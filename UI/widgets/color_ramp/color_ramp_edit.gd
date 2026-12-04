extends VBoxContainer
class_name ColorRampEdit

## Edits a color ramp (Gradient) like Blender's Color Ramp: the bar shows the colors, the
## markers under it are the stops. Drag a marker to move it, click the bar to add a stop there,
## right-click a marker (or press -) to remove it; the selected stop's color and position are
## below. Drop a color on the bar to add a stop with it, drop a gradient to replace the ramp.
## Never changes the Gradient it was given: each edit hands out a new one (so undo keeps the old).

signal gradient_changed(gradient : Gradient)

## Drag data for a whole ramp: {"type": "gradient", "gradient": Gradient}.
const DRAG_TYPE := "gradient"
const MARKER_HEIGHT := 12.0

var gradient : Gradient:
	set(v):
		_load(v)
	get:
		return _build()

## Stops as [offset, color] pairs, kept sorted; the selected one is tracked by identity.
var _stops : Array = []
var _selected : Array = []
var _mode := Gradient.GRADIENT_INTERPOLATE_LINEAR
var _bar : _Bar
var _color_button : ColorDragButton
var _position : SpinBox
var _interpolation : OptionButton
var _remove : Button
var _updating := false

func _init():
	_bar = _Bar.new()
	_bar.ramp_edit = self
	add_child(_bar)

	var row := HBoxContainer.new()
	add_child(row)
	var add := _small_button(row, "+", "Add a stop in the middle of the widest gap")
	add.pressed.connect(_add_in_widest_gap)
	_remove = _small_button(row, "−", "Remove the selected stop (right-click a marker too)")
	_remove.pressed.connect(func(): _remove_stop(_selected))
	var flip := _small_button(row, "⇄", "Flip the ramp")
	flip.pressed.connect(_flip)
	_interpolation = OptionButton.new()
	for item in ["Linear", "Constant", "Smooth"]:
		_interpolation.add_item(item)
	_interpolation.tooltip_text = "How colors change between stops"
	_interpolation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_interpolation.item_selected.connect(func(index):
		_mode = GradientText.MODES[index]
		_emit())
	row.add_child(_interpolation)

	var stop_row := HBoxContainer.new()
	add_child(stop_row)
	_color_button = ColorDragButton.new()
	_color_button.custom_minimum_size = Vector2(40, 24)
	_color_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_button.tooltip_text = "The selected stop's color"
	_color_button.color_changed.connect(func(color):
		if _updating or _selected.is_empty():
			return
		_selected[1] = color
		_emit())
	stop_row.add_child(_color_button)
	_position = SpinBox.new()
	_position.min_value = 0.0
	_position.max_value = 1.0
	_position.step = 0.001
	_position.tooltip_text = "The selected stop's position"
	_position.value_changed.connect(func(value):
		if _updating or _selected.is_empty():
			return
		_selected[0] = value
		_sort()
		_emit())
	stop_row.add_child(_position)
	_load(GradientText.two_colors(Color.BLACK, Color.WHITE))

func _small_button(row : Container, text : String, tooltip : String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.custom_minimum_size = Vector2(26, 24)
	row.add_child(button)
	return button

func _load(source : Gradient) -> void:
	# The ramp it just handed out often comes straight back (the inspector refreshing): keep the
	# stops as they are, a marker may be being dragged
	if source and !_stops.is_empty() and source.offsets == _build().offsets and source.colors == _build().colors \
			and source.interpolation_mode == _mode:
		return
	var selected_index := _stops.find(_selected)
	_stops.clear()
	if source:
		for i in source.get_point_count():
			_stops.append([source.get_offset(i), source.get_color(i)])
		_mode = source.interpolation_mode
	_sort()
	_selected = _stops[clampi(selected_index, 0, _stops.size() - 1)] if !_stops.is_empty() else []
	_refresh()

func _build() -> Gradient:
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for stop in _stops:
		offsets.append(stop[0])
		colors.append(stop[1])
	return GradientText.make(offsets, colors, _mode)

func _sort() -> void:
	_stops.sort_custom(func(a, b): return a[0] < b[0])

func _emit() -> void:
	_refresh()
	gradient_changed.emit(_build())

func _refresh() -> void:
	_updating = true
	if !_selected.is_empty():
		_color_button.color = _selected[1]
		_position.value = _selected[0]
	_remove.disabled = _stops.size() <= 2
	_interpolation.select(maxi(GradientText.MODES.find(_mode), 0))
	_updating = false
	_bar.queue_redraw()

## The color the ramp has at an offset (for new stops).
func color_at(offset : float) -> Color:
	return _build().sample(offset)

func add_stop(offset : float, color : Color) -> void:
	var stop := [clampf(offset, 0.0, 1.0), color]
	_stops.append(stop)
	_sort()
	_selected = stop
	_emit()

func _add_in_widest_gap() -> void:
	var best := 0
	for i in range(1, _stops.size() - 1):
		if _stops[i + 1][0] - _stops[i][0] > _stops[best + 1][0] - _stops[best][0]:
			best = i
	var offset : float = (_stops[best][0] + _stops[best + 1][0]) * 0.5 if _stops.size() >= 2 else 0.5
	add_stop(offset, color_at(offset))

func _remove_stop(stop : Array) -> void:
	if _stops.size() <= 2 or !_stops.has(stop):
		return
	var index := _stops.find(stop)
	_stops.erase(stop)
	_selected = _stops[mini(index, _stops.size() - 1)]
	_emit()

func _flip() -> void:
	for stop in _stops:
		stop[0] = 1.0 - stop[0]
	_sort()
	_emit()

## The bar with the colors and the stop markers under it.
class _Bar extends Control:
	var ramp_edit
	var _dragging : Array = []

	func _init():
		custom_minimum_size = Vector2(120, 26 + MARKER_HEIGHT)
		tooltip_text = "Click to add a stop, drag the markers, right-click one to remove it. Drop colors or gradients here."

	func _bar_rect() -> Rect2:
		return Rect2(Vector2(6, 0), Vector2(size.x - 12, size.y - MARKER_HEIGHT))

	func _offset_at(x : float) -> float:
		var rect := _bar_rect()
		return clampf((x - rect.position.x) / rect.size.x, 0.0, 1.0)

	func _draw():
		var rect := _bar_rect()
		# Checker behind, for transparent colors
		var cell := 6.0
		var y := 0.0
		while y < rect.size.y:
			var x := 0.0
			while x < rect.size.x:
				var dark := int(x / cell + y / cell) % 2 == 0
				draw_rect(Rect2(rect.position + Vector2(x, y), Vector2(minf(cell, rect.size.x - x), minf(cell, rect.size.y - y))),
					Color(0.6, 0.6, 0.6) if dark else Color(0.85, 0.85, 0.85))
				x += cell
			y += cell
		var built : Gradient = ramp_edit._build()
		var steps := int(rect.size.x)
		for i in steps:
			draw_rect(Rect2(rect.position + Vector2(i, 0), Vector2(1.0, rect.size.y)), built.sample((i + 0.5) / steps))
		draw_rect(rect, Color(0, 0, 0, 0.6), false, 1.0)
		for stop in ramp_edit._stops:
			var x : float = rect.position.x + stop[0] * rect.size.x
			var top := rect.end.y
			var marker := PackedVector2Array([Vector2(x, top), Vector2(x + 6, top + MARKER_HEIGHT), Vector2(x - 6, top + MARKER_HEIGHT)])
			var selected : bool = stop == ramp_edit._selected
			draw_colored_polygon(marker, Color(stop[1], 1.0))
			draw_polyline(PackedVector2Array([marker[0], marker[1], marker[2], marker[0]]),
				ToolsManager.selected_tool_color if selected else Color.WHITE, 2.0 if selected else 1.0, true)

	## The stop whose marker (or line on the bar) is near x, or [].
	func _stop_near(x : float) -> Array:
		var rect := _bar_rect()
		var best : Array = []
		var best_distance := 8.0
		for stop in ramp_edit._stops:
			var distance := absf(rect.position.x + stop[0] * rect.size.x - x)
			if distance <= best_distance:
				best_distance = distance
				best = stop
		return best

	func _gui_input(event : InputEvent):
		if event is InputEventMouseButton and event.pressed:
			var near := _stop_near(event.position.x)
			if event.button_index == MOUSE_BUTTON_RIGHT and !near.is_empty():
				ramp_edit._remove_stop(near)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				if near.is_empty(): # On the bar: a new stop there, with the color it has there
					var offset := _offset_at(event.position.x)
					ramp_edit.add_stop(offset, ramp_edit.color_at(offset))
					near = ramp_edit._selected
				ramp_edit._selected = near
				_dragging = near
				ramp_edit._refresh()
				accept_event()
		elif event is InputEventMouseButton and !event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = []
		elif event is InputEventMouseMotion and !_dragging.is_empty() and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_dragging[0] = _offset_at(event.position.x)
			ramp_edit._sort()
			ramp_edit._emit()
			accept_event()

	func _can_drop_data(_at_position : Vector2, data) -> bool:
		return ColorDrag.is_color(data) or (data is Dictionary and data.get("type") == DRAG_TYPE)

	func _drop_data(at_position : Vector2, data) -> void:
		if ColorDrag.is_color(data):
			ramp_edit.add_stop(_offset_at(at_position.x), data)
		else:
			ramp_edit._load(data.gradient)
			ramp_edit._emit()
