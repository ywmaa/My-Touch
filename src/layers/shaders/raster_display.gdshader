shader_type canvas_item;
// Shows a raster layer (premultiplied pixels) with the stroke being painted on top of it,
// so the stroke previews with its final opacity before it is merged into the layer.
render_mode blend_premul_alpha;

uniform sampler2D stroke_buffer : filter_nearest;
uniform bool stroke_active = false;
uniform bool stroke_erase = false;
uniform float stroke_opacity = 1.0;

// Another paint layer's pixels as this layer's normal map (lights shade it), unpainted = flat
uniform bool use_normal_map = false;
uniform sampler2D normal_texture : filter_linear;
// Where this layer's pixels are in the normal map layer's (their areas may differ, see pixel_rect)
uniform vec2 normal_uv_scale = vec2(1.0);
uniform vec2 normal_uv_offset = vec2(0.0);

#include "res://src/layers/shaders/raster_selection.gdshaderinc"

varying float layer_opacity;

void vertex() {
	layer_opacity = COLOR.a; // The layer opacity (modulate). In fragment COLOR also has the texture in it
}

void fragment() {
	vec4 layer = texture(TEXTURE, UV);
	if (stroke_active) {
		vec4 stroke = texture(stroke_buffer, UV) * stroke_opacity * selected(UV);
		layer = stroke_erase ? layer * (1.0 - stroke.a) : stroke + layer * (1.0 - stroke.a);
	}
	// Always set: a shader that writes NORMAL_MAP anywhere gets lit from it, and its default
	// (0, 0, 1) decodes to a tilted surface (lit off-center, with a hard dark edge). Flat is
	// (0.5, 0.5, 1).
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	if (use_normal_map) {
		vec2 normal_uv = UV * normal_uv_scale + normal_uv_offset;
		bool inside = normal_uv.x >= 0.0 && normal_uv.y >= 0.0 && normal_uv.x <= 1.0 && normal_uv.y <= 1.0;
		vec4 normal_pixel = inside ? texture(normal_texture, normal_uv) : vec4(0.0); // Premultiplied
		vec3 encoded = normal_pixel.a > 0.0 ? normal_pixel.rgb / normal_pixel.a : vec3(0.5, 0.5, 1.0);
		NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), encoded, normal_pixel.a);
	}
	COLOR = layer * layer_opacity;
}
