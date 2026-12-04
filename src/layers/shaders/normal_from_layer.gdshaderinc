// Another layer's pixels (a paint layer painted with the normal map brush, or an imported normal
// map image) as this layer's normal map: lights shade it. Unpainted (transparent) = flat.
uniform bool use_normal_map = false;
uniform sampler2D normal_texture : filter_linear;
uniform bool normal_premultiplied = true; // Paint layers' pixels are, images aren't
// From this layer's UV to the normal map layer's (they may be placed, sized or rotated differently)
uniform vec2 normal_uv_x = vec2(1.0, 0.0);
uniform vec2 normal_uv_y = vec2(0.0, 1.0);
uniform vec2 normal_uv_origin = vec2(0.0);
// A height map instead: the layer's brightness is how high the surface is (transparent: lowest),
// its slopes become the normals. Strength: how steep a slope gets.
uniform bool normal_from_height = false;
uniform float height_strength = 8.0;

float height_at(vec2 uv) {
	vec4 pixel = texture(normal_texture, uv);
	vec3 premultiplied = normal_premultiplied ? pixel.rgb : pixel.rgb * pixel.a;
	return dot(premultiplied, vec3(0.299, 0.587, 0.114));
}

// Canvas y points down and Godot's normal maps have green up (see the normal map brush)
vec3 normal_from_heights(vec2 uv) {
	// Sobel: the slope over the 3x3 pixels around, which smooths out 8-bit height steps
	vec2 texel = 1.0 / vec2(textureSize(normal_texture, 0));
	float tl = height_at(uv + texel * vec2(-1.0, -1.0));
	float t = height_at(uv + texel * vec2(0.0, -1.0));
	float tr = height_at(uv + texel * vec2(1.0, -1.0));
	float l = height_at(uv + texel * vec2(-1.0, 0.0));
	float r = height_at(uv + texel * vec2(1.0, 0.0));
	float bl = height_at(uv + texel * vec2(-1.0, 1.0));
	float b = height_at(uv + texel * vec2(0.0, 1.0));
	float br = height_at(uv + texel * vec2(1.0, 1.0));
	float dx = ((tr + 2.0 * r + br) - (tl + 2.0 * l + bl)) * 0.25;
	float dy = ((bl + 2.0 * b + br) - (tl + 2.0 * t + tr)) * 0.25;
	vec3 normal = normalize(vec3(-dx * height_strength, dy * height_strength, 1.0));
	return normal * 0.5 + 0.5;
}

// Always write NORMAL_MAP from this in a shader that writes it anywhere: its default (0, 0, 1)
// decodes to a tilted surface (lit off-center, with a hard dark edge). Flat is (0.5, 0.5, 1).
vec3 layer_normal(vec2 uv) {
	vec3 flat_normal = vec3(0.5, 0.5, 1.0);
	if (!use_normal_map) {
		return flat_normal;
	}
	vec2 normal_uv = normal_uv_x * uv.x + normal_uv_y * uv.y + normal_uv_origin;
	if (normal_uv.x < 0.0 || normal_uv.y < 0.0 || normal_uv.x > 1.0 || normal_uv.y > 1.0) {
		return flat_normal;
	}
	if (normal_from_height) {
		return normal_from_heights(normal_uv);
	}
	vec4 normal_pixel = texture(normal_texture, normal_uv);
	if (normal_pixel.a <= 0.0) {
		return flat_normal;
	}
	vec3 encoded = normal_premultiplied ? normal_pixel.rgb / normal_pixel.a : normal_pixel.rgb;
	return mix(flat_normal, encoded, normal_pixel.a);
}
