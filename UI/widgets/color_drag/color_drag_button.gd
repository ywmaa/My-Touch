extends ColorPickerButton
class_name ColorDragButton

## A color picker button that can be dragged onto other pickers (mixes the colors, Shift replaces)
## or onto the canvas (fills there like the bucket tool), and accepts dropped colors.
## Hovering it, Ctrl+C copies its color and Ctrl+V pastes one.

func _get_drag_data(_at_position : Vector2):
	return ColorDrag.begin(self, color)

func _can_drop_data(_at_position : Vector2, data) -> bool:
	return ColorDrag.is_color(data) and !disabled

func _drop_data(_at_position : Vector2, data) -> void:
	_set_color(ColorDrag.dropped_color(color, data))

func _input(event : InputEvent):
	if !disabled:
		ColorDrag.handle_copy_paste(self, event, func(): return color, _set_color)

func _set_color(new_color : Color):
	if !edit_alpha:
		new_color.a = color.a
	if new_color == color:
		return
	color = new_color
	color_changed.emit(color) # Like picking it, so whatever edits the value gets it
