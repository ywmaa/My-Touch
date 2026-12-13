extends ToolBase

enum coordinates {xy,x,y}
var direction : coordinates = coordinates.xy
var axis_position : Vector2 = Vector2.ZERO
## Where the selected layers were when the move started, and the drag so far (unsnapped), so
## snapping to guides never adds up and letting go of a guide is smooth.
var _start_positions : Dictionary = {}
var _start_bounds := Rect2()
var _drag := Vector2.ZERO

func _init():
	tool_name = "Move Tool"
	tool_button_shortcut = "Shift+G"
	tool_desc = "Moves the selected layers by dragging (G; X/Y lock an axis)"
	tool_icon = get_icon_from_project_folder("move")


func get_inspector_properties():
	pass



func shortcut_pressed():
	if Input.is_action_just_pressed("move") and !ToolsManager.current_tool_owns_edit_keys() and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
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
	move_by(pointer_step())

func draw_preview(image_view : CanvasItem, _mouse_position : Vector2i):
	if !tool_active:
		return
	if !ToolsManager.current_project:
		return
	if ToolsManager.current_project.layers_container.selected_layers.is_empty():
		return
	# From the layer's position: some layers' nodes stay put while the position moves something
	# else (the 3D light layer's holder covers the canvas, its position is the light's)
	var layer : base_layer = ToolsManager.current_project.layers_container.selected_layers[0]
	var node : Node2D = layer.main_object as Node2D
	if node == null:
		return
	axis_position = (node.get_parent() as Node2D).global_transform * layer.position if node.get_parent() is Node2D else node.global_position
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
	ToolsManager.current_project.history.create_action("Move Layers")
	_start_positions.clear()
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_undo_property(selected,"position",selected.position)
		_start_positions[selected] = selected.position
	_start_bounds = _selection_bounds()
	_drag = Vector2.ZERO
	direction = coordinates.xy
	super.enable_tool()
func cancel_tool(): # Redo Actions
	if !tool_active:
		return super.cancel_tool()
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_do_property(selected, "position", selected.position)
	# Always close the action opened in enable_tool, then undo it once to restore the positions
	ToolsManager.current_project.history.commit_action()
	ToolsManager.current_project.undo_redo.undo()
	super.cancel_tool()
func confirm_tool(): # Confirm Actions
	for selected in ToolsManager.current_project.layers_container.selected_layers:
		ToolsManager.current_project.history.add_do_property(selected, "position", selected.position)
	ToolsManager.current_project.history.commit_action() # Always close the action opened in enable_tool
	super.confirm_tool()


## Moves the selected layers by a drag step (axis locks and Shift's precision included), with
## their edges or center pulled onto nearby guides.
func move_by(amount : Vector2) -> void:
	_drag += amount * ToolsManager.effect_scaling_factor
	var offset := _drag
	match direction:
		coordinates.x:
			offset.y = 0.0
		coordinates.y:
			offset.x = 0.0
	if _start_bounds.has_area():
		var snap := MTGraph.snap_rect_to_guides(Rect2(_start_bounds.position + offset, _start_bounds.size))
		if direction != coordinates.y:
			offset.x += snap.x
		if direction != coordinates.x:
			offset.y += snap.y
	for layer in ToolsManager.current_project.layers_container.selected_layers:
		if _start_positions.has(layer):
			layer.position = _start_positions[layer] + offset

## The selected layers' area on the canvas, all together.
func _selection_bounds() -> Rect2:
	var bounds := Rect2()
	var first := true
	for layer in ToolsManager.current_project.layers_container.selected_layers:
		var rect := _layer_bounds(layer)
		if !rect.has_area():
			continue
		bounds = rect if first else bounds.merge(rect)
		first = false
	return bounds

static func _layer_bounds(layer) -> Rect2:
	if layer is base_layer and layer.type == base_layer.LAYER_TYPE.RASTER:
		return layer.get_rect()
	var node := layer.main_object as CanvasItem
	if node == null or !node.is_inside_tree():
		return Rect2()
	return node.get_global_transform() * layer.get_local_bounds() # Layers' nodes sit in canvas space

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

