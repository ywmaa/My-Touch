// Another layer's pixels (a paint layer painted with the normal map brush, or an imported normal
// map image) as this layer's normal map: lights shade it. Unpainted (transparent) = flat.
uniform bool use_normal_map = false;
uniform sampler2D normal_texture : filter_linear;
uniform bool normal_premultiplied = true; // Paint layers' pixels are, images aren't
// From this layer's UV to the normal map layer's (they may be placed, sized or rotated differently)
uniform vec2 normal_uv_x = vec2(1.0, 0.0);
uniform vec2 normal_uv_y = vec2(0.0, 1.0);
uniform vec2 normal_uv_origin = vec2(0.0);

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
	vec4 normal_pixel = texture(normal_texture, normal_uv);
	if (normal_pixel.a <= 0.0) {
		return flat_normal;
	}
	vec3 encoded = normal_premultiplied ? normal_pixel.rgb / normal_pixel.a : normal_pixel.rgb;
	return mix(flat_normal, encoded, normal_pixel.a);
}
