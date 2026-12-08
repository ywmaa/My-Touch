extends ToolBase

enum coordinates {xy,x,y}
var direction : coordinates = coordinates.xy
var axis_position : Vector2 = Vector2.ZERO

func _init():
	tool_name = "Scale Tool"
	tool_button_shortcut = "Shift+S"
	tool_desc = "Scales the selected layers by dragging (S; X/Y lock an axis)"
	tool_icon = get_icon_from_project_folder("scale")


func get_inspector_properties():
	pass



func shortcut_pressed():
	if Input.is_action_just_pressed("scale") and !ToolsManager.current_tool_owns_edit_keys() and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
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
	if Input.is_action_just_pressed("lock_x") and tool_active:
		lock_x()
	if Input.is_action_just_pressed("lock_y") and tool_active:
		lock_y()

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


func mouse_moved(_event : InputEventMouseMotion):
	if !tool_active:
		return
	if !ToolsManager.current_project.layers_container.selected_layers:
		cancel_tool() # Closes the action enable_tool opened
		return
	var step := pointer_step() # Once per event, for every layer
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		scale(selected, step * ToolsManager.get_process_delta_time(), selected.lock_aspect)

func draw_preview(image_view : CanvasItem, _mouse_position : Vector2i):
	if !tool_active:
		return
	if ToolsManager.current_project.layers_container.selected_layers.is_empty():
		return
	axis_position = ToolsManager.current_project.layers_container.selected_layers[0].main_object.position
	# Draw Axis (unless turned off in Preferences)
	if !mt_globals.get_config("show_transform_axes"):
		return
	if direction == coordinates.x or direction == coordinates.xy:
		image_view.draw_line(axis_position * Vector2(-100000,1), axis_position * Vector2(100000,1), Color(1,0,0), -1, true)
	if direction == coordinates.y or direction == coordinates.xy:
		image_view.draw_line(axis_position * Vector2(1,-100000), axis_position * Vector2(1,100000), Color(0,1,0), -1, true)
	

func enable_tool(): # Save History and Enable Tool
	if ToolsManager.current_project.layers_container.selected_layers.is_empty():
		return # Nothing to transform: don't open an undo action that nothing would close
	ToolsManager.current_project.history.create_action("Scale Layers")
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_undo_property(selected,"scale",selected.scale)
	direction = coordinates.xy
	super.enable_tool()
func cancel_tool(): # Redo Actions
	if !tool_active:
		return super.cancel_tool()
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_do_property(selected, "scale", selected.scale)
	# Always close the action opened in enable_tool, then undo it once to restore the values
	ToolsManager.current_project.history.commit_action()
	ToolsManager.current_project.undo_redo.undo()
	super.cancel_tool()
func confirm_tool(): # Confirm Actions
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_do_property(selected, "scale", selected.scale)
	ToolsManager.current_project.history.commit_action() # Always close the action opened in enable_tool
	super.confirm_tool()


func scale(object,amount:Vector2,lock_aspect:bool):
	match direction:
		coordinates.xy:
			object.scale += amount *ToolsManager.effect_scaling_factor
			if lock_aspect:
				object.scale.y = object.scale.x
		coordinates.x:
			object.scale.x += amount.x *ToolsManager.effect_scaling_factor
			if lock_aspect:
				object.scale.y = object.scale.x
		coordinates.y:
			object.scale.y += amount.y *ToolsManager.effect_scaling_factor
			if lock_aspect:
				object.scale.x = object.scale.y

func lock_x():
	if direction == coordinates.x:
		direction = coordinates.xy
	else:
		direction = coordinates.x

func lock_y():
	if direction == coordinates.y:
		direction = coordinates.xy
	else:
		direction = coordinates.y
