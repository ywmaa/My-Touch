shader_type canvas_item;
// An image layer with another layer as its normal map (see normal_from_layer.gdshaderinc).

#include "res://src/layers/shaders/normal_from_layer.gdshaderinc"

void fragment() {
	NORMAL_MAP = layer_normal(UV);
}
