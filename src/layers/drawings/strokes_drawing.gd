extends LayerDrawing
class_name StrokesDrawing

## A Brush Strokes node's picture: the layer's vector strokes (base_layer.strokes) in their group
## (base_layer.get_strokes_group, kept with the layer: removing the node and undoing finds them).
## The group draws them while the layer draws the node itself, else it only marks their area (no
## picture of them reaches the graph's shader yet).

func _group() -> CanvasGroup:
	var layer := get_layer()
	return layer.get_strokes_group() if layer else null

func canvas_item() -> CanvasItem:
	var layer := get_layer()
	return layer.strokes_container() if layer and _group() else null

func update(_graph : Dictionary, own : bool) -> void:
	var group := _group()
	if group == null:
		return
	var layer := get_layer()
	layer._use_plain_strokes(own and layer.has_active_effects()) # (See base_layer's Strokes)
	var wanted : Material = null if own else LayerDrawing.area_material()
	if group.material != wanted:
		group.material = wanted

func local_bounds() -> Rect2:
	var layer := get_layer()
	return layer.strokes_bounds() if layer else Rect2()

## The node went: its strokes stay with the layer (undo may bring the node back), out of sight.
func release() -> void:
	var layer := get_layer()
	var holder : CanvasItem = layer.strokes_container() if layer else null
	if is_instance_valid(holder) and holder.get_parent():
		holder.get_parent().remove_child(holder)
