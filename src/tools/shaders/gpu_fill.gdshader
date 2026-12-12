shader_type canvas_item;
render_mode unshaded, blend_disabled;

// One pass of GpuFill (see gpu_fill.gd), on a full-size rect. Values are written as they are
// (blend_disabled), alpha included. Textures are read at pixel centers, never filtered.
//
// Fill texture F: r = filled, g = filled by this round (not at its start), b = flags, a = filled.
// Scan texture S: r = a filled pixel reachable to the right (down), g = to the left (up), b = flags.
// Flags (b * 255): 1 = the window to the right is all matching, 2 = to the left, 4 = filled at
// the round's start, 8 = the pixel matches.

const int MATCH = 0;       // canvas -> F: f = matches (every matching pixel), flags: matches
const int SEED = 1;        // F (matches) -> F: f = the start pixel only
const int INIT = 2;        // F -> S
const int STEP = 3;        // S -> S, windows doubled to 2 * step
const int FINAL = 4;       // S -> F
const int COPY = 5;        // anything -> the same
const int REDUCE = 6;      // F -> smaller: g = any g in its block

uniform int mode;
// The previous pass (each pass has a BackBufferCopy before it)
uniform sampler2D prev : hint_screen_texture, filter_nearest, repeat_disable;
// REDUCE: the fill viewport
uniform sampler2D source : filter_nearest, repeat_disable;
uniform sampler2D canvas : filter_nearest, repeat_disable;
uniform sampler2D allowed : filter_nearest, repeat_disable;
uniform bool use_allowed;
uniform ivec2 size;        // this pass's size in pixels
uniform ivec2 source_size;
uniform ivec2 start;
uniform int max_distance;  // squared, in 0..255 channel units
uniform bool exact;
uniform int axis;          // 0: along rows, 1: along columns
uniform int step;
uniform bool new_round;    // INIT: a round starts (remember what's filled now)
uniform int block;         // REDUCE: pixels per block side

// One reader per texture: a function can't take samplers with different hints
vec2 center(ivec2 p, ivec2 tex_size) {
	return (vec2(p) + 0.5) / vec2(tex_size);
}
vec4 at_prev(ivec2 p) { return textureLod(prev, center(p, size), 0.0); }
vec4 at_canvas(ivec2 p) { return textureLod(canvas, center(p, size), 0.0); }
vec4 at_allowed(ivec2 p) { return textureLod(allowed, center(p, size), 0.0); }
vec4 at_source(ivec2 p) { return textureLod(source, center(p, source_size), 0.0); }

int flags_of(vec4 c) {
	return int(round(c.b * 255.0));
}

bool has(int flags, int bit) {
	return (flags / bit) % 2 == 1;
}

ivec4 bytes(vec4 c) {
	return ivec4(round(c * 255.0));
}

bool color_matches(ivec4 c, ivec4 s) {
	if (c == s) return true;
	if (exact) return false;
	if (c.a == 0 && s.a == 0) return true;
	ivec4 d = c - s;
	return d.r * d.r + d.g * d.g + d.b * d.b + d.a * d.a <= max_distance;
}

void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(size)));
	vec4 result = vec4(0.0);
	if (mode == MATCH) {
		bool hit = color_matches(bytes(at_canvas(p)), bytes(at_canvas(start)));
		if (use_allowed && at_allowed(p).r < 0.5 / 255.0) hit = false;
		if (use_allowed && at_allowed(start).r < 0.5 / 255.0) hit = false; // Start outside
		float f = hit ? 1.0 : 0.0;
		result = vec4(f, f, float(hit ? 8 : 0) / 255.0, f);
	} else if (mode == SEED) {
		bool matches = has(flags_of(at_prev(p)), 8);
		float f = (p == start && matches) ? 1.0 : 0.0;
		result = vec4(f, f, float(matches ? 8 : 0) / 255.0, f);
	} else if (mode == INIT) {
		vec4 c = at_prev(p);
		int flags = flags_of(c);
		bool matches = has(flags, 8);
		bool filled = c.r > 0.5;
		bool was = new_round ? filled : has(flags, 4);
		int out_flags = (matches ? 1 + 2 + 8 : 0) + (was ? 4 : 0);
		result = vec4(c.r, c.r, float(out_flags) / 255.0, 1.0);
	} else if (mode == STEP) {
		ivec2 dir = axis == 0 ? ivec2(1, 0) : ivec2(0, 1);
		vec4 c = at_prev(p);
		int flags = flags_of(c);
		ivec2 ahead = p + dir * step;
		ivec2 behind = p - dir * step;
		bool ahead_in = all(greaterThanEqual(ahead, ivec2(0))) && all(lessThan(ahead, size));
		bool behind_in = all(greaterThanEqual(behind, ivec2(0))) && all(lessThan(behind, size));
		vec4 a = ahead_in ? at_prev(ahead) : vec4(0.0);
		vec4 b = behind_in ? at_prev(behind) : vec4(0.0);
		bool right_all = has(flags, 1);
		bool left_all = has(flags, 2);
		// Reach doubles: what this window sees, plus the next window's if this one is all matching
		bool right = c.r > 0.5 || (right_all && a.r > 0.5);
		bool left = c.g > 0.5 || (left_all && b.g > 0.5);
		bool right_all2 = right_all && ahead_in && has(flags_of(a), 1);
		bool left_all2 = left_all && behind_in && has(flags_of(b), 2);
		int out_flags = (right_all2 ? 1 : 0) + (left_all2 ? 2 : 0) + (has(flags, 4) ? 4 : 0) + (has(flags, 8) ? 8 : 0);
		result = vec4(right ? 1.0 : 0.0, left ? 1.0 : 0.0, float(out_flags) / 255.0, 1.0);
	} else if (mode == FINAL) {
		vec4 c = at_prev(p);
		int flags = flags_of(c);
		bool matches = has(flags, 8);
		bool filled = matches && (c.r > 0.5 || c.g > 0.5);
		bool added = filled && !has(flags, 4);
		float f = filled ? 1.0 : 0.0;
		result = vec4(f, added ? 1.0 : 0.0, float(flags - flags % 4) / 255.0, f);
	} else if (mode == COPY) {
		result = at_prev(p);
	} else if (mode == REDUCE) {
		float any_added = 0.0;
		for (int y = 0; y < block; y++) {
			for (int x = 0; x < block; x++) {
				ivec2 q = p * block + ivec2(x, y);
				if (q.x < source_size.x && q.y < source_size.y) {
					any_added = max(any_added, at_source(q).g);
				}
			}
		}
		result = vec4(0.0, any_added, 0.0, any_added); // Alpha: get_used_rect finds it
	}
	COLOR = result;
}
