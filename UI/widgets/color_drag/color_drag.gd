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
