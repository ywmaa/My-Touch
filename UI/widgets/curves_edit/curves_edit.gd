class_name CurvesEdit
extends VBoxContainer

## Edits a Curves effect's setting (LayerCurves: a curve per channel). Buttons pick the channel
## (RGB, R, G, B); the square below shows its curve, the other channels' bent curves faintly.
## Click or tap on the curve's square to add a point, drag a point to move it, double click /
## double tap it (or right click it, or drag it far off the square) to remove it. The two end
## points stay. Reset straightens the shown channel.

## Sent while editing (each move of a point), with the whole new value.
signal curves_changed(curves : Dictionary)

const LABELS := {"rgb": "RGB", "r": "R", "g": "G", "b": "B"}
const COLORS := {"rgb": Color(0.92, 0.92, 0.92), "r": Color(1.0, 0.35, 0.35), "g": Color(0.35, 0.9, 0.4), "b": Color(0.4, 0.6, 1.0)}
## How far (pixels) from a point a press still grabs it.
const GRAB := 14.0
## How far off the square a dragged point goes before it's removed.
const REMOVE_DISTANCE := 48.0

## The value edited. Setting it from outside is ignored while a point is dragged.
var curves : Dictionary = LayerCurves.identity():
	set(v):
		if _dragging >= 0:
			return
		curves = LayerCurves.normalize(v)
		if _graph:
			_graph.queue_redraw()

## The channel shown and edited.
var channel := "rgb"

var _graph : Control
var _buttons := {}
var _dragging := -1 # Index of the dragged point in the channel's curve, -1 when none
var _drag_removed := false # The dragged point is off the square: it goes on release

func _init() -> void:
	var row := HBoxContainer.new()
	var group := ButtonGroup.new()
	for c in LayerCurves.CHANNELS:
		var button := Button.new()
		button.text = LABELS[c]
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = c == channel
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_color_override("font_color", COLORS[c])
		button.add_theme_color_override("font_pressed_color", COLORS[c])
		button.tooltip_text = "Edit the curve of all three colors" if c == "rgb" else "Edit the %s curve" % {"r": "red", "g": "green", "b": "blue"}[c]
		button.pressed.connect(_show_channel.bind(c))
		row.add_child(button)
		_buttons[c] = button
	var reset := Button.new()
	reset.text = "Reset"
	reset.focus_mode = Control.FOCUS_NONE
	reset.tooltip_text = "Straighten the shown curve"
	reset.pressed.connect(_reset_channel)
	row.add_child(reset)
	add_child(row)
	_graph = Control.new()
	_graph.custom_minimum_size = Vector2(120, 120)
	_graph.mouse_filter = Control.MOUSE_FILTER_STOP
	_graph.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_graph.tooltip_text = "Click to add a point, drag to move it, double click to remove it"
	_graph.draw.connect(_draw_graph)
	_graph.gui_input.connect(_graph_input)
	_graph.resized.connect(_keep_square)
	add_child(_graph)

## The square's height follows its width (within reason), so the curve isn't squashed.
func _keep_square() -> void:
	var side := clampf(_graph.size.x, 120.0, 320.0)
	if !is_equal_approx(_graph.custom_minimum_size.y, side):
		_graph.custom_minimum_size.y = side

func _show_channel(c : String) -> void:
	channel = c
	_graph.queue_redraw()

func _reset_channel() -> void:
	var changed := curves.duplicate()
	changed[channel] = PackedVector2Array([Vector2.ZERO, Vector2.ONE])
	_apply(changed)

func _apply(changed : Dictionary) -> void:
	curves = changed
	_graph.queue_redraw()
	curves_changed.emit(curves.duplicate())

# --- Drawing

## Curve space (0..1, y up) to the square's pixels and back. A small inset keeps the end points
## whole at the edges.
func _inset() -> float:
	return 6.0

func _to_pixels(p : Vector2) -> Vector2:
	var area := _graph.size - Vector2.ONE * _inset() * 2.0
	return Vector2(_inset() + p.x * area.x, _inset() + (1.0 - p.y) * area.y)

func _to_curve(pixels : Vector2) -> Vector2:
	var area := (_graph.size - Vector2.ONE * _inset() * 2.0).max(Vector2.ONE)
	return Vector2((pixels.x - _inset()) / area.x, 1.0 - (pixels.y - _inset()) / area.y)

func _draw_graph() -> void:
	var rect := Rect2(_to_pixels(Vector2(0, 1)), _to_pixels(Vector2(1, 0)) - _to_pixels(Vector2(0, 1)))
	_graph.draw_rect(rect, Color(0, 0, 0, 0.3))
	var grid := Color(1, 1, 1, 0.08)
	for i in range(1, 4):
		var t := i * 0.25
		_graph.draw_line(_to_pixels(Vector2(t, 0)), _to_pixels(Vector2(t, 1)), grid)
		_graph.draw_line(_to_pixels(Vector2(0, t)), _to_pixels(Vector2(1, t)), grid)
	_graph.draw_line(_to_pixels(Vector2.ZERO), _to_pixels(Vector2.ONE), Color(1, 1, 1, 0.15))
	_graph.draw_rect(rect, Color(1, 1, 1, 0.2), false)
	for c in LayerCurves.CHANNELS: # The other bent curves, faintly
		if c != channel and curves[c] != PackedVector2Array([Vector2.ZERO, Vector2.ONE]):
			var faint : Color = COLORS[c]
			faint.a = 0.35
			_draw_curve(curves[c], faint, 1.0)
	_draw_curve(curves[channel], COLORS[channel], 2.0)
	var points : PackedVector2Array = curves[channel]
	for i in points.size():
		var at := _to_pixels(points[i])
		var removing := i == _dragging and _drag_removed
		_graph.draw_circle(at, 5.0, Color(0, 0, 0, 0.6))
		_graph.draw_circle(at, 4.0, Color(1, 1, 1, 0.25) if removing else COLORS[channel])

func _draw_curve(points : PackedVector2Array, color : Color, width : float) -> void:
	var count := clampi(int(_graph.size.x / 3.0), 32, LayerCurves.LUT_SIZE)
	var values := LayerCurves.bake(points, count)
	var line := PackedVector2Array()
	for k in count:
		line.append(_to_pixels(Vector2(float(k) / float(count - 1), values[k])))
	_graph.draw_polyline(line, color, width, true)

# --- Editing

func _point_at(pixels : Vector2) -> int:
	var points : PackedVector2Array = curves[channel]
	var best := -1
	var best_distance := GRAB
	for i in points.size():
		var distance := _to_pixels(points[i]).distance_to(pixels)
		if distance <= best_distance:
			best = i
			best_distance = distance
	return best

func _graph_input(event : InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			_remove_point(_point_at(button.position))
			_graph.accept_event()
		elif button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
			var index := _point_at(button.position)
			if button.double_click and index >= 0:
				_remove_point(index)
			elif index >= 0:
				_dragging = index
				_drag_removed = false
			else:
				_dragging = _add_point(_to_curve(button.position))
				_drag_removed = false
			_graph.accept_event()
		elif button.button_index == MOUSE_BUTTON_LEFT and !button.pressed and _dragging >= 0:
			var index := _dragging
			var removed := _drag_removed
			_dragging = -1
			_drag_removed = false
			if removed:
				_remove_point(index)
			_graph.queue_redraw()
			_graph.accept_event()
	elif event is InputEventMouseMotion and _dragging >= 0:
		_move_point(_dragging, (event as InputEventMouseMotion).position)
		_graph.accept_event()

## Adds a point (between its neighbors by x) and returns its index.
func _add_point(at : Vector2) -> int:
	at = at.clamp(Vector2.ZERO, Vector2.ONE)
	var points : PackedVector2Array = curves[channel].duplicate()
	var index := points.size()
	for i in points.size():
		if points[i].x > at.x:
			index = i
			break
	# Too close to a neighbor (same x): move that one instead
	if index > 0 and absf(points[index - 1].x - at.x) < 0.01:
		return index - 1
	if index < points.size() and absf(points[index].x - at.x) < 0.01:
		return index
	points.insert(index, at)
	var changed := curves.duplicate()
	changed[channel] = points
	_set_while_dragging(changed)
	return index

## Moves a point to the pointer, between its neighbors. Dragged far off the square, a middle point
## shows it'll be removed on release.
func _move_point(index : int, pixels : Vector2) -> void:
	var points : PackedVector2Array = curves[channel].duplicate()
	var middle := index > 0 and index < points.size() - 1
	var area := Rect2(_to_pixels(Vector2(0, 1)), _to_pixels(Vector2(1, 0)) - _to_pixels(Vector2(0, 1)))
	_drag_removed = middle and !area.grow(REMOVE_DISTANCE).has_point(pixels)
	var at := _to_curve(pixels).clamp(Vector2.ZERO, Vector2.ONE)
	var low := points[index - 1].x + 0.01 if index > 0 else 0.0
	var high := points[index + 1].x - 0.01 if index < points.size() - 1 else 1.0
	at.x = clampf(at.x, low, maxf(low, high))
	points[index] = at
	var changed := curves.duplicate()
	changed[channel] = points
	_set_while_dragging(changed)

func _remove_point(index : int) -> void:
	var points : PackedVector2Array = curves[channel].duplicate()
	if index <= 0 or index >= points.size() - 1: # The ends stay
		return
	points.remove_at(index)
	var changed := curves.duplicate()
	changed[channel] = points
	_set_while_dragging(changed)

## Changes the value even mid-drag (the setter ignores outside sets then) and sends it.
func _set_while_dragging(changed : Dictionary) -> void:
	var dragging := _dragging
	_dragging = -1
	curves = changed
	_dragging = dragging
	_graph.queue_redraw()
	curves_changed.emit(curves.duplicate())
