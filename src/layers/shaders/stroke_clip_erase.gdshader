shader_type canvas_item;
render_mode blend_sub;
// An eraser stroke clipped by the selection it was drawn in (see stroke_clip.gdshaderinc).

#include "res://src/layers/shaders/stroke_clip.gdshaderinc"

void vertex() {
	clip_uv = clip_uv_of(VERTEX);
}

void fragment() {
	// blend_sub takes away alpha * alpha: the square root makes the mask scale it linearly
	COLOR.a *= sqrt(clip_amount(clip_uv));
}
