class_name ToolbarArrow
extends Button

## A small button showing a triangle that points one way: the toolbar's hide button (toward the
## edge) and the button that shows it again (away from the edge, over the canvas).

## Where the triangle points.
var direction := Vector2.LEFT:
	set(value):
		direction = value
		queue_redraw()

func _init():
	focus_mode = FOCUS_NONE
	mouse_default_cursor_shape = CURSOR_POINTING_HAND

func _draw():
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.3
	var across := Vector2(-direction.y, direction.x)
	var back := center - direction * radius * 0.6
	draw_colored_polygon(PackedVector2Array([center + direction * radius, back + across * radius, back - across * radius]),
		get_theme_color("font_hover_color" if is_hovered() else "font_color", "Button"))
