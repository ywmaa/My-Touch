class_name TwoFingerPanZoom
extends RefCounted

## Two-finger pan and pinch zoom for a view that isn't the canvas (Reference Panel, Node Editor),
## from the fingers' own positions: the system's pan and zoom gestures are off (see
## CanvasTouchGestures). Feed it every input event from _input(); fingers count only if they land
## inside [member area]. While two are down, the mouse the first finger emulates should be ignored
## (swallow_mouse()).

## The second finger landed: cancel what the first one started (a drag, a pick...).
signal started
## The fingers' middle moved, by screen pixels.
signal panned(by : Vector2)
## The fingers spread by [param factor] around [param center] (viewport coordinates).
signal zoomed(factor : float, center : Vector2)

## The view's rectangle (viewport coordinates): touches starting elsewhere are ignored.
var area : Callable
var _touches : Dictionary = {} # index -> position

func _init(p_area : Callable) -> void:
	area = p_area

## Whether two fingers move the view now.
func active() -> bool:
	return _touches.size() >= 2

## Takes a touch event. True if it was one of this view's touches.
func handle(event : InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if event.pressed:
			if !(area.call() as Rect2).has_point(event.position):
				return false
			_touches[event.index] = event.position
			if _touches.size() == 2:
				started.emit()
			return true
		return _touches.erase(event.index)
	if event is InputEventScreenDrag and _touches.has(event.index):
		if _touches.size() < 2:
			_touches[event.index] = event.position
			return true
		var before := _pair()
		_touches[event.index] = event.position
		var after := _pair()
		panned.emit((after[0] + after[1]) * 0.5 - (before[0] + before[1]) * 0.5)
		var spread_before : float = before[0].distance_to(before[1])
		if spread_before > 1.0:
			zoomed.emit(after[0].distance_to(after[1]) / spread_before, (after[0] + after[1]) * 0.5)
		return true
	return false

## Mouse motion the first finger emulates while two fingers are down: not for the view.
func swallow_mouse(event : InputEvent) -> bool:
	return active() and event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION

func _pair() -> Array:
	var keys := _touches.keys()
	return [_touches[keys[0]], _touches[keys[1]]]
