shader_type canvas_item;
// Merges the finished stroke (premultiplied) into the layer at the stroke opacity.
render_mode blend_premul_alpha;

uniform float opacity = 1.0;

void fragment() {
	COLOR = texture(TEXTURE, UV) * opacity;
}
