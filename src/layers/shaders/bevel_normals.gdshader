// Bevel from the shape, pass 2 (see BevelNormals): the distances of pass 1 as a height (rounded:
// rising steeply from the edge, flat from the width inward), its slopes as normals, as the height
// map reading does (normal_from_layer.gdshaderinc). Transparent pixels stay flat.
shader_type canvas_item;
render_mode blend_disabled;

uniform sampler2D distances : filter_nearest, repeat_disable;
uniform sampler2D source : filter_nearest, repeat_disable;
uniform float width = 8.0;

float height_at(vec2 uv) {
	vec2 rg = texture(distances, clamp(uv, vec2(0.0), vec2(1.0))).rg;
	float t = (rg.r * 255.0 + rg.g) / 255.0; // 0 at the edge, 1 at the width
	return width * (1.0 - (1.0 - t) * (1.0 - t)); // In pixels: slopes in pixels per pixel
}

void fragment() {
	if (texture(source, UV).a < 0.5) {
		COLOR = vec4(0.5, 0.5, 1.0, 1.0);
	} else {
		// The slopes over a few pixels for wide bevels: the distances wobble by a fraction of a pixel,
		// which a 3x3 stencil turns into streaks
		vec2 texel = clamp(width / 8.0, 1.0, 4.0) / vec2(textureSize(distances, 0));
		float tl = height_at(UV + texel * vec2(-1.0, -1.0));
		float t = height_at(UV + texel * vec2(0.0, -1.0));
		float tr = height_at(UV + texel * vec2(1.0, -1.0));
		float l = height_at(UV + texel * vec2(-1.0, 0.0));
		float r = height_at(UV + texel * vec2(1.0, 0.0));
		float bl = height_at(UV + texel * vec2(-1.0, 1.0));
		float b = height_at(UV + texel * vec2(0.0, 1.0));
		float br = height_at(UV + texel * vec2(1.0, 1.0));
		float spacing = clamp(width / 8.0, 1.0, 4.0);
		float dx = ((tr + 2.0 * r + br) - (tl + 2.0 * l + bl)) / (8.0 * spacing);
		float dy = ((bl + 2.0 * b + br) - (tl + 2.0 * t + tr)) / (8.0 * spacing);
		// Canvas y points down and the normals have green up (see the normal map brush)
		vec3 n = normalize(vec3(-dx, dy, 1.0));
		COLOR = vec4(n * 0.5 + 0.5, 1.0);
	}
}
