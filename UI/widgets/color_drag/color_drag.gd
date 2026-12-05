class_name ColorDrag

## Dragging colors around the app: from any color picker (or the toolbar colors) onto another
## picker copies the color, onto the canvas fills there like the bucket tool.
## The drag data is a plain Color, so anything accepting TYPE_COLOR works with it.

const PREVIEW_SIZE := 28.0

## The swatch following the cursor while dragging, a circle of the color beside the pointer.
static func make_preview(color : Color) -> Control:
	var holder := Control.new()
	var swatch := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(PREVIEW_SIZE))
	style.set_border_width_all(2)
	style.border_color = Color.WHITE if color.get_luminance() < 0.5 else Color.BLACK
	style.shadow_size = 4
	style.shadow_color = Color(0, 0, 0, 0.4)
	swatch.add_theme_stylebox_override("panel", style)
	swatch.size = Vector2.ONE * PREVIEW_SIZE
	swatch.position = Vector2(10, 10) # Beside the pointer, not under it
	holder.add_child(swatch)
	return holder

## Starts dragging a color from a control.
static func begin(from : Control, color : Color) -> Color:
	from.set_drag_preview(make_preview(color))
	return color

static func is_color(data) -> bool:
	return typeof(data) == TYPE_COLOR

## A color dropped on another one mixes with it, half and half (Shift: replaces it instead).
static func dropped_color(current : Color, dropped : Color) -> Color:
	if Input.is_key_pressed(KEY_SHIFT):
		return dropped
	return current.lerp(dropped, 0.5)

## Ctrl+C / Ctrl+V over a color (Blender style, by hovering, no click needed): copies it as
## "#rrggbb" text, pastes any color text. Returns true when it handled the key.
static func handle_copy_paste(control : Control, event : InputEvent, get_color : Callable, set_color : Callable) -> bool:
	if !(event is InputEventKey) or !event.pressed or event.echo or !event.is_command_or_control_pressed():
		return false
	if event.keycode != KEY_C and event.keycode != KEY_V:
		return false
	if !control.is_visible_in_tree() or !control.get_global_rect().has_point(control.get_global_mouse_position()):
		return false
	if event.keycode == KEY_C:
		var color : Color = get_color.call()
		DisplayServer.clipboard_set("#" + color.to_html(color.a < 1.0))
	else:
		var pasted = color_from_text(DisplayServer.clipboard_get())
		if pasted == null:
			return false # Not a color: let the normal paste happen
		set_color.call(pasted)
	control.get_viewport().set_input_as_handled() # Not the layer copy/paste
	return true

## The color written in a text ("#ff8800", "ff8800", "red"...), or null if it isn't one.
static func color_from_text(text : String):
	text = text.strip_edges()
	var color := Color.from_string(text, Color(0, 0, 0, -1))
	if color.a < 0.0 and !text.begins_with("#"):
		color = Color.from_string("#" + text, Color(0, 0, 0, -1))
	return color if color.a >= 0.0 else null
