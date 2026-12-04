extends "res://src/tools/brush_tool.gd"

## Painting mode's Erase tool: the brush tool with settings (and a preset) of its own. Always
## erases, also after loading a preset saved for drawing.

func _init():
	tool_name = "Erase"
	tool_button_shortcut = ""
	tool_desc = "Painting mode: erases with its own brush settings and preset (F: size, Shift+F: strength)"
	tool_icon = get_icon_from_project_folder("eraser")
	fixed_brush_type = E_BRUSH_TYPE.BRUSH_ERASE
	brush_type = E_BRUSH_TYPE.BRUSH_ERASE
	brushsize = 40.0

func answers_brush_key() -> bool:
	return false
