shader_type canvas_item;
// One brush dab into the stroke buffer: the draw color tinted by the tip's shape.
// Normal blending onto the transparent buffer keeps it premultiplied.

uniform bool use_tip = false; // Texture tip, else a round tip
uniform float hardness : hint_range(0.0, 1.0) = 1.0;
uniform bool pixel_hard = false; // No antialiasing (pencil)

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	float shape;
	if (use_tip) {
		shape = texture(TEXTURE, UV).a;
	} else {
		float r = length(UV * 2.0 - 1.0);
		if (pixel_hard) {
			shape = r <= 1.0 ? 1.0 : 0.0;
		} else {
			float edge = max(1.0 - hardness, fwidth(r) * 1.5);
			shape = 1.0 - smoothstep(1.0 - edge, 1.0, r);
		}
	}
	COLOR = vec4(tint.rgb, tint.a * shape);
}
