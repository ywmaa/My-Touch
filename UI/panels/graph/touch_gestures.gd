class_name CanvasTouchGestures
extends Control

## Finger gestures on the canvas view:
## - two fingers: move, zoom and rotate the view (the canvas follows the fingers; rotating starts
##   once the fingers turned a little, and sticks to straight angles)
## - two-finger tap: undo; three-finger tap: redo
## - one finger held still: picks the color under it (shown above the finger, drag to pick
##   elsewhere, lifting it makes it the current color); a finger that moves first paints as usual
## - a quick pinch, in or out: fits the whole canvas in view and resets the rotation, animated
## Lays over the view without taking any input: it only watches the touches.
## The view follows the fingers' own positions, so the system's pan and zoom gestures are off
## (project setting input_devices/pointing/android/enable_pan_and_scale_gestures): on Android
## they replace the finger movement and couldn't rotate.

## Longest a tap can take, from the first finger down to the last one up.
const TAP_MSEC := 300
## How far (screen pixels) a finger may slide and still be a tap or a hold.
const SLOP := 24.0
## How long a finger stays still before it picks a color.
const HOLD_MSEC := 450
## A pinch that grows (or shrinks) this much within QUICK_PINCH_MSEC fits the canvas.
const QUICK_PINCH_RATIO := 1.5
const QUICK_PINCH_MSEC := 500
## The fingers turn this much (radians) before the view starts rotating, so pinches don't tilt it.
const ROTATE_START := deg_to_rad(12.0)
## Rotations this close to a straight angle (0, 90, 180, 270 degrees) stick to it.
const ROTATE_SNAP := deg_to_rad(5.0)
## How long the fit after a quick pinch takes.
const FIT_SECONDS := 0.3
## The picked color is shown this far above the finger, so the finger doesn't hide it.
const LOUPE_OFFSET := Vector2(0, -90)
const LOUPE_RADIUS := 34.0

var graph : MTGraph
## Fingers on the screen: index -> {start, position} (window coordinates).
var _touches : Dictionary = {}
var _started_msec : int = 0
var _most_fingers : int = 0
var _moved : bool = false
var _on_canvas : bool = false
var _pinch_start_distance : float = 0.0
var _pinch_start_msec : int = 0
## How far apart the two fingers got, at most and at least, compared to the start.
var _pinch_widest : float = 1.0
var _pinch_narrowest : float = 1.0
## How far the fingers turned since the second one landed, and whether the view rotates with them.
var _turned : float = 0.0
var _rotating : bool = false
## The view's rotation as the fingers want it, before sticking to straight angles.
var _free_rotation : float = 0.0
var _fit_tween : Tween
var _picking : bool = false
## Android turned the held finger into a right click (its long press): the pick follows the
## mouse until that button is released.
var _picking_with_mouse : bool = false
var _pick_image : Image
var _picked_color := Color.TRANSPARENT
var _pick_position := Vector2.ZERO # Window coordinates

func _init():
	mouse_filter = MOUSE_FILTER_IGNORE

func _input(event : InputEvent) -> void:
	if event is InputEventScreenTouch:
		_on_touch(event.index, event.position, event.pressed, Time.get_ticks_msec(), event.canceled)
	elif event is InputEventScreenDrag:
		_on_drag(event.index, event.position)
	elif _picking_with_mouse and event is InputEventMouseMotion:
		_pick_at(event.position)
	elif _picking_with_mouse and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled() # The long press's right click isn't one
		if !event.pressed:
			_picking_with_mouse = false
			_stop_picking(true)

func _on_touch(index : int, at : Vector2, pressed : bool, now : int, canceled := false) -> void:
	if pressed:
		if _touches.is_empty(): # A new gesture
			_started_msec = now
			_most_fingers = 0
			_moved = false
			_on_canvas = graph != null and graph.is_visible_in_tree() and graph.get_global_rect().has_point(at) \
					and !ToolsManager.is_over_canvas_overlay(at)
		_touches[index] = {"start": at, "position": at}
		_most_fingers = maxi(_most_fingers, _touches.size())
		if _touches.size() == 2:
			_pinch_start_distance = _finger_distance()
			_pinch_start_msec = now
			_pinch_widest = 1.0
			_pinch_narrowest = 1.0
			_turned = 0.0
			_rotating = false
			if graph and graph.camera:
				_free_rotation = graph.camera.rotation
			if _on_canvas and _fit_tween and _fit_tween.is_valid():
				_fit_tween.kill() # The fingers take the view back
		if _touches.size() > 1 and _picking: # A second finger: not a pick after all
			_picking_with_mouse = false
			_stop_picking(false)
	elif _touches.has(index):
		_touches.erase(index)
		if canceled and _touches.is_empty() and _on_canvas and _most_fingers == 1 and !_moved:
			# Android's long press: the finger is still down, as a right click from now on
			if !_picking:
				_start_picking(at)
			_picking_with_mouse = _picking
			if _picking:
				return
		if _touches.size() == 1 and _most_fingers == 2:
			_check_quick_pinch(now, at)
		if _touches.is_empty():
			_finish(now)

func _on_drag(index : int, at : Vector2) -> void:
	if !_touches.has(index):
		return
	var before : Array = _two_fingers()
	_touches[index].position = at
	if at.distance_to(_touches[index].start) > SLOP:
		_moved = true
	if _touches.size() == 2 and _pinch_start_distance > 0.0:
		var ratio := _finger_distance() / _pinch_start_distance
		_pinch_widest = maxf(_pinch_widest, ratio)
		_pinch_narrowest = minf(_pinch_narrowest, ratio)
		if _on_canvas:
			_move_view(before, _two_fingers())
	if _picking and index == _touches.keys()[0]:
		_pick_at(at)

func _process(_delta) -> void:
	if graph:
		position = Vector2.ZERO
		size = graph.size
	if _picking or !_on_canvas or _moved or _most_fingers != 1 or _touches.size() != 1:
		return
	if Time.get_ticks_msec() - _started_msec >= HOLD_MSEC:
		_start_picking(_touches.values()[0].position)

func _finger_distance() -> float:
	var points : Array = _touches.values()
	return points[0].position.distance_to(points[1].position) if points.size() >= 2 else 0.0

## The first two fingers' positions, or [] with fewer fingers.
func _two_fingers() -> Array:
	var points : Array = _touches.values()
	return [points[0].position, points[1].position] if points.size() >= 2 else []

## Moves, zooms and rotates the view so the canvas stays under the fingers, from where they were
## to where they are (window positions).
func _move_view(before : Array, after : Array) -> void:
	var camera : Camera2D = graph.camera if graph else null
	if camera == null or before.size() < 2 or after.size() < 2:
		return
	var from_line : Vector2 = before[1] - before[0]
	var to_line : Vector2 = after[1] - after[0]
	if from_line.length() < 1.0 or to_line.length() < 1.0:
		return
	var view_origin := graph.get_global_rect().position
	var from_middle : Vector2 = (before[0] + before[1]) * 0.5 - view_origin
	var to_middle : Vector2 = (after[0] + after[1]) * 0.5 - view_origin
	var turn := from_line.angle_to(to_line)
	_turned += turn
	if !_rotating and absf(_turned) >= ROTATE_START:
		_rotating = true
	# The canvas point under the fingers' middle goes where the middle is now
	camera.force_update_scroll()
	var held := camera.get_canvas_transform().affine_inverse() * from_middle
	var zoom := clampf(camera.zoom.x * to_line.length() / from_line.length(), camera.zoom_min.x, camera.zoom_max.x)
	camera.zoom = Vector2(zoom, zoom)
	if _rotating:
		_free_rotation = wrapf(_free_rotation - turn, -PI, PI) # The canvas turns with the fingers
		var straight := snappedf(_free_rotation, PI * 0.5)
		camera.rotation = straight if absf(_free_rotation - straight) <= ROTATE_SNAP else _free_rotation
	camera.force_update_scroll()
	camera.offset += held - camera.get_canvas_transform().affine_inverse() * to_middle
	camera.force_update_scroll()
	camera.zoom_changed()

## A finger of a pinch is lifted: was it quick, and did the fingers spread or close a lot?
func _check_quick_pinch(now : int, lifted_at : Vector2) -> void:
	if !_on_canvas or _pinch_start_distance <= 0.0 or now - _pinch_start_msec > QUICK_PINCH_MSEC:
		return
	var other : Vector2 = _touches.values()[0].position
	var ratio := lifted_at.distance_to(other) / _pinch_start_distance
	var widest := maxf(_pinch_widest, ratio)
	var narrowest := minf(_pinch_narrowest, ratio)
	if widest >= QUICK_PINCH_RATIO or narrowest <= 1.0 / QUICK_PINCH_RATIO:
		_most_fingers = 0 # Done, the gesture isn't a tap either
		fit_view()

func _finish(now : int) -> void:
	if _picking:
		_stop_picking(true)
		return
	if !_on_canvas or _moved or now - _started_msec > TAP_MSEC:
		return
	if _most_fingers == 2:
		ProjectsManager.undo()
	elif _most_fingers == 3:
		ProjectsManager.redo()

## Fits the whole canvas in the view, unrotated, animated from where the view is.
func fit_view() -> void:
	if !graph or !graph.camera:
		return
	var camera : Camera2D = graph.camera
	if _fit_tween and _fit_tween.is_valid():
		_fit_tween.kill()
	var from := [wrapf(camera.rotation, -PI, PI), camera.zoom, camera.offset]
	camera.rotation = 0.0
	graph.center_view() # Where the fit ends
	var to := [0.0, camera.zoom, camera.offset]
	_set_view(0.0, from, to)
	_fit_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fit_tween.tween_method(_set_view.bind(from, to), 0.0, 1.0, FIT_SECONDS)

func _set_view(weight : float, from : Array, to : Array) -> void:
	var camera : Camera2D = graph.camera
	camera.rotation = lerpf(from[0], to[0], weight)
	camera.zoom = from[1].lerp(to[1], weight)
	camera.offset = from[2].lerp(to[2], weight)
	camera.zoom_changed()

# -----------------------------------------------------------------------
#                        Hold to pick a color
# -----------------------------------------------------------------------

## The tool that gets the picked color: the current one if it has colors, else the last one that did.
func _color_tool() -> ToolBase:
	var tool := ToolsManager.current_tool
	if tool and "drawing_color1" in tool:
		return tool
	return ToolsManager.last_color_tool

func _start_picking(at : Vector2) -> void:
	if _color_tool() == null or ProjectsManager.current_project == null:
		return
	# The finger started the tool (a brush stroke waiting for movement): it's a pick instead
	for tool in [ToolsManager.current_tool, ToolsManager.shortcut_tool]:
		if tool and tool.tool_active:
			tool.cancel_tool()
	_picking = true
	_pick_image = mt_globals.main_window.app_render.get_texture().get_image() # Once: it doesn't change while picking
	_pick_at(at)

func _pick_at(at : Vector2) -> void:
	_pick_position = at
	var color := ToolsManager.sample_color(screen_to_canvas(at), false, _pick_image)
	if color.a > 0.0:
		_picked_color = Color(color, 1.0) # The tool's opacity setting handles transparency
	queue_redraw()

func _stop_picking(apply : bool) -> void:
	_picking = false
	_pick_image = null
	var tool := _color_tool()
	if apply and tool and _picked_color.a > 0.0:
		tool.set("drawing_color1", _picked_color)
		tool.changed.emit()
	_picked_color = Color.TRANSPARENT
	queue_redraw()

## Canvas pixel under a window position.
func screen_to_canvas(at : Vector2) -> Vector2:
	var preview : CanvasItem = graph.get_node("Viewport/TransparentChecker/Preview")
	var in_view := at - graph.get_global_rect().position
	return preview.get_global_transform_with_canvas().affine_inverse() * in_view

func _draw() -> void:
	if !_picking:
		return
	var center := _pick_position - get_global_rect().position + LOUPE_OFFSET
	var shown := _picked_color if _picked_color.a > 0.0 else Color(0, 0, 0, 0)
	draw_circle(center, LOUPE_RADIUS + 4.0, Color(0, 0, 0, 0.6))
	draw_circle(center, LOUPE_RADIUS, Color.WHITE)
	if shown.a > 0.0:
		draw_circle(center, LOUPE_RADIUS - 4.0, shown)
	draw_arc(_pick_position - get_global_rect().position, 10.0, 0.0, TAU, 32, Color.WHITE, 2.0) # Where it picks
