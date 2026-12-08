// Smudge dabs, drawn straight into a raster layer's pixels (premultiplied): each lays down the paint
// the brush carries, as much as amount * the tip's shape. What it carries is what the previous dab
// left there, which is what the one before left, and so on: the dabs of one frame all read the same
// copy of the pixels (snapshot, made every frame), so the chain is replayed from it: chain_offsets
// (layer pixels from this dab to the earlier ones, latest first) and their amounts. The oldest is
// the last dab of an earlier frame, already in the copy. paint_load mixes the brush's own paint
// into what it carries at each dab (the wet brush; 0 for smudging).
//
// SMUDGE_MUL then SMUDGE_ADD (two draws per dab) make out = here * (1 - a) + picked * a on all four
// channels, transparency included, from the pixels as they are (dabs of the same frame build up):
// blend_mul multiplies by (1 - a); blend_add adds rgb * alpha and alpha * alpha, so the color is
// sent divided by sqrt(alpha) and the alpha as sqrt(alpha).
// SMUDGE_REPLACE (Pigment mixing) writes the spectral mix of the copy here and the picked paint.

uniform sampler2D snapshot : filter_linear, repeat_disable;
uniform vec2 pixels_size = vec2(1.0);
const int MAX_CHAIN = 16;
uniform int chain_count = 0;
uniform vec2 chain_offsets[MAX_CHAIN];
uniform float chain_amounts[MAX_CHAIN];
uniform float amount = 0.5;
uniform bool use_tip = false;
uniform float hardness : hint_range(0.0, 1.0) = 1.0;
uniform bool pixel_hard = false;
uniform vec4 load_color = vec4(0.0); // Premultiplied
uniform float paint_load = 0.0;

#include "res://src/layers/shaders/raster_selection.gdshaderinc"
#ifdef SMUDGE_REPLACE
#include "res://src/layers/shaders/spectral_mix.gdshaderinc"
#endif

varying vec2 layer_position;

void vertex() {
	layer_position = VERTEX; // The dabs are drawn in the layer's own pixels
}

float dab_shape(vec2 uv, sampler2D tip) {
	if (use_tip) {
		return texture(tip, uv).a;
	}
	float r = length(uv * 2.0 - 1.0);
	if (pixel_hard) {
		return r <= 1.0 ? 1.0 : 0.0;
	}
	float edge = max(1.0 - hardness, fwidth(r) * 1.5);
	return 1.0 - smoothstep(1.0 - edge, 1.0, r);
}

vec4 sample_pixels(vec2 at) {
	vec2 uv = at / pixels_size;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return vec4(0.0);
	}
	return texture(snapshot, uv);
}

// The paint the brush carries to [at] (this dab's pixel), [shape] being the tip there.
vec4 carried_paint(vec2 at, float shape) {
	if (chain_count <= 0) {
		return mix(sample_pixels(at), load_color, paint_load);
	}
	vec4 carried = sample_pixels(at + chain_offsets[chain_count - 1]);
	for (int m = chain_count - 2; m >= 0; m--) {
		float a = clamp(chain_amounts[m] * shape, 0.0, 1.0);
		carried = mix(sample_pixels(at + chain_offsets[m]), mix(carried, load_color, paint_load), a);
	}
	return mix(carried, load_color, paint_load);
}

void fragment() {
	float shape = dab_shape(UV, TEXTURE) * selected(layer_position / pixels_size);
	float a = clamp(amount * shape, 0.0, 1.0);
#ifndef SMUDGE_MUL
	vec4 picked = carried_paint(layer_position, shape);
#endif
#ifdef SMUDGE_MUL
	COLOR = vec4(1.0 - a);
#endif
#ifdef SMUDGE_ADD
	vec4 d = picked * a;
	float k = sqrt(max(d.a, 0.0));
	COLOR = k > 0.00001 ? vec4(d.rgb / k, k) : vec4(0.0);
#endif
#ifdef SMUDGE_REPLACE
	if (a < 0.002) {
		discard;
	}
	// The two paints in proportion to how much of each there is (their coverage), mixed as pigments
	vec4 here = sample_pixels(layer_position);
	float from_picked = picked.a * a;
	float from_here = here.a * (1.0 - a);
	float alpha = from_picked + from_here;
	vec3 color = vec3(0.0);
	if (alpha > 0.0001) {
		if (from_here <= 0.0001) {
			color = picked.rgb / max(picked.a, 0.0001);
		} else if (from_picked <= 0.0001) {
			color = here.rgb / here.a;
		} else {
			color = spectral_mix(here.rgb / here.a, picked.rgb / picked.a, from_picked / alpha);
		}
	}
	COLOR = vec4(color * alpha, alpha);
#endif
}
