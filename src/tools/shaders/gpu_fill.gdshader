shader_type canvas_item;
render_mode unshaded, blend_disabled;

// One pass of GpuFill (see gpu_fill.gd), on a full-size rect. Values are written as they are
// (blend_disabled), alpha included. Textures are read at pixel centers, never filtered.
//
// Fill texture F: r = filled, g = filled by this round (not at its start), b = flags, a = filled.
// Flags (b * 255): 4 = filled at the round's start, 8 = the pixel matches, 16 = (a run's first
// pixel) something in its run is filled.
// Run textures (a viewport per axis, made first): where each pixel's run of matching pixels
// starts along its row, or its column (r * 256 + g). Not in alpha: the back buffer copy that
// passes read from doesn't keep it.

const int MATCH = 0;       // canvas -> F: f = matches (every matching pixel), flags: matches
const int SEED = 1;        // F (matches) -> F: f = the start pixel only
const int GATHER = 2;      // F -> F: each run's first pixel notes whether its run holds a filled one
const int SPREAD = 3;      // F -> F: the whole run takes what its first pixel noted
const int COPY = 5;        // anything -> the same
const int REDUCE = 6;      // F -> smaller: g = any g in its block
const int RUN_INIT = 7;    // canvas -> E: the pixel before (if it matches too), else itself
const int RUN_JUMP = 8;    // E -> E: follow the pointer's pointer (log2 of the size passes)

uniform int mode;
// The previous pass (each pass has a BackBufferCopy before it)
uniform sampler2D prev : hint_screen_texture, filter_nearest, repeat_disable;
// REDUCE: the fill viewport
uniform sampler2D source : filter_nearest, repeat_disable;
uniform sampler2D runs_x : filter_nearest, repeat_disable;
uniform sampler2D runs_y : filter_nearest, repeat_disable;
uniform sampler2D canvas : filter_nearest, repeat_disable;
uniform sampler2D allowed : filter_nearest, repeat_disable;
uniform bool use_allowed;
uniform ivec2 size;        // this pass's size in pixels
uniform ivec2 source_size;
uniform ivec2 start;
uniform int max_distance;  // squared, in 0..255 channel units
uniform bool exact;
uniform int axis;          // 0: along rows, 1: along columns
uniform bool new_round;    // GATHER: a round starts (remember what's filled now)
uniform int block;         // REDUCE: pixels per block side

// One reader per texture: a function can't take samplers with different hints
vec2 center(ivec2 p, ivec2 tex_size) {
	return (vec2(p) + 0.5) / vec2(tex_size);
}
vec4 at_prev(ivec2 p) { return textureLod(prev, center(p, size), 0.0); }
vec4 at_runs_x(ivec2 p) { return textureLod(runs_x, center(p, size), 0.0); }
vec4 at_runs_y(ivec2 p) { return textureLod(runs_y, center(p, size), 0.0); }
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

bool matches_at(ivec2 p) {
	if (use_allowed && (at_allowed(p).r < 0.5 / 255.0 || at_allowed(start).r < 0.5 / 255.0)) return false;
	return color_matches(bytes(at_canvas(p)), bytes(at_canvas(start)));
}

// A coordinate kept in a run texture.
int decode(vec4 e) {
	ivec4 b = bytes(e);
	return b.r * 256 + b.g;
}

vec4 encode(int value) {
	return vec4(float(value / 256) / 255.0, float(value % 256) / 255.0, 0.0, 1.0);
}

// Where p's run starts along the axis (a coordinate on that axis).
int run_start(ivec2 p, int along) {
	return decode(along == 0 ? at_runs_x(p) : at_runs_y(p));
}

void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(size)));
	vec4 result = vec4(0.0);
	if (mode == MATCH) {
		bool hit = matches_at(p);
		float f = hit ? 1.0 : 0.0;
		result = vec4(f, f, float(hit ? 8 : 0) / 255.0, f);
	} else if (mode == SEED) {
		bool matches = has(flags_of(at_prev(p)), 8);
		float f = (p == start && matches) ? 1.0 : 0.0;
		result = vec4(f, f, float(matches ? 8 : 0) / 255.0, f);
	} else if (mode == GATHER) {
		vec4 c = at_prev(p);
		int flags = flags_of(c);
		bool matches = has(flags, 8);
		bool filled = c.r > 0.5;
		bool was = new_round ? filled : has(flags, 4);
		bool any_filled = false;
		ivec2 dir = axis == 0 ? ivec2(1, 0) : ivec2(0, 1);
		if (matches && run_start(p, axis) == p[axis]) {
			// The run's first pixel walks it (the others don't: each run is walked once)
			ivec2 q = p;
			while (q[axis] < size[axis]) {
				vec4 d = at_prev(q);
				if (!has(flags_of(d), 8)) break;
				if (d.r > 0.5) {
					any_filled = true;
					break;
				}
				q += dir;
			}
		}
		int out_flags = (matches ? 8 : 0) + (was ? 4 : 0) + (any_filled ? 16 : 0);
		result = vec4(c.r, c.g, float(out_flags) / 255.0, c.a);
	} else if (mode == SPREAD) {
		vec4 c = at_prev(p);
		int flags = flags_of(c);
		bool matches = has(flags, 8);
		bool filled = c.r > 0.5;
		if (matches && !filled) {
			ivec2 first = p;
			first[axis] = run_start(p, axis);
			filled = has(flags_of(at_prev(first)), 16);
		}
		bool added = filled && !has(flags, 4);
		float f = filled ? 1.0 : 0.0;
		result = vec4(f, added ? 1.0 : 0.0, float((matches ? 8 : 0) + (has(flags, 4) ? 4 : 0)) / 255.0, f);
	} else if (mode == RUN_INIT) {
		// Points at the pixel before when both match, else at itself
		ivec2 before = p;
		before[axis] -= 1;
		bool joined = before[axis] >= 0 && matches_at(p) && matches_at(before);
		result = encode(joined ? before[axis] : p[axis]);
	} else if (mode == RUN_JUMP) {
		// Each pass follows the pointer's pointer: after log2(size) passes, the run's start
		ivec2 pointed = p;
		pointed[axis] = decode(at_prev(p));
		result = encode(decode(at_prev(pointed)));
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
