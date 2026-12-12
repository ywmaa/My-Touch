// Where a point is along a gradient from start to end: 0 at the start, 1 at the end.
// Shapes (saved by index, only append): 0 linear, 1 radial, 2 reflected, 3 conic, 4 box.
float gradient_factor(vec2 p, vec2 start, vec2 end, int shape) {
	vec2 dir = end - start;
	float len_sq = max(dot(dir, dir), 0.000001);
	vec2 d = p - start;
	float along = dot(d, dir);
	float across = dir.x * d.y - dir.y * d.x;
	if (shape == 1) {
		return clamp(length(d) / sqrt(len_sq), 0.0, 1.0);
	}
	if (shape == 3) {
		// Once around the start, clockwise from the drag's direction
		float turn = atan(across, along) / 6.28318530718;
		return turn < 0.0 ? turn + 1.0 : turn;
	}
	if (shape == 4) {
		// Squares around the start, turned with the drag: its end is on the outer one's side
		return clamp(max(abs(along), abs(across)) / len_sq, 0.0, 1.0);
	}
	float t = along / len_sq;
	return clamp(shape == 2 ? abs(t) : t, 0.0, 1.0);
}
