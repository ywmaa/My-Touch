// A layer as a flat card in the 3D light's scene (light_3d_layer), or the backdrop behind them.
// It renders how lit it is (1 lit, 0 in shadow), not its colors: the light layer turns that into
// shadows over the canvas. Its picture's alpha is its shape: it casts shadows from its opaque
// pixels only (alpha scissor works in the shadow pass too).
shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled;

uniform sampler2D picture : filter_linear, repeat_disable;
uniform bool receives = true; // Off: always lit (it still hides the backdrop behind it)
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
}

void light() {
	// How much light arrives, shadows included, whatever the angle (the cards face the viewer)
	DIFFUSE_LIGHT += vec3(receives ? ATTENUATION : 1.0);
}
