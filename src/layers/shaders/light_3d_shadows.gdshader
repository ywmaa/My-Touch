// The 3D light layer's picture: its scene's render (how lit each pixel is, see card_3d.gdshader)
// as shadows of a color, and highlights of the light's color where slopes (normal maps) face it.
// The layer's opacity is how strong they are.
shader_type canvas_item;
render_mode unshaded;

uniform vec4 tint : source_color = vec4(0.0, 0.0, 0.0, 0.6);
uniform vec4 highlight : source_color = vec4(1.0, 0.95, 0.85, 0.5);

varying float strength;

void vertex() {
	strength = COLOR.a; // The modulate (COLOR in fragment() already holds the texture)
}

// The 3D render is stored in sRGB: back to the linear value the cards wrote
float to_linear(float c) {
	return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}

void fragment() {
	float lit = clamp(to_linear(texture(TEXTURE, UV).r) * 2.0, 0.0, 2.0);
	if (lit < 1.0) {
		COLOR = vec4(tint.rgb, tint.a * (1.0 - lit) * strength);
	} else {
		COLOR = vec4(highlight.rgb, highlight.a * min(lit - 1.0, 1.0) * strength);
	}
}
