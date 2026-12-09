// The 3D light layer's picture: its scene's render (how lit each pixel is) as shadows of a color.
// The layer's opacity is how strong they are.
shader_type canvas_item;
render_mode unshaded;

uniform vec4 tint : source_color = vec4(0.0, 0.0, 0.0, 0.6);

varying float strength;

void vertex() {
	strength = COLOR.a; // The modulate (COLOR in fragment() already holds the texture)
}

void fragment() {
	float lit = clamp(texture(TEXTURE, UV).r, 0.0, 1.0);
	COLOR = vec4(tint.rgb, tint.a * (1.0 - lit) * strength);
}
