// Shared by gradient_fill.gdshader (draw) and gradient_erase.gdshader (erase).
// Points are in the layer's local space (canvas pixels). The colors come from the layer's color
// ramp, baked into a 1D texture (GradientTexture1D), so any number of stops works.
#include "res://src/layers/shaders/gradient_shape.gdshaderinc"

uniform vec2 start_point;
uniform vec2 end_point;
uniform sampler2D ramp : filter_linear, repeat_disable;
uniform int shape = 0; // See gradient_shape.gdshaderinc

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float gradient_offset() {
	return gradient_factor(local_pos, start_point, end_point, shape);
}

vec4 gradient_color() {
	return texture(ramp, vec2(gradient_offset(), 0.5));
}
