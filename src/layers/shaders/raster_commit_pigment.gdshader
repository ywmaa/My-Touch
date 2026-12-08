shader_type canvas_item;
// Merges the finished stroke (premultiplied) into the layer at the stroke opacity, mixing with
// the paint already there as pigments do (Pigment mixing). A blend mode can't do that math, so the
// pixels under the stroke come in as a texture (the area undo reads just before the merge draws,
// see raster_layer._give_pixels_under) and the mixed result is written over them.
render_mode blend_disabled;

uniform float opacity = 1.0;
uniform sampler2D pixels_under : filter_nearest;
uniform vec4 under_rect = vec4(0.0, 0.0, 1.0, 1.0); // The area pixels_under covers, in the layer's pixels

#include "res://src/layers/shaders/raster_selection.gdshaderinc"
#include "res://src/layers/shaders/spectral_mix.gdshaderinc"

varying vec2 pixel_position;

void vertex() {
	pixel_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; // Where in the layer's pixels
}

void fragment() {
	vec4 stroke = texture(TEXTURE, UV) * opacity * selected(UV);
	vec2 under_uv = (pixel_position - under_rect.xy) / under_rect.zw;
	if (stroke.a <= 0.0 || any(lessThan(under_uv, vec2(0.0))) || any(greaterThan(under_uv, vec2(1.0)))) {
		discard; // Untouched pixels stay exactly as they are
	}
	COLOR = spectral_over(stroke, texture(pixels_under, under_uv));
}
