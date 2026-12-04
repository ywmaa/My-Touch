shader_type canvas_item;
render_mode blend_mix;
// A stroke clipped by the selection it was drawn in (see stroke_clip.gdshaderinc).

#include "res://src/layers/shaders/stroke_clip.gdshaderinc"

// Textured strokes: the tip's alpha in the stroke's color
uniform bool tint = false;
uniform vec3 texture_color;

void vertex() {
	clip_uv = clip_uv_of(VERTEX);
}

void fragment() {
	vec4 color = COLOR;
	if (tint) {
		color.rgb = texture_color;
	}
	color.a *= clip_amount(clip_uv);
	COLOR = color;
}
