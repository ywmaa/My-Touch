extends ColorPickerButton
class_name ColorDragButton

## A color picker button that can be dragged onto other pickers (copies the color) or onto
## the canvas (fills there like the bucket tool), and accepts dropped colors.

func _get_drag_data(_at_position : Vector2):
	return ColorDrag.begin(self, color)

func _can_drop_data(_at_position : Vector2, data) -> bool:
	return ColorDrag.is_color(data) and !disabled

func _drop_data(_at_position : Vector2, data) -> void:
	var dropped : Color = data
	if !edit_alpha:
		dropped.a = color.a
	if dropped == color:
		return
	color = dropped
	color_changed.emit(color) # Like picking it, so whatever edits the value gets it
