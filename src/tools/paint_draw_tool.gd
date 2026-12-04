extends "res://src/tools/brush_tool.gd"

## Painting mode's Draw tool: the brush tool with settings (and a preset) of its own, so drawing
## and erasing each keep their size, strength and tip. Always draws.

func _init():
	tool_name = "Draw"
	tool_button_shortcut = ""
	tool_desc = "Painting mode: draws with its own brush settings and preset (F: size, Shift+F: strength)"
	tool_icon = get_icon_from_project_folder("brush")
	fixed_brush_type = E_BRUSH_TYPE.BRUSH_DRAW
	brush_type = E_BRUSH_TYPE.BRUSH_DRAW

## In painting mode the B key (hold to brush) uses this tool instead of the Brush Tool.
func answers_brush_key() -> bool:
	return ToolsManager.painting_mode
