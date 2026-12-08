// The pixel selection (canvas space) seen from a raster layer's own pixels, which may be moved,
// rotated or scaled. selected() is 1 where painting is allowed.
uniform bool use_selection = false;
uniform sampler2D selection : filter_linear;
uniform bool selection_red = false; // A stroke's own mask (L8): how much is in its red
uniform vec2 canvas_size = vec2(1.0);
uniform vec2 layer_size = vec2(1.0);
uniform vec2 to_canvas_x = vec2(1.0, 0.0);
uniform vec2 to_canvas_y = vec2(0.0, 1.0);
uniform vec2 to_canvas_origin = vec2(0.0);

float selected(vec2 layer_uv) {
	if (!use_selection) {
		return 1.0;
	}
	vec2 local = layer_uv * layer_size;
	vec2 canvas_uv = (to_canvas_x * local.x + to_canvas_y * local.y + to_canvas_origin) / canvas_size;
	if (canvas_uv.x < 0.0 || canvas_uv.y < 0.0 || canvas_uv.x > 1.0 || canvas_uv.y > 1.0) {
		return 0.0;
	}
	vec4 mask = texture(selection, canvas_uv);
	return selection_red ? mask.r : mask.a;
}
