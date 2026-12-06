class_name BusyIndicator
extends Control

## Shows that something is still being worked on (a big bucket fill, a magic wand selection): a
## spinner and a short text next to the pointer (where the user clicked, on touch screens).
## Work calls BusyIndicator.begin(self, "Filling") when it starts and end(self) when it's done;
## the editor shows the indicator only if the work takes longer than SHOW_AFTER, so quick ones
## don't flash it.

## Seconds before the indicator shows.
const SHOW_AFTER := 0.15
const PADDING := Vector2(8, 5)
const SPINNER := 14.0

## worker -> {text, since (msec)}: the work going on.
static var _work : Dictionary = {}

static func begin(worker : Object, text : String) -> void:
	_work[worker] = {"text": text, "since": Time.get_ticks_msec()}

static func end(worker : Object) -> void:
	_work.erase(worker)

static func is_busy() -> bool:
	return !_work.is_empty()

var _style := StyleBoxFlat.new()

func _ready():
	top_level = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	_style.bg_color = Color(0.1, 0.1, 0.1, 0.85)
	_style.set_corner_radius_all(6)
	visible = false

func _process(_delta):
	var text := _shown_text()
	visible = text != ""
	if !visible:
		return
	var font := get_theme_font("font", "Label")
	var font_size := get_theme_font_size("font_size", "Label")
	size = Vector2(SPINNER + 6, 0) + font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size) + PADDING * 2
	size.y = maxf(size.y, SPINNER + PADDING.y * 2)
	# Beside the pointer, kept inside the window
	var at := get_global_mouse_position() + Vector2(18, 18)
	var window_size := Vector2(get_viewport_rect().size)
	global_position = at.clamp(Vector2.ZERO, (window_size - size).max(Vector2.ZERO))
	queue_redraw()

## The longest-running work's text, once it's been going for SHOW_AFTER; "" for nothing to show.
func _shown_text() -> String:
	var now := Time.get_ticks_msec()
	var oldest := {}
	for worker in _work.keys():
		if !is_instance_valid(worker):
			_work.erase(worker) # Freed without saying it was done
			continue
		if oldest.is_empty() or _work[worker].since < oldest.since:
			oldest = _work[worker]
	if oldest.is_empty() or now - int(oldest.since) < SHOW_AFTER * 1000.0:
		return ""
	return str(oldest.text) + "…"

func _draw():
	draw_style_box(_style, Rect2(Vector2.ZERO, size))
	var center := Vector2(PADDING.x + SPINNER * 0.5, size.y * 0.5)
	var turn := fmod(Time.get_ticks_msec() / 1000.0, 1.0) * TAU
	draw_arc(center, SPINNER * 0.5, turn, turn + TAU * 0.7, 16, Color(1, 1, 1, 0.9), 2.0, true)
	var font := get_theme_font("font", "Label")
	var font_size := get_theme_font_size("font_size", "Label")
	var baseline := (size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, Vector2(PADDING.x + SPINNER + 6, baseline), _shown_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
