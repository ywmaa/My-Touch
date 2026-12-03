shader_type canvas_item;
// Marching ants around the pixel selection: moving black and white dashes on its edge.
// The texture is the selection mask (alpha = selected).
// Neighbors are looked one screen pixel away (zoomed out, several mask pixels share a
// screen pixel and a one-texel edge would be skipped here and there), and outside the canvas
// counts as not selected, so edges along the canvas border show too.

float selected_at(sampler2D mask, vec2 uv) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 0.0;
	}
	return step(0.5, texture(mask, uv).a);
}

void fragment() {
	float inside = selected_at(TEXTURE, UV);
	vec2 reach = fwidth(UV); // One screen pixel: never skips texels zoomed out, stays thin zoomed in
	float neighbors = selected_at(TEXTURE, UV + vec2(reach.x, 0.0))
		+ selected_at(TEXTURE, UV - vec2(reach.x, 0.0))
		+ selected_at(TEXTURE, UV + vec2(0.0, reach.y))
		+ selected_at(TEXTURE, UV - vec2(0.0, reach.y));
	float edge = inside * step(neighbors, 3.5); // Selected, next to something unselected
	float dash = mod(floor((FRAGCOORD.x + FRAGCOORD.y) / 4.0 + TIME * 6.0), 2.0);
	COLOR = vec4(vec3(dash), edge);
}
