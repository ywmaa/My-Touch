extends Control
class_name LightGizmos

## Light layers' gizmos over a canvas view, as in game engines and Blender: every visible light
## shows a symbol (drag it to move the light, a click selects it), and the selected lights their
## handles (range, height pole, a spot's cone, a directional light's gimbal). Each drag is one
## undo step. The layers describe their gizmo (base_layer.get_gizmo) in canvas pixels; this draws
## it in screen pixels on top of the view (not part of the picture: not exported).
## Preferences: show_light_gizmos.

const SYMBOL_RADIUS := 11.0
const HANDLE_RADIUS := 6.0
## How far (screen pixels) from a handle or symbol a press still grabs it: more for fingers.
const GRAB_DISTANCE := 12.0
const GRAB_DISTANCE_TOUCH := 24.0
const LINE_COLOR := Color(1.0, 0.85, 0.3, 0.9)
const OUTLINE := Color(0.05, 0.05, 0.08, 0.9)
const HOVER_COLOR := Color(1.0, 1.0, 1.0)

## The canvas view drawn over (MTGraph).
var graph : Control
## The drag going on: {layer, id, offset (canvas: handle - pointer at the press), before: {property: value}}.
var _drag := {}
## The handle under the pointer: [layer, id] or [].
var _hover : Array = []
var _unblock_frame := -1

func _init():
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_delta):
	if _unblock_frame >= 0 and Engine.get_process_frames() > _unblock_frame:
		_unblock_frame = -1
		ToolsManager.input_blocked = false

static func shown() -> bool:
	return mt_globals.get_config("show_light_gizmos") and ProjectsManager.current_project != null

## From canvas pixels to this control's pixels.
func _to_view() -> Transform2D:
	return Transform2D(0.0, -(get_parent() as Control).position - position) * graph._canvas_to_view()

## Canvas pixels per screen pixel.
func _per_pixel() -> float:
	return 1.0 / maxf(graph._canvas_to_view().x.length(), 0.0001)

## The visible layers with a gizmo, drawing order (the topmost last: it's picked first).
func _layers() -> Array:
	var project : Project = ProjectsManager.current_project
	var result : Array = []
	for layer in project._all_layers(project.layers_container.layers):
		if !layer.get_gizmo(1.0).is_empty() and _visible(layer):
			result.append(layer)
	return result

static func _visible(layer : base_layer) -> bool:
	while layer:
		if layer.hidden:
			return false
		layer = layer.parent
	return true

static func _selected(layer : base_layer) -> bool:
	return ProjectsManager.current_project.layers_container.selected_layers.has(layer)

# -----------------------------------------------------------------------
#                                 Drawing
# -----------------------------------------------------------------------

func _draw():
	if !shown():
		return
	var to_view := _to_view()
	var per_pixel := _per_pixel()
	var scale_on_screen := to_view.x.length()
	var font := get_theme_default_font()
	for layer in _layers():
		var gizmo : Dictionary = layer.get_gizmo(per_pixel)
		var selected := _selected(layer)
		if selected:
			for ring in gizmo.rings:
				_outlined_arc(to_view * (ring[0] as Vector2), ring[1] * scale_on_screen)
			for line in gizmo.lines:
				var from : Vector2 = to_view * (line[0] as Vector2)
				var to : Vector2 = to_view * (line[1] as Vector2)
				draw_line(from, to, OUTLINE, 3.0, true)
				draw_dashed_line(from, to, LINE_COLOR, 1.5, 6.0, true, true)
			for handle in gizmo.handles:
				var at : Vector2 = to_view * (handle.at as Vector2)
				var active : bool = _is(layer, handle.id, _hover) or (!_drag.is_empty() and _drag.layer == layer and _drag.id == handle.id)
				draw_circle(at, HANDLE_RADIUS + 1.5, OUTLINE)
				draw_circle(at, HANDLE_RADIUS, HOVER_COLOR if active else LINE_COLOR)
				if active and handle.has("label"):
					_label(font, at + Vector2(HANDLE_RADIUS + 4.0, -HANDLE_RADIUS - 2.0), handle.label)
		_symbol(gizmo.symbol, to_view * (gizmo.at as Vector2), gizmo.color, selected, _is(layer, "move", _hover), font)

func _is(layer : base_layer, id : String, pair : Array) -> bool:
	return pair.size() == 2 and pair[0] == layer and pair[1] == id

func _outlined_arc(center : Vector2, radius : float) -> void:
	if radius < 1.0:
		return
	var points := clampi(int(radius * 0.5), 24, 256)
	draw_arc(center, radius, 0.0, TAU, points, OUTLINE, 3.0, true)
	draw_arc(center, radius, 0.0, TAU, points, LINE_COLOR, 1.5, true)

func _label(font : Font, at : Vector2, text : String) -> void:
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, OUTLINE)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

## The light's symbol: a bulb (point), a sun (directional), a bulb with a cone (spot), or a
## "3D" bulb (the 3D light). Its fill is the light's color.
func _symbol(kind : String, at : Vector2, color : Color, selected : bool, hovered : bool, font : Font) -> void:
	var fill := Color(color, 1.0)
	var rim := HOVER_COLOR if hovered or selected else OUTLINE
	if kind == "sun":
		for i in 8:
			var direction := Vector2.from_angle(TAU * i / 8.0)
			draw_line(at + direction * (SYMBOL_RADIUS - 1.0), at + direction * (SYMBOL_RADIUS + 6.0), OUTLINE, 4.0, true)
			draw_line(at + direction * (SYMBOL_RADIUS - 1.0), at + direction * (SYMBOL_RADIUS + 5.0), fill, 2.0, true)
	elif kind == "spot":
		var cone := PackedVector2Array([at + Vector2(4, -6), at + Vector2(SYMBOL_RADIUS + 9, -10), at + Vector2(SYMBOL_RADIUS + 9, 10), at + Vector2(4, 6)])
		draw_colored_polygon(cone, Color(fill, 0.6))
		draw_polyline(cone + PackedVector2Array([cone[0]]), OUTLINE, 1.5, true)
	draw_circle(at, SYMBOL_RADIUS + 2.0, rim)
	draw_circle(at, SYMBOL_RADIUS, fill)
	if kind == "bulb" or kind == "spot":
		draw_circle(at, SYMBOL_RADIUS * 0.45, Color(1, 1, 1, 0.85)) # The glow
	elif kind == "light3d":
		var size := 11
		var width := font.get_string_size("3D", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string(font, at + Vector2(-width * 0.5, size * 0.35), "3D", HORIZONTAL_ALIGNMENT_LEFT, -1, size, OUTLINE)
	if selected:
		draw_arc(at, SYMBOL_RADIUS + 5.0, 0.0, TAU, 32, Color(1, 1, 1, 0.8), 1.5, true)

# -----------------------------------------------------------------------
#                                  Input
# -----------------------------------------------------------------------

## The handle or symbol at [param at] (this control's pixels): [layer, id] or []. The selected
## lights' handles first, then the symbols, topmost first.
func _pick(at : Vector2) -> Array:
	var to_view := _to_view()
	var per_pixel := _per_pixel()
	var reach := GRAB_DISTANCE_TOUCH if DisplayServer.is_touchscreen_available() else GRAB_DISTANCE
	var layers := _layers()
	layers.reverse()
	for layer in layers:
		if _selected(layer):
			for handle in layer.get_gizmo(per_pixel).handles:
				if (to_view * (handle.at as Vector2)).distance_to(at) <= reach:
					return [layer, handle.id]
	for layer in layers:
		if (to_view * (layer.get_gizmo(per_pixel).at as Vector2)).distance_to(at) <= reach + SYMBOL_RADIUS * 0.5:
			return [layer, "move"]
	return []

## Takes presses on gizmos and their drags before the tools see them. [param view_at]: the
## pointer in the canvas view's pixels. True when it used the event.
func handle_input(event : InputEvent, view_at : Vector2) -> bool:
	if !shown() or !(event is InputEventMouse):
		return false
	var at := view_at - (get_parent() as Control).position - position
	var canvas_at : Vector2 = _to_view().affine_inverse() * at
	if !_drag.is_empty():
		if !is_instance_valid(_drag.layer):
			_drag = {}
			return false
		if event is InputEventMouseMotion:
			_drag.layer.drag_gizmo(_drag.id, canvas_at + _drag.offset, _per_pixel())
			queue_redraw()
		elif event is InputEventMouseButton and !event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_finish_drag()
		return true
	if event is InputEventMouseMotion and event.button_mask == 0:
		var hovered := _pick(at) if Rect2(Vector2.ZERO, size).has_point(at) else []
		if hovered != _hover:
			_hover = hovered
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if !hovered.is_empty() else Input.CURSOR_ARROW)
			queue_redraw()
		return false
	if !(event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return false
	if !Rect2(Vector2.ZERO, size).has_point(at):
		return false
	var picked := _pick(at)
	if picked.is_empty():
		return false
	var layer : base_layer = picked[0]
	if !_selected(layer): # A click on a light's symbol selects it
		var container : layers_manager = ProjectsManager.current_project.layers_container
		ProjectsManager.select_none()
		container.select_layer(layer)
	var grabbed : Vector2 = layer.get_gizmo(_per_pixel()).at
	if picked[1] != "move":
		for handle in layer.get_gizmo(_per_pixel()).handles:
			if handle.id == picked[1]:
				grabbed = handle.at
	var before := {}
	for property in layer.get_gizmo_properties():
		before[property] = layer.get(property)
	_drag = {layer = layer, id = picked[1], offset = grabbed - canvas_at, before = before}
	ToolsManager.input_blocked = true
	return true

## One undo step for the drag (none when nothing changed).
func _finish_drag() -> void:
	var layer : base_layer = _drag.layer
	var changed := {}
	for property in _drag.before:
		if layer.get(property) != _drag.before[property]:
			changed[property] = layer.get(property)
	if !changed.is_empty() and layer.parent_project:
		var history = layer.parent_project.history
		history.create_action("Move Light" if _drag.id == "move" else "Change Light")
		for property in changed:
			history.add_do_property(layer, property, changed[property])
			history.add_undo_property(layer, property, _drag.before[property])
		history.commit_action(false) # Already applied while dragging
		layer.parent_project.need_save = true
	_drag = {}
	_unblock_frame = Engine.get_process_frames() # The tools see the release this frame: unblock after it
	queue_redraw()

## The pointer left the view: no handle stays highlighted, nor the pointing cursor.
func clear_hover() -> void:
	if !_hover.is_empty():
		_hover = []
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		queue_redraw()
