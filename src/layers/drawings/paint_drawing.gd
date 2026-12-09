extends LayerDrawing
class_name PaintDrawing

## A Paint node's picture: the layer's pixels (base_layer.get_layer_pixels, kept with the layer, so
## removing the node and undoing finds them). Its display shows them with the stroke being painted,
## or only marks their area while the graph's shader draws them.

func _pixels() -> LayerPixels:
	var layer := get_layer()
	return layer.get_layer_pixels() if layer else null

func canvas_item() -> CanvasItem:
	var found := _pixels()
	return found.display if found and is_instance_valid(found.display) else null

func update(_graph : Dictionary, own : bool) -> void:
	var found := _pixels()
	if found and is_instance_valid(found.display):
		(found.display.material as ShaderMaterial).set_shader_parameter("area_only", !own)

func local_bounds() -> Rect2:
	var layer := get_layer()
	return Rect2(layer.get_pixel_area()) if layer else Rect2()

func picture_source() -> Array:
	var found := _pixels()
	if found == null or !is_instance_valid(found.display) or found.display.get_parent() == null:
		return []
	return [found.pixels.get_texture(), found.display, found.display.get_parent()]

## The node went: its pixels stay with the layer (undo may bring the node back), out of sight.
func release() -> void:
	var layer := get_layer()
	var found := layer.layer_pixels if layer else null
	if found and is_instance_valid(found.display) and found.display.get_parent():
		found.display.get_parent().remove_child(found.display)
