extends ToolBase

func _init():
	tool_name = "Rotate Tool"
	tool_button_shortcut = "Shift+R"
	tool_desc = "Rotates the selected layers by dragging (R; X/Y lock an axis)"
	tool_icon = get_icon_from_project_folder("rotate")


func get_inspector_properties():
	pass



func shortcut_pressed():
	if Input.is_action_just_pressed("rotate") and !ToolsManager.current_tool_owns_edit_keys() and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
		ToolsManager.shortcut_tool = self
		if !tool_active:
			enable_tool()
			return
		if tool_active:
			confirm_tool()
			return
	if ToolsManager.canvas_press_started():
		if !tool_active and ToolsManager.current_tool == self:
			enable_from_press()
			return
		if tool_active:
			confirm_tool()
			return
	if Input.is_action_just_pressed("cancel"):
		cancel_tool()

func mouse_pressed(
	event : InputEventMouseButton,
	_image : base_layer,
	_color1 : Color = Color.BLACK,
	_color2 : Color = Color.WHITE,
):
	if event.button_index == MOUSE_BUTTON_RIGHT and tool_active:
		cancel_tool()


func get_affected_rect() -> Rect2i:
	printerr("Not implemented: get_affected_rect! (" + get_script().resource_path.get_file() + ")")
	return Rect2i()

## The mouse position (canvas pixels) at the last move, to measure the angle it turned.
var _last_mouse := Vector2.ZERO

## Turns each selected layer around its own origin (what its rotation turns around) by the angle
## the mouse moved around that point. Canvas pixels everywhere, so every layer type works.
func mouse_moved(_event : InputEventMouseMotion):
	if !tool_active:
		return
	var layers := ToolsManager.current_project.layers_container.selected_layers
	if layers.is_empty():
		cancel_tool() # Closes the action enable_tool opened
		return
	var mouse : Vector2 = ToolsManager.current_mouse_position
	for selected in layers:
		var node := selected.main_object as CanvasItem
		if node == null or !node.is_inside_tree():
			continue
		var pivot : Vector2 = node.get_global_transform().origin
		if mouse.distance_to(pivot) < 2.0 or _last_mouse.distance_to(pivot) < 2.0:
			continue # Too close to the pivot: the angle jumps
		var turned := wrapf((mouse - pivot).angle() - (_last_mouse - pivot).angle(), -PI, PI)
		rotate(selected, rad_to_deg(turned))
	_last_mouse = mouse
func draw_preview(_image_view : CanvasItem, _mouse_position : Vector2i):
	pass
	

func enable_tool(): # Save History and Enable Tool
	if ToolsManager.current_project.layers_container.selected_layers.is_empty():
		return # Nothing to transform: don't open an undo action that nothing would close
	_last_mouse = ToolsManager.current_mouse_position
	ToolsManager.current_project.history.create_action("Rotate Layers")
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_undo_property(selected,"rotation",selected.rotation)
	super.enable_tool()
func cancel_tool(): # Redo Actions
	if !tool_active:
		return super.cancel_tool()
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_do_property(selected, "rotation", selected.rotation)
	# Always close the action opened in enable_tool, then undo it once to restore the values
	ToolsManager.current_project.history.commit_action()
	ToolsManager.current_project.undo_redo.undo()
	super.cancel_tool()
func confirm_tool(): # Confirm Actions
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_do_property(selected, "rotation", selected.rotation)
	ToolsManager.current_project.history.commit_action() # Always close the action opened in enable_tool
	super.confirm_tool()


func rotate(object, rotation_amount:float):
	object.rotation += rotation_amount *ToolsManager.effect_scaling_factor
