class_name ColorPress
extends RefCounted

## Presses on a color swatch (the toolbar colors, color buttons), the same everywhere:
## - a tap opens its color picker: at once when there's no copied color (a double tap would do
##   nothing), else once no second tap came within DOUBLE_TAP_MSEC
## - a double tap pastes the copied color (any color text: "#ff8800", "ff8800", "red")
## - holding it still copies its color and starts dragging it: drop it on another color or on
##   the canvas (dragging it right away works too, through the control's _get_drag_data)
## Android turns a long press into a right click: it cancels the finger's press (a canceled left
## release) and sends right button events while the finger stays down. Those belong to the drag
## here, and lifting the finger drops the color where it is.
## The control forwards its _gui_input, _input and _process (see ToolColors, ColorDragButton).

## How long a still press takes to become a hold.
const HOLD_MSEC := 400
## Longest wait from a tap's release to the next press for a double tap.
const DOUBLE_TAP_MSEC := 200
## How far (pixels) a press may move and still be a tap or a hold.
const SLOP := 10.0

var control : Control
## func(position) -> Color, or null where there's no color.
var color_at : Callable
## func(position, color): sets the color there.
var set_color : Callable
## func(position): opens the color picker for the color there.
var open_picker : Callable

var _down := false
var _down_msec := 0
var _down_position := Vector2.ZERO
## A hold started a drag that isn't dropped yet.
var _holding := false
## Android's long press: its right button events are the drag's.
var _long_press := false
var _tap_msec := -1 # The last tap's release, while its picker waits for a second tap
var _tap_position := Vector2.ZERO
## This press is the second tap of a double tap.
var _second_tap := false

func _init(p_control : Control, p_color_at : Callable, p_set_color : Callable, p_open_picker : Callable):
	control = p_control
	color_at = p_color_at
	set_color = p_set_color
	open_picker = p_open_picker

## From the control's _gui_input. True when the event was used (the control accepts it).
func gui_input(event : InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_down = color_at.call(event.position) != null
			_down_msec = Time.get_ticks_msec()
			_second_tap = _tap_msec >= 0 and _down_msec - _tap_msec <= DOUBLE_TAP_MSEC \
					and event.position.distance_to(_tap_position) <= SLOP * 2.0
			_tap_msec = -1 # A press: the first tap's picker doesn't open (a double tap, or a new press)
			_down_position = event.position
			return _down
		if event.canceled or !_down: # (Canceled: Android's long press, see input())
			return false
		_down = false
		if event.position.distance_to(_down_position) <= SLOP:
			_tap(event.position)
		return true
	if event is InputEventMouseMotion and _down and event.position.distance_to(_down_position) > SLOP:
		_down = false # Dragged away: a plain drag (the control's _get_drag_data), not a tap
	return false

## From the control's _input, before the GUI sees the event. True when it was used (the control
## marks it handled).
func input(event : InputEvent) -> bool:
	if !(event is InputEventMouseButton):
		return false
	if event.button_index == MOUSE_BUTTON_LEFT and !event.pressed and event.canceled and (_down or _holding):
		# Android's long press: the finger stays down. Not a release, or the drag would drop here
		if !_holding:
			_hold()
		_long_press = _holding
		return true
	if _long_press and event.button_index == MOUSE_BUTTON_RIGHT:
		if !event.pressed: # The finger is lifted: drop the color there (the GUI drops on a left release)
			_long_press = false
			_holding = false
			var release := InputEventMouseButton.new()
			release.button_index = MOUSE_BUTTON_LEFT
			release.pressed = false
			release.position = event.position
			release.global_position = event.global_position
			Input.parse_input_event(release)
		return true
	return false

## From the control's _process.
func process() -> void:
	var now := Time.get_ticks_msec()
	if _down and now - _down_msec >= HOLD_MSEC:
		_hold()
	if _tap_msec >= 0 and now - _tap_msec > DOUBLE_TAP_MSEC:
		_tap_msec = -1
		open_picker.call(_tap_position)
	if _holding and !_long_press and !control.get_viewport().gui_is_dragging():
		_holding = false # Dropped (or canceled) with the button that started it

## A drag started from the control (it moved): the press is no tap or hold anymore.
func drag_started() -> void:
	_down = false

func _tap(at : Vector2) -> void:
	var pasted = ColorDrag.color_from_text(DisplayServer.clipboard_get())
	if _second_tap:
		_second_tap = false
		if pasted != null:
			set_color.call(at, pasted)
		return
	if pasted == null: # Nothing to paste: no double tap to wait for
		open_picker.call(at)
		return
	_tap_msec = Time.get_ticks_msec()
	_tap_position = at

## Held still: copies the color and starts dragging it.
func _hold() -> void:
	_down = false
	var color = color_at.call(_down_position)
	if color == null:
		return
	DisplayServer.clipboard_set("#" + (color as Color).to_html((color as Color).a < 1.0))
	_holding = true
	control.force_drag(color, ColorDrag.make_preview(color))
