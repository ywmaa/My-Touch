extends LayerDrawing
class_name PaintDrawing

## A Paint node's picture: the layer's own pixels. For now only paint layers have pixels (their
## display shows them, with the stroke being painted): this tells the display whether it draws them
## or only marks their area.

## The paint layer's display (placed in order among the drawings: it stays the layer's).
func canvas_item() -> CanvasItem:
	var layer := get_layer()
	return layer.display if layer is raster_layer and is_instance_valid(layer.display) else null

func update(_graph : Dictionary, own : bool) -> void:
	var layer := get_layer()
	if layer is raster_layer and is_instance_valid(layer.display):
		(layer.display.material as ShaderMaterial).set_shader_parameter("area_only", !own)

func local_bounds() -> Rect2:
	var layer := get_layer()
	return layer.get_local_bounds() if layer is raster_layer else Rect2()

func release() -> void:
	update({}, false) # (The display stays: the layer's)
