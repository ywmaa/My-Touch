extends Window
class_name ScreenColorPicker

## Picks a color from anywhere on the screen: shows a capture of the screen the app is on, full
## screen, with a loupe; a click picks the pixel under the mouse, Esc or right click cancels.
## Only where the system lets apps capture the screen (see is_supported()). On Wayland, which
## doesn't, the compositor's own color picker runs instead when one is installed (see
## EXTERNAL_PICKERS).

signal picked(color : Color)
signal canceled

const LOUPE_PIXELS := 11 # Pixels across the loupe
const LOUPE_SIZE := 132.0

var _capture : Image
var _view : TextureRect
var _loupe : Control

## Windows, macOS and X11 can; Wayland, Android and the web don't let apps read the screen.
static func is_supported() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE)

## Wayland: programs that let the user pick a color on screen and print it, tried in order.
## (The desktop portal's PickColor answers on the caller's own D-Bus connection, which a shell
## command can't keep open, so these are used instead.)
const EXTERNAL_PICKERS := [
	{"name": "niri", "needs_env": "NIRI_SOCKET", "check": "niri", "command": "niri", "args": ["msg", "--json", "pick-color"]},
	{"name": "hyprpicker", "needs_env": "", "check": "hyprpicker", "command": "hyprpicker", "args": ["--format=hex"]},
	# wlroots desktops (Sway...): slurp picks a point, grim reads that pixel (a 1x1 PPM, its last 3 bytes)
	{"name": "grim", "needs_env": "", "check": "grim slurp", "command": "sh", "args": ["-c", "grim -g \"$(slurp -p)\" -t ppm - | tail -c 3 | od -An -tu1"]},
]

## Can pick from the screen somehow: a capture, or an external picker program (Wayland).
static func can_pick() -> bool:
	return is_supported() or !external_picker().is_empty()

## The first installed EXTERNAL_PICKERS entry ({} for none). Only on Wayland.
static func external_picker() -> Dictionary:
	if OS.get_name() != "Linux" or OS.get_environment("WAYLAND_DISPLAY") == "":
		return {}
	for picker in EXTERNAL_PICKERS:
		if picker.needs_env != "" and OS.get_environment(picker.needs_env) == "":
			continue
		if OS.execute("sh", ["-c", "command -v " + " && command -v ".join(picker.check.split(" "))]) == 0:
			return picker
	return {}

## Runs the external picker in the background; on_picked gets the color (nothing if canceled).
static func open_external(on_picked : Callable) -> bool:
	var picker := external_picker()
	if picker.is_empty():
		return false
	var thread := Thread.new()
	thread.start(func():
		var output := []
		var exit_code := OS.execute(picker.command, picker.args, output, true)
		ScreenColorPicker._external_done.call_deferred(thread, exit_code, "".join(output), picker.name, on_picked))
	return true

static func _external_done(thread : Thread, exit_code : int, output : String, picker_name : String, on_picked : Callable) -> void:
	thread.wait_to_finish()
	var color = parse_external_output(picker_name, output) if exit_code == 0 else null
	if color is Color:
		on_picked.call(color)

## The color an external picker printed, or null (canceled, or not understood).
static func parse_external_output(picker_name : String, output : String):
	output = output.strip_edges()
	match picker_name:
		"niri": # {"rgb": [r, g, b]} from 0 to 1, or null when canceled
			var data = JSON.parse_string(output)
			if data is Dictionary and data.has("Ok"):
				data = data.Ok
			if data is Dictionary and data.has("PickedColor"):
				data = data.PickedColor
			if data is Dictionary and data.get("rgb") is Array and data.rgb.size() >= 3:
				return Color(float(data.rgb[0]), float(data.rgb[1]), float(data.rgb[2]))
		"hyprpicker": # #rrggbb
			var found := RegEx.create_from_string("#[0-9a-fA-F]{6}").search(output)
			if found:
				return Color.html(found.get_string())
		"grim": # Three bytes: r g b
			var values := Array(output.split(" ", false)).map(func(v): return int(v))
			if values.size() >= 3:
				return Color8(values[0], values[1], values[2])
	return null

## Opens the picker over the screen the app is on (or the external picker on Wayland). Returns
## false where neither is possible.
static func open(on_picked : Callable) -> bool:
	if !is_supported():
		return open_external(on_picked)
	var screen := DisplayServer.window_get_current_screen()
	var capture := DisplayServer.screen_get_image(screen)
	if capture == null or capture.is_empty():
		return false
	var picker := ScreenColorPicker.new()
	picker._capture = capture
	picker.picked.connect(on_picked)
	picker.borderless = true
	picker.always_on_top = true
	picker.transient = false
	picker.position = DisplayServer.screen_get_position(screen)
	picker.size = DisplayServer.screen_get_size(screen)
	mt_globals.main_window.get_viewport().gui_embed_subwindows = false # A real window over everything
	mt_globals.main_window.add_child(picker)
	picker.show()
	picker.grab_focus()
	return true

func _ready():
	_view = TextureRect.new()
	_view.texture = ImageTexture.create_from_image(_capture)
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_loupe = Control.new()
	_loupe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loupe.size = Vector2(LOUPE_SIZE, LOUPE_SIZE + 24.0)
	_loupe.draw.connect(_draw_loupe)
	add_child(_loupe)
	close_requested.connect(_cancel)

## The captured pixel under a position in this window (the capture may be in physical pixels).
func _pixel_at(window_position : Vector2) -> Vector2i:
	var scale := Vector2(_capture.get_size()) / Vector2(size)
	var pixel := Vector2i((window_position * scale).floor())
	return pixel.clamp(Vector2i.ZERO, _capture.get_size() - Vector2i.ONE)

func _input(event : InputEvent):
	if event is InputEventMouseMotion:
		_loupe.position = event.position + Vector2(20, 20)
		# Keep the loupe on screen
		_loupe.position.x = minf(_loupe.position.x, size.x - _loupe.size.x)
		_loupe.position.y = minf(_loupe.position.y, size.y - _loupe.size.y)
		_loupe.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var color := _capture.get_pixelv(_pixel_at(event.position))
			color.a = 1.0
			picked.emit(color)
			queue_free()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_cancel()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel()

func _cancel():
	canceled.emit()
	queue_free()

## A magnified square of the pixels around the mouse, the middle one outlined, and its color.
func _draw_loupe():
	var center := _pixel_at(get_mouse_position())
	var cell := LOUPE_SIZE / LOUPE_PIXELS
	var half := int(LOUPE_PIXELS / 2.0)
	for y in LOUPE_PIXELS:
		for x in LOUPE_PIXELS:
			var pixel := (center + Vector2i(x - half, y - half)).clamp(Vector2i.ZERO, _capture.get_size() - Vector2i.ONE)
			_loupe.draw_rect(Rect2(x * cell, y * cell, cell, cell), _capture.get_pixelv(pixel))
	_loupe.draw_rect(Rect2(half * cell, half * cell, cell, cell), Color.WHITE, false, 2.0)
	_loupe.draw_rect(Rect2(0, 0, LOUPE_SIZE, LOUPE_SIZE), Color.BLACK, false, 2.0)
	var color := _capture.get_pixelv(center)
	_loupe.draw_rect(Rect2(0, LOUPE_SIZE, LOUPE_SIZE, 24.0), color)
	var text_color := Color.BLACK if color.get_luminance() > 0.5 else Color.WHITE
	_loupe.draw_string(ThemeDB.fallback_font, Vector2(6, LOUPE_SIZE + 17), "#" + color.to_html(false), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, text_color)
