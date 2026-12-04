extends TextureRect


## Marching ants around the pixel selection, drawn over the canvas (not part of the picture).
var _selection_overlay : TextureRect
const SELECTION_ANTS_SHADER : Shader = preload("res://src/selection/selection_ants.gdshader")

func _update_selection_overlay():
	if _selection_overlay == null:
		_selection_overlay = TextureRect.new()
		_selection_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_selection_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var material := ShaderMaterial.new()
		material.shader = SELECTION_ANTS_SHADER
		_selection_overlay.material = material
		add_child(_selection_overlay)
	var project := ProjectsManager.current_project
	var selection : PixelSelection = project.selection if project else null
	var shown : bool = selection != null and selection.has_selection()
	_selection_overlay.visible = shown
	if shown:
		_selection_overlay.texture = selection.texture
		_selection_overlay.size = selection.texture.get_size()

## The shading reference behind the painting: drawn under the canvas render, never part of it.
var _reference_background : TextureRect

func _update_reference_background():
	if _reference_background == null:
		_reference_background = TextureRect.new()
		_reference_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reference_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_reference_background.stretch_mode = TextureRect.STRETCH_SCALE
		get_parent().add_child.call_deferred(_reference_background)
		get_parent().move_child.call_deferred(_reference_background, get_index()) # Under this preview
		return
	var project := ProjectsManager.current_project
	var data : Dictionary = project.reference_background if project else {}
	var shown : bool = !data.is_empty() and data.get("visible", true)
	_reference_background.visible = shown
	if !shown:
		return
	_reference_background.texture = ShadingBackground.texture_for(project)
	var shown_size := Vector2(900, 900) * float(data.get("scale", 1.0))
	_reference_background.size = shown_size
	_reference_background.position = position + data.get("position", Vector2.ZERO) - shown_size * 0.5
	_reference_background.modulate.a = data.get("opacity", 1.0)

func _process(delta):
	_update_selection_overlay()
	_update_reference_background()
	if !texture.viewport_path:
		texture.viewport_path = mt_globals.main_window.app_render.get_path()
	queue_redraw()
	if !get_parent().get_parent().get_parent().visible or get_parent().get_parent().get_parent().has_focus == false:
		return
	ToolsManager.current_mouse_position = get_local_mouse_position()
	ToolsManager.mouse_position_delta = ToolsManager.current_mouse_position - ToolsManager.previous_mouse_position if ToolsManager.smooth_mode == false else Input.get_last_mouse_velocity() * delta
	ToolsManager.previous_mouse_position = get_local_mouse_position()
	
func _draw():
	draw_selection_highlight()
	ToolsManager.call_thread_safe("draw_preview", self, get_local_mouse_position())

## Outlines the selected layers. Drawn on the preview only, so it never shows up in exports.
func draw_selection_highlight():
	if !ProjectsManager.current_project:
		return
	var screen_scale := get_global_transform_with_canvas().get_scale().x
	var pixel := 1.0 / screen_scale if screen_scale > 0.0 else 1.0 # One screen pixel, in canvas pixels
	var layers_container := ProjectsManager.current_project.layers_container
	var active := layers_container.get_active_layer()
	for layer in layers_container.selected_layers:
		if layer != active:
			draw_layer_outline(layer, ToolsManager.selected_tool_color, 1.5 * pixel)
	# The active layer (the one tools apply to) on top, in its own color and thicker
	if active:
		draw_layer_outline(active, ToolsManager.active_layer_color, 2.5 * pixel)

func draw_layer_outline(layer: base_layer, color: Color, width: float):
	var node := layer.main_object as CanvasItem
	if node == null or !node.is_inside_tree() or !node.is_visible_in_tree():
		return
	var bounds : Rect2 = layer.get_local_bounds()
	if bounds.size == Vector2.ZERO:
		return
	# Through the node's transform so rotated/scaled/parented layers are outlined exactly
	var xform := node.get_global_transform_with_canvas()
	var corners := PackedVector2Array([
		xform * bounds.position,
		xform * Vector2(bounds.end.x, bounds.position.y),
		xform * bounds.end,
		xform * Vector2(bounds.position.x, bounds.end.y),
		xform * bounds.position,
	])
	draw_polyline(corners, Color(0, 0, 0, 0.6), width * 2.0)
	draw_polyline(corners, color, width)

func pass_event_to_tool(event) -> bool:
	# Touch jumps the pointer on press, update the position now instead of waiting for _process.
	if event is InputEventMouse:
		ToolsManager.current_mouse_position = make_input_local(event).position
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		ToolsManager.last_press_was_touch = event.device == InputEvent.DEVICE_ID_EMULATION
		# A finger lands anywhere: no movement since the previous touch, or dragged layers would jump
		ToolsManager.previous_mouse_position = ToolsManager.current_mouse_position
		ToolsManager.mouse_position_delta = Vector2.ZERO
	# Only on the press itself, while a tool is active the click belongs to that tool.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Ctrl (Cmd on macOS) + click selects only the top visible layer under the mouse
		mouse_selection_check(event.is_command_or_control_pressed())
	return ToolsManager.handle_image_input(event)

func mouse_selection_check(only_top_layer: bool = false):
	if ToolsManager.current_tool:
		if ToolsManager.current_tool.tool_active:
			return
		# Drawing/transform tools work on the current selection, only selection tools pick layers
		if !ToolsManager.current_tool.selects_on_click:
			return
	if ToolsManager.shortcut_tool:
		if ToolsManager.shortcut_tool.tool_active:
			return
	#print("pic mouse pos: ", preview.get_local_mouse_position())
	var selected_layers : Array[base_layer] = layers_mouse_overlap_check(ProjectsManager.current_project.layers_container.layers, get_local_mouse_position())
	if only_top_layer:
		selected_layers = get_top_visible_layer(selected_layers)
	var empty_layers_array : Array[base_layer] = []
	ProjectsManager.current_project.layers_container.selected_layers = empty_layers_array
	for layer in selected_layers:
		ProjectsManager.current_project.layers_container.select_layer(layer)

func layers_mouse_overlap_check(layers:Array[base_layer], mouse_pos:Vector2) -> Array[base_layer]:
	var overlap_layers: Array[base_layer] = []
	for layer in layers:
		#print(layer.get_rect())
		if layer.get_rect().has_point(mouse_pos):
			overlap_layers.append(layer)
		overlap_layers.append_array(layers_mouse_overlap_check(layer.children, mouse_pos))
	return overlap_layers

## Layers are found in drawing order (later siblings and children draw on top),
## so the top one is the last that isn't hidden.
func get_top_visible_layer(layers: Array[base_layer]) -> Array[base_layer]:
	var result : Array[base_layer] = []
	for i in range(layers.size() - 1, -1, -1):
		if is_layer_visible(layers[i]):
			result.append(layers[i])
			break
	return result

func is_layer_visible(layer: base_layer) -> bool:
	while layer:
		if layer.hidden:
			return false
		layer = layer.parent
	return true

func _input(event):
	var graph = get_parent().get_parent().get_parent()
	if graph.handle_guides_input(event): # Rulers and guides take their own clicks and drags
		return
	if !graph.visible or graph.has_focus == false:
		return
	pass_event_to_tool(event)

# Colors dragged from a picker land here: drops go to the control under the mouse inside the
# canvas viewport, at_position is in canvas pixels.
func _can_drop_data(at_position : Vector2, data) -> bool:
	if data is Dictionary and data.get("type") == "shading_reference": # The shading reference as a background
		return ProjectsManager.current_project != null
	return ColorDrag.is_color(data) and ProjectsManager.current_project != null \
		and Rect2(Vector2.ZERO, ProjectsManager.current_project.canvas_size).has_point(at_position)

func _drop_data(at_position : Vector2, data) -> void:
	if data is Dictionary and data.get("type") == "shading_reference":
		ShadingBackground.place(ProjectsManager.current_project, data.get("panel"), at_position)
		return
	var bucket = ToolsManager.get_tool("Bucket Tool")
	if bucket:
		bucket.fill_with_color(at_position, data)
