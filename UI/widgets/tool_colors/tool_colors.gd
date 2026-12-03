extends Control
class_name ToolColors

## The current tool's two colors as overlapping circles in the toolbar (primary in front).
## Tap a circle to open the tool settings, tap the arrow to swap them, drag a circle to drop
## its color on a picker or on the canvas, drop a color on a circle to set it.
## For tools without colors (e.g. the color picker), shows the last tool with colors.

const PRIMARY_PROPERTY := "drawing_color1"
const SECONDARY_PROPERTY := "drawing_color2"

## Emitted when a circle is tapped, the toolbar opens the tool settings.
signal open_settings_requested(at_global_position : Vector2)

var _last_colors : Array = []
var _press_position := Vector2.INF

func _ready():
	var touch := OS.get_name() == "Android" or OS.get_name() == "iOS"
	custom_minimum_size = Vector2(0, 64 if touch else 34)
	tooltip_text = "Tool colors: tap to edit, drag onto the canvas or a color picker, tap the arrow to swap"
	mouse_filter = Control.MOUSE_FILTER_STOP

func _process(_delta):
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

func _radius() -> float:
	return minf(size.x, size.y) * 0.34

func _primary_center() -> Vector2:
	return size * 0.5 - Vector2.ONE * _radius() * 0.4

func _secondary_center() -> Vector2:
	return size * 0.5 + Vector2.ONE * _radius() * 0.4

func _swap_center() -> Vector2:
	return size * 0.5 + Vector2(_radius() * 1.0, -_radius() * 1.0)

func _has_secondary() -> bool:
	return _tool() != null and SECONDARY_PROPERTY in _tool()

func _draw():
	if _last_colors.is_empty():
		return
	var radius := _radius()
	if _has_secondary() and _last_colors[1] != null:
		_draw_swatch(_secondary_center(), radius, _last_colors[1])
		_draw_swap_arrow(_swap_center(), radius * 0.45)
	_draw_swatch(_primary_center(), radius, _last_colors[0])

func _draw_swatch(center : Vector2, radius : float, color : Color):
	if color.a < 1.0: # Checker behind transparent colors
		draw_circle(center, radius, Color(0.8, 0.8, 0.8))
		draw_circle(center, radius * 0.5, Color(0.5, 0.5, 0.5))
	draw_circle(center, radius, color)
	draw_arc(center, radius, 0.0, TAU, 32, Color.BLACK, 3.0, true)
	draw_arc(center, radius, 0.0, TAU, 32, Color.WHITE, 1.5, true)

func _draw_swap_arrow(center : Vector2, radius : float):
	var color := get_theme_color("font_color", "Label")
	draw_arc(center, radius, PI * 0.1, PI * 0.9, 12, color, 1.5, true)
	for end_angle in [PI * 0.1, PI * 0.9]:
		var tip := center + Vector2.from_angle(end_angle) * radius
		var side := 1.0 if end_angle < PI * 0.5 else -1.0
		draw_line(tip, tip + Vector2(side * radius * 0.5, -radius * 0.25), color, 1.5, true)
		draw_line(tip, tip + Vector2(0.0, -radius * 0.55), color, 1.5, true)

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
		elif _press_position != Vector2.INF and event.position.distance_to(_press_position) < 8.0:
			_press_position = Vector2.INF
			if _has_secondary() and event.position.distance_to(_swap_center()) <= _radius() * 0.6:
				_swap()
			elif _color_at(event.position) != "":
				open_settings_requested.emit(get_global_mouse_position())
			accept_event()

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
	if !visible or _tool() == null:
		return
	var property := _color_at(get_local_mouse_position())
	if property == "":
		return
	ColorDrag.handle_copy_paste(self, event, func(): return _tool().get(property),
		func(color : Color):
			_tool().set(property, color)
			_tool().changed.emit())
