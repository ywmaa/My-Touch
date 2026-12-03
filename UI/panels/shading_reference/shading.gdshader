shader_type spatial;
// Painterly shading for studying light: the light and shadow colors are picked by the artist
// instead of coming from the light's energy and the environment.
render_mode ambient_light_disabled;

uniform vec4 base_color : source_color = vec4(0.85, 0.85, 0.85, 1.0);
uniform vec4 light_color : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform vec4 shadow_color : source_color = vec4(0.18, 0.2, 0.28, 1.0);
// Reflected light, bouncing back into the shadow side from the opposite direction
uniform vec4 bounce_color : source_color = vec4(0.45, 0.35, 0.3, 1.0);
uniform float bounce_strength : hint_range(0.0, 1.0) = 0.25;
// Width of the terminator (the edge between light and form shadow)
uniform float softness : hint_range(0.0, 1.0) = 0.15;
// How much the lit side darkens as it turns away from the light (0: one flat light value)
uniform float halftones : hint_range(0.0, 1.0) = 0.6;
// 0 or 1: smooth. 2: two values (notan), 3+: posterized value steps
uniform int bands : hint_range(0, 8) = 0;
uniform float specular : hint_range(0.0, 1.0) = 0.15;
// Planes: the surface is shaded as big flat planes, like a planar study model
uniform bool faceted = false;
// Number of plane directions, fewer means bigger planes
uniform int plane_count : hint_range(8, 400) = 90;
uniform bool cast_shadows = true;

varying vec3 object_normal;

void vertex() {
	object_normal = NORMAL;
}

// The nearest of plane_count directions spread evenly over a sphere (Fibonacci sphere)
vec3 nearest_plane_direction(vec3 n) {
	vec3 best = n;
	float best_dot = -2.0;
	float count = float(plane_count);
	for (int i = 0; i < plane_count; i++) {
		float y = 1.0 - 2.0 * (float(i) + 0.5) / count;
		float radius = sqrt(max(0.0, 1.0 - y * y));
		float angle = float(i) * 2.39996323;
		vec3 direction = vec3(cos(angle) * radius, y, sin(angle) * radius);
		float d = dot(n, direction);
		if (d > best_dot) {
			best_dot = d;
			best = direction;
		}
	}
	return best;
}

void fragment() {
	ALBEDO = base_color.rgb;
	if (faceted) {
		// Snapped in the model's own space, so the planes stay on the form when it turns
		vec3 plane_normal = nearest_plane_direction(normalize(object_normal));
		NORMAL = normalize(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * plane_normal));
	}
}

void light() {
	float n_dot_l = dot(NORMAL, LIGHT);
	float form = smoothstep(-softness * 0.5 - 0.001, softness * 0.5 + 0.001, n_dot_l);
	float turning = mix(1.0, clamp(n_dot_l, 0.0, 1.0), halftones);
	// Cast shadows only where the surface faces the light: near the terminator the form shadow
	// already covers it, and shadow maps get noisy at grazing angles
	float cast = cast_shadows ? mix(1.0, ATTENUATION, smoothstep(0.05, 0.3, n_dot_l)) : 1.0;
	float lit = form * turning * cast;
	if (bands >= 2) {
		float steps = float(bands - 1);
		lit = floor(lit * steps + 0.5) / steps;
	}
	vec3 color = mix(shadow_color.rgb, light_color.rgb, lit);
	float bounce = max(0.0, dot(NORMAL, -LIGHT)) * (1.0 - lit) * bounce_strength;
	color += bounce_color.rgb * bounce;
	DIFFUSE_LIGHT += color;
	if (specular > 0.0 && bands < 2) {
		vec3 half_vector = normalize(LIGHT + VIEW);
		SPECULAR_LIGHT += light_color.rgb * pow(max(dot(NORMAL, half_vector), 0.0), 40.0) * specular * lit;
	}
}
