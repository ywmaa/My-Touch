shader_type canvas_item;
// A caster's 3D shadow falling on an upright receiver layer (see received_shadows.gd): the
// caster's silhouette (this sprite's texture, already shifted onto the receiver), shown where the
// receiver has pixels, and only from the caster's parts that reach it above its ground line.

uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.6);
uniform float blur = 4.0; // In caster texture pixels
// Caster UV -> canvas y; caster points above `cut` reach the receiver above its ground line
uniform vec3 canvas_y_row;
uniform float cut;
// Caster UV -> receiver UV (where its shadow lands on the receiver)
uniform vec3 receiver_row_x;
uniform vec3 receiver_row_y;
uniform sampler2D receiver_texture : filter_linear;

void fragment() {
	vec3 uv1 = vec3(UV, 1.0);
	float reaches = 1.0 - smoothstep(cut - 0.75, cut + 0.75, dot(canvas_y_row, uv1));
	vec2 receiver_uv = vec2(dot(receiver_row_x, uv1), dot(receiver_row_y, uv1));
	vec2 inside = step(vec2(0.0), receiver_uv) * step(receiver_uv, vec2(1.0));
	float receiver = texture(receiver_texture, receiver_uv).a * inside.x * inside.y;
	vec2 reach = TEXTURE_PIXEL_SIZE * max(blur, 0.0) * 0.5;
	float alpha = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			alpha += texture(TEXTURE, UV + vec2(float(x), float(y)) * reach).a;
		}
	}
	alpha /= 25.0;
	COLOR = vec4(shadow_color.rgb, shadow_color.a * alpha * receiver * reaches);
}
