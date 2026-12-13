shader_type canvas_item;
// A layer's cast shadow without a light: its silhouette (the texture's alpha), tinted, blurred,
// and fading with the distance from the base (where the shape touches the ground). The sprite's
// transform lays it on the ground (skewed and squashed).

uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.6);
uniform float softness = 4.0; // Blur, in texture pixels
uniform float fade = 0.5; // 0: same darkness all along, 1: gone at the top of the shape
// The height above the base line at a UV: dot(height_row, vec3(UV, 1.0)), 0 at the base, 1 at the
// top of the shape (the shape may be turned in the texture: see base_layer.shadow_frame)
uniform vec3 height_row = vec3(0.0, -1.0, 1.0);
uniform float softness_growth = 0.0; // 3D: sharp where the shape touches the ground, softer farther away

// 3D: upright layers standing in the shadow's way (receivers, see received_shadows.gd). Caster
// points above a receiver's cut (canvas y) land on that receiver where it has pixels, so not on
// the ground; and the ground behind a receiver (above its ground line) is hidden by its pixels.
uniform int receiver_count = 0;
uniform vec3 canvas_y_row; // UV -> canvas y
uniform vec3 local_to_canvas_x; // This sprite's own space -> canvas
uniform vec3 local_to_canvas_y;
uniform float receiver_cuts[4];
uniform float receiver_grounds[4];
uniform vec3 receiver_rows_x[4]; // UV -> the receiver's UV where the shadow lands on it
uniform vec3 receiver_rows_y[4];
uniform vec3 canvas_to_receiver_x[4]; // Canvas -> the receiver's UV
uniform vec3 canvas_to_receiver_y[4];
uniform sampler2D receiver_textures[4] : filter_linear;

varying vec2 canvas_position;

void vertex() {
	vec3 local = vec3(VERTEX, 1.0);
	canvas_position = vec2(dot(local_to_canvas_x, local), dot(local_to_canvas_y, local));
}

float receiver_alpha(int i, vec2 receiver_uv) {
	vec2 inside = step(vec2(0.0), receiver_uv) * step(receiver_uv, vec2(1.0));
	// Constant indices: the Compatibility renderer (GLSL 3.0) can't index samplers with a variable
	float alpha = 0.0;
	if (i == 0) {
		alpha = texture(receiver_textures[0], receiver_uv).a;
	} else if (i == 1) {
		alpha = texture(receiver_textures[1], receiver_uv).a;
	} else if (i == 2) {
		alpha = texture(receiver_textures[2], receiver_uv).a;
	} else {
		alpha = texture(receiver_textures[3], receiver_uv).a;
	}
	return alpha * inside.x * inside.y;
}

float blocked(vec2 uv, vec2 position) {
	vec3 uv1 = vec3(uv, 1.0);
	vec3 position1 = vec3(position, 1.0);
	float y = dot(canvas_y_row, uv1);
	float block = 0.0;
	for (int i = 0; i < 4; i++) {
		if (i >= receiver_count) {
			break;
		}
		float reaches = 1.0 - smoothstep(receiver_cuts[i] - 0.75, receiver_cuts[i] + 0.75, y);
		vec2 landing = vec2(dot(receiver_rows_x[i], uv1), dot(receiver_rows_y[i], uv1));
		block = max(block, receiver_alpha(i, landing) * reaches);
		float behind = 1.0 - smoothstep(receiver_grounds[i] - 0.75, receiver_grounds[i] + 0.75, position.y);
		vec2 in_front = vec2(dot(canvas_to_receiver_x[i], position1), dot(canvas_to_receiver_y[i], position1));
		block = max(block, receiver_alpha(i, in_front) * behind);
	}
	return block;
}

void fragment() {
	float height = clamp(dot(height_row, vec3(UV, 1.0)), 0.0, 1.0);
	float blur = softness * mix(1.0, 0.15 + 2.0 * height, softness_growth);
	vec2 reach = TEXTURE_PIXEL_SIZE * max(blur, 0.0) * 0.5;
	float alpha = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			alpha += texture(TEXTURE, UV + vec2(float(x), float(y)) * reach).a;
		}
	}
	alpha /= 25.0;
	if (receiver_count > 0) {
		alpha *= 1.0 - blocked(UV, canvas_position);
	}
	COLOR = vec4(shadow_color.rgb, shadow_color.a * alpha * (1.0 - fade * height));
}
