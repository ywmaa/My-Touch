shader_type canvas_item;
// Marching ants around the pixel selection: moving black and white dashes on its edge.
// The texture is the selection mask (alpha = selected).

void fragment() {
	float inside = step(0.5, texture(TEXTURE, UV).a);
	vec2 texel = TEXTURE_PIXEL_SIZE;
	float neighbors = step(0.5, texture(TEXTURE, UV + vec2(texel.x, 0.0)).a)
		+ step(0.5, texture(TEXTURE, UV - vec2(texel.x, 0.0)).a)
		+ step(0.5, texture(TEXTURE, UV + vec2(0.0, texel.y)).a)
		+ step(0.5, texture(TEXTURE, UV - vec2(0.0, texel.y)).a);
	float edge = inside * step(neighbors, 3.5); // Selected, next to an unselected pixel
	float dash = mod(floor((FRAGCOORD.x + FRAGCOORD.y) / 4.0 + TIME * 6.0), 2.0);
	COLOR = vec4(vec3(dash), edge);
}
