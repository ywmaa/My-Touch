extends ToolBase

## Click the canvas to pick a color for the last tool that has colors (brush, bucket, gradient).
## The same works with Alt+click while one of those tools is current.

enum E_SAMPLE { CANVAS, ACTIVE_LAYER }
var sample : E_SAMPLE = E_SAMPLE.CANVAS
## Which color of the target tool gets the picked one.
enum E_SLOT { PRIMARY, SECONDARY }
var slot : E_SLOT = E_SLOT.PRIMARY

func _init():
	tool_name = "Color Picker Tool"
	tool_button_shortcut = "I"
	tool_desc = "Click the canvas to pick a color for the last painting tool (Alt+click picks while painting)"
	tool_icon = get_icon_from_project_folder("colorpicker")

func get_inspector_properties():
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["sample,Canvas,Active layer"] = "Settings"
	PropertiesToShow["slot,Primary color,Secondary color"] = "Settings"
	return [["Settings"] as Array[String], PropertiesToShow]

func get_property_descriptions() -> Dictionary:
	return {
		"sample": "Canvas: the color you see; Active layer: only the active paint layer's color",
		"slot": "which of the tool's two colors gets the picked one",
	}

func shortcut_pressed():
	if Input.is_action_just_pressed("color_picker") and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
		ToolsManager.assign_tool(tool_name, ToolsManager.TOOLS.find(self))
		return
	if ToolsManager.current_tool == self and Input.is_action_just_pressed("mouse_left"):
		var target := ToolsManager.last_color_tool if ToolsManager.last_color_tool else ToolsManager.get_tool("Brush Tool")
		if target:
			ToolsManager.pick_color(ToolsManager.current_mouse_position, target,
				sample == E_SAMPLE.ACTIVE_LAYER, "drawing_color2" if slot == E_SLOT.SECONDARY else "drawing_color1")

func mouse_pressed(_event : InputEventMouseButton, _image : base_layer):
	pass

func mouse_moved(_event : InputEventMouseMotion):
	pass

func key_pressed(_event : InputEventKey):
	pass

func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	if ToolsManager.current_tool != self:
		return
	draw_crosshair(image_view, mouse_position, 6, Color.WHITE)
