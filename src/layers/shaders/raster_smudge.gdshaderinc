// Smudge dabs, drawn straight into a raster layer's pixels (premultiplied): each lays down the paint
// the brush carries, as much as amount * the tip's shape. What it carries is what the previous dab
// left there, which is what the one before left, and so on: the dabs of one frame all read the same
// copy of the pixels (snapshot, made every frame), so the chain is replayed from it: chain_offsets
// (layer pixels from this dab to the earlier ones, latest first) and their amounts. The oldest is
// the last dab of an earlier frame, already in the copy. paint_load mixes the brush's own paint
// into what it carries at each dab, and its dabs mix with the paint they land on (the wet brush;
// 0 for smudging). With pigment, paints mix as pigments (spectral_mix) instead of as light.
//
// SMUDGE_MUL then SMUDGE_ADD (two draws per dab) make out = here * (1 - a) + picked * a on all four
// channels, transparency included, from the pixels as they are (dabs of the same frame build up):
// blend_mul multiplies by (1 - a); blend_add adds rgb * alpha and alpha * alpha, so the color is
// sent divided by sqrt(alpha) and the alpha as sqrt(alpha). (The pixels can't be read as they are
// in a shader instead: the 2D back buffer loses the transparency on the Mobile renderer.)
// With pigment the paints don't mix linearly: the add draw aims at the pigment mix (added_paint).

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
uniform float pickup = -1.0; // How much of the paint under it the brush takes up per dab (-1: all, smudging)
uniform bool pigment = false;
uniform bool smear_alpha = true; // Transparency mixes as a color does (else only paint mixes)

#ifdef READS_PIXELS
// The pixels as the dabs before this one left them (a BackBufferCopy of this spot before each dab).
// On the Mobile renderer its transparency reads 1 (screen_alpha false).
uniform sampler2D screen_pixels : hint_screen_texture, filter_nearest;
uniform bool screen_alpha = false;
#endif

#include "res://src/layers/shaders/raster_selection.gdshaderinc"
#include "res://src/layers/shaders/spectral_mix.gdshaderinc"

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

// Paints x and y (premultiplied) mixed, t of y: with pigment and as_paint as paints (spectral_mix,
// which costs a lot), in proportion to how much of each there is (their coverage); else as light.
vec4 mix_paint(vec4 x, vec4 y, float t, bool as_paint) {
	if (!pigment || !as_paint) {
		return mix(x, y, t);
	}
	float from_x = x.a * (1.0 - t);
	float from_y = y.a * t;
	float alpha = from_x + from_y;
	if (alpha <= 0.0001) {
		return vec4(0.0);
	}
	// Nearly transparent paint has no color to speak of (8 bits divided by a tiny alpha: specks)
	if (x.a < 0.01 || y.a < 0.01 || from_x <= 0.0001 || from_y <= 0.0001) {
		return mix(x, y, t);
	}
	vec3 color_x = min(x.rgb / x.a, vec3(1.0));
	vec3 color_y = min(y.rgb / y.a, vec3(1.0));
	return vec4(spectral_mix(color_x, color_y, from_y / alpha) * alpha, alpha);
}

// A brush loaded with paint (the wet brush) without smear_alpha always lays paint down: what it
// carries is the paints mixed (in proportion to how much of each) at full coverage; empty canvas
// doesn't thin it. With smear_alpha it does (reloading brings the coverage back).
vec4 loaded(vec4 carried) {
	if (paint_load <= 0.0 || smear_alpha || carried.a <= 0.0001) {
		return carried;
	}
	return vec4(carried.rgb / carried.a, 1.0);
}

// The brush's paint after a dab: loaded with its own paint again.
vec4 reload(vec4 carried, bool as_paint) {
	return paint_load > 0.0 ? loaded(mix_paint(carried, load_color, paint_load, as_paint)) : carried;
}

// What a dab lays down where the paint [here] is, the brush carrying [carried]: wet paint (the wet
// brush) mixes with the paint it lands on (more the wetter: pickup); smudging lays down what it carries.
// How much of the paint [here] wet paint mixes in where it lands (see laid).
float laid_amount(vec4 here, vec4 carried) {
	if (paint_load <= 0.0) {
		return 0.0;
	}
	if (smear_alpha) { // Empty canvas mixes in too: the paint thins
		return 0.75 * max(pickup, 0.0);
	}
	if (here.a <= 0.0001 || carried.a <= 0.0001) {
		return 0.0;
	}
	// The same all over the dab (scaled by the tip's shape, the dab's edges would show)
	return 0.75 * max(pickup, 0.0) * here.a;
}

vec4 laid(vec4 here, vec4 carried, bool as_paint) {
	float amount_here = laid_amount(here, carried);
	if (amount_here <= 0.0) {
		return carried;
	}
	vec4 mixed = mix_paint(carried, here, amount_here, as_paint);
	return smear_alpha ? mixed : loaded(mixed);
}

// The paint the brush carries to [at] (this dab's pixel), [shape] being the tip there. At each dab
// the brush lays down what it carries (as much as that dab's amount), picks up some of the result
// there (pickup; smudging: all of it) and is loaded with its own paint again (paint_load).
// With pigment, smudging mixes the dabs replayed after the earliest as light: the pigment mix costs a
// lot (for every pixel of every dab), and what the brush carries from frame to frame is in the
// pixels, which each dab's own mix wrote as paints. Wet paint mixes as paints all along (as light,
// blue and yellow carried along make grey, not green).
vec4 carried_paint(vec2 at, float shape) {
	bool wet = paint_load > 0.0;
	float p = pickup < 0.0 ? 1.0 : clamp(pickup * shape, 0.0, 1.0);
	if (chain_count <= 0) {
		return reload(sample_pixels(at), true);
	}
	vec4 carried = reload(sample_pixels(at + chain_offsets[chain_count - 1]), true);
	for (int m = chain_count - 2; m >= 0; m--) {
		float a = clamp(chain_amounts[m] * shape, 0.0, 1.0);
		vec4 here = sample_pixels(at + chain_offsets[m]);
		vec4 result = mix_paint(here, laid(here, carried, wet), a, wet);
		carried = reload(mix_paint(carried, result, p, wet), wet);
	}
	return carried;
}

// The two draws make out = here * (1 - a) + added. Mixing as light, added is picked * a. With pigment,
// out is to be the pigment mix of here (the pixels as they are: READS_PIXELS) and the picked paint.
// added can't be below 0 (rarely needed: here * (1 - a) is dark). Smudging without smear_alpha aims at
// the mix with here's coverage.
vec4 added_paint(vec4 here, vec4 picked, float a) {
	if (!pigment && (smear_alpha || paint_load > 0.0)) {
		return picked * a;
	}
	vec4 target = mix_paint(here, picked, a, true);
	if (!smear_alpha && paint_load <= 0.0) {
		// Smudging without smear_alpha: the colors mix, each pixel keeps its coverage
		target = target.a > 0.0001 ? vec4(target.rgb / target.a * here.a, here.a) : here;
	}
	return max(target - here * (1.0 - a), vec4(0.0));
}

// The paint under this pixel of the dab now: the copy, without this frame's earlier dabs, or with
// READS_PIXELS the pixels as they are. Where their transparency can't be read (screen_alpha false),
// only where the copy is opaque (dabs over paint keep it opaque): guessing it from the color made
// paint mixed over empty canvas drift brighter. Elsewhere the copy (over empty canvas it has nothing,
// and the dab then just covers).
vec4 paint_here(vec2 screen_uv) {
	vec4 copy = sample_pixels(layer_position);
#ifdef READS_PIXELS
	vec4 now = texture(screen_pixels, screen_uv);
	if (screen_alpha) {
		return now;
	}
	return copy.a > 0.996 ? vec4(now.rgb, 1.0) : copy;
#else
	return copy;
#endif
}

void fragment() {
	float shape = dab_shape(UV, TEXTURE) * selected(layer_position / pixels_size);
	float a = clamp(amount * shape, 0.0, 1.0);
	if (a < 0.002) {
		discard;
	}
#ifdef SMUDGE_MUL
	COLOR = vec4(1.0 - a);
#endif
#ifdef SMUDGE_ADD
	vec4 here = paint_here(SCREEN_UV);
	vec4 carried = carried_paint(layer_position, shape);
	vec4 added;
	if (pigment && paint_load > 0.0) {
		// Wet paint: laid on the paint here (mixing in amount_here of it), then covering a of it, as one
		// pigment mix (here's part: 1 - a + a * amount_here)
		float amount_here = laid_amount(here, carried);
		vec4 brush_paint = smear_alpha || amount_here <= 0.0 ? carried : loaded(carried);
		vec4 target = mix_paint(here, brush_paint, a * (1.0 - amount_here), true);
		// The coverage as the two steps make it (the one mix gives the brush only a * (1 - amount_here))
		float laid_alpha = smear_alpha ? mix(carried.a, here.a, amount_here) : brush_paint.a;
		float alpha = here.a * (1.0 - a) + laid_alpha * a;
		target = target.a > 0.0001 ? vec4(target.rgb / target.a * alpha, alpha) : vec4(0.0);
		added = max(target - here * (1.0 - a), vec4(0.0));
	} else {
		added = added_paint(here, laid(here, carried, true), a);
	}
	float k = sqrt(max(added.a, 0.0));
	COLOR = k > 0.00001 ? vec4(added.rgb / k, k) : vec4(0.0);
#endif
}
