extends ToolBase

var mouse_down := false

func _init():
	tool_name = "Select Tool"
	tool_button_shortcut = ""
	tool_desc = "Selects layers by clicking them or dragging a box (Ctrl+click: only the top layer)"
	tool_icon = get_icon_from_project_folder("select")
	selects_on_click = true

## No settings: selecting pixels (and their buttons) is the Selection Tool's job.
func get_inspector_properties():
	return [[] as Array[String], {}]



func shortcut_pressed():
	# G ("move") belongs to the Move tool, handling it here too opened a second nested undo action.
	if ToolsManager.canvas_press_started():
		if !tool_active and ToolsManager.current_tool == self:
			enable_tool()
			return
		if tool_active:
			confirm_tool()
			return
	if Input.is_action_just_pressed("cancel"):
		cancel_tool()

func mouse_pressed(
	event : InputEventMouseButton,
	_image : base_layer,
):
	if event.button_index == MOUSE_BUTTON_RIGHT and tool_active:
		cancel_tool()


func get_affected_rect() -> Rect2i:
	return Rect2i()


func mouse_moved(_event : InputEventMouseMotion):
	if !tool_active:
		return
	if !ToolsManager.current_project.layers_container.selected_layers:
		tool_active = false
	

func draw_preview(_image_view : CanvasItem, _mouse_position : Vector2i):
	if !tool_active:
		return
	if !ToolsManager.current_project:
		return
	if ToolsManager.current_project.layers_container.selected_layers.is_empty():
		return
	
func enable_tool(): # Save History and Enable Tool
	ToolsManager.current_project.history.create_action("Move Layers")
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_undo_property(selected,"position",selected.position)
	super.enable_tool()
func cancel_tool(): # Redo Actions
	if ToolsManager.current_project.layers_container.selected_layers:
		for selected in ToolsManager.current_project.layers_container.selected_layers:
			ToolsManager.current_project.history.add_do_property(selected, "position", selected.position)
		ToolsManager.current_project.history.commit_action()
		for selected in ToolsManager.current_project.layers_container.selected_layers:
			ToolsManager.current_project.undo_redo.undo()
	super.cancel_tool()
func confirm_tool(): # Confirm Actions
	if ToolsManager.current_project.layers_container.selected_layers:
		for selected in ToolsManager.current_project.layers_container.selected_layers:
			ToolsManager.current_project.history.add_do_property(selected, "position", selected.position)
		ToolsManager.current_project.history.commit_action()
	super.confirm_tool()
