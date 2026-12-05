extends Control
class_name ToolColors

## The current tool's two colors in the toolbar, each circle in its own button-sized square:
## stacked in a narrow toolbar, side by side in a wide one, with the swap arrow between them.
## Tap a circle to pick its color (a color picker opens right there), double tap it to paste a
## copied color, hold it to copy its color and drag it onto a picker or the canvas (see ColorPress).
## Tap the arrow to swap them, drop a color on a circle to set it.
## For tools without colors (e.g. the color picker), shows the last tool with colors.

const PRIMARY_PROPERTY := "drawing_color1"
const SECONDARY_PROPERTY := "drawing_color2"

var _last_colors : Array = []
var _press_position := Vector2.INF
var _picker_popup : PopupPanel
var _picker : ColorPicker
var _picking_property := ""
var _press : ColorPress
## In a toolbar row (top or bottom of the canvas view): side by side, as tall as the row.
var horizontal := false:
	set(value):
		horizontal = value
		_update_minimum_size()
		queue_redraw()

func _ready():
	_press = ColorPress.new(self, _pressed_color, _set_pressed_color, _open_pressed_picker)
	resized.connect(_update_minimum_size)
	tooltip_text = "Tool colors: tap to pick a color, double tap to paste one, hold to copy it and drag it onto the canvas or a color picker, tap the arrow to swap"
	mouse_filter = Control.MOUSE_FILTER_STOP

func _process(_delta):
	_press.process()
	var tool := _tool()
	var has_colors : bool = tool != null and PRIMARY_PROPERTY in tool
	if visible != has_colors:
		visible = has_colors
	if !has_colors:
		return
	var colors := [tool.get(PRIMARY_PROPERTY), tool.get(SECONDARY_PROPERTY) if SECONDARY_PROPERTY in tool else null]
	if colors != _last_colors:
		_last_colors = colors
		queue_redraw()

## The side of one color's square: as wide as the toolbar (touch-friendly width on phones).
func _cell() -> float:
	return maxf(size.x if !_side_by_side() else size.y, 24.0)

## The thin row (or column) between the two squares that holds the swap arrow.
func _gap() -> float:
	return roundf(_cell() * 0.55)

## Wide toolbar: the squares go side by side, else stacked.
func _side_by_side() -> bool:
	if horizontal:
		return true
	return size.x >= size.y * 2.0 + roundf(size.y * 0.55) and size.y > 0.0

func _update_minimum_size():
	# Stacked: two squares as wide as the toolbar plus the arrow row
	var wanted := Vector2(0, roundf(size.x * 2.55)) if !_side_by_side() else Vector2.ZERO
	if horizontal: # Two squares as tall as the row plus the arrow between
		wanted = Vector2(roundf(size.y * 2.55), 0)
	if custom_minimum_size != wanted:
		custom_minimum_size = wanted

func _radius() -> float:
	return _cell() * 0.4

func _primary_center() -> Vector2:
	if _side_by_side():
		return Vector2(size.x * 0.5 - _gap() * 0.5 - _cell() * 0.5, size.y * 0.5)
	return Vector2(size.x * 0.5, _cell() * 0.5)

func _secondary_center() -> Vector2:
	if _side_by_side():
		return Vector2(size.x * 0.5 + _gap() * 0.5 + _cell() * 0.5, size.y * 0.5)
	return Vector2(size.x * 0.5, _cell() + _gap() + _cell() * 0.5)

func _swap_center() -> Vector2:
	if _side_by_side():
		return size * 0.5
	return Vector2(size.x * 0.5, _cell() + _gap() * 0.5)

func _has_secondary() -> bool:
	return _tool() != null and SECONDARY_PROPERTY in _tool()

func _draw():
	if _last_colors.is_empty():
		return
	var radius := _radius()
	if _has_secondary() and _last_colors[1] != null:
		_draw_swatch(_secondary_center(), radius, _last_colors[1])
		_draw_swap_arrow(_swap_center(), _gap() * 0.42)
	_draw_swatch(_primary_center(), radius, _last_colors[0])

func _draw_swatch(center : Vector2, radius : float, color : Color):
	if color.a < 1.0: # Checker behind transparent colors
		draw_circle(center, radius, Color(0.8, 0.8, 0.8))
		draw_circle(center, radius * 0.5, Color(0.5, 0.5, 0.5))
	draw_circle(center, radius, color)
	draw_arc(center, radius, 0.0, TAU, 32, Color.BLACK, 3.0, true)
	draw_arc(center, radius, 0.0, TAU, 32, Color.WHITE, 1.5, true)

## A two-headed arrow pointing at both colors (vertical when stacked): tap it to swap them.
func _draw_swap_arrow(center : Vector2, half_length : float):
	var color := get_theme_color("font_color", "Label")
	var along := Vector2.RIGHT if _side_by_side() else Vector2.DOWN
	var across := Vector2(-along.y, along.x)
	var head := half_length * 0.55
	draw_line(center - along * half_length, center + along * half_length, color, 1.5, true)
	for direction in [-1.0, 1.0]:
		var tip : Vector2 = center + along * half_length * direction
		draw_line(tip, tip - along * head * direction + across * head, color, 1.5, true)
		draw_line(tip, tip - along * head * direction - across * head, color, 1.5, true)

## Which color is under the position: PRIMARY_PROPERTY, SECONDARY_PROPERTY or "".
func _color_at(pos : Vector2) -> String:
	var radius := _radius()
	if pos.distance_to(_primary_center()) <= radius:
		return PRIMARY_PROPERTY
	if _has_secondary() and pos.distance_to(_secondary_center()) <= radius:
		return SECONDARY_PROPERTY
	return ""

func _gui_input(event : InputEvent):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_position = event.position
		elif !event.canceled and _press_position != Vector2.INF and event.position.distance_to(_press_position) < 8.0 \
				and _has_secondary() and event.position.distance_to(_swap_center()) <= maxf(_gap() * 0.7, 8.0):
			_press_position = Vector2.INF
			_swap()
			accept_event()
			return
	if _press.gui_input(event):
		accept_event()

## A color picker for one of the colors, next to the circles. The tool's color follows it live.
func _open_picker(property : String):
	if _picker_popup == null:
		_picker_popup = PopupPanel.new()
		_picker = ColorPicker.new()
		_picker.color_changed.connect(_on_picked)
		_picker_popup.add_child(_picker)
		_picker_popup.popup_hide.connect(_on_picker_closed)
		add_child(_picker_popup)
	_picking_property = property
	_picker.color = _tool().get(property)
	var popup_size := Vector2i(_picker.get_combined_minimum_size()) + Vector2i(16, 16)
	# Beside the toolbar, kept inside the window (subwindows are embedded: canvas coordinates)
	var window_size := Vector2i(get_viewport_rect().size)
	var at := Vector2i(global_position + Vector2(size.x + 4.0, 0.0))
	if at.x + popup_size.x > window_size.x:
		at.x = int(global_position.x) - popup_size.x - 4
	at.y = clampi(at.y, 0, maxi(window_size.y - popup_size.y, 0))
	_picker_popup.popup(Rect2i(at, popup_size))

func _on_picked(color : Color):
	var tool := _tool()
	if tool and _picking_property != "":
		tool.set(_picking_property, color)
		queue_redraw()

## The tool settings show the new color once picking is done (not on every drag step).
func _on_picker_closed():
	if _tool():
		_tool().changed.emit()
	_picking_property = ""

## The color of the circle under a position, or null (for ColorPress).
func _pressed_color(at : Vector2):
	var property := _color_at(at)
	return _tool().get(property) if _tool() != null and property != "" else null

func _set_pressed_color(at : Vector2, color : Color) -> void:
	var property := _color_at(at)
	if _tool() != null and property != "":
		_tool().set(property, color)
		_tool().changed.emit()

func _open_pressed_picker(at : Vector2) -> void:
	if _tool() != null and _color_at(at) != "":
		_open_picker(_color_at(at))

func _swap():
	var tool := _tool()
	if tool.has_method("switch_color"):
		tool.switch_color()
	else:
		var primary : Color = tool.get(PRIMARY_PROPERTY)
		tool.set(PRIMARY_PROPERTY, tool.get(SECONDARY_PROPERTY))
		tool.set(SECONDARY_PROPERTY, primary)
		tool.changed.emit()

func _get_drag_data(at_position : Vector2):
	var property := _color_at(at_position)
	if property == "":
		return null
	_press_position = Vector2.INF
	_press.drag_started()
	return ColorDrag.begin(self, _tool().get(property))

func _can_drop_data(_at_position : Vector2, data) -> bool:
	return ColorDrag.is_color(data) and visible

func _drop_data(at_position : Vector2, data) -> void:
	var property := _color_at(at_position)
	if property == "":
		property = PRIMARY_PROPERTY
	_tool().set(property, ColorDrag.dropped_color(_tool().get(property), data)) # Mixes (Shift: replaces)
	_tool().changed.emit() # Refreshes the tool settings

## The current tool, or the one the color picker picks for when the current tool has no colors.
func _tool() -> ToolBase:
	var tool := ToolsManager.current_tool
	if tool != null and PRIMARY_PROPERTY in tool:
		return tool
	return ToolsManager.last_color_tool

## Hovering a circle, Ctrl+C copies its color, Ctrl+V pastes one.
func _input(event : InputEvent):
	if _press.input(event):
		get_viewport().set_input_as_handled()
		return
	if !visible or _tool() == null:
		return
	var property := _color_at(get_local_mouse_position())
	if property == "":
		return
	ColorDrag.handle_copy_paste(self, event, func(): return _tool().get(property),
		func(color : Color):
			_tool().set(property, color)
			_tool().changed.emit())
