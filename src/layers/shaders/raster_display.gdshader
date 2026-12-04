shader_type canvas_item;
// Shows a raster layer (premultiplied pixels) with the stroke being painted on top of it,
// so the stroke previews with its final opacity before it is merged into the layer.
render_mode blend_premul_alpha;

uniform sampler2D stroke_buffer : filter_nearest;
uniform bool stroke_active = false;
uniform bool stroke_erase = false;
uniform float stroke_opacity = 1.0;

#include "res://src/layers/shaders/normal_from_layer.gdshaderinc"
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
	NORMAL_MAP = layer_normal(UV);
	COLOR = layer * layer_opacity;
}
