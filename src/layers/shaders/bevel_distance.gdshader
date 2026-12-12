// Bevel from the shape, pass 1 (see BevelNormals): each pixel of the shape (a source layer's
// alpha) gets its distance to the nearest transparent pixel (or the picture's edge), up to the
// width, measured as a circle (round corners), a square (sharp corners) or a diamond (cut corners).
// Searched ring by ring, each way that reaches it refined between rings to a fraction of a pixel.
// Written as 16 bits over red and green (0 at the edge, 1 at the width or farther).
shader_type canvas_item;
render_mode blend_disabled;

uniform sampler2D source : filter_nearest, repeat_disable; // The layer's pixels (helpers can't read TEXTURE)
uniform sampler2D source_smooth : filter_linear, repeat_disable; // The same, filtered: the edge between pixels
uniform float width = 8.0; // In the source's pixels
uniform int shape = 0; // 0 round, 1 square, 2 diamond

bool outside(vec2 uv) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return true; }
	return texture(source, uv).a < 0.5;
}

float alpha_between(vec2 uv) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return 0.0; }
	return texture(source_smooth, uv).a;
}

float metric(vec2 o) {
	if (shape == 1) { return max(abs(o.x), abs(o.y)); }
	if (shape == 2) { return (abs(o.x) + abs(o.y)) * 0.70710678; }
	return length(o);
}

void fragment() {
	float w = clamp(width, 1.0, 64.0);
	float best = w;
	if (outside(UV)) {
		best = 0.0;
	} else {
		vec2 texel = 1.0 / vec2(textureSize(source, 0));
		int rings = int(clamp(ceil(w / 1.5), 1.0, 43.0));
		bool found = false;
		for (int r = 1; r <= rings; r++) {
			float radius = w * float(r) / float(rings);
			float inner = w * float(r - 1) / float(rings);
			int steps = int(clamp(ceil(6.2832 * radius / 1.5), 8.0, 96.0));
			for (int k = 0; k < steps; k++) {
				float angle = 6.2832 * float(k) / float(steps);
				vec2 way = vec2(cos(angle), sin(angle));
				if (outside(UV + way * radius * texel)) {
					found = true;
					// Where the edge is that way, between this ring and the one before, to a
					// fraction of a pixel (rings alone leave steps in the shading); the nearest of
					// these over every way that reaches it is the distance
					float lo = inner;
					float hi = radius;
					for (int i = 0; i < 6; i++) {
						float m = (lo + hi) * 0.5;
						if (alpha_between(UV + way * m * texel) < 0.5) { hi = m; } else { lo = m; }
					}
					best = min(best, metric(way * (lo + hi) * 0.5));
				}
			}
			// Farther rings can't be nearer (by this measure) once one was found
			if (found && inner * (shape == 1 ? 0.70710678 : 1.0) >= best) { break; }
		}
	}
	float v = clamp(best / w, 0.0, 1.0) * 255.0;
	COLOR = vec4(floor(v) / 255.0, fract(v), 0.0, 1.0);
}
