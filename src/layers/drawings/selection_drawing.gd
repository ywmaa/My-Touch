extends LayerDrawing
class_name SelectionDrawing

## A Saved Selection node's picture: its selection layer's (selection_layer.picture: the copied
## picture in Copy mode, the hole in Cut a hole mode). Only selection layers have one (they keep
## the boundary and picture). While drawn by the layer it shows them; else the copied picture only
## marks its area (the graph's shader draws it) and the hole doesn't cut.

func _selection() -> selection_layer:
	return get_layer() as selection_layer

func canvas_item() -> CanvasItem:
	var layer := _selection()
	return layer.picture if layer else null

func update(_graph : Dictionary, own : bool) -> void:
	var layer := _selection()
	if layer:
		layer.show_picture(own)

func local_bounds() -> Rect2:
	var layer := _selection()
	return Rect2(layer.mask_rect) if layer else Rect2()

func picture_source() -> Array:
	var layer := _selection()
	if layer == null or layer.mode != selection_layer.E_MODE.COPY or layer.content_texture == null or layer.picture.get_parent() == null:
		return []
	return [layer.content_texture, layer.content_sprite, layer.picture]

## The node went: the picture stays with the layer (undo may bring the node back), out of sight.
func release() -> void:
	var layer := _selection()
	if layer and layer.picture.get_parent():
		layer.picture.get_parent().remove_child(layer.picture)
