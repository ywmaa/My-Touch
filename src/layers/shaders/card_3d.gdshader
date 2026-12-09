// A layer as a flat card in the 3D light's scene (light_3d_layer), or the backdrop behind them.
// It renders how lit it is, not its colors: the light layer turns that into shadows (and
// highlights) over the canvas. Its picture's alpha is its shape: it casts shadows from its opaque
// pixels only (alpha scissor works in the shadow pass too).
// Output: red = lit / 2 (1 = lit as a flat card facing the viewer; less: shadow or a slope turned
// away; more: a slope facing the light), so values above 1 survive the 8-bit render.
shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled;

// The layer's normal or height map, as the 2D lights read it (base_layer._set_normal_uniforms)
#include "res://src/layers/shaders/normal_from_layer.gdshaderinc"

uniform sampler2D picture : filter_linear, repeat_disable;
uniform bool receives = true; // Off: no shadows on it (it still hides the backdrop behind it)
// How far back (toward the backdrop, canvas pixels) the card stands in the light's view: a flat card
// can't shadow itself, but the shadow map's coarse texels would say so in rings (acne). Less than
// the light layer's CARD_SPACING, so it still shadows the cards behind it.
uniform float shadow_push = 3.0;

void vertex() {
	if (IN_SHADOW_PASS) {
		VERTEX.z -= shadow_push; // The card's own z is the canvas's (its transform keeps z unscaled)
	}
}

void fragment() {
	ALBEDO = vec3(1.0);
	ALPHA = texture(picture, UV).a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	NORMAL_MAP = layer_normal(UV);
}

void light() {
	float shadow = receives ? ATTENUATION : 1.0;
	// The surface's slope relative to a flat card (whose normal is the view's z): flat parts stay
	// as they are, slopes facing away darken, those facing the light brighten
	float shade = 1.0;
	if (use_normal_map) {
		shade = clamp(max(dot(NORMAL, LIGHT), 0.0) / max(LIGHT.z, 0.1), 0.0, 2.0);
	}
	DIFFUSE_LIGHT += vec3(shadow * shade * 0.5);
}
