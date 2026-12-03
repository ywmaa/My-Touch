shader_type canvas_item;
// Erases with the finished stroke: multiplies every channel (premultiplied) by what is left.
render_mode blend_mul;

uniform float opacity = 1.0;

#include "res://src/layers/shaders/raster_selection.gdshaderinc"

void fragment() {
	COLOR = vec4(1.0 - texture(TEXTURE, UV).a * opacity * selected(UV));
}
