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
	preload("res://src/tools/stroke_edit_tool.gd").new(),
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
## The canvas views (graphs register themselves): a finger landing anywhere else never presses
## on the canvas, even while the canvas still counts as hovered (touch moves the pointer late).
var canvas_views : Array[Control] = []

## Whether the toolbar shows the tool now.
func is_tool_shown(tool : ToolBase) -> bool:
	if painting_mode:
		return tool.tool_name in PAINTING_MODE_TOOLS
	return !(tool.tool_name in PAINTING_MODE_ONLY_TOOLS)

func select_tool(p_tool_name : String) -> void:
	var tool := get_tool(p_tool_name)
	if tool:
		assign_tool(p_tool_name, TOOLS.find(tool))

## Whether a window position is on a canvas view, not on something drawn over it.
func is_on_canvas_view(at : Vector2) -> bool:
	if is_over_canvas_overlay(at):
		return false
	for view in canvas_views:
		if is_instance_valid(view) and view.is_visible_in_tree() and view.get_global_rect().has_point(at):
			return true
	return false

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

# -----------------------------------------------------------------------
#   Finger presses wait a moment: a second finger makes them a gesture
# -----------------------------------------------------------------------

## A finger press on the canvas starts the tool only after this long, or as soon as the finger
## moves or lifts: a second finger within it makes it a gesture (pinch, pan, two-finger tap) and
## the tool never starts. Tools ask canvas_press_started() instead of reading the press.
const TOUCH_PRESS_DELAY_MSEC := 90
## How far (screen pixels) the finger moves before the press counts at once (a stroke).
const TOUCH_PRESS_SLOP := 8.0
var _fingers : Dictionary = {} # Touch index -> where it landed (screen)
var _touch_press_pending : bool = false
var _touch_press_since : int = 0
var _touch_gesture : bool = false # Two or more fingers since the first one landed
var _press_frame : int = -1 # The frame a held finger press counts as pressed
var _release_after_press : bool = false # The finger lifted before its press counted
## The frame a finger landed off the canvas (on the toolbar, a panel): its press isn't the canvas'.
var _off_canvas_press_frame : int = -1
## Canvas position where the finger landed (set by the canvas on the press): strokes start
## there, not where the press counted.
var touch_press_position : Vector2 = Vector2.INF
## Run when a held finger press counts (e.g. picking the layer under it), dropped for gestures.
var _on_touch_press : Array[Callable] = []

## True on the frame a left press on the canvas starts tools: a mouse click at once, a finger
## once it's clearly not the start of a gesture (see TOUCH_PRESS_DELAY_MSEC).
## Whether the current tool uses G / R / S and Delete itself right now (see ToolBase.owns_edit_keys).
func current_tool_owns_edit_keys() -> bool:
	return current_tool != null and current_tool.owns_edit_keys()

func canvas_press_started() -> bool:
	if Input.is_key_pressed(KEY_SPACE) and Input.is_key_pressed(KEY_SHIFT):
		return false # Shift+Space + drag turns the view (Camera2D)
	if _press_frame == Engine.get_process_frames():
		return true
	if _off_canvas_press_frame == Engine.get_process_frames():
		return false
	if _touch_press_pending or _touch_gesture:
		return false
	return Input.is_action_just_pressed("mouse_left")

## Where a stroke started by this press begins: where the finger landed, or the pointer.
func press_position() -> Vector2:
	if _press_frame == Engine.get_process_frames() and touch_press_position != Vector2.INF:
		return touch_press_position
	return current_mouse_position

## For the canvas: something to do once the press counts (at once for a mouse press). Godot sends
## a finger's emulated mouse press before the touch itself, so the canvas says which it was.
func when_press_counts(action : Callable, from_touch : bool) -> void:
	if from_touch:
		_on_touch_press.append(action)
	else:
		action.call()

func _watch_touches(event : InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_fingers[event.index] = event.position
			if _fingers.size() == 1 and !is_on_canvas_view(event.position):
				# E.g. dragging a color from the toolbar: never a press on the canvas
				_off_canvas_press_frame = Engine.get_process_frames()
				_touch_press_pending = false
				_touch_gesture = false
				_on_touch_press.clear()
			elif _fingers.size() == 1:
				_touch_press_pending = true
				_touch_press_since = Time.get_ticks_msec()
				_touch_gesture = false
			else: # A gesture: the first finger never meant to use the tool
				_touch_press_pending = false
				_touch_gesture = true
				_on_touch_press.clear()
		else:
			_fingers.erase(event.index)
			if _touch_press_pending: # A quick tap still counts
				_release_after_press = true
				_count_touch_press()
			if _fingers.is_empty():
				_touch_gesture = false
	elif event is InputEventScreenDrag and _touch_press_pending and _fingers.has(event.index):
		if event.position.distance_to(_fingers[event.index]) > TOUCH_PRESS_SLOP:
			_count_touch_press()

func _count_touch_press() -> void:
	_touch_press_pending = false
	_press_frame = Engine.get_process_frames()
	for action in _on_touch_press:
		action.call()
	_on_touch_press.clear()

## The press counted after the finger was already lifted: tools waiting for the release get it.
func _send_late_release() -> void:
	_release_after_press = false
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.device = InputEvent.DEVICE_ID_EMULATION
	release.position = current_mouse_position
	handle_image_input(release)

func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	if shortcut_tool != null: shortcut_tool.draw_preview(image_view, mouse_position)
	if current_tool != null: current_tool.draw_preview(image_view, mouse_position)
	
	

func handle_image_input(event) -> bool:
	
	if event is InputEventKey: return false
	# A canceled touch (Android turns a long press into a right click) isn't a release: the stroke
	# isn't done, the finger may be picking a color instead (see CanvasTouchGestures)
	if event is InputEventMouseButton and event.canceled: return false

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

	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT \
			and event.device != InputEvent.DEVICE_ID_EMULATION and current_tool \
			and !TOOLS.any(func(t): return t.uses_right_click()):
		# A real right click (a long press on touch screens picks a color) while no tool uses it:
		# the current tool's quick actions
		QuickActionsMenu.open(current_tool, mt_globals.main_window.get_global_mouse_position())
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
	if _release_after_press and _press_frame < Engine.get_process_frames():
		_send_late_release() # The frame after a tap's press counted
	if _touch_press_pending and Time.get_ticks_msec() - _touch_press_since >= TOUCH_PRESS_DELAY_MSEC:
		_count_touch_press()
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
	_update_effect_scaling() # (Also when the window loses the keyboard: no event comes then)
	var over_overlay := is_over_canvas_overlay() and !(current_tool and current_tool.tool_active)
	for view in active_canvas:
		if active_canvas[view] and is_instance_valid(view) and window_has_keys(view.get_window()) and !over_overlay:
			left_mouse_cursor_visible = mt_globals.show_left_tool_icon
			# A click that confirms active tools (e.g. moving with the G shortcut) must not
			# also start the current tool, so only the active tools get it.
			# Alt+click picks a color for the current tool instead of using it
			if Input.is_action_just_pressed("mouse_left") and Input.is_key_pressed(KEY_ALT) \
					and current_tool and "drawing_color1" in current_tool and !current_tool.tool_active:
				pick_color(current_mouse_position, current_tool)
				break
			var active_tools : Array[ToolBase] = []
			if canvas_press_started():
				active_tools = TOOLS.filter(func(tool): return tool.tool_active)
			for tool in (active_tools if !active_tools.is_empty() else TOOLS):
				tool.shortcut_pressed()
			break
	mt_globals.main_window.left_cursor.visible = left_mouse_cursor_visible
func _input(event):
	_watch_touches(event)
	if event is InputEventMouseButton and event.pressed:
		_windows_with_keys[get_window()] = true # (A click gives the window the keyboard)
	_update_effect_scaling()

## Per window, whether it has the keyboard: false from its focus_exited (another window, e.g. a
## floating panel, took it) to its focus_entered. Not Window.has_focus(): it can say false for a
## window in use on some systems.
var _windows_with_keys := {}

func window_has_keys(window : Window) -> bool:
	if !_windows_with_keys.has(window):
		_windows_with_keys[window] = true
		window.focus_entered.connect(func(): _windows_with_keys[window] = true)
		window.focus_exited.connect(func(): _windows_with_keys[window] = false)
		window.tree_exiting.connect(func(): _windows_with_keys.erase(window))
	return _windows_with_keys[window]

## Shift slows moves down and smooths strokes, only for work on the canvas: Shift held while typing
## in another panel or window isn't for the tools.
func _update_effect_scaling() -> void:
	var for_canvas := is_canvas_hovered() or (current_tool != null and current_tool.tool_active)
	effect_scaling_factor = 0.25 if for_canvas and Input.is_key_pressed(KEY_SHIFT) else 1.0

## Whether the mouse is over a canvas view whose window has the keyboard. Tools listen to keys only
## then: Input's key state is shared by every window, so keys typed in a floating panel, or with
## the mouse over another panel, would otherwise reach them.
func is_canvas_hovered() -> bool:
	for view in active_canvas:
		if active_canvas[view] and is_instance_valid(view) and window_has_keys(view.get_window()):
			return true
	return false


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
	



## Layers brushes and fills paint on: paint layers with their Paint node (pixels; see
## base_layer.has_template_node) and vector brush layers.
func is_paintable(layer : base_layer) -> bool:
	return layer != null and ((layer.type == base_layer.LAYER_TYPE.RASTER and layer.has_template_node()) or layer.type == base_layer.LAYER_TYPE.BRUSH)

## The layer to paint on: the active one if it can be painted, else the first paintable layer,
## else a new raster layer. Switching to another layer selects only it, so the layers that were
## selected (and what other tools would apply to) don't stay selected under it.
func get_paint_layer() -> base_layer:
	var selected := ToolsManager.current_project.layers_container.selected_layers
	if selected.is_empty() or !is_paintable(selected[0]):
		select_or_create_paint_layer()
	return ToolsManager.current_project.layers_container.selected_layers[0]

func select_or_create_paint_layer():
	var container : layers_manager = ToolsManager.current_project.layers_container
	for layer in container.layers:
		if is_paintable(layer):
			_select_only(container, layer)
			return
	if !ProjectsManager.current_project:
		return
	var new_layer := raster_layer.new()
	new_layer.init(container.get_unused_layer_name(), ProjectsManager.current_project)
	_select_only(container, new_layer)

func _select_only(container : layers_manager, layer : base_layer) -> void:
	container.selected_layers.clear()
	container.selected_layers.append(layer)
	container._on_layers_changed()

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
