class_name CanvasTouchGestures
extends Control

## Finger gestures on the canvas view:
## - two-finger tap: undo; three-finger tap: redo
## - one finger held still: picks the color under it (shown above the finger, drag to pick
##   elsewhere, lifting it makes it the current color); a finger that moves first paints as usual
## - a quick pinch, in or out: fits the whole canvas in view and resets the rotation (slower
##   pinches zoom as usual, see Camera2D)
## Lays over the view without taking any input: it only watches the touches.

## Longest a tap can take, from the first finger down to the last one up.
const TAP_MSEC := 300
## How far (screen pixels) a finger may slide and still be a tap or a hold.
const SLOP := 24.0
## How long a finger stays still before it picks a color.
const HOLD_MSEC := 450
## A pinch that grows (or shrinks) this much within QUICK_PINCH_MSEC fits the canvas.
const QUICK_PINCH_RATIO := 1.5
const QUICK_PINCH_MSEC := 500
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
## The spread so far from the system's magnify events (Android sends those instead of finger
## drags while two fingers are down), and the last event, to skip the copies Android sends twice.
var _magnified : float = 1.0
var _last_magnify := []
var _picking : bool = false
var _pick_image : Image
var _picked_color := Color.TRANSPARENT
var _pick_position := Vector2.ZERO # Window coordinates

func _init():
	mouse_filter = MOUSE_FILTER_IGNORE

func _input(event : InputEvent) -> void:
	if event is InputEventScreenTouch:
		_on_touch(event.index, event.position, event.pressed, Time.get_ticks_msec())
	elif event is InputEventScreenDrag:
		_on_drag(event.index, event.position)
	elif event is InputEventMagnifyGesture:
		_on_magnify(event.factor, event.position)

func _on_touch(index : int, at : Vector2, pressed : bool, now : int) -> void:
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
			_magnified = 1.0
			_last_magnify = []
		if _touches.size() > 1 and _picking: # A second finger: not a pick after all
			_stop_picking(false)
	elif _touches.has(index):
		_touches.erase(index)
		if _touches.size() == 1 and _most_fingers == 2:
			_check_quick_pinch(now, at)
		if _touches.is_empty():
			_finish(now)

func _on_drag(index : int, at : Vector2) -> void:
	if !_touches.has(index):
		return
	_touches[index].position = at
	if at.distance_to(_touches[index].start) > SLOP:
		_moved = true
	if _touches.size() == 2 and _pinch_start_distance > 0.0:
		var ratio := _finger_distance() / _pinch_start_distance
		_pinch_widest = maxf(_pinch_widest, ratio)
		_pinch_narrowest = minf(_pinch_narrowest, ratio)
	if _picking and index == _touches.keys()[0]:
		_pick_at(at)

## A pinch step from the system: the fingers' spread changed by `factor`.
func _on_magnify(factor : float, at : Vector2) -> void:
	if _touches.size() != 2 or factor <= 0.0:
		return
	var key := [factor, at, Time.get_ticks_msec()]
	if !_last_magnify.is_empty() and _last_magnify[0] == factor and _last_magnify[1] == at \
			and key[2] - _last_magnify[2] <= 5:
		return # The same event again
	_last_magnify = key
	_magnified *= factor
	_pinch_widest = maxf(_pinch_widest, _magnified)
	_pinch_narrowest = minf(_pinch_narrowest, _magnified)
	if _magnified > 1.15 or _magnified < 1.0 / 1.15: # A pinch, not a two-finger tap
		_moved = true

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

## Fits the whole canvas in the view, unrotated.
func fit_view() -> void:
	if graph and graph.camera:
		graph.camera.rotation = 0.0
		graph.center_view()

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
