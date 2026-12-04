extends Node


signal color_changed(color, button)
signal tool_changed(assigned_tool)

var active_canvas : Dictionary
var pen_pressure := 1.0
var horizontal_mirror := false
var vertical_mirror := false
var pixel_perfect := false
var selected_tool_color := Color("0086cf")
## Highlight of the active layer (the one tools apply to), in the graph and the layers tree.
var active_layer_color := Color("ffa41b")
var effect_scaling_factor : float = 1.0
var current_color1 : Color
var current_color2 : Color
var TOOLS : Array[ToolBase] = [
	preload("res://src/tools/select_tool.gd").new(),
	preload("res://src/tools/move_tool.gd").new(),
	preload("res://src/tools/rotate_tool.gd").new(),
	preload("res://src/tools/scale_tool.gd").new(),
	preload("res://src/tools/crop_tool.gd").new(),
	preload("res://src/tools/brush_tool.gd").new(),
	preload("res://src/tools/paint_draw_tool.gd").new(), # Painting mode only
	preload("res://src/tools/paint_erase_tool.gd").new(), # Painting mode only
	preload("res://src/tools/gradient_tool.gd").new(),
	#preload("res://src/tools/brush_clone_tool.gd").new(),
	preload("res://src/tools/bucket_tool.gd").new(),
	preload("res://src/tools/color_picker_tool.gd").new(),
	preload("res://src/tools/selection_tool.gd").new(),
	preload("res://src/tools/undo_tool_button.gd").new(),
	preload("res://src/tools/redo_tool_button.gd").new(),
	preload("res://src/tools/context_menu_tool.gd").new(),
	preload("res://src/tools/layers_menu_tool.gd").new(),
	preload("res://src/tools/properties_menu_tool.gd").new(),
	preload("res://src/tools/drawer_menu_tool.gd").new(),
]

signal painting_mode_changed(on : bool)
## The toolbar in painting mode (View > Painting mode), by tool_name.
const PAINTING_MODE_TOOLS := ["Draw", "Erase", "undo", "redo", "layers_panel", "toggle_drawer"]
## Tools only painting mode shows.
const PAINTING_MODE_ONLY_TOOLS := ["Draw", "Erase"]
## Painting mode: a calm view for painting, with only the tools above. Set it through the editor
## (MainWindow.set_painting_mode), which also hides the panels.
var painting_mode : bool = false:
	set(on):
		if on == painting_mode:
			return
		painting_mode = on
		var tool_name : String = current_tool.tool_name if current_tool else ""
		if on and !(tool_name in PAINTING_MODE_TOOLS):
			select_tool("Draw")
		elif !on and tool_name in PAINTING_MODE_ONLY_TOOLS:
			select_tool("Brush Tool")
		painting_mode_changed.emit(on)
## Controls drawn over the canvas view (the painting mode sliders): pressing on them doesn't use
## the tools.
var canvas_overlays : Array[Control] = []

## Whether the toolbar shows the tool now.
func is_tool_shown(tool : ToolBase) -> bool:
	if painting_mode:
		return tool.tool_name in PAINTING_MODE_TOOLS
	return !(tool.tool_name in PAINTING_MODE_ONLY_TOOLS)

func select_tool(p_tool_name : String) -> void:
	var tool := get_tool(p_tool_name)
	if tool:
		assign_tool(p_tool_name, TOOLS.find(tool))

func is_over_canvas_overlay(at = null) -> bool:
	for overlay in canvas_overlays:
		if is_instance_valid(overlay) and overlay.is_visible_in_tree() \
				and overlay.get_global_rect().has_point(overlay.get_global_mouse_position() if at == null else at):
			return true
	return false

var current_tool : ToolBase
var shortcut_tool : ToolBase
## Set while the canvas view uses the mouse itself (dragging a guide): tools ignore it.
var input_blocked : bool = false
## The last current tool with colors (brush, bucket, gradient): the color picker sets its color.
var last_color_tool : ToolBase
var current_project : Project
var camera : Camera2D
@export var smooth_mode : bool = false
var current_mouse_position : Vector2
## The last left press on the canvas came from a finger (touch emulated as mouse).
var last_press_was_touch : bool = false
var previous_mouse_position : Vector2
var mouse_position_delta : Vector2

func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	if shortcut_tool != null: shortcut_tool.draw_preview(image_view, mouse_position)
	if current_tool != null: current_tool.draw_preview(image_view, mouse_position)
	
	

func handle_image_input(event) -> bool:
	
	if event is InputEventKey: return false

	if !current_project:
		return false

	# A second finger means pinch/pan, not drawing.
	if (event is InputEventScreenTouch and event.pressed and event.index > 0) \
	or event is InputEventMagnifyGesture or event is InputEventPanGesture:
		for tool in [current_tool, shortcut_tool]:
			if tool and tool.has_method("multi_touch_started"):
				tool.multi_touch_started()
	
	
	if current_project.layers_container.selected_layers.is_empty():
		return false
	
	
	if event is InputEventMouseMotion:
#		current_tool.selection = selection  # Needed because Image Script tool does not normally use clicks
		# I better just fetch it from the Workspace but also ehhhh incapsulation
		if current_tool != null: current_tool.mouse_moved(event)
		if shortcut_tool != null: shortcut_tool.mouse_moved(event)

	elif event is InputEventMouseButton:
		if current_tool:
	#		current_tool.selection = selection
			current_tool.mouse_pressed(
				event,
				current_project.layers_container.selected_layers[0],
			)
		if shortcut_tool:
			shortcut_tool.mouse_pressed(
				event,
				current_project.layers_container.selected_layers[0],
			)
		if current_tool:
			if current_tool.image_hide_mode != 2:
				for layer in current_project.layers_container.selected_layers:
					layer.main_object.self_modulate.a = 1.0
		if current_tool:
			if event.pressed && current_tool.image_hide_mode == 1:
				for layer in current_project.layers_container.selected_layers:
					layer.main_object.self_modulate.a = 0.0

	return true
func _process(_delta):
	current_project = ProjectsManager.current_project
	if !current_project:
		return
	# Per-frame work that doesn't depend on the mouse being over the canvas
	for tool in TOOLS:
		if tool.touch_drag_released(): # Hold and drag on touch: lifting the finger confirms, anywhere
			tool.confirm_tool()
	if current_tool and current_tool.has_method("update_every_frame"):
		current_tool.update_every_frame()
	var left_mouse_cursor_visible : bool = false
	if input_blocked:
		mt_globals.main_window.left_cursor.visible = false
		return
	# Over the sliders the canvas isn't used, unless a stroke is going on (it ends wherever)
	var over_overlay := is_over_canvas_overlay() and !(current_tool and current_tool.tool_active)
	for c in active_canvas.values():
		if c == true and !over_overlay:
			left_mouse_cursor_visible = mt_globals.show_left_tool_icon
			# A click that confirms active tools (e.g. moving with the G shortcut) must not
			# also start the current tool, so only the active tools get it.
			# Alt+click picks a color for the current tool instead of using it
			if Input.is_action_just_pressed("mouse_left") and Input.is_key_pressed(KEY_ALT) \
					and current_tool and "drawing_color1" in current_tool and !current_tool.tool_active:
				pick_color(current_mouse_position, current_tool)
				break
			var active_tools : Array[ToolBase] = []
			if Input.is_action_just_pressed("mouse_left"):
				active_tools = TOOLS.filter(func(tool): return tool.tool_active)
			for tool in (active_tools if !active_tools.is_empty() else TOOLS):
				tool.shortcut_pressed()
			break
	mt_globals.main_window.left_cursor.visible = left_mouse_cursor_visible
func _input(_event):
	if Input.is_key_pressed(KEY_SHIFT):
		effect_scaling_factor = 0.25
	else:
		effect_scaling_factor = 1.0


func assign_tool(_p_name: String, button: int) -> void:
	if TOOLS[button].tool_name == "add_layer" or\
	TOOLS[button].tool_name == "layer_properties" or\
	TOOLS[button].tool_name == "toggle_drawer" or\
	TOOLS[button].tool_name == "layers_panel" or\
	TOOLS[button].tool_name == "undo" or\
	TOOLS[button].tool_name == "redo":
		TOOLS[button].enable_tool()
		return
	current_tool = TOOLS[button]
	if "drawing_color1" in current_tool:
		last_color_tool = current_tool
	emit_signal("tool_changed",current_tool)
	update_tool_cursors()


func update_tool_cursors() -> void:
	var cursor_icon = current_tool.tool_icon
	mt_globals.main_window.left_cursor.texture = cursor_icon
	



## Layers brushes and fills paint on: raster (pixels) and vector brush layers.
func is_paintable(layer : base_layer) -> bool:
	return layer != null and (layer.type == base_layer.LAYER_TYPE.RASTER or layer.type == base_layer.LAYER_TYPE.BRUSH)

## The layer to paint on: the active one if it can be painted, else the first paintable layer,
## else a new raster layer.
func get_paint_layer() -> base_layer:
	var selected := ToolsManager.current_project.layers_container.selected_layers
	if selected.is_empty() or !is_paintable(selected[0]):
		select_or_create_paint_layer()
	return ToolsManager.current_project.layers_container.selected_layers[0]

func select_or_create_paint_layer():
	for layer in ToolsManager.current_project.layers_container.layers:
		if is_paintable(layer):
			ToolsManager.current_project.layers_container.selected_layers.insert(0, layer)
			return
	if !ProjectsManager.current_project:
		return
	var new_layer := raster_layer.new()
	new_layer.init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
	ToolsManager.current_project.layers_container.selected_layers.insert(0, new_layer)

func get_tool(p_tool_name : String) -> ToolBase:
	for tool in TOOLS:
		if tool.tool_name == p_tool_name:
			return tool
	return null

## The color shown at a canvas position (or the active paint layer's color there), with straight
## alpha. Reads the pixels back from the GPU, so only on clicks, not every frame.
## [param canvas_image]: a picture of the canvas read earlier (for many samples in a row).
func sample_color(canvas_position : Vector2, from_active_layer : bool = false, canvas_image : Image = null) -> Color:
	var image : Image = canvas_image
	var layer := current_project.layers_container.get_active_layer() if current_project else null
	if from_active_layer and layer is raster_layer:
		image = layer.get_image()
	elif image == null:
		image = mt_globals.main_window.app_render.get_texture().get_image()
	if from_active_layer and layer is raster_layer:
		canvas_position = layer.canvas_to_local(canvas_position) # The layer may be moved or rotated
	var pixel := Vector2i(canvas_position.floor())
	if pixel.x < 0 or pixel.y < 0 or pixel.x >= image.get_width() or pixel.y >= image.get_height():
		return Color(0, 0, 0, 0)
	var color := image.get_pixelv(pixel)
	if color.a > 0.0: # Stored premultiplied
		color = Color(color.r / color.a, color.g / color.a, color.b / color.a, color.a)
	return color

## Picks the color at the position into a tool's color (drawing_color1 by default).
func pick_color(canvas_position : Vector2, tool : ToolBase, from_active_layer : bool = false, property : String = "drawing_color1") -> Color:
	var color := sample_color(canvas_position, from_active_layer)
	if color.a <= 0.0:
		return color # Nothing there, keep the tool's color
	color.a = 1.0 # The tool's opacity setting handles transparency
	tool.set(property, color)
	tool.changed.emit()
	return color
