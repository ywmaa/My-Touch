// A selection layer cutting a hole: what's drawn below it is multiplied by 1 - the boundary (its
// alpha too), so it turns transparent inside. The layer's opacity is how much.
shader_type canvas_item;
render_mode blend_mul, unshaded;

varying float strength;

void vertex() {
	strength = COLOR.a; // The modulate (COLOR in fragment() already holds the texture)
}

void fragment() {
	float m = texture(TEXTURE, UV).r * strength;
	COLOR = vec4(1.0 - m);
}
