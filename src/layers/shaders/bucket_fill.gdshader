shader_type canvas_item;
#include "res://src/layers/shaders/gradient_shape.gdshaderinc"

// The texture is the fill mask (L8: white where filled).
uniform vec4 fill_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
// Grows the fill by this many pixels, so it reaches under the soft edges of the lines.
uniform int grow = 1;

// Filling animation, only for show: 1.0 means done (the whole fill is visible).
uniform float progress = 1.0;
uniform vec2 center = vec2(0.0); // Click position, in texture pixels
uniform float max_radius = 1.0; // Distance from the click to the farthest filled pixel

// A gradient instead of the color (the gradient tool limited to a color area): its ramp, ends and
// shape, in a space where the mask's top left pixel is at ramp_origin.
uniform bool use_ramp = false;
uniform sampler2D ramp : filter_linear, repeat_disable;
uniform vec2 ramp_origin;
uniform vec2 ramp_start;
uniform vec2 ramp_end;
uniform int ramp_shape = 0;

void fragment() {
	float mask = texture(TEXTURE, UV).r;
	for (int x = -grow; x <= grow; x++) {
		for (int y = -grow; y <= grow; y++) {
			if (x * x + y * y <= grow * grow) {
				mask = max(mask, texture(TEXTURE, UV + vec2(float(x), float(y)) * TEXTURE_PIXEL_SIZE).r);
			}
		}
	}
	vec3 color = fill_color.rgb;
	float alpha = fill_color.a;
	if (use_ramp) {
		vec4 along = texture(ramp, vec2(gradient_factor(ramp_origin + UV / TEXTURE_PIXEL_SIZE, ramp_start, ramp_end, ramp_shape), 0.5));
		color = along.rgb;
		alpha = along.a;
	}
	if (progress < 1.0) {
		// A wobbly liquid front spreading from the click, with a light rim
		vec2 offset = UV / TEXTURE_PIXEL_SIZE - center;
		float distance_to_center = length(offset);
		float angle = atan(offset.y, offset.x);
		float wobble = (sin(angle * 7.0 + TIME * 6.0) + 0.5 * sin(angle * 13.0 - TIME * 4.0))
				* min(max_radius * 0.02, 12.0) * (1.0 - progress);
		float soft = clamp(max_radius * 0.03, 2.0, 24.0);
		float front = progress * (max_radius + soft * 2.0) + wobble;
		mask *= 1.0 - smoothstep(front - soft, front, distance_to_center);
		float rim = 1.0 - clamp(abs(distance_to_center - (front - soft)) / (soft * 2.0), 0.0, 1.0);
		color = mix(color, vec3(1.0), rim * 0.45 * (1.0 - progress * progress));
	}
	COLOR = vec4(color, alpha * mask);
}
