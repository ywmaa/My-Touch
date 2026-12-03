shader_type canvas_item;
// One brush dab into the stroke buffer: the draw color tinted by the tip's shape.
// Normal blending onto the transparent buffer keeps it premultiplied.
// Clone: the color comes from a snapshot of the source, at this pixel + the clone offset.

uniform bool use_tip = false; // Texture tip, else a round tip
uniform float hardness : hint_range(0.0, 1.0) = 1.0;
uniform bool pixel_hard = false; // No antialiasing (pencil)

uniform bool clone = false;
uniform sampler2D clone_source : filter_linear; // Premultiplied, canvas-sized
uniform vec2 clone_offset = vec2(0.0); // Canvas pixels from the painted spot to its source

// Normal map brush, dome mode: a round bump per dab, its normals encoded as colors
uniform bool normal_dome = false;
uniform float normal_tilt = 0.785; // How steep the bump's edge leans (radians)
uniform bool normal_flip_green = false; // DirectX style (green down)

// canvas_size and to_canvas_* (layer pixels to canvas pixels)
#include "res://src/layers/shaders/raster_selection.gdshaderinc"

varying vec4 tint;
varying vec2 layer_position;

void vertex() {
	tint = COLOR;
	layer_position = VERTEX; // The dabs are drawn in the layer's own pixels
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
	if (clone) {
		vec2 canvas_position = to_canvas_x * layer_position.x + to_canvas_y * layer_position.y + to_canvas_origin;
		vec2 source_uv = (canvas_position + clone_offset) / canvas_size;
		vec4 source = vec4(0.0);
		if (source_uv.x >= 0.0 && source_uv.y >= 0.0 && source_uv.x <= 1.0 && source_uv.y <= 1.0) {
			source = texture(clone_source, source_uv);
		}
		// Back to straight color: normal blending multiplies by alpha again
		COLOR = vec4(source.rgb / max(source.a, 0.0001), source.a * tint.a * shape);
	} else if (normal_dome) {
		vec2 d = UV * 2.0 - 1.0;
		float steepness = tan(clamp(normal_tilt, -1.5, 1.5));
		vec3 n = normalize(vec3(d * steepness, sqrt(max(0.0, 1.0 - dot(d, d)))));
		float green = normal_flip_green ? n.y : -n.y;
		COLOR = vec4(n.x * 0.5 + 0.5, green * 0.5 + 0.5, n.z * 0.5 + 0.5, tint.a * shape);
	} else {
		COLOR = vec4(tint.rgb, tint.a * shape);
	}
}
