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
## Points mode (N again, or the Mode setting) edits the selected strokes' points: drag a stroke to
## reshape it, the points around fading out over Falloff (canvas pixels along the stroke). Click a
## point to select it (Shift: add/remove), box over empty space for several; dragging a selected
## point drags them all, G / R / S move, turn and scale them with the same falloff. Ctrl+click on a
## stroke adds a point there, Delete removes the selected points, Smooth evens out the selected
## points (or whole strokes when no point is selected).
##
## Redraw mode (N a third time) redraws a part of a stroke: draw starting on it, and what you draw
## replaces the part between where you started and where you came back onto it. Ending away from
## the stroke replaces its end, the way you drew.
##
## Width mode (N a fourth time): press on a stroke and drag up to make it thicker there, down to
## make it thinner, fading out over Falloff along the stroke.
##
## Strokes of other visible Vector Brush layers are picked too (the active layer first): a press on
## one makes its layer the active one. Erase strokes and gradients aren't picked (they're cuts and backgrounds). A fill moves with the
## selection but keeps its shape (its mask isn't turned or scaled), and so does the clip of strokes
## drawn inside a pixel selection.

enum DRAG { NONE, MOVE, BOX, SCALE, ROTATE, KEY_MOVE, KEY_ROTATE, KEY_SCALE, POINTS, POINT_BOX, REDRAW, WIDTH }
enum EDIT_MODE { STROKES, POINTS, REDRAW, WIDTH }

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
var layer : base_layer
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
## Points mode: the selected points (Stroke -> PackedInt32Array, in order).
var selected_points : Dictionary = {}
## While points are dragged: how much each point follows (Stroke -> PackedFloat32Array, 0..1).
var _grab : Dictionary = {}
## The point pressed on ([Stroke, index]), before the drag shows whether it's a click.
var _pressed_point : Array = []
## Redraw mode: the stroke being redrawn and the path drawn so far (canvas).
var _redraw_target : Stroke
var _redraw_path := PackedVector2Array()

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

## Strokes: select, move, turn and scale whole strokes. Points: reshape the selected strokes.
## Redraw: draw over a part of a stroke to replace it. Width: drag up / down on a stroke to thicken / thin it there.
var edit_mode : int = EDIT_MODE.STROKES:
	set(value):
		if value == edit_mode:
			return
		if _drag != DRAG.NONE:
			cancel_tool()
		edit_mode = value
		selected_points.clear()
		changed.emit()
## Points mode: how far along a stroke (canvas pixels) a drag still pulls the points around the
## grabbed ones, fading out. 0: only the grabbed or selected points move.
var falloff := 40.0
## Points mode: how strongly Smooth evens out the points (rounds of averaging with neighbors).
var smooth_strength := 8
var smooth_function : Callable = smooth_selection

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
	groups.append("Edit")
	properties["edit_mode,Strokes,Points,Redraw,Width"] = "Edit"
	if edit_mode in [EDIT_MODE.POINTS, EDIT_MODE.WIDTH]:
		properties["falloff:minvalue:0.0:maxvalue:1000.0:step:1.0"] = "Edit"
	if edit_mode == EDIT_MODE.POINTS:
		properties["smooth_strength:minvalue:1:maxvalue:100:step:1"] = "Edit"
		if !selected.is_empty():
			properties["smooth_function"] = "Edit"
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
		"edit_mode": "Strokes: select and transform whole strokes; Points: reshape the selected strokes by their points; Redraw: draw over a part of a stroke to replace it; Width: drag up / down on a stroke to thicken / thin it there (N again: the next mode)",
		"falloff": "Points and Width modes: how far along a stroke (canvas pixels) a drag still reaches, fading out; 0 changes only the grabbed or selected points",
		"smooth_strength": "Points mode: rounds of averaging each point with its neighbors when smoothing",
	}

## While strokes are selected, G / R / S and Delete are this tool's (not the layer tools' or the
## Layers panel's).
func owns_edit_keys() -> bool:
	return !selected.is_empty() and ToolsManager.current_tool == self

## N while this tool is already current: the next mode (Strokes, Points, Redraw, Width).
func shortcut_repeated() -> void:
	edit_mode = (edit_mode + 1) % EDIT_MODE.size()

# -----------------------------------------------------------------------
#                                  Input
# -----------------------------------------------------------------------

func update_every_frame():
	# The selection belongs to the active layer: it goes when another layer is active, and
	# strokes that left the layer (undo) leave the selection
	var active = ToolsManager.current_project.layers_container.get_active_layer() if ToolsManager.current_project else null
	var editable : base_layer = active if active and active.has_strokes() else null
	if editable != layer:
		if _drag != DRAG.NONE:
			cancel_tool()
		layer = editable
		_set_selection([])
	elif layer and selected.any(func(stroke): return !layer.strokes.has(stroke)):
		_set_selection(selected.filter(func(stroke): return layer.strokes.has(stroke)))
	if !selected_points.is_empty() and _drag == DRAG.NONE:
		_prune_points()

func shortcut_pressed():
	if ToolsManager.current_tool != self:
		if _drag != DRAG.NONE:
			cancel_tool()
		return
	if layer == null: # No Vector Brush layer active: a click on a stroke of one picks it
		if ToolsManager.canvas_press_started():
			_press(ToolsManager.press_position())
		else:
			_update_hover(ToolsManager.current_mouse_position)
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
			if !selected_points.is_empty(): # Points first, then the strokes
				selected_points.clear()
			else:
				_set_selection([])
			return
	if ToolsManager.canvas_press_started():
		_press(ToolsManager.press_position())
		return
	_update_hover(ToolsManager.current_mouse_position)


## Right clicks cancel a drag.
func uses_right_click() -> bool:
	return tool_active or _drag != DRAG.NONE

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
	_activate_layer_under(pos)
	if layer == null:
		return
	if edit_mode == EDIT_MODE.POINTS:
		_press_points(pos)
		return
	if edit_mode == EDIT_MODE.REDRAW:
		_press_redraw(pos)
		return
	if edit_mode == EDIT_MODE.WIDTH:
		_press_width(pos)
		return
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
		DRAG.WIDTH:
			if dragged:
				_apply_width(pos)
		DRAG.REDRAW:
			if _redraw_path.is_empty() or pos.distance_to(_redraw_path[-1]) >= view_scale:
				_redraw_path.append(pos)
		DRAG.POINTS:
			if dragged:
				_apply(Transform2D(0.0, pos - _drag_start))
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
		DRAG.WIDTH:
			if dragged:
				_record("Change Width", _before)
		DRAG.REDRAW:
			_redraw_path.append(pos)
			redraw(_redraw_target, _redraw_path, _end_reach(_redraw_target))
			_redraw_target = null
			_redraw_path = PackedVector2Array()
		DRAG.POINTS:
			if dragged:
				_record("Edit Points", _before)
			elif !_pressed_point.is_empty(): # A click on one of several selected points: only that one
				selected_points = {_pressed_point[0]: PackedInt32Array([_pressed_point[1]])}
		DRAG.POINT_BOX:
			_end_point_box(pos, dragged)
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
	_pressed_point = []
	_grab.clear()
	_before.clear()

# -----------------------------------------------------------------------
#               G / R / S: transforming with the pointer, as with layers
# -----------------------------------------------------------------------

func _begin_key_transform(kind : DRAG) -> void:
	_drag_start = ToolsManager.current_mouse_position
	_axis_lock = Vector2.ONE
	if edit_mode == EDIT_MODE.POINTS:
		if selected_points.is_empty():
			return # (Whole strokes move in Strokes mode)
		_begin_points_drag(kind, selection_weights())
		return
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
		_record("Edit Points" if !_grab.is_empty() else names[_drag], _before)
	_drag = DRAG.NONE
	_before.clear()
	_grab.clear()
	super.confirm_tool()

## Puts the strokes back as they were before the drag.
func cancel_tool():
	for stroke in _before:
		stroke.set_edit_state(_before[stroke])
	_drag = DRAG.NONE
	_before.clear()
	_grab.clear()
	_pressed_stroke = null
	_pressed_point = []
	_redraw_target = null
	_redraw_path = PackedVector2Array()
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
	if !_grab.is_empty():
		_apply_to_points(transform)
		return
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
	for stroke in selected_points.keys():
		if !selected.has(stroke):
			selected_points.erase(stroke)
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

## The top stroke under a canvas position (null for none), on the active layer (or [param on]).
func stroke_at(pos : Vector2, on : base_layer = null) -> Stroke:
	var target := on if on else layer
	if target == null:
		return null
	var tolerance := _pick_tolerance()
	for i in range(target.strokes.size() - 1, -1, -1):
		var stroke : Stroke = target.strokes[i]
		if is_pickable(stroke) and _hits(stroke, pos, tolerance):
			return stroke
	return null

func _hits(stroke : Stroke, pos : Vector2, tolerance : float) -> bool:
	if stroke.type == Stroke.TYPE.SHAPE: # Inside, or on its outline
		if Geometry2D.is_point_in_polygon(pos, stroke.points):
			return true
		var outline := _closed(stroke.points)
		for i in outline.size() - 1:
			if pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, outline[i], outline[i + 1])) <= tolerance:
				return true
		return false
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
			var touched := _polyline_touches(_closed(stroke.points), box) or Geometry2D.is_point_in_polygon(box.get_center(), stroke.points) \
					if stroke.type == Stroke.TYPE.SHAPE else _polyline_touches(stroke.points, box)
			if stroke.type == Stroke.TYPE.FILL or stroke.points.size() == 1 or touched:
				result.append(stroke)
	return result

## A shape's corners with the first again at the end: its outline as a polyline.
static func _closed(points : PackedVector2Array) -> PackedVector2Array:
	var outline := points.duplicate()
	if !points.is_empty():
		outline.append(points[0])
	return outline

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
	if stroke.type == Stroke.TYPE.SHAPE: # (Its border is inside)
		return bounds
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
	if selected.is_empty() or edit_mode != EDIT_MODE.STROKES:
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
	if over == null and _handle_at(pos) == DRAG.NONE:
		var found := _other_layer_stroke_at(pos)
		over = found[1] if !found.is_empty() else null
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
	if edit_mode == EDIT_MODE.POINTS and !selected_points.is_empty():
		delete_points()
		return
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
	layer.refresh_strokes() # The copies' lines are made on the next draw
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
	if ToolsManager.current_tool != self:
		return
	var line := 1.5 * view_scale
	if layer == null: # Only the hovered stroke of a layer that isn't active yet
		if _hover:
			_draw_stroke_outline(image_view, _hover, Color(SELECTION_COLOR, 0.6), line)
		return
	if _hover and !selected.has(_hover) and _drag == DRAG.NONE:
		_draw_stroke_outline(image_view, _hover, Color(SELECTION_COLOR, 0.6), line)
	for stroke in selected:
		_draw_stroke_outline(image_view, stroke, SELECTION_COLOR, line)
	if _drag in [DRAG.BOX, DRAG.POINT_BOX]:
		var box := Rect2(_drag_start, Vector2.ZERO).expand(ToolsManager.current_mouse_position)
		image_view.draw_rect(box, Color(SELECTION_COLOR, 0.12))
		image_view.draw_rect(box, SELECTION_COLOR, false, line)
	if edit_mode == EDIT_MODE.POINTS:
		_draw_points(image_view, line)
		return
	if edit_mode == EDIT_MODE.REDRAW:
		_draw_redraw(image_view, line)
		return
	if edit_mode == EDIT_MODE.WIDTH:
		_draw_points(image_view, line, false)
		return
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
	var line := _closed(stroke.points) if stroke.type == Stroke.TYPE.SHAPE else stroke.points
	image_view.draw_polyline(line, Color(0, 0, 0, 0.5), width * 3.0)
	image_view.draw_polyline(line, color, width)

# -----------------------------------------------------------------------
#                    Points mode: reshaping the selected strokes
# -----------------------------------------------------------------------

## Whether a stroke has points to edit (a fill is one position and a mask).
static func has_editable_points(stroke : Stroke) -> bool:
	return stroke.type != Stroke.TYPE.FILL and !stroke.points.is_empty()

func _press_points(pos : Vector2) -> void:
	_press_additive = Input.is_key_pressed(KEY_SHIFT)
	if Input.is_key_pressed(KEY_CTRL): # Ctrl+click on a stroke: a new point there (brush strokes
		# have points every few pixels, so a click on the line is always near one)
		var target := _selected_stroke_at(pos)
		if target:
			insert_point(target, pos)
			return
	var point := point_at(pos)
	if !point.is_empty():
		var stroke : Stroke = point[0]
		var indices : PackedInt32Array = selected_points.get(stroke, PackedInt32Array())
		if _press_additive: # Shift+click: that point in or out of the selection, no drag
			_toggle_point(stroke, point[1])
			return
		if !indices.has(point[1]):
			selected_points = {stroke: PackedInt32Array([point[1]])}
		_pressed_point = point
		_begin_points_drag(DRAG.POINTS, selection_weights())
		return
	var on_line := _selected_stroke_at(pos)
	if on_line:
		_begin_points_drag(DRAG.POINTS, {on_line: _grab_weights(on_line, pos)})
		return
	var other := stroke_at(pos)
	if other: # Another stroke: it becomes the one being edited (Shift: one more)
		var new_selection : Array = selected.duplicate() if _press_additive else []
		if !new_selection.has(other):
			new_selection.append(other)
		_set_selection(new_selection)
		return
	_begin_drag(DRAG.POINT_BOX)

func _end_point_box(pos : Vector2, dragged : bool) -> void:
	if !dragged: # A click on empty space: the points go, then (a second click) the strokes
		if _press_additive:
			return
		if !selected_points.is_empty():
			selected_points.clear()
		else:
			_set_selection([])
		return
	var box := Rect2(_drag_start, Vector2.ZERO).expand(pos)
	var result : Dictionary = selected_points.duplicate() if _press_additive else {}
	for stroke in selected:
		if !has_editable_points(stroke):
			continue
		var indices : PackedInt32Array = result.get(stroke, PackedInt32Array())
		for i in stroke.points.size():
			if box.has_point(stroke.points[i]) and !indices.has(i):
				indices.append(i)
		if !indices.is_empty():
			indices.sort()
			result[stroke] = indices
	selected_points = result

func _toggle_point(stroke : Stroke, index : int) -> void:
	var indices : PackedInt32Array = selected_points.get(stroke, PackedInt32Array()).duplicate()
	if indices.has(index):
		indices.remove_at(indices.find(index))
	else:
		indices.append(index)
		indices.sort()
	if indices.is_empty():
		selected_points.erase(stroke)
	else:
		selected_points[stroke] = indices

## Selected points that no longer exist (after an undo) leave the selection.
func _prune_points() -> void:
	for stroke in selected_points.keys():
		var count := (stroke as Stroke).points.size()
		var kept := PackedInt32Array()
		for i in selected_points[stroke]:
			if i < count:
				kept.append(i)
		if kept.is_empty() or !selected.has(stroke):
			selected_points.erase(stroke)
		else:
			selected_points[stroke] = kept

## Selects points by index on a stroke (commands); the stroke joins the selection.
func select_points(stroke : Stroke, indices : PackedInt32Array, add := false) -> void:
	edit_mode = EDIT_MODE.POINTS
	if !selected.has(stroke):
		var new_selection : Array = selected.duplicate() if add else []
		new_selection.append(stroke)
		_set_selection(new_selection)
	if !add:
		selected_points.clear()
	var result : PackedInt32Array = selected_points.get(stroke, PackedInt32Array()).duplicate()
	for i in indices:
		if i >= 0 and i < stroke.points.size() and !result.has(i):
			result.append(i)
	result.sort()
	if result.is_empty():
		selected_points.erase(stroke)
	else:
		selected_points[stroke] = result

## The point of a selected stroke under a canvas position: [Stroke, index] ([] for none).
func point_at(pos : Vector2) -> Array:
	var reach := _handle_radius()
	var best : Array = []
	var best_distance := INF
	for stroke in selected:
		if !has_editable_points(stroke):
			continue
		for i in stroke.points.size():
			var distance := pos.distance_to(stroke.points[i])
			if distance <= reach and distance < best_distance:
				best_distance = distance
				best = [stroke, i]
	return best

## The top selected stroke whose line is under a canvas position.
func _selected_stroke_at(pos : Vector2) -> Stroke:
	var tolerance := _pick_tolerance()
	for i in range(selected.size() - 1, -1, -1):
		if has_editable_points(selected[i]) and _hits(selected[i], pos, tolerance):
			return selected[i]
	return null

## Where a stroke's line is closest to a canvas position: {segment, t, point}.
## (segment -1: a single point.)
static func closest_on_stroke(stroke : Stroke, pos : Vector2) -> Dictionary:
	var points := stroke.points
	if stroke.type == Stroke.TYPE.SHAPE:
		points = _closed(points) # (The last segment closes it: a point inserted there goes at the end)
	if points.size() < 2:
		return {"segment": -1, "t": 0.0, "point": points[0] if !points.is_empty() else pos}
	var best := {"segment": 0, "t": 0.0, "point": points[0]}
	var best_distance := INF
	for i in points.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(pos, points[i], points[i + 1])
		var distance := pos.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			var length := points[i].distance_to(points[i + 1])
			best = {"segment": i, "t": points[i].distance_to(closest) / length if length > 0.0 else 0.0, "point": closest}
	return best

## How far along the stroke each point is (canvas pixels from the first).
static func arc_lengths(points : PackedVector2Array) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(points.size())
	var total := 0.0
	for i in points.size():
		if i > 0:
			total += points[i - 1].distance_to(points[i])
		result[i] = total
	return result

## How much a point this far (along the stroke) from a grabbed one follows it: 1 at the grabbed
## point, easing out to 0 at the falloff distance.
func falloff_weight(distance : float) -> float:
	if falloff <= 0.0:
		return 1.0 if distance <= 0.0001 else 0.0
	if distance >= falloff:
		return 0.0
	var x := distance / falloff
	return (1.0 - x * x) * (1.0 - x * x)

## Each point's weight from the grabbed places [param centers] (positions along the stroke, in order).
func _weights_around(arc : PackedFloat32Array, centers : PackedFloat32Array) -> PackedFloat32Array:
	var weights := PackedFloat32Array()
	weights.resize(arc.size())
	var j := 0
	for i in arc.size():
		while j + 1 < centers.size() and centers[j + 1] <= arc[i]:
			j += 1
		var distance := absf(arc[i] - centers[j])
		if j + 1 < centers.size():
			distance = minf(distance, absf(centers[j + 1] - arc[i]))
		weights[i] = falloff_weight(distance)
	return weights

## Weights for grabbing a stroke's line at a canvas position (the nearest point with no falloff).
func _grab_weights(stroke : Stroke, pos : Vector2) -> PackedFloat32Array:
	if stroke.type == Stroke.TYPE.SHAPE: # Grabbing a side moves its two corners
		var side := closest_on_stroke(stroke, pos)
		var weights := PackedFloat32Array()
		weights.resize(stroke.points.size())
		if side.segment >= 0:
			weights[side.segment] = 1.0
			weights[(side.segment + 1) % stroke.points.size()] = 1.0
		return weights
	var arc := arc_lengths(stroke.points)
	var hit := closest_on_stroke(stroke, pos)
	var at := 0.0
	if hit.segment >= 0:
		at = lerpf(arc[hit.segment], arc[hit.segment + 1], hit.t)
		if falloff <= 0.0: # Only one point moves: the nearer end of the segment
			at = arc[hit.segment] if hit.t < 0.5 else arc[hit.segment + 1]
	return _weights_around(arc, PackedFloat32Array([at]))

## Weights from the selected points: 1 on them, fading out along their strokes (Stroke -> weights).
func selection_weights() -> Dictionary:
	var result := {}
	for stroke in selected_points:
		var arc := arc_lengths(stroke.points)
		var centers := PackedFloat32Array()
		for i in selected_points[stroke]:
			centers.append(arc[i])
		result[stroke] = _weights_around(arc, centers)
	return result

func _begin_points_drag(kind : DRAG, grab : Dictionary) -> void:
	_begin_drag(kind)
	_grab = grab
	for stroke in _before.keys():
		if !_grab.has(stroke):
			_before.erase(stroke)
	# Turning and scaling go around the fully grabbed points
	var total := Vector2.ZERO
	var count := 0
	for stroke in _grab:
		var weights : PackedFloat32Array = _grab[stroke]
		for i in weights.size():
			if weights[i] >= 0.999:
				total += stroke.points[i]
				count += 1
	if count > 0:
		_pivot = total / count

## Moves the grabbed points by [param transform], each as much as its weight.
func _apply_to_points(transform : Transform2D) -> void:
	for stroke in _grab:
		var state : Dictionary = _before[stroke].duplicate()
		var points : PackedVector2Array = (state.points as PackedVector2Array).duplicate()
		var weights : PackedFloat32Array = _grab[stroke]
		for i in mini(points.size(), weights.size()):
			if weights[i] > 0.0:
				points[i] = points[i].lerp(transform * points[i], weights[i])
		state.points = points
		stroke.set_edit_state(state)

## Moves, turns and scales the selected points (with the falloff) as one undo step (commands).
func transform_points(transform_around_pivot : Callable) -> void:
	if selected_points.is_empty():
		return
	_begin_points_drag(DRAG.KEY_MOVE, selection_weights())
	_apply_to_points(transform_around_pivot.call(_pivot))
	_record("Edit Points", _before)
	_drag = DRAG.NONE
	_grab.clear()
	_before.clear()
	tool_active = false

## Ctrl+click on a selected stroke: a new point on its line there, which becomes the selected
## point. Returns its index (-1: none, a stroke of one point has no line).
func insert_point(stroke : Stroke, pos : Vector2) -> int:
	var hit := closest_on_stroke(stroke, pos)
	if hit.segment < 0:
		return -1
	var before := {stroke: stroke.get_edit_state()}
	var state : Dictionary = stroke.get_edit_state()
	var index : int = hit.segment + 1
	var points : PackedVector2Array = state.points
	points.insert(index, hit.point)
	var per_point := stroke.type != Stroke.TYPE.SHAPE # (A shape's colors are its fill and border)
	var pressure : PackedFloat32Array = state.size_pressure
	if per_point and pressure.size() > index:
		pressure.insert(index, lerpf(pressure[index - 1], pressure[index], hit.t))
	var colors : PackedColorArray = state.color
	if per_point and colors.size() > index:
		colors.insert(index, colors[index - 1].lerp(colors[index], hit.t))
	stroke.set_edit_state(state)
	_record("Add Point", before)
	selected_points = {stroke: PackedInt32Array([index])}
	return index

## A stroke's edit state without the points at [param drop] (their pressure and color go too).
static func without_points(state : Dictionary, drop : PackedInt32Array) -> Dictionary:
	var result := state.duplicate()
	var gone := {}
	for i in drop:
		gone[i] = true
	var points := PackedVector2Array()
	var pressure := PackedFloat32Array()
	var colors := PackedColorArray()
	var old_pressure : PackedFloat32Array = state.size_pressure
	var old_colors : PackedColorArray = state.color
	for i in (state.points as PackedVector2Array).size():
		if gone.has(i):
			continue
		points.append(state.points[i])
		if i < old_pressure.size():
			pressure.append(old_pressure[i])
		if i < old_colors.size():
			colors.append(old_colors[i])
	result.points = points
	result.size_pressure = pressure
	if old_colors.size() != (state.points as PackedVector2Array).size(): # Not one per point (a shape's fill and border)
		colors = old_colors
	result.color = colors
	return result

## Delete in Points mode: removes the selected points, one undo step. A stroke left with too few
## points (fewer than two of a line) is deleted.
func delete_points() -> void:
	if layer == null or selected_points.is_empty():
		return
	var before := {}
	var removed : Array = []
	for stroke in selected_points:
		var left : int = stroke.points.size() - (selected_points[stroke] as PackedInt32Array).size()
		if left < 1 or (left < 2 and stroke.points.size() >= 2) or (left < 3 and stroke.type == Stroke.TYPE.SHAPE):
			removed.append(stroke)
		else:
			before[stroke] = stroke.get_edit_state()
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action("Delete Points")
	for stroke in before:
		var after := without_points(before[stroke], selected_points[stroke])
		stroke.set_edit_state(after)
		history.add_do_method(stroke.set_edit_state.bind(after))
		history.add_undo_method(stroke.set_edit_state.bind(before[stroke]))
	if !removed.is_empty():
		var kept := _typed(layer.strokes.filter(func(stroke): return !removed.has(stroke)))
		history.add_do_property(layer, "strokes", kept)
		history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
		layer.strokes = kept
	history.commit_action(false) # Already done
	selected_points.clear()
	if !removed.is_empty():
		_set_selection(selected.filter(func(stroke): return !removed.has(stroke)))
	ProjectsManager.send_changed_signal()

## Smooth (the button): evens out the selected points, fading out over the falloff, or whole
## selected strokes when no point is selected. The ends stay. One undo step.
func smooth_selection(rounds := -1) -> void:
	if rounds < 0:
		rounds = smooth_strength
	var weights := selection_weights()
	if weights.is_empty():
		for stroke in selected:
			if has_editable_points(stroke):
				var all := PackedFloat32Array()
				all.resize(stroke.points.size())
				all.fill(1.0)
				weights[stroke] = all
	if weights.is_empty():
		return
	var before := {}
	for stroke in weights:
		before[stroke] = stroke.get_edit_state()
		var state : Dictionary = stroke.get_edit_state()
		state.points = smoothed(state.points, weights[stroke], rounds)
		stroke.set_edit_state(state)
	_record("Smooth Strokes", before)

## Points averaged with their neighbors [param rounds] times, each as much as its weight (ends stay).
static func smoothed(points : PackedVector2Array, weights : PackedFloat32Array, rounds : int) -> PackedVector2Array:
	var result := points.duplicate()
	for _pass in rounds:
		var previous := result.duplicate()
		for i in range(1, result.size() - 1):
			var w := weights[i] if i < weights.size() else 0.0
			if w > 0.0:
				result[i] = previous[i].lerp((previous[i - 1] + previous[i + 1]) * 0.5, 0.5 * w)
	return result

## The selected strokes' points: squares, the selected ones filled, the ones a drag pulls tinted by
## how much they follow, and the falloff around the pointer over a stroke.
func _draw_points(image_view : CanvasItem, line : float, squares := true) -> void:
	var weights : Dictionary = _grab if !_grab.is_empty() else selection_weights()
	var dot := 2.5 * view_scale
	var spacing := 6.0 * view_scale # Dense brush points: not every one gets a square
	for stroke in selected:
		if !has_editable_points(stroke):
			continue
		var stroke_weights : PackedFloat32Array = weights.get(stroke, PackedFloat32Array())
		var chosen : PackedInt32Array = selected_points.get(stroke, PackedInt32Array())
		var last_drawn := Vector2.INF
		for i in stroke.points.size():
			var point := stroke.points[i]
			var weight := stroke_weights[i] if i < stroke_weights.size() else 0.0
			if chosen.has(i):
				image_view.draw_rect(Rect2(point - Vector2.ONE * dot * 1.6, Vector2.ONE * dot * 3.2), Color(0, 0, 0, 0.7))
				image_view.draw_rect(Rect2(point - Vector2.ONE * dot * 1.2, Vector2.ONE * dot * 2.4), SELECTION_COLOR)
				last_drawn = point
			elif weight > 0.01:
				image_view.draw_circle(point, dot, Color(1.0, 0.6, 0.15, 0.25 + 0.75 * weight))
			elif squares and (i == 0 or i == stroke.points.size() - 1 or point.distance_to(last_drawn) >= spacing):
				image_view.draw_rect(Rect2(point - Vector2.ONE * dot, Vector2.ONE * dot * 2.0), Color(0, 0, 0, 0.6))
				image_view.draw_rect(Rect2(point - Vector2.ONE * (dot - line * 0.5), Vector2.ONE * (dot - line * 0.5) * 2.0), Color.WHITE)
				last_drawn = point
	if _drag == DRAG.NONE and falloff > 0.0 and _hover and (selected.has(_hover) or !squares):
		image_view.draw_arc(ToolsManager.current_mouse_position, falloff, 0.0, TAU, 48, Color(1.0, 0.6, 0.15, 0.6), line)

# -----------------------------------------------------------------------
#                 Redraw mode: drawing over a part of a stroke
# -----------------------------------------------------------------------

func _press_redraw(pos : Vector2) -> void:
	# A selected stroke under the press first (it may lie under another), else the top one
	var target := _selected_stroke_at(pos)
	if target == null:
		target = stroke_at(pos)
	if target == null or !has_editable_points(target) or target.points.size() < 2 or target.type == Stroke.TYPE.SHAPE:
		return
	if !selected.has(target):
		_set_selection([target])
	_redraw_target = target
	_redraw_path = PackedVector2Array([pos])
	_begin_drag(DRAG.REDRAW)

## How near the stroke (canvas pixels) the drawing must end to come back onto it.
func _end_reach(stroke : Stroke) -> float:
	return maxf(stroke.size * 0.5, 0.0) + _pick_tolerance() * 2.0

## Where a stroke's line is nearest a position, as a place along it: segment + t (e.g. 3.25).
static func _place_on(stroke : Stroke, pos : Vector2) -> float:
	var hit := closest_on_stroke(stroke, pos)
	return float(hit.segment) + hit.t

## A value of a per-point array at a place along the stroke (segment + t), between its points.
static func _value_at(values : Array, place : float):
	var i := clampi(int(floor(place)), 0, values.size() - 1)
	var j := mini(i + 1, values.size() - 1)
	var t : float = place - floor(place)
	return values[i].lerp(values[j], t) if values[i] is Color else lerpf(values[i], values[j], t)

## Redraws a part of [param stroke] with [param path] (canvas points, starting on the stroke), one
## undo step. Returns false when the path doesn't start on the stroke.
func redraw(stroke : Stroke, path : PackedVector2Array, end_reach : float) -> bool:
	if stroke == null or path.size() < 2:
		return false
	var before := stroke.get_edit_state()
	var after := redrawn_state(stroke, before, path, end_reach)
	if after.is_empty():
		return false
	stroke.set_edit_state(after)
	_record("Redraw Stroke", {stroke: before})
	return true

## A stroke's edit state with a part replaced by [param path]: between where the path starts and
## where it comes back within [param end_reach] of the line, or (ending away from it) from where it
## starts to the end it heads for. Width and color run from one side of the cut to the other.
## {} when the path is too short or the stroke has no line.
static func redrawn_state(stroke : Stroke, state : Dictionary, path : PackedVector2Array, end_reach : float) -> Dictionary:
	var points : PackedVector2Array = state.points
	if points.size() < 2 or path.size() < 2:
		return {}
	var drawn := _resampled(path, clampf(_average_spacing(points), 1.0, 8.0))
	var from := _place_on(stroke, drawn[0])
	var to := -1.0 # (-1: the path ends away from the stroke)
	var end_hit := closest_on_stroke(stroke, drawn[-1])
	if drawn[-1].distance_to(end_hit.point) <= end_reach:
		to = float(end_hit.segment) + end_hit.t
	if to < 0.0:
		# Ending away: the part from the start to the end of the stroke the drawing heads for
		var segment := clampi(int(floor(from)), 0, points.size() - 2)
		var heading := points[segment + 1] - points[segment]
		to = float(points.size() - 1) if heading.dot(drawn[-1] - drawn[0]) >= 0.0 else 0.0
	if absf(to - from) < 0.001 and drawn.size() < 3:
		return {}
	if to < from: # Drawn against the stroke's direction
		drawn.reverse()
		var swap := from
		from = to
		to = swap
	var pressure : Array = Array(state.size_pressure)
	var colors : Array = Array(state.color)
	var has_pressure := pressure.size() == points.size()
	var has_colors := colors.size() == points.size()
	var result_points := PackedVector2Array()
	var result_pressure := PackedFloat32Array()
	var result_colors := PackedColorArray()
	var keep_until := int(floor(from)) # Points up to this one stay (the cut starts after them)...
	var keep_from := int(ceil(to)) # ...and from this one on
	if from <= 0.0:
		keep_until = -1 # The drawing replaces the start
	if to >= float(points.size() - 1):
		keep_from = points.size() # ...or the end
	for i in keep_until + 1:
		result_points.append(points[i])
		if has_pressure: result_pressure.append(pressure[i])
		if has_colors: result_colors.append(colors[i])
	var pressure_from : float = _value_at(pressure, from) if has_pressure else 1.0
	var pressure_to : float = _value_at(pressure, to) if has_pressure else 1.0
	var color_from : Color = _value_at(colors, from) if has_colors else Color.WHITE
	var color_to : Color = _value_at(colors, to) if has_colors else Color.WHITE
	for i in drawn.size():
		var t := float(i) / float(drawn.size() - 1)
		result_points.append(drawn[i])
		if has_pressure: result_pressure.append(lerpf(pressure_from, pressure_to, t))
		if has_colors: result_colors.append(color_from.lerp(color_to, t))
	for i in range(keep_from, points.size()):
		result_points.append(points[i])
		if has_pressure: result_pressure.append(pressure[i])
		if has_colors: result_colors.append(colors[i])
	var result := state.duplicate()
	result.points = result_points
	if has_pressure: result.size_pressure = result_pressure
	if has_colors: result.color = result_colors
	return result

static func _average_spacing(points : PackedVector2Array) -> float:
	if points.size() < 2:
		return 1.0
	var arc := arc_lengths(points)
	return arc[-1] / float(points.size() - 1)

## The path with points every [param spacing] canvas pixels along it (its ends kept).
static func _resampled(path : PackedVector2Array, spacing : float) -> PackedVector2Array:
	var result := PackedVector2Array([path[0]])
	var carried := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var length := a.distance_to(b)
		var at := spacing - carried
		while at <= length:
			result.append(a.lerp(b, at / length))
			at += spacing
		carried = length - (at - spacing)
	if result[-1].distance_to(path[-1]) > spacing * 0.25:
		result.append(path[-1])
	else:
		result[-1] = path[-1]
	return result

## While drawing: the path, and what the stroke becomes.
func _draw_redraw(image_view : CanvasItem, line : float) -> void:
	if _drag != DRAG.REDRAW or _redraw_target == null or _redraw_path.size() < 2:
		return
	var preview := redrawn_state(_redraw_target, _redraw_target.get_edit_state(), _redraw_path, _end_reach(_redraw_target))
	if !preview.is_empty():
		image_view.draw_polyline(preview.points, Color(0, 0, 0, 0.5), line * 3.0)
		image_view.draw_polyline(preview.points, SELECTION_COLOR, line) # What it becomes
	image_view.draw_polyline(_redraw_path, Color.WHITE, line)
	var end_hit := closest_on_stroke(_redraw_target, _redraw_path[-1])
	if _redraw_path[-1].distance_to(end_hit.point) <= _end_reach(_redraw_target):
		image_view.draw_circle(end_hit.point, _handle_radius() * 0.6, SELECTION_COLOR) # Lands back here

# -----------------------------------------------------------------------
#              Width mode: thicker / thinner along a stroke
# -----------------------------------------------------------------------

## Screen pixels of dragging that double (up) or halve (down) the width at the grabbed place.
const WIDTH_DRAG_DOUBLING := 80.0

func _press_width(pos : Vector2) -> void:
	var target := _selected_stroke_at(pos)
	if target == null:
		target = stroke_at(pos)
	if target == null or !has_editable_points(target) or target.type == Stroke.TYPE.SHAPE: # (A shape's border is even)
		return
	if !selected.has(target):
		_set_selection([target])
	_begin_points_drag(DRAG.WIDTH, {target: _grab_weights(target, pos)})

func _apply_width(pos : Vector2) -> void:
	var factor := pow(2.0, -(pos.y - _drag_start.y) / view_scale / WIDTH_DRAG_DOUBLING)
	for stroke in _grab:
		stroke.set_edit_state(widened_state(_before[stroke], _grab[stroke], factor))

## A stroke's edit state with its width times [param factor] at each point, as much as the point's
## weight. The pressure along the stroke can't go over 1: when it would, the stroke's size grows and
## every point's pressure shrinks to match, so the rest of the stroke keeps its width.
static func widened_state(state : Dictionary, weights : PackedFloat32Array, factor : float) -> Dictionary:
	var result := state.duplicate()
	var count := (state.points as PackedVector2Array).size()
	var pressure : PackedFloat32Array = (state.size_pressure as PackedFloat32Array).duplicate()
	var old_size := pressure.size()
	pressure.resize(count)
	for i in range(old_size, count):
		pressure[i] = 1.0 # (Strokes without pressure: full width everywhere)
	var most := 0.0
	for i in count:
		var weight := weights[i] if i < weights.size() else 0.0
		pressure[i] = maxf(pressure[i] * lerpf(1.0, factor, weight), 0.0)
		most = maxf(most, pressure[i])
	var size : float = state.size
	if most > 1.0:
		for i in count:
			pressure[i] /= most
		size *= most
	result.size_pressure = pressure
	result.size = size
	return result

## Thickens (factor > 1) or thins a stroke around the place nearest a canvas position, fading out
## over the falloff, as one undo step (commands).
func change_width(stroke : Stroke, pos : Vector2, factor : float) -> void:
	var before := {stroke: stroke.get_edit_state()}
	stroke.set_edit_state(widened_state(before[stroke], _grab_weights(stroke, pos), factor))
	_record("Change Width", before)

# -----------------------------------------------------------------------
#          Strokes on other layers: picking one makes its layer active
# -----------------------------------------------------------------------

## The visible Vector Brush layers, the top one first.
func _paint_layers_top_first() -> Array:
	var found : Array = []
	if ToolsManager.current_project:
		_collect_paint_layers(ToolsManager.current_project.layers_container.layers, found)
	found.reverse()
	return found

## (In drawing order: a layer's children draw after it, on top.)
static func _collect_paint_layers(layers : Array, found : Array) -> void:
	for each in layers:
		if each.hidden:
			continue # (Its children are hidden with it)
		if each.has_strokes():
			found.append(each)
		_collect_paint_layers(each.children, found)

## The top stroke under a canvas position on a visible Vector Brush layer other than the active
## one: [layer, stroke], or [] for none.
func _other_layer_stroke_at(pos : Vector2) -> Array:
	for each in _paint_layers_top_first():
		if each == layer:
			continue
		var stroke := stroke_at(pos, each)
		if stroke:
			return [each, stroke]
	return []

## A press on nothing of the active layer (no handle, point or stroke) but on a stroke of another
## Vector Brush layer: that layer becomes the active one, so the press picks the stroke there.
func _activate_layer_under(pos : Vector2) -> void:
	if layer and (_handle_at(pos) != DRAG.NONE or stroke_at(pos) != null or !point_at(pos).is_empty()):
		return
	var found := _other_layer_stroke_at(pos)
	if found.is_empty():
		return
	var layers_container = ToolsManager.current_project.layers_container
	var none : Array[base_layer] = []
	layers_container.selected_layers = none
	layers_container.select_layer(found[0])
	layer = found[0] # (update_every_frame then keeps it)
	_set_selection([])
