extends ToolBase

func _init():
	tool_name = "Select Tool"
	tool_button_shortcut = ""
	tool_desc = "Selects layers by clicking them (Ctrl+click: only the top layer)"
	tool_icon = get_icon_from_project_folder("select")
	selects_on_click = true

## No settings: selecting pixels (and their buttons) is the Selection Tool's job.
func get_inspector_properties():
	return [[] as Array[String], {}]

## Clicks are handled by the canvas (Preview.mouse_selection_check, for tools that select on
## click). This tool never becomes active and never records undo steps: it used to open a
## "Move Layers" action on a click that was only closed when a layer got selected, and every
## later change then folded into that open action, so undo seemed to lose the whole history.
func shortcut_pressed():
	pass

func get_affected_rect() -> Rect2i:
	return Rect2i()

func mouse_moved(_event : InputEventMouseMotion):
	pass

func key_pressed(_event : InputEventKey):
	pass

func draw_preview(_image_view : CanvasItem, _mouse_position : Vector2i):
	pass

func mouse_pressed(_event : InputEventMouseButton, _image : base_layer):
	pass
