extends Control
class_name CanvasRuler

## A ruler along the top (or the left) of the canvas view, in canvas pixels. Follows zoom and
## pan, picks a readable step (1, 2, 5, 10, 20, 50...), and marks the mouse position.

const THICKNESS := 18.0
const MIN_LABEL_SPACING := 60.0 # Screen pixels between labelled ticks, at least

var vertical : bool = false
var graph : Control # The canvas view (MTGraph)

func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Numbers of ticks just outside the ruler would be drawn over the panel title or the next panel
	clip_contents = true

func _process(_delta):
	if is_visible_in_tree():
		queue_redraw()

## Screen position along the ruler of a canvas coordinate, and the screen pixels per canvas pixel.
func _mapping() -> Array:
	var preview : CanvasItem = graph.transparent_checker.get_node("Preview")
	var to_view : Transform2D = preview.get_global_transform_with_canvas()
	var origin : Vector2 = to_view.origin - position - get_parent().position
	var zoom : float = to_view.get_scale().y if vertical else to_view.get_scale().x
	return [origin.y if vertical else origin.x, maxf(zoom, 0.0001)]

func _draw():
	if graph == null or !ProjectsManager.current_project:
		return
	var mapping := _mapping()
	var origin : float = mapping[0]
	var zoom : float = mapping[1]
	var length : float = size.y if vertical else size.x
	var line_color := get_theme_color("font_color", "Label")
	var faint := Color(line_color, 0.45)
	draw_rect(Rect2(Vector2.ZERO, size), get_theme_color("panel_bg", "Editor") if has_theme_color("panel_bg", "Editor") else Color(0.13, 0.13, 0.14, 0.92))
	# The smallest 1/2/5 x 10^n step whose labels don't collide
	var step := 1.0
	while step * zoom < MIN_LABEL_SPACING:
		var digits := str(int(step))
		step = step * 2.5 if digits.begins_with("2") else step * 2.0
	var font := get_theme_default_font()
	var font_size := 10
	var first := floorf(-origin / zoom / step) * step
	var value := first
	while (value * zoom + origin) <= length:
		var at := value * zoom + origin
		_tick(at, THICKNESS, line_color)
		var minor := step / 5.0
		if minor * zoom >= 6.0:
			for m in range(1, 5):
				_tick(at + m * minor * zoom, THICKNESS * (0.5 if m == 2 or m == 3 else 0.3), faint)
		var label := str(int(round(value)))
		var label_length := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if vertical: # Written along the ruler, upwards from the tick
			if at + 3.0 - label_length >= 0.0: # Only whole numbers, not cut at the end
				draw_set_transform(Vector2(THICKNESS - 4.0, at + 3.0), -PI * 0.5)
				draw_string(font, Vector2.ZERO, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, line_color)
				draw_set_transform(Vector2.ZERO)
		elif at + 3.0 >= 0.0:
			draw_string(font, Vector2(at + 3.0, font_size + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, line_color)
		value += step
	# Where the mouse is on the canvas
	var mouse : Vector2 = ToolsManager.current_mouse_position
	var mouse_at : float = (mouse.y if vertical else mouse.x) * zoom + origin
	if mouse_at >= 0.0 and mouse_at <= length:
		_tick(mouse_at, THICKNESS, ToolsManager.selected_tool_color, 2.0)

## A tick of a given length, from the edge next to the canvas.
func _tick(at : float, tick_length : float, color : Color, width := 1.0):
	if vertical:
		draw_line(Vector2(THICKNESS - tick_length, at), Vector2(THICKNESS, at), color, width)
	else:
		draw_line(Vector2(at, THICKNESS - tick_length), Vector2(at, THICKNESS), color, width)
