shader_type canvas_item;
// A layer's cast shadow without a light: its silhouette (the texture's alpha), tinted, blurred,
// and fading with the distance from the base (where the shape touches the ground). The sprite's
// transform lays it on the ground (skewed and squashed).

uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.6);
uniform float softness = 4.0; // Blur, in texture pixels
uniform float fade = 0.5; // 0: same darkness all along, 1: gone at the top of the shape
uniform float base_uv_y = 1.0; // The base line, as a texture V coordinate
uniform float top_uv_y = 0.0; // The top of the shape
uniform float softness_growth = 0.0; // 3D: sharp where the shape touches the ground, softer farther away

void fragment() {
	float height = clamp((base_uv_y - UV.y) / max(base_uv_y - top_uv_y, 0.0001), 0.0, 1.0);
	float blur = softness * mix(1.0, 0.15 + 2.0 * height, softness_growth);
	vec2 reach = TEXTURE_PIXEL_SIZE * max(blur, 0.0) * 0.5;
	float alpha = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			alpha += texture(TEXTURE, UV + vec2(float(x), float(y)) * reach).a;
		}
	}
	alpha /= 25.0;
	COLOR = vec4(shadow_color.rgb, shadow_color.a * alpha * (1.0 - fade * height));
}
