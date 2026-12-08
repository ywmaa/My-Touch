extends ToolBase

## Stroke Edit (N): select the strokes of a Vector Brush layer and change them.
## Click a stroke to select it (Shift+click adds or removes it); drag over empty space for a box
## (the strokes it touches); click empty space to deselect. Drag a selected stroke to move the
## selection; the box around it scales from its corners and turns from the knob above it (Ctrl:
## 15° steps, 10% steps). G / R / S move, rotate and scale with the pointer as with layers (click
## confirms, Esc or right-click cancels, X / Y keep a move on one axis). Delete removes the strokes,
## Ctrl+D (Edit > Duplicate) duplicates them in place, A (Edit > Select All) selects them all, Alt+A none. The tool settings change the selection's color, size and
## opacity. Every change is one undo step.
##
## Erase strokes and gradients aren't picked (they're cuts and backgrounds). A fill moves with the
## selection but keeps its shape (its mask isn't turned or scaled), and so does the clip of strokes
## drawn inside a pixel selection.

enum DRAG { NONE, MOVE, BOX, SCALE, ROTATE, KEY_MOVE, KEY_ROTATE, KEY_SCALE }

const HANDLE_RADIUS_MOUSE := 6.0
const HANDLE_RADIUS_TOUCH := 14.0
## Screen pixels around a stroke that still pick it.
const PICK_TOLERANCE_MOUSE := 5.0
const PICK_TOLERANCE_TOUCH := 16.0
## Screen pixels from the top of the box to the rotate knob.
const ROTATE_KNOB_DISTANCE := 28.0
## A press that moves less than this (screen pixels) is a click, not a drag.
const CLICK_DISTANCE := 3.0
const SNAP_ANGLE := PI / 12.0
const SNAP_SCALE := 0.1
const SELECTION_COLOR := Color(0.25, 0.65, 1.0)

## The Vector Brush layer the selection is on.
var layer : paint_layer
var selected : Array[Stroke] = []
var _drag := DRAG.NONE
## Where the drag started, on the canvas.
var _drag_start := Vector2.ZERO
## The stroke pressed on, before the drag shows whether it's a click or a move.
var _pressed_stroke : Stroke
var _press_additive := false
## Each dragged stroke's edit state before the drag (Stroke -> Dictionary).
var _before : Dictionary = {}
## Rotate and scale go around this point (the middle of the selection's box).
var _pivot := Vector2.ZERO
## G: Vector2(1, 0) / (0, 1) keeps the move on one axis (X / Y).
var _axis_lock := Vector2.ONE
var _hover : Stroke
## Canvas pixels per screen pixel (from the last draw), so handles keep their size on screen.
var view_scale := 1.0
## Decoded fill masks, for picking fills (Stroke -> Image).
var _fill_masks : Dictionary = {}

func _init():
	tool_name = "Stroke Edit Tool"
	tool_button_shortcut = "N"
	tool_desc = "Select the strokes of a Vector Brush layer and move, turn, scale, recolor or delete them"
	tool_icon = get_icon_from_project_folder("stroke_edit")
	settings_appear_later = true

# -----------------------------------------------------------------------
#                       Settings: the selection's look
# -----------------------------------------------------------------------

## The selection's color (the first stroke's). Setting it recolors every selected stroke, keeping
## how transparent each point is.
var stroke_color : Color:
	get:
		for stroke in selected:
			if !stroke.color.is_empty():
				var c := stroke.color[0]
				c.a = 1.0
				return c
		return Color.BLACK
	set(value):
		value.a = 1.0
		if selected.is_empty() or value.is_equal_approx(stroke_color):
			return
		var recolor := func(stroke : Stroke):
			var colors := stroke.color.duplicate()
			for i in colors.size():
				colors[i] = Color(value, colors[i].a)
			stroke.color = colors
		_change_selection("Stroke Color", recolor, UndoRedo.MERGE_ENDS)

## The selection's size (the first stroke's width). Setting it gives every selected stroke that width.
var stroke_size : float:
	get: return selected[0].size if !selected.is_empty() else 0.0
	set(value):
		if selected.is_empty() or is_equal_approx(value, stroke_size):
			return
		_change_selection("Stroke Size", func(stroke : Stroke): stroke.size = value, UndoRedo.MERGE_ENDS)

## The selection's opacity (the most opaque point of the first stroke). Setting it scales every
## point's opacity so that one becomes this, keeping the fades along a stroke.
var stroke_opacity : float:
	get: return _max_alpha(selected[0]) if !selected.is_empty() else 1.0
	set(value):
		if selected.is_empty() or is_equal_approx(value, stroke_opacity):
			return
		var fade := func(stroke : Stroke):
			var most := _max_alpha(stroke)
			var colors := stroke.color.duplicate()
			for i in colors.size():
				colors[i].a = clampf(colors[i].a / most * value if most > 0.0 else value, 0.0, 1.0)
			stroke.color = colors
		_change_selection("Stroke Opacity", fade, UndoRedo.MERGE_ENDS)

var duplicate_function : Callable = duplicate_selection
var delete_function : Callable = delete_selection

static func _max_alpha(stroke : Stroke) -> float:
	var most := 0.0
	for c in stroke.color:
		most = maxf(most, c.a)
	return most

func get_inspector_properties():
	var groups : Array[String] = []
	var properties := {}
	if !selected.is_empty():
		groups.append("Selected strokes")
		properties["stroke_color"] = "Selected strokes"
		properties["stroke_size:minvalue:0.5:maxvalue:1024.0:step:0.5"] = "Selected strokes"
		properties["stroke_opacity:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Selected strokes"
		properties["duplicate_function"] = "Selected strokes"
		properties["delete_function"] = "Selected strokes"
	return [groups, properties]

func get_property_descriptions() -> Dictionary:
	return {
		"stroke_color": "the selected strokes' color (each point keeps its transparency)",
		"stroke_size": "the selected strokes' width in canvas pixels (pressure still thins them along the way)",
		"stroke_opacity": "the selected strokes' opacity: the most opaque point gets this, fades along a stroke are kept",
	}

## While strokes are selected, G / R / S and Delete are this tool's (not the layer tools' or the
## Layers panel's).
func owns_edit_keys() -> bool:
	return !selected.is_empty() and ToolsManager.current_tool == self

# -----------------------------------------------------------------------
#                                  Input
# -----------------------------------------------------------------------

func update_every_frame():
	# The selection belongs to the active layer: it goes when another layer is active, and
	# strokes that left the layer (undo) leave the selection
	var active = ToolsManager.current_project.layers_container.get_active_layer() if ToolsManager.current_project else null
	var editable : paint_layer = active if active is paint_layer else null
	if editable != layer:
		if _drag != DRAG.NONE:
			cancel_tool()
		layer = editable
		_set_selection([])
	elif layer and selected.any(func(stroke): return !layer.strokes.has(stroke)):
		_set_selection(selected.filter(func(stroke): return layer.strokes.has(stroke)))

func shortcut_pressed():
	if ToolsManager.current_tool != self:
		if _drag != DRAG.NONE:
			cancel_tool()
		return
	if layer == null:
		return
	if _drag in [DRAG.KEY_MOVE, DRAG.KEY_ROTATE, DRAG.KEY_SCALE]:
		_key_transform_frame()
		return
	if _drag != DRAG.NONE:
		_drag_frame()
		return
	var plain := !Input.is_key_pressed(KEY_CTRL) and !Input.is_key_pressed(KEY_ALT) and !Input.is_key_pressed(KEY_SHIFT)
	if !selected.is_empty():
		if Input.is_action_just_pressed("move") and plain:
			_begin_key_transform(DRAG.KEY_MOVE)
			return
		if Input.is_action_just_pressed("rotate") and plain:
			_begin_key_transform(DRAG.KEY_ROTATE)
			return
		if Input.is_action_just_pressed("scale") and plain:
			_begin_key_transform(DRAG.KEY_SCALE)
			return
		if Input.is_action_just_pressed("delete"):
			delete_selection()
			return
		if Input.is_action_just_pressed("cancel"):
			_set_selection([])
			return
	if ToolsManager.canvas_press_started():
		_press(ToolsManager.press_position())
		return
	_update_hover(ToolsManager.current_mouse_position)

func mouse_pressed(event : InputEventMouseButton, _image : base_layer):
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and _drag != DRAG.NONE:
		cancel_tool()

func mouse_moved(_event : InputEventMouseMotion):
	pass

func key_pressed(_event : InputEventKey):
	pass

func multi_touch_started():
	# Two fingers pinch or pan the view: the first finger wasn't meant to edit
	if _drag != DRAG.NONE:
		cancel_tool()

func _pick_tolerance() -> float:
	return (PICK_TOLERANCE_TOUCH if ToolsManager.last_press_was_touch else PICK_TOLERANCE_MOUSE) * view_scale

func _handle_radius() -> float:
	return (HANDLE_RADIUS_TOUCH if DisplayServer.is_touchscreen_available() else HANDLE_RADIUS_MOUSE) * view_scale

func _press(pos : Vector2) -> void:
	_drag_start = pos
	# A handle of the selection's box first, then a stroke, then empty space (a box)
	var handle := _handle_at(pos)
	if handle != DRAG.NONE:
		_begin_drag(handle)
		return
	var stroke := stroke_at(pos)
	_press_additive = Input.is_key_pressed(KEY_SHIFT)
	_pressed_stroke = stroke
	if stroke:
		if !selected.has(stroke) and !_press_additive: # (Shift+click only adds or removes it, on release)
			_set_selection([stroke])
		_begin_drag(DRAG.MOVE)
		return
	_begin_drag(DRAG.BOX)

func _begin_drag(kind : DRAG) -> void:
	_drag = kind
	_before.clear()
	for stroke in selected:
		_before[stroke] = stroke.get_edit_state()
	_pivot = selection_bounds().get_center()
	super.enable_tool()

## Every frame while the press lasts: follows the pointer, ends on release.
func _drag_frame() -> void:
	var pos := ToolsManager.current_mouse_position
	var dragged := _drag_start.distance_to(pos) > CLICK_DISTANCE * view_scale
	if !Input.is_action_pressed("mouse_left"):
		_end_drag(pos, dragged)
		return
	match _drag:
		DRAG.MOVE:
			if dragged and !(_press_additive and _pressed_stroke):
				_apply(Transform2D(0.0, pos - _drag_start))
		DRAG.SCALE:
			_apply(_scale_transform(pos))
		DRAG.ROTATE:
			_apply(_rotate_transform(pos))

func _end_drag(pos : Vector2, dragged : bool) -> void:
	var kind := _drag
	_drag = DRAG.NONE
	tool_active = false
	started_by_touch = false
	match kind:
		DRAG.MOVE:
			if _press_additive and _pressed_stroke: # Shift+click: in or out of the selection
				var new_selection := selected.duplicate()
				if new_selection.has(_pressed_stroke):
					new_selection.erase(_pressed_stroke)
				else:
					new_selection.append(_pressed_stroke)
				_set_selection(new_selection)
			elif dragged:
				_record("Move Strokes", _before)
			elif _pressed_stroke: # A click on one of several selected strokes: only that one
				_set_selection([_pressed_stroke])
		DRAG.SCALE:
			_record("Scale Strokes", _before)
		DRAG.ROTATE:
			_record("Rotate Strokes", _before)
		DRAG.BOX:
			if !dragged: # A click on empty space
				if !_press_additive:
					_set_selection([])
			else:
				var box := Rect2(_drag_start, Vector2.ZERO).expand(pos)
				var new_selection : Array[Stroke] = []
				if _press_additive:
					new_selection.assign(selected)
				for stroke in strokes_in(box):
					if !new_selection.has(stroke):
						new_selection.append(stroke)
				_set_selection(new_selection)
	_pressed_stroke = null
	_before.clear()

# -----------------------------------------------------------------------
#               G / R / S: transforming with the pointer, as with layers
# -----------------------------------------------------------------------

func _begin_key_transform(kind : DRAG) -> void:
	_drag_start = ToolsManager.current_mouse_position
	_axis_lock = Vector2.ONE
	_begin_drag(kind)

func _key_transform_frame() -> void:
	if Input.is_action_just_pressed("cancel"):
		cancel_tool()
		return
	if ToolsManager.canvas_press_started():
		confirm_tool()
		return
	if _drag == DRAG.KEY_MOVE:
		if Input.is_action_just_pressed("lock_x"):
			_axis_lock = Vector2(1, 0) if _axis_lock != Vector2(1, 0) else Vector2.ONE
		if Input.is_action_just_pressed("lock_y"):
			_axis_lock = Vector2(0, 1) if _axis_lock != Vector2(0, 1) else Vector2.ONE
	var pos := ToolsManager.current_mouse_position
	match _drag:
		DRAG.KEY_MOVE: _apply(Transform2D(0.0, (pos - _drag_start) * _axis_lock))
		DRAG.KEY_ROTATE: _apply(_rotate_transform(pos))
		DRAG.KEY_SCALE: _apply(_scale_transform(pos))

func confirm_tool():
	var names := {DRAG.KEY_MOVE: "Move Strokes", DRAG.KEY_ROTATE: "Rotate Strokes", DRAG.KEY_SCALE: "Scale Strokes"}
	if names.has(_drag):
		_record(names[_drag], _before)
	_drag = DRAG.NONE
	_before.clear()
	super.confirm_tool()

## Puts the strokes back as they were before the drag.
func cancel_tool():
	for stroke in _before:
		stroke.set_edit_state(_before[stroke])
	_drag = DRAG.NONE
	_before.clear()
	_pressed_stroke = null
	super.cancel_tool()

func _scale_transform(pos : Vector2) -> Transform2D:
	var from := _drag_start.distance_to(_pivot)
	var factor := pos.distance_to(_pivot) / from if from > 0.001 else 1.0
	if Input.is_key_pressed(KEY_CTRL):
		factor = maxf(snappedf(factor, SNAP_SCALE), SNAP_SCALE)
	return Transform2D(0.0, _pivot) * Transform2D(0.0, Vector2(factor, factor), 0.0, Vector2.ZERO) * Transform2D(0.0, -_pivot)

func _rotate_transform(pos : Vector2) -> Transform2D:
	var angle := (_drag_start - _pivot).angle_to(pos - _pivot)
	if Input.is_key_pressed(KEY_CTRL):
		angle = snappedf(angle, SNAP_ANGLE)
	return Transform2D(0.0, _pivot) * Transform2D(angle, Vector2.ZERO) * Transform2D(0.0, -_pivot)

## Shows the dragged strokes transformed from where they were before the drag.
func _apply(transform : Transform2D) -> void:
	for stroke in _before:
		stroke.set_edit_state(transformed_state(stroke, _before[stroke], transform))

## A stroke's edit state moved, turned and scaled by [param transform]. The width scales with it;
## fills (and the clip of strokes drawn in a selection) only move: their masks keep their shape.
static func transformed_state(stroke : Stroke, state : Dictionary, transform : Transform2D) -> Dictionary:
	var result := state.duplicate(true)
	var points : PackedVector2Array = state.points
	if stroke.type == Stroke.TYPE.FILL:
		if !points.is_empty():
			var middle := points[0] + Vector2(stroke.fill_size) * 0.5
			result.points = PackedVector2Array([points[0] + transform * middle - middle])
		return result
	result.points = transform * points
	result.size = state.size * sqrt(absf(transform.determinant()))
	result.clip_position = transform * state.clip_position
	return result

# -----------------------------------------------------------------------
#                       Selection, picking and changes
# -----------------------------------------------------------------------

func _set_selection(strokes : Array) -> void:
	var new_selection : Array[Stroke] = []
	new_selection.assign(strokes)
	if new_selection == selected:
		return
	selected = new_selection
	changed.emit() # The tool settings show the selection's look (or nothing)

## Edit > Select All with this tool current: every stroke it can pick. False when there's no
## Vector Brush layer (Select All then selects pixels as usual).
func select_all_strokes() -> bool:
	if layer == null or ToolsManager.current_tool != self:
		return false
	_set_selection(layer.strokes.filter(is_pickable))
	return true

## Selects strokes of the active layer by index (commands).
func select_indices(indices : Array) -> void:
	if layer == null:
		return
	var strokes : Array = []
	for i in indices:
		if i >= 0 and i < layer.strokes.size():
			strokes.append(layer.strokes[i])
	_set_selection(strokes)

## Whether the tool picks this stroke: not erase strokes (cuts) or gradients (backgrounds).
static func is_pickable(stroke : Stroke) -> bool:
	return stroke.mode == Stroke.MODE.DRAW and stroke.type != Stroke.TYPE.GRADIANT and !stroke.points.is_empty()

## The top stroke under a canvas position (null for none).
func stroke_at(pos : Vector2) -> Stroke:
	if layer == null:
		return null
	var tolerance := _pick_tolerance()
	for i in range(layer.strokes.size() - 1, -1, -1):
		var stroke : Stroke = layer.strokes[i]
		if is_pickable(stroke) and _hits(stroke, pos, tolerance):
			return stroke
	return null

func _hits(stroke : Stroke, pos : Vector2, tolerance : float) -> bool:
	if stroke.type == Stroke.TYPE.FILL:
		var local := Vector2i((pos - stroke.points[0]).floor())
		if local.x < 0 or local.y < 0 or local.x >= stroke.fill_size.x or local.y >= stroke.fill_size.y:
			return false
		var mask := _fill_mask(stroke)
		return mask != null and mask.get_pixelv(local).r > 0.5
	var points := stroke.points
	var half := stroke.size * 0.5
	if points.size() == 1:
		return pos.distance_to(points[0]) <= half * _pressure(stroke, 0) + tolerance
	for i in points.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(pos, points[i], points[i + 1])
		var along := points[i].distance_to(closest) / maxf(points[i].distance_to(points[i + 1]), 0.0001)
		var width := lerpf(_pressure(stroke, i), _pressure(stroke, i + 1), along) * half
		if pos.distance_to(closest) <= width + tolerance:
			return true
	return false

static func _pressure(stroke : Stroke, index : int) -> float:
	return stroke.size_pressure[index] if index < stroke.size_pressure.size() else 1.0

func _fill_mask(stroke : Stroke) -> Image:
	if !_fill_masks.has(stroke):
		var image := Image.new()
		_fill_masks[stroke] = image if image.load_png_from_buffer(stroke.fill_mask_png) == OK else null
	return _fill_masks[stroke]

## The pickable strokes a box on the canvas touches.
func strokes_in(box : Rect2) -> Array[Stroke]:
	var result : Array[Stroke] = []
	if layer == null:
		return result
	for stroke in layer.strokes:
		if is_pickable(stroke) and box.intersects(stroke_bounds(stroke), true):
			if stroke.type == Stroke.TYPE.FILL or stroke.points.size() == 1 or _polyline_touches(stroke.points, box):
				result.append(stroke)
	return result

static func _polyline_touches(points : PackedVector2Array, box : Rect2) -> bool:
	for point in points:
		if box.has_point(point):
			return true
	var corners := [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]
	for i in points.size() - 1:
		for side in 4:
			if Geometry2D.segment_intersects_segment(points[i], points[i + 1], corners[side], corners[(side + 1) % 4]) != null:
				return true
	return false

## The area a stroke covers on the canvas, its width included.
static func stroke_bounds(stroke : Stroke) -> Rect2:
	if stroke.points.is_empty():
		return Rect2()
	if stroke.type == Stroke.TYPE.FILL:
		return Rect2(stroke.points[0], stroke.fill_size)
	var bounds := Rect2(stroke.points[0], Vector2.ZERO)
	for point in stroke.points:
		bounds = bounds.expand(point)
	return bounds.grow(stroke.size * 0.5)

## The box around the selection (empty with nothing selected).
func selection_bounds() -> Rect2:
	var bounds := Rect2()
	for i in selected.size():
		bounds = stroke_bounds(selected[i]) if i == 0 else bounds.merge(stroke_bounds(selected[i]))
	return bounds

## The rotate knob, above the middle of the box.
func _rotate_knob(bounds : Rect2) -> Vector2:
	return Vector2(bounds.get_center().x, bounds.position.y - ROTATE_KNOB_DISTANCE * view_scale)

## Which box handle is at a canvas position: SCALE (a corner), ROTATE (the knob) or NONE.
func _handle_at(pos : Vector2) -> DRAG:
	if selected.is_empty():
		return DRAG.NONE
	var bounds := selection_bounds()
	var reach := _handle_radius() * 1.5
	if pos.distance_to(_rotate_knob(bounds)) <= reach:
		return DRAG.ROTATE
	for corner in [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		if pos.distance_to(corner) <= reach:
			return DRAG.SCALE
	return DRAG.NONE

## (Only when the pointer moved: picking goes through every stroke.)
var _hover_checked_at := Vector2.INF

func _update_hover(pos : Vector2) -> void:
	if pos == _hover_checked_at:
		return
	_hover_checked_at = pos
	var over := stroke_at(pos) if _handle_at(pos) == DRAG.NONE else null
	_hover = over

## Changes every selected stroke with [param change] (called with each stroke), as one undo step.
func _change_selection(action_name : String, change : Callable, merge := UndoRedo.MERGE_DISABLE) -> void:
	var before := {}
	for stroke in selected:
		before[stroke] = stroke.get_edit_state()
		change.call(stroke)
		stroke.queue_update()
	_record(action_name, before, merge)

## One undo step from the strokes' states before (Stroke -> state) to now.
func _record(action_name : String, before : Dictionary, merge := UndoRedo.MERGE_DISABLE) -> void:
	if before.is_empty() or ToolsManager.current_project == null:
		return
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action(action_name, merge)
	for stroke in before:
		history.add_do_method(stroke.set_edit_state.bind(stroke.get_edit_state()))
		history.add_undo_method(stroke.set_edit_state.bind(before[stroke]))
	history.commit_action(false) # Already done
	ProjectsManager.send_changed_signal()

## Delete (or the button): removes the selected strokes, one undo step.
func delete_selection() -> void:
	if layer == null or selected.is_empty():
		return
	var kept := layer.strokes.filter(func(stroke): return !selected.has(stroke))
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action("Delete Strokes")
	history.add_do_property(layer, "strokes", _typed(kept))
	history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
	history.commit_action()
	_set_selection([])
	ProjectsManager.send_changed_signal()

## Ctrl+D (or the button): copies of the selected strokes in place, each above its original; the
## copies become the selection (to move them away).
func duplicate_selection() -> void:
	if layer == null or selected.is_empty():
		return
	var with_copies : Array = []
	var copies : Array = []
	for stroke in layer.strokes:
		with_copies.append(stroke)
		if selected.has(stroke):
			var copy : Stroke = stroke.duplicate(true)
			copy.need_redraw = true
			with_copies.append(copy)
			copies.append(copy)
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action("Duplicate Strokes")
	history.add_do_property(layer, "strokes", _typed(with_copies))
	history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
	history.commit_action()
	layer.refresh() # The copies' lines are made on the next draw
	_set_selection(copies)
	ProjectsManager.send_changed_signal()

static func _typed(strokes : Array) -> Array[Stroke]:
	var result : Array[Stroke] = []
	result.assign(strokes)
	return result

# -----------------------------------------------------------------------
#                                  Drawing
# -----------------------------------------------------------------------

func draw_preview(image_view : CanvasItem, _mouse_position : Vector2i):
	var screen_scale := image_view.get_global_transform_with_canvas().get_scale().x
	view_scale = 1.0 / screen_scale if screen_scale > 0.0 else 1.0
	if layer == null or ToolsManager.current_tool != self:
		return
	var line := 1.5 * view_scale
	if _hover and !selected.has(_hover) and _drag == DRAG.NONE:
		_draw_stroke_outline(image_view, _hover, Color(SELECTION_COLOR, 0.6), line)
	for stroke in selected:
		_draw_stroke_outline(image_view, stroke, SELECTION_COLOR, line)
	if _drag == DRAG.BOX:
		var box := Rect2(_drag_start, Vector2.ZERO).expand(ToolsManager.current_mouse_position)
		image_view.draw_rect(box, Color(SELECTION_COLOR, 0.12))
		image_view.draw_rect(box, SELECTION_COLOR, false, line)
	if selected.is_empty():
		return
	# The box with its handles: corners scale, the knob above turns
	var bounds := selection_bounds()
	image_view.draw_rect(bounds, Color(0, 0, 0, 0.5), false, line * 3.0)
	image_view.draw_rect(bounds, Color.WHITE, false, line)
	var knob := _rotate_knob(bounds)
	var top := Vector2(bounds.get_center().x, bounds.position.y)
	image_view.draw_line(top, knob, Color.WHITE, line)
	var radius := _handle_radius()
	for corner in [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		image_view.draw_rect(Rect2(corner - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), Color(0, 0, 0, 0.6))
		image_view.draw_rect(Rect2(corner - Vector2.ONE * (radius - line), Vector2.ONE * (radius - line) * 2.0), Color.WHITE)
	image_view.draw_circle(knob, radius, Color(0, 0, 0, 0.6))
	image_view.draw_circle(knob, radius - line, SELECTION_COLOR)

## The stroke's path as a thin line (its outline for fills).
func _draw_stroke_outline(image_view : CanvasItem, stroke : Stroke, color : Color, width : float) -> void:
	if stroke.type == Stroke.TYPE.FILL:
		image_view.draw_rect(stroke_bounds(stroke), color, false, width)
		return
	if stroke.points.size() == 1:
		image_view.draw_arc(stroke.points[0], maxf(stroke.size * 0.5, width * 2.0), 0.0, TAU, 24, color, width)
		return
	image_view.draw_polyline(stroke.points, Color(0, 0, 0, 0.5), width * 3.0)
	image_view.draw_polyline(stroke.points, color, width)
