extends ColorPickerButton
class_name ColorDragButton

## A color picker button that can be dragged onto other pickers (mixes the colors, Shift replaces)
## or onto the canvas (fills there like the bucket tool), and accepts dropped colors.
## Tap it to pick a color, double tap to paste a copied color, hold it to copy its color and drag
## it (see ColorPress). Hovering it, Ctrl+C copies its color and Ctrl+V pastes one.

var _press : ColorPress

func _ready():
	_press = ColorPress.new(self, func(_at : Vector2): return color if !disabled else null,
		func(_at : Vector2, new_color : Color): _set_color(new_color),
		func(_at : Vector2): _open_popup())

func _process(_delta):
	if _press:
		_press.process()

func _gui_input(event : InputEvent):
	# Left clicks are ColorPress's: the button's own click would open the picker on every
	# release, holds and double taps included
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and _press and !disabled:
		_press.gui_input(event)
		accept_event()
	elif _press:
		_press.gui_input(event)

func _get_drag_data(_at_position : Vector2):
	if _press:
		_press.drag_started()
	return ColorDrag.begin(self, color)

func _can_drop_data(_at_position : Vector2, data) -> bool:
	return ColorDrag.is_color(data) and !disabled

func _drop_data(_at_position : Vector2, data) -> void:
	_set_color(ColorDrag.dropped_color(color, data))

func _input(event : InputEvent):
	if _press and _press.input(event):
		get_viewport().set_input_as_handled()
		return
	if !disabled:
		ColorDrag.handle_copy_paste(self, event, func(): return color, _set_color)

func _set_color(new_color : Color):
	if !edit_alpha:
		new_color.a = color.a
	if new_color == color:
		return
	color = new_color
	color_changed.emit(color) # Like picking it, so whatever edits the value gets it

## The button's color picker, below the button (above it when there's no room), as its own click
## would open it.
func _open_popup() -> void:
	var picker := get_picker() # Made and connected by the button: picking sets the color
	picker.color = color
	var popup := get_popup()
	popup.reset_size()
	var popup_size := Vector2(popup.get_contents_minimum_size())
	var window_size := get_viewport_rect().size
	var at := global_position + Vector2(0.0, size.y)
	if at.y + popup_size.y > window_size.y and global_position.y - popup_size.y >= 0.0:
		at.y = global_position.y - popup_size.y
	at.x = clampf(at.x, 0.0, maxf(window_size.x - popup_size.x, 0.0))
	popup.position = Vector2i(at)
	popup.popup()
