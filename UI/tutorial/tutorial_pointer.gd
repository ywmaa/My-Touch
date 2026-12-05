class_name TutorialPointer
extends RefCounted

## The animated hint a tutorial step shows at its target: a hand (touch devices) or a mouse
## pointer (computers) acting out the gesture, or fingertips for multi-finger gestures, or a key
## being pressed. Drawn by TutorialOverlay every frame, looping.
## Gestures: "tap", "double_tap", "hold", "drag", "hold_drag" (hold at the point, then drag to
## the end point), "two_drag", "pinch", "rotate", "quick_pinch", "two_tap", "three_tap",
## "key:<name>" (e.g. "key:F").

## One loop of the animation, in seconds.
const LOOP := 1.6
const HAND := preload("res://icon.png")
const HAND_HEIGHT := 46.0
## Where the fingertip is in the hand picture (a fraction of its size).
const FINGERTIP := Vector2(0.42, 0.24)
const RIPPLE := Color(1.0, 0.64, 0.11) # The tutorial's orange
const FINGER := Color(1, 1, 1, 0.9)

## Draws the gesture at "at" (and toward "to" for drags), "time" seconds into the step.
static func draw(canvas : CanvasItem, gesture : String, at : Vector2, to : Vector2, time : float) -> void:
	var p := fmod(time, LOOP) / LOOP # 0..1 through the loop
	if gesture.begins_with("key:"):
		_draw_key(canvas, at, gesture.trim_prefix("key:"), p)
		return
	match gesture:
		"tap":
			var down := _between(p, 0.25, 0.4)
			_ripple(canvas, at, _between(p, 0.3, 0.8))
			_pointer(canvas, at + Vector2(14, 14) * (1.0 - _between(p, 0.0, 0.25)), down > 0.0 and p < 0.55)
		"double_tap":
			_ripple(canvas, at, _between(p, 0.25, 0.6))
			_ripple(canvas, at, _between(p, 0.45, 0.85))
			_pointer(canvas, at, (p > 0.25 and p < 0.35) or (p > 0.45 and p < 0.55))
		"hold":
			var held := _between(p, 0.15, 0.75)
			if held > 0.0:
				canvas.draw_arc(at, 22.0, -PI / 2.0, -PI / 2.0 + TAU * held, 32, RIPPLE, 3.0, true)
			_pointer(canvas, at, p > 0.15 and p < 0.85)
		"drag":
			var moved := _ease(_between(p, 0.15, 0.75))
			var now := at.lerp(to, moved)
			if moved > 0.0:
				canvas.draw_line(at, now, Color(RIPPLE, 0.8), 4.0, true)
			_pointer(canvas, now, p > 0.1 and p < 0.8)
		"hold_drag":
			var held := _between(p, 0.05, 0.35)
			var moved := _ease(_between(p, 0.4, 0.85))
			if held > 0.0 and moved == 0.0:
				canvas.draw_arc(at, 22.0, -PI / 2.0, -PI / 2.0 + TAU * held, 32, RIPPLE, 3.0, true)
			var now := at.lerp(to, moved)
			if moved > 0.0:
				canvas.draw_circle(now + Vector2(-18, -18), 10.0, RIPPLE) # The dragged color
			_pointer(canvas, now, p > 0.05 and p < 0.9)
		"two_drag":
			var shift := (to - at) * _ease(_between(p, 0.15, 0.8))
			for side in [-1.0, 1.0]:
				_finger(canvas, at + Vector2(side * 22.0, 0) + shift)
		"pinch":
			var spread := lerpf(18.0, 60.0, _ease(_between(p, 0.15, 0.8)))
			for side in [-1.0, 1.0]:
				_finger(canvas, at + Vector2(side, -side).normalized() * spread) # Apart along a diagonal
		"rotate":
			var angle := lerpf(0.0, PI / 3.0, _ease(_between(p, 0.15, 0.8)))
			for side in [-1.0, 1.0]:
				_finger(canvas, at + Vector2(side * 40.0, 0).rotated(angle))
		"quick_pinch":
			var spread := lerpf(15.0, 70.0, _ease(_between(p, 0.1, 0.3)))
			if p < 0.4:
				for side in [-1.0, 1.0]:
					_finger(canvas, at + Vector2(side, -side) * spread * 0.7)
			_ripple(canvas, at, _between(p, 0.35, 0.8), 60.0)
		"two_tap", "three_tap":
			var count := 2 if gesture == "two_tap" else 3
			for i in count:
				var spot := at + Vector2((i - (count - 1) * 0.5) * 34.0, 0)
				_ripple(canvas, spot, _between(p, 0.3, 0.75))
				if p > 0.2 and p < 0.45:
					_finger(canvas, spot)

## 0 before "from", 1 after "to", in between linearly.
static func _between(p : float, from : float, to : float) -> float:
	return clampf((p - from) / (to - from), 0.0, 1.0)

static func _ease(x : float) -> float:
	return x * x * (3.0 - 2.0 * x)

## A ring growing and fading where the press lands.
static func _ripple(canvas : CanvasItem, at : Vector2, t : float, radius := 28.0) -> void:
	if t <= 0.0 or t >= 1.0:
		return
	canvas.draw_arc(at, radius * t, 0.0, TAU, 32, Color(RIPPLE, 1.0 - t), 3.0, true)

static func _finger(canvas : CanvasItem, at : Vector2) -> void:
	canvas.draw_circle(at, 15.0, Color(0, 0, 0, 0.35))
	canvas.draw_circle(at, 13.0, FINGER)

## The hand (touch) or mouse pointer with its tip at "at"; pressed: a little smaller, as pushed.
static func _pointer(canvas : CanvasItem, at : Vector2, pressed : bool) -> void:
	var scale := 0.9 if pressed else 1.0
	if TouchUI.is_touch_device():
		var size := Vector2(HAND.get_width(), HAND.get_height()) * (HAND_HEIGHT * scale / HAND.get_height())
		var rect := Rect2(at - size * FINGERTIP, size)
		for offset in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2)]: # A white halo: seen on dark too
			canvas.draw_texture_rect(HAND, Rect2(rect.position + offset, rect.size), false, Color.WHITE)
		canvas.draw_texture_rect(HAND, rect, false, Color.BLACK)
		return
	var arrow := PackedVector2Array([Vector2(0, 0), Vector2(0, 22), Vector2(6, 17), Vector2(10, 26),
		Vector2(14, 24), Vector2(10, 15.5), Vector2(17, 15.5)])
	for i in arrow.size():
		arrow[i] = at + arrow[i] * scale
	canvas.draw_colored_polygon(arrow, Color.WHITE)
	arrow.append(arrow[0])
	canvas.draw_polyline(arrow, Color.BLACK, 1.5, true)

## A keyboard key being pressed, with its name on it.
static func _draw_key(canvas : CanvasItem, at : Vector2, key : String, p : float) -> void:
	var font := ThemeDB.fallback_font
	var text_size := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
	var size := Vector2(maxf(40.0, text_size.x + 22.0), 38.0)
	var down := p > 0.3 and p < 0.5
	var rect := Rect2(at - size * 0.5 + (Vector2(0, 3) if down else Vector2.ZERO), size)
	if !down:
		canvas.draw_rect(Rect2(rect.position + Vector2(0, 4), rect.size), Color(0, 0, 0, 0.5)) # Its side
	canvas.draw_rect(rect, Color(0.95, 0.95, 0.95) if !down else Color(0.82, 0.82, 0.82))
	canvas.draw_rect(rect, Color(0.2, 0.2, 0.2), false, 1.5)
	canvas.draw_string(font, Vector2(rect.position.x + (rect.size.x - text_size.x) * 0.5, rect.position.y + rect.size.y * 0.5 + 6.0),
		key, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.1, 0.1, 0.1))
	_ripple(canvas, at, _between(p, 0.35, 0.8), 34.0)
