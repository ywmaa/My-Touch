extends MarginContainer
class_name MainWindow
var quitting : bool = false

var recent_files = []

var current_tab = null

var updating : bool = false
var need_update : bool = false

#@onready var projects = $VBoxContainer/ProjectTabs
@onready var app_render : SubViewport = $AppRender
## The canvas as the view shows it: the same scene as app_render (shared World2D) plus the
## reference layers, which draw on a render layer app_render skips (reference_layer.RENDER_LAYER).
## So exports, thumbnails, fills and the color picker, which all read app_render, never see them.
## It only renders while the project shows a reference layer; else the view shows app_render.
var view_render : SubViewport
## Records the current project's timelapse (see Timelapse).
var timelapse : Timelapse

func _setup_view_render() -> void:
	# (Neither draws the layers under post-process layers: those show them, see post_process_layer)
	app_render.canvas_cull_mask = 0xFFFFFFFF & ~reference_layer.RENDER_LAYER & ~post_process_layer.ALL_POST_BITS
	view_render = SubViewport.new()
	view_render.name = "ViewRender"
	view_render.disable_3d = true
	view_render.transparent_bg = true
	view_render.snap_2d_transforms_to_pixel = app_render.snap_2d_transforms_to_pixel
	view_render.snap_2d_vertices_to_pixel = app_render.snap_2d_vertices_to_pixel
	view_render.world_2d = app_render.world_2d
	view_render.canvas_cull_mask = 0xFFFFFFFF & ~post_process_layer.ALL_POST_BITS
	view_render.render_target_update_mode = SubViewport.UPDATE_DISABLED
	app_render.add_child(view_render) # Inside, like the paint layers' viewports

## The render the canvas view shows this frame (see view_render).
func shown_render() -> SubViewport:
	if view_render == null or !ShadingBackground.has_shown_reference(ProjectsManager.current_project):
		if view_render:
			view_render.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return app_render
	view_render.size = app_render.size
	view_render.msaa_2d = app_render.msaa_2d
	view_render.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	return view_render
@export var collapsible : CollapsibleContainer
@onready var layout : DockableContainer = $VBoxContainer/Layout
const SAVED_LAYOUT_PATH := "user://layout.tres"
var library
var brushes

const FPS_LIMIT_MIN = 20
const FPS_LIMIT_MAX = 500
const IDLE_FPS_LIMIT_MIN = 1
const IDLE_FPS_LIMIT_MAX = 100

const RECENT_FILES_COUNT = 15

const THEMES = [ "Dark", "Blue", "Light", "OLED" ]
const EXPORT_TYPES = [ "png", "jpeg"]

const MENU = [
	{ menu="File/New Layer", command="create_add_context_menu", shortcut="Shift+A" },
	{ menu="File/New Resource", command="create_add_resource_context_menu", shortcut="Shift+A" },
	{ menu="File/New Project", command="new_project", shortcut="Control+N" },
	{ menu="File/Load", command="load_project", shortcut="Control+O" },
	{ menu="File/Load recent", submenu="load_recent", standalone_only=true },
	{ menu="File/Projects...", command="show_projects_window" },
	{ menu="File/Examples", submenu="examples" },
	{ menu="File/-" },
	{ menu="File/Create Custom Brush from Canvas", command="canvas_custom_brush" },
	{ menu="File/-" },
	{ menu="File/Save", command="save_project", shortcut="Control+S" },
	{ menu="File/Save as...", command="save_project_as", shortcut="Control+Shift+S" },
	{ menu="File/Save all...", command="save_all_projects", config="project_tabs" }, # Only with several projects open
	{ menu="File/Pack Project as ZIP...", command="pack_project" }, # One zip with the project's data, to move or share it
	{ menu="File/Auto Save", command="toggle_auto_save", checked="auto_save_on" }, # Preferences' "Save every change"
	{ menu="File/-" },
	{ menu="File/Record Timelapse", command="toggle_record_timelapse", checked="timelapse_recording" }, # This project's (see Timelapse)
	{ menu="File/Delete Timelapse...", command="delete_timelapse" },
	{ menu="File/-" },
	{ menu="File/Export", submenu="export" },
	{ menu="File/Export Timelapse Video...", command="export_timelapse_video" },
	{ menu="File/-" },
	{ menu="File/Open File Location", command="open_file_location" },
	{ menu="File/-" },
	{ menu="File/Close", command="close_project", shortcut="Control+Shift+Q" },
	{ menu="File/Quit", command="quit", shortcut="Control+Q" },

	{ menu="Edit/Undo", command="edit_undo", shortcut="Control+Z" },
	{ menu="Edit/Redo", command="edit_redo", shortcut="Control+Shift+Z" },
	{ menu="Edit/-" },
	{ menu="Edit/Cut", command="edit_cut", shortcut="Control+X" },
	{ menu="Edit/Copy", command="edit_copy", shortcut="Control+C" },
	{ menu="Edit/Paste", command="edit_paste", shortcut="Control+V" },
	{ menu="Edit/Duplicate", command="edit_duplicate", shortcut="Control+D" },
	{ menu="Edit/-" },
	{ menu="Edit/Select All", command="edit_select_all", shortcut="A" },
	{ menu="Edit/Quick Actions", command="quick_actions", shortcut="Control+A" },
	{ menu="Edit/Select None", command="edit_select_none", shortcut="Alt+A" },
	{ menu="Edit/Invert Selection", command="edit_select_invert", shortcut="Control+I" },
	{ menu="Edit/Parent Layer", command="parent_layer", shortcut="Control+P" },
	{ menu="Edit/Trim Paint Layer", command="trim_paint_layer" },
	{ menu="Edit/-" },
	{ menu="Edit/Load Selection", command="edit_load_selection" },
	{ menu="Edit/Save Selection", command="edit_save_selection" },
	{ menu="Edit/-" },
	{ menu="Edit/Set theme", submenu="set_theme" },
	{ menu="Edit/Preferences", command="edit_preferences" },

	{ menu="Image/Scale Image...", command="image_scale" },
	{ menu="Image/Crop to Selection", command="image_crop_to_selection" },
	{ menu="Image/-" },
	{ menu="Image/Flip Canvas Horizontally", command="image_flip_canvas_horizontally" },
	{ menu="Image/Flip Canvas Vertically", command="image_flip_canvas_vertically" },
	{ menu="Image/Rotate Canvas 90° Clockwise", command="image_rotate_canvas_clockwise" },
	{ menu="Image/Rotate Canvas 90° Counterclockwise", command="image_rotate_canvas_counterclockwise" },
	{ menu="Image/Rotate Canvas 180°", command="image_rotate_canvas_half" },
	{ menu="Image/-" },
	{ menu="Image/Flip Layer Horizontally", command="image_flip_layer_horizontally" },
	{ menu="Image/Flip Layer Vertically", command="image_flip_layer_vertically" },
	{ menu="Image/Rotate Layer 90° Clockwise", command="image_rotate_layer_clockwise" },
	{ menu="Image/Rotate Layer 90° Counterclockwise", command="image_rotate_layer_counterclockwise" },

	{ menu="View/Center view", command="view_center", shortcut="C" },
	{ menu="View/Reset zoom", command="view_reset_zoom", shortcut="Control+0" },
	{ menu="View/Show rulers", command="toggle_rulers", checked="rulers_shown", shortcut="Control+Shift+R" },
	{ menu="View/Show guides", command="toggle_guides", checked="guides_shown" },
	{ menu="View/Lock guides", command="toggle_lock_guides", checked="guides_locked" },
	{ menu="View/Snap to guides", command="toggle_snap_to_guides", checked="guides_snap" },
	{ menu="View/Clear guides", command="clear_guides" },
	{ menu="View/-" },
	{ menu="View/Painting mode", command="toggle_painting_mode", checked="painting_mode_on", shortcut="Tab" },
	{ menu="View/Layouts", submenu="layouts" },
	{ menu="View/-" },
	{ menu="View/New floating window", command="new_window", needs_subwindows=true }, # Not on web/Android/iOS: no separate windows
	{ menu="View/New dockable window", command="new_dock_window" },
	{ menu="View/Shading Reference", command="new_shading_reference_window" },
	{ menu="View/Fullscreen", command="fullscreen", checked="is_fullscreen", shortcut="F11"},

	# Hidden for now: only the tutorials are ready
	#{ menu="Help/User manual", command="show_doc", shortcut="F1" },
	#{ menu="Help/Report a bug", command="bug_report" },
	{ menu="Help/Tutorials", submenu="tutorials" },
	#{ menu="Help/-" },
	#{ menu="Help/About", command="about" },
]

@onready var left_cursor: Sprite2D = $LeftCursor

func _input(event: InputEvent) -> void:
	left_cursor.position = get_global_mouse_position() + Vector2(-32, 32)
	# Tab: painting mode on / off. Taken here, before Godot uses Tab to move the focus (the menu
	# shortcut would never see it); in a text field Tab stays the field's.
	if event is InputEventKey and event.keycode == KEY_TAB and event.pressed and !event.echo \
			and !event.ctrl_pressed and !event.alt_pressed and !event.shift_pressed and !event.meta_pressed:
		var focused := get_viewport().gui_get_focus_owner()
		if !(focused is LineEdit or focused is TextEdit):
			get_viewport().set_input_as_handled()
			set_painting_mode(!ToolsManager.painting_mode)
			return
	# Space (toggle_drawer) opens and closes the bottom drawer from anywhere but text fields. Taken
	# here, before the panels: otherwise it would also press the last clicked button.
	if event is InputEventKey and event.is_action_pressed("toggle_drawer", false, true) and !event.shift_pressed: # (Shift+Space: turning the view)
		var focused := get_viewport().gui_get_focus_owner()
		if !(focused is LineEdit or focused is TextEdit):
			get_viewport().set_input_as_handled()
			collapsible.open_tween_toggle()
			return
	# Tool shortcuts only over the canvas: other panels have keys of their own (the Node Editor's M, Shift+D...)
	for tool in ToolsManager.TOOLS if ToolsManager.is_canvas_hovered() else []:
		if tool.tool_button_shortcut == event.as_text() and ToolsManager.is_tool_shown(tool):
			if ToolsManager.current_tool == tool and event is InputEventKey and event.pressed and !event.echo:
				tool.shortcut_repeated()
				continue
			ToolsManager.assign_tool(tool.tool_name,ToolsManager.TOOLS.find(tool))
	if event is InputEventMouseButton and event.pressed:
		close_drawer_if_outside(event.position)

## Touching/clicking outside the bottom drawer closes it, unless the user prefers to keep it open.
## Presses inside popups opened from the drawer (e.g. a color picker) go to those windows, not here.
func close_drawer_if_outside(pos: Vector2) -> void:
	if mt_globals.get_config("keep_drawer_open") or !collapsible.is_opened():
		return
	if collapsible.get_global_rect().has_point(pos):
		return
	# The tools bar opens/toggles the drawer itself, let its buttons handle it
	for tools_bar in find_children("*", "ScrollContainer", true, false):
		if tools_bar.get_script() and tools_bar.get_script().resource_path.ends_with("tools_panel.gd") \
				and tools_bar.is_visible_in_tree() and tools_bar.get_global_rect().has_point(pos):
			return
	collapsible.close_tween()

func _enter_tree():
	mt_globals.main_window = self

var current_screen_sensor : DisplayServer.ScreenOrientation
func _process(_delta):
	#if current_screen_sensor != DisplayServer.screen_get_orientation():
		#current_screen_sensor = DisplayServer.screen_get_orientation()
	if layout._layout.resource_name.contains("touch") and !ToolsManager.painting_mode:
		touch_mode_switch()
	collapsible.custom_minimum_size.x = DisplayServer.window_get_size().x * (1.0-ui_scale)
	var y_minimum_size = DisplayServer.window_get_size().y/ 3.0 * (1.0/ui_scale)
	collapsible.get_node(collapsible.sizing_node).custom_minimum_size.y = y_minimum_size
	if collapsible.is_opened():
		collapsible.custom_minimum_size.y = y_minimum_size
#	layout._update_layout_with_children()
#	print(layout.get_tab_count())


# Called when the node enters the scene tree for the first time.
func _ready():
	_setup_view_render()
	add_child(BusyIndicator.new()) # "Filling…" by the pointer while slow work runs
	timelapse = Timelapse.new() # Records the current project's timelapse as it's worked on
	timelapse.name = "Timelapse"
	WebVideo.setup() # Browsers: starts checking whether they can make MP4s
	add_child(timelapse)
	ProjectsManager.project_switched.connect(_on_project_switched)
	
	## Mobile notch / camera cutout
	if OS.get_name() == "Android" || OS.get_name() ==  "iOS":
		get_window().size_changed.connect(_on_window_size_changed) # Rotation

	## Wider gaps between docked panels on phones, so fingers can grab them to resize
	if OS.get_name() == "Android" || OS.get_name() == "iOS":
		layout.theme = get_touch_layout_theme()

	set_physics_process(false)
	get_tree().set_auto_accept_quit(false)
	
	# No storage permission is requested on Android: projects are saved in the app's own folder,
	# anything outside of it goes through the system picker (see MTStorage).
	if MTStorage.is_web() and !OS.is_userfs_persistent():
		MTStorage._show_message.call_deferred("Storage not available", "This browser doesn't allow saving projects (private mode or blocked storage). Use \"Download…\" when saving to keep your work.")


	if mt_globals.get_config("locale") == "":
		mt_globals.set_config("locale", TranslationServer.get_locale())
	
	on_config_changed()
	get_screen_position()
	
	

	# Restore the window position/size if values are present in the configuration cache
	if mt_globals.config.has_section_key("window", "screen"):
		DisplayServer.window_set_current_screen(mt_globals.config.get_value("window", "screen"))
	if mt_globals.config.has_section_key("window", "maximized"):
		DisplayServer.window_set_mode(mt_globals.config.get_value("window", "maximized"))
	if DisplayServer.window_get_mode() != DisplayServer.WindowMode.WINDOW_MODE_MAXIMIZED:
		if mt_globals.config.has_section_key("window", "position"):
			DisplayServer.window_set_position(mt_globals.config.get_value("window", "position"))
		if mt_globals.config.has_section_key("window", "size"):
			DisplayServer.window_set_size(mt_globals.config.get_value("window", "size"))

	# Restore the theme
	var theme_name : String = "dark"
	if mt_globals.config.has_section_key("window", "theme"):
		theme_name = mt_globals.config.get_value("window", "theme")
	set_app_theme(theme_name)

	
	# Set a minimum window size to prevent UI elements from collapsing on each other.
	DisplayServer.window_set_min_size(Vector2i(1024, 600))
	# Set window title
	DisplayServer.window_set_title(str(ProjectSettings.get_setting("application/config/name") + " v" + str(ProjectSettings.get_setting("application/config/version"))))


#	# Load recent projects
	load_recents()
	# Create menus
	mt_globals.menu_manager.create_menus(MENU, self, $VBoxContainer/TopBar/Menu)
	# Whether AI agents can use the app, and are using it now (click for details)
	var live_indicator := LiveServerIndicator.new()
	$VBoxContainer/TopBar.add_child(live_indicator)
	$VBoxContainer/TopBar.move_child(live_indicator, $VBoxContainer/TopBar/VSeparator.get_index())

	do_load_projects(OS.get_cmdline_args())
	# Started without a project to open: a new canvas, with the start window over it (see
	# start_screen) to pick a draft or recent project instead
	if ProjectsManager.projects.is_empty():
		new_project()
	
	get_viewport().connect("files_dropped", on_files_dropped)
	
	add_child(context_menu)
	
	
	var saved_layout : DockableLayout = ResourceLoader.load(SAVED_LAYOUT_PATH)
	if saved_layout:
		use_layout(saved_layout.clone())
	else:
		print("Warning: Can't User Load Layout")
		if OS.get_name() == "Android" or OS.get_name() == "iOS":
			graph_only_mode()
		else:
			default_mode_switch()
	# A project opened before the layout above came in gets its own back
	_apply_project_layout(ProjectsManager.current_project)
	if mt_globals.get_config("painting_mode"): # Left in painting mode last time
		set_painting_mode(true)
	await get_tree().process_frame
	if !_automated_run():
		start_screen()

## Started by a script or an agent (no one at the screen for the start window).
static func _automated_run() -> bool:
	return ["--run-file", "--live-server", "--describe-md", "--mcp"].any(func(flag): return OS.get_cmdline_user_args().has(flag))

const TOUCH_SPLIT_SEPARATION := 24

## Only overrides the split separation, everything else still comes from the app theme.
func get_touch_layout_theme() -> Theme:
	var touch_theme := Theme.new()
	for split_class in ["HSplitContainer", "VSplitContainer"]:
		touch_theme.set_constant("separation", split_class, TOUCH_SPLIT_SEPARATION)
	return touch_theme

var context_menu : PopupMenu = PopupMenu.new()

func create_add_context_menu(pos: Vector2 = get_global_mouse_position()):
	context_menu.clear()
	context_menu.add_item("Import Image")
	context_menu.add_item("Load Project As Image")
	context_menu.add_separator()
	context_menu.add_item("Paint Layer", 8)
	context_menu.add_item("Vector Brush Layer", 3)
	context_menu.add_item("Gradient Layer", 7)
	context_menu.add_item("Light Layer", 9)
	context_menu.add_item("3D Light Layer (real shadows on a backdrop)", 11)
	context_menu.add_item("Post-process Layer (effects on the layers below)", 10)
	context_menu.add_separator()
	context_menu.add_item("Text Layer", 5)
	context_menu.add_item("Selection Layer", 6)
	context_menu.add_item("Layer Object (no kind: add nodes in the Node Editor)", 12)

	_use_context_menu_handler(add_context_menu_item_pressed)
	context_menu.position = pos
	context_menu.visible = true

## The layer and resource menus share one PopupMenu, only one handler may be connected.
func _use_context_menu_handler(handler: Callable):
	for other in [add_context_menu_item_pressed, add_resource_context_menu_item_pressed]:
		if other != handler and context_menu.id_pressed.is_connected(other):
			context_menu.id_pressed.disconnect(other)
	if !context_menu.id_pressed.is_connected(handler):
		context_menu.id_pressed.connect(handler)

func add_context_menu_item_pressed(id: int):
	var container : layers_manager = ProjectsManager.current_project.layers_container if ProjectsManager.current_project else null
	var before : Array = container.layers.duplicate() if container else []
	_add_layer_from_menu(id)
	# New layers made right here are one undo step each (imports finish later, on their own), and
	# the new one is selected, as the Layers panel's + button does
	if container and id in [3, 5, 6, 7, 8, 9, 10, 11, 12]:
		for layer in container.layers:
			if !before.has(layer):
				container.record_added_layer(layer)
				ProjectsManager.select_none()
				container.select_layer(layer)

func _add_layer_from_menu(id: int):
	match id:
		0: #import image
			if !ProjectsManager.current_project:
				return
			import_image()
		1: #project layer
			if !ProjectsManager.current_project:
				return
			edit_load_project_as_image()
		3: #project layer
			if !ProjectsManager.current_project:
				return
			object_layer.new(base_layer.LAYER_TYPE.BRUSH).init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		5: #text layer
			if !ProjectsManager.current_project:
				return
			object_layer.new(base_layer.LAYER_TYPE.TEXT).init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		6: #selection layer
			if !ProjectsManager.current_project:
				return
			# The current pixel selection's boundary, else the whole canvas
			var cropped := selection_layer.mask_from_selection(ProjectsManager.current_project.selection)
			selection_layer.new().init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project,
				null, cropped[0] if !cropped.is_empty() else null, cropped[1] if !cropped.is_empty() else Rect2i())
		7: #gradient layer
			if !ProjectsManager.current_project:
				return
			object_layer.new(base_layer.LAYER_TYPE.GRADIENT).init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		12: # Layer Object: no kind, its nodes make it
			if !ProjectsManager.current_project:
				return
			object_layer.new().init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		11: # 3D light layer
			if !ProjectsManager.current_project:
				return
			light_3d_layer.new().init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		9: # light layer
			if !ProjectsManager.current_project:
				return
			light_layer.new().init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		8: # paint layer (pixels)
			if !ProjectsManager.current_project:
				return
			object_layer.new(base_layer.LAYER_TYPE.RASTER).init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)
		10: # post-process layer (effects on what's below)
			if !ProjectsManager.current_project:
				return
			post_process_layer.new().init(ProjectsManager.current_project.layers_container.get_unused_layer_name(), ProjectsManager.current_project)

func create_add_resource_context_menu(pos: Vector2 = get_global_mouse_position()):
	context_menu.clear()
	context_menu.add_item("New Custom Brush")
	
	_use_context_menu_handler(add_resource_context_menu_item_pressed)
	context_menu.position = pos
	context_menu.visible = true

func add_resource_context_menu_item_pressed(id: int):
	match id:
		0: #import image
			if !ProjectsManager.current_project:
				return
			_import_brush_image()

## Picks an image and adds it to the brush library (custom brushes, kept for every project), then
## paints with it.
func _import_brush_image() -> void:
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.add_filter("*.png,*.jpg,*.jpeg,*.webp,*.svg,*.tga;Images")
	dialog.system_picker = true
	add_child(dialog)
	var files = await dialog.select_files()
	if files.is_empty():
		return
	var image := MTStorage.load_image(files[0])
	if image == null or image.is_empty():
		return
	_use_brush(BrushLibrary.add_custom(image, MTStorage.image_file_name(files[0]).get_basename()))

func _use_brush(brush : brush_texture_resource) -> void:
	for tool in ToolsManager.TOOLS:
		if tool.tool_name == "Brush Tool":
			tool.current_brush_texture_resource = brush

func open_edit_resource_popup(resource: base_resource) -> void:
	var popup := PopupPanel.new()
	#popup.always_on_top = true
	popup.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_PRIMARY_SCREEN
	popup.size = Vector2(500, 500)
	var editor : ResourceInspector = preload("res://UI/windows/resource_dialog/ResourceInspector.tscn").instantiate()
	add_child(popup)
	popup.add_child(editor)
	editor.current_resource = resource
	popup.show()

func canvas_custom_brush() -> void:
	if !ProjectsManager.current_project:
		return
	var rendering_window : Viewport = $AppRender
	# Wait until the frame has finished before getting the texture.
	await RenderingServer.frame_post_draw
	var image : Image = rendering_window.get_texture().get_image()
	_use_brush(BrushLibrary.add_custom(image, "canvas brush")) # In the brush library, for every project
var popup : PopupPanel = PopupPanel.new()
func create_temp_properties_panel(pos:Vector2 = get_global_mouse_position()):
	add_child(popup)
	for child in popup.get_children():
		popup.remove_child(child)
		child.queue_free()
	var properties = preload("res://UI/panels/layer_inspector/LayerInspector.tscn").instantiate()
	properties.custom_minimum_size = Vector2(300,300)
	popup.add_child(properties)
	popup.position = pos
	popup.visible = true
func create_temp_layers_panel(pos:Vector2 = get_global_mouse_position()):
	add_child(popup)
	for child in popup.get_children():
		popup.remove_child(child)
		child.queue_free()
	var layers = preload("res://UI/panels/layers/layers.tscn").instantiate()
	layers.custom_minimum_size = Vector2(300,300)
	popup.add_child(layers)
	popup.position = pos
	popup.visible = true

var ui_scale : float = 1.0
## Rotation moves the cutout to another edge. The safe area can catch up a moment after the
## resize, so it's applied again a few frames later.
func _on_window_size_changed() -> void:
	_apply_safe_area()
	for i in 3:
		await get_tree().process_frame
	_apply_safe_area()

## Keeps the UI clear of the camera cutout (phones): margins as big as the parts of the window
## outside the display's safe area. The safe area is in screen pixels, the margins in UI units,
## which the UI scale enlarges (a 104 px cutout made a 156 px band at scale 1.5).
func _apply_safe_area() -> void:
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		return
	var safe_area := DisplayServer.get_display_safe_area()
	var window_size := get_window().size
	var ui_factor := maxf(get_tree().root.content_scale_factor, 0.01)
	var top := maxi(safe_area.position.y, 0)
	var left := maxi(safe_area.position.x, 0)
	var bottom := maxi(window_size.y - safe_area.end.y, 0)
	var right := maxi(window_size.x - safe_area.end.x, 0)
	add_theme_constant_override("margin_top", ceili(top / ui_factor))
	add_theme_constant_override("margin_left", ceili(left / ui_factor))
	add_theme_constant_override("margin_right", ceili(right / ui_factor))
	add_theme_constant_override("margin_bottom", ceili(bottom / ui_factor))

func on_config_changed() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if mt_globals.get_config("vsync") else DisplayServer.VSYNC_DISABLED)
	# Convert FPS to microseconds per frame.
	# Clamp the FPS to reasonable values to avoid locking up the UI.
# warning-ignore:narrowing_conversion
	OS.low_processor_usage_mode_sleep_usec = (1.0 / clamp(mt_globals.get_config("fps_limit"), FPS_LIMIT_MIN, FPS_LIMIT_MAX)) * 1_000_000
	# locale
	var locale = mt_globals.get_config("locale")
	if locale != "" and locale != TranslationServer.get_locale():
		TranslationServer.set_locale(locale)
		get_tree().call_group("updated_from_locale", "update_from_locale")
	
	
	var default_scale : float
	if OS.get_name() == "Android" || OS.get_name() ==  "iOS":
		default_scale = 1.5
	else:
		default_scale = 1.0
		
	ui_scale = mt_globals.get_config("ui_scale")
	if ui_scale <= 0:
		# If scale is set to 0 (auto), scale everything if the display requires it (crude hiDPI support).
		# This prevents UI elements from being too small on hiDPI displays.
		ui_scale = 2 if DisplayServer.screen_get_dpi() >= 192 and DisplayServer.window_get_size().x >= 2048 else default_scale
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	get_tree().root.content_scale_size = Vector2i()
	get_tree().root.content_scale_factor = ui_scale
	_apply_safe_area()
	get_tree().call_group("toolbar_layout", "apply_toolbar_layout") # Side, button size
	
	#collapsible.get_node(collapsible.sizing_node).size.y = 500.0 * (2.1-ui_scale)
	

	
#func get_current_graph_edit() -> MTGraph:
#	var graph_edit = projects.get_current_tab_control()
#	if graph_edit != null and graph_edit.has_method("get_graph_edit"):
#		return graph_edit.get_graph_edit()
#	return null

func _notification(what : int) -> void:
	match what:
		MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT:
			# Limit FPS to decrease CPU/GPU usage while the window is unfocused.
# warning-ignore:narrowing_conversion
			OS.low_processor_usage_mode_sleep_usec = (1.0 / clamp(mt_globals.get_config("idle_fps_limit"), IDLE_FPS_LIMIT_MIN, IDLE_FPS_LIMIT_MAX)) * 1_000_000
		MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN:
			# Return to the normal FPS limit when the window is focused.
# warning-ignore:narrowing_conversion
			OS.low_processor_usage_mode_sleep_usec = (1.0 / clamp(mt_globals.get_config("fps_limit"), FPS_LIMIT_MIN, FPS_LIMIT_MAX)) * 1_000_000
		MainLoop.NOTIFICATION_APPLICATION_RESUMED:
			refresh_after_resume()
		1006: # NOTIFICATION_WM_QUIT_REQUEST
			await get_tree().process_frame
			quit()

## Coming back to the app (e.g. from the Android file/folder picker): the drawing surface is
## recreated, but low processor mode only redraws on changes, which can leave a black screen.
## Draw continuously for a moment, and drop an on-screen keyboard that no text field asked for.
const RESUME_REDRAW_TIME := 1.0
func refresh_after_resume() -> void:
	OS.low_processor_usage_mode = false
	get_tree().create_timer(RESUME_REDRAW_TIME).timeout.connect(func():
		OS.low_processor_usage_mode = ProjectSettings.get_setting("application/run/low_processor_mode", true))
	var focus_owner := get_viewport().gui_get_focus_owner()
	if !(focus_owner is LineEdit or focus_owner is TextEdit):
		DisplayServer.virtual_keyboard_hide()

# -----------------------------------------------------------------------
#                             File menu
# -----------------------------------------------------------------------

func new_project() -> void:
	ProjectsManager.new_project()


func load_project() -> void:
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.add_filter("*.mt.tres;My Touch text files")
	dialog.add_filter("*.zip;My Touch project package")
	add_child(dialog)
	dialog.current_dir = get_project_dialog_dir()
	var files = await dialog.select_files()
	if files.size() > 0:
		do_load_projects(files)

## Folder the project open dialogs start in.
func get_project_dialog_dir() -> String:
	var dir : String = mt_globals.config.get_value("path", "project", "")
	if dir == "" or !DirAccess.dir_exists_absolute(dir):
		return MTStorage.projects_dir()
	return dir

func do_load_projects(filenames) -> void:
	var file_name : String = ""
	for f in filenames:
		if MTStorage.is_saf(f):
			if !MTStorage.file_exists(f):
				continue
			do_load_project(f)
			continue
		var file = FileAccess.open(f, FileAccess.READ)
		if file == null:
			continue
		file_name = file.get_path_absolute()
		file = null
		do_load_project(file_name)
	if file_name != "":
		mt_globals.config.set_value("path", "project", file_name.get_base_dir())

func do_load_project(file_name) -> bool:
	var status : bool = false
	match file_name.get_extension():
		"tres":
			status = do_load_mt(file_name)
		"zip": # Project package (e.g. downloaded from the web version), unpack and open it
			var project_path := MTStorage.unpack_project(file_name, MTStorage.package_dest_dir(file_name))
			if project_path == "":
				return false
			return do_load_project(project_path)
	if status:
		add_recent(file_name)
	else:
		remove_recent(file_name)
	return status
func do_load_mt(filename : String) -> bool:
	var name_used = false
	var name_without_path = filename.substr(filename.rfind("/")+1)
	for project in ProjectsManager.projects:
		if project.save_path == filename:
			ProjectsManager.current_project = project
			return true
		if project.save_path.substr(filename.rfind("/")+1) == name_without_path:
			project.name_used = true
			name_used = true
	ProjectsManager.load_file(filename, name_used)
	return true

func create_menu_load_recent(menu) -> void:
	menu.clear()
	if recent_files.is_empty():
		menu.add_item("No items found", 0)
		menu.set_item_disabled(0, true)
	else:
		for i in recent_files.size():
			menu.add_item(MTStorage.display_path(recent_files[i]), i)
		if !menu.is_connected("id_pressed", _on_LoadRecent_id_pressed):
			menu.connect("id_pressed", _on_LoadRecent_id_pressed)

func _on_LoadRecent_id_pressed(id) -> void:
	do_load_project(recent_files[id])

func load_recents() -> void:
	var f = FileAccess.open("user://recent_files.cache", FileAccess.READ)
	if f != null:
		recent_files = JSON.parse_string(f.get_as_text())
		
		f = null

func save_recents() -> void:
	var f = FileAccess.open("user://recent_files.cache", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(recent_files))
	f = null

func add_recent(path, save = true) -> void:
	remove_recent(path, false)
	recent_files.push_front(path)
	while recent_files.size() > RECENT_FILES_COUNT:
		recent_files.pop_back()
	if save:
		save_recents()

func remove_recent(path, save = true) -> void:
	while true:
		var index = recent_files.find(path)
		if index >= 0:
			recent_files.remove_at(index)
		else:
			break
	if save:
		save_recents()

func save_project() -> bool:
	return await ProjectsManager.save()

func save_project_as() -> bool:
	return await ProjectsManager.save_as()

func save_all_projects() -> void:
	for project in ProjectsManager.projects:
		project.save_project()

## Saves the current project and packs it with its data folder into a zip the user picks (the
## web downloads it). File > Open takes it back.
func pack_project() -> void:
	var project : Project = ProjectsManager.current_project
	if !project:
		return
	var zip_name := MTStorage.display_name(project.save_path).trim_suffix(MTStorage.PROJECT_EXTENSION) + ".zip"
	if MTStorage.is_web():
		var temp := "user://_pack_download.zip"
		if project.pack(temp):
			MTStorage.web_download(FileAccess.get_file_as_bytes(temp), zip_name)
		DirAccess.remove_absolute(temp)
		return
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.add_filter("*.zip;Packed My Touch project")
	add_child(dialog)
	dialog.current_dir = ProjectsManager.get_last_project_dir()
	dialog.current_file = zip_name
	var files = await dialog.select_files()
	if files.size() != 1:
		return
	var path : String = files[0]
	if !path.to_lower().ends_with(".zip") and !MTStorage.is_saf(path):
		path += ".zip"
	if !project.pack(path):
		push_error("Couldn't pack the project into " + path)




func create_menu_export(menu : PopupMenu):
	menu.clear()
	for E in EXPORT_TYPES:
		menu.add_item(E)
	if !menu.is_connected("id_pressed", _on_export_id_pressed):
		menu.connect("id_pressed", _on_export_id_pressed)
func _on_export_id_pressed(id) -> void:
	var export_name : String = EXPORT_TYPES[id].to_lower()
	match export_name:
		"png":
			export_png_image()
		"jpeg":
			export_jpeg_image()
const _STRAIGHT_ALPHA_SHADER := "shader_type canvas_item;\nrender_mode blend_disabled, unshaded;\nvoid fragment() {\n\tvec4 c = texture(TEXTURE, UV);\n\tCOLOR = c.a > 0.0 ? vec4(c.rgb / c.a, c.a) : vec4(0.0);\n}\n"

## The canvas picture for image files: with straight colors, as PNG and JPEG store them. The
## canvas keeps its pixels premultiplied (half-transparent red is dark red at half alpha); saved
## as they are, soft edges and blurs came out too dark. A one-off GPU pass divides them back.
func get_canvas_image() -> Image:
	await RenderingServer.frame_post_draw # The latest changes rendered
	var viewport := SubViewport.new()
	viewport.size = app_render.size
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := TextureRect.new()
	rect.texture = app_render.get_texture()
	rect.size = Vector2(app_render.size)
	rect.material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = _STRAIGHT_ALPHA_SHADER
	(rect.material as ShaderMaterial).shader = shader
	viewport.add_child(rect)
	add_child(viewport)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image

func export_png_image():
	if !ProjectsManager.current_project:
		return
	if MTStorage.is_web(): # Browsers can't pick a save location, download it
		MTStorage.web_download((await get_canvas_image()).save_png_to_buffer(), get_export_file_name("png"))
		return
	# Prompt for a target PNG file
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.add_filter("*.png;PNG image file")
	add_child(dialog)
	dialog.current_dir = MTStorage.pictures_dir()
	var files = await dialog.select_files()
	if files.size() != 1:
		return
	(await get_canvas_image()).save_png(files[0])
	
func export_jpeg_image():
	if !ProjectsManager.current_project:
		return
	if MTStorage.is_web(): # Browsers can't pick a save location, download it
		MTStorage.web_download((await get_canvas_image()).save_jpg_to_buffer(), get_export_file_name("jpeg"))
		return
	# Prompt for a target PNG file
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.add_filter("*.jpeg;JPEG image file")
	add_child(dialog)
	dialog.current_dir = MTStorage.pictures_dir()
	var files = await dialog.select_files()
	if files.size() != 1:
		return
	(await get_canvas_image()).save_jpg(files[0])

## File > Export Timelapse Video...: asks for the options (TimelapseExport) and where to save, then
## makes the video with a progress bar (Cancel stops it).
func export_timelapse_video() -> void:
	var project := ProjectsManager.current_project
	if project == null:
		return
	if Timelapse.frame_count(project) == 0:
		$MessageLabel.show_message("No timelapse frames yet: they're recorded as the project is worked on" + ("" if project.record_timelapse else " (File > Record Timelapse is off)"))
		return
	var dialog := preload("res://UI/windows/timelapse_export_dialog/timelapse_export_dialog.gd").new()
	add_child(dialog)
	var options : Dictionary = await dialog.ask(project)
	if !options.ok or !is_instance_valid(project):
		return
	var extension : String = options.format
	# Phones and browsers: made in the app's folder (kept to share it), then saved to the gallery or
	# downloaded. Computers: saved where the user picks.
	var keep_in_app := MTStorage.is_web() or MTStorage.is_android()
	if keep_in_app:
		MTStorage.clear_dir(TIMELAPSE_EXPORTS) # Only the last export is kept
		DirAccess.make_dir_recursive_absolute(TIMELAPSE_EXPORTS)
		options.path = TIMELAPSE_EXPORTS.path_join(get_export_file_name(extension))
	else:
		var file_dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
		file_dialog.min_size = Vector2(500, 500)
		file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.add_filter("*.%s;%s video" % [extension, extension.to_upper()])
		add_child(file_dialog)
		file_dialog.current_dir = MTStorage.pictures_dir()
		file_dialog.current_file = get_export_file_name(extension)
		var files = await file_dialog.select_files()
		if files.size() != 1 or !is_instance_valid(project):
			return
		options.path = files[0]
		if !MTStorage.is_saf(options.path) and options.path.get_extension().to_lower() != extension:
			options.path += "." + extension
	var export := TimelapseExport.new(project, options)
	var progress := _timelapse_progress_popup(export)
	var result : Dictionary = await export.run()
	progress.queue_free()
	if !result.ok:
		$MessageLabel.show_message("Timelapse video not made: " + result.error)
		return
	var mime := "video/mp4" if extension == TimelapseExport.FORMAT_MP4 else "video/x-msvideo"
	var note := ""
	if MTStorage.is_android():
		note = "Saved in the gallery (Movies/My Touch)" if MTShare.save_video_to_gallery(result.path, result.path.get_file(), mime) != "" \
			else "Not saved in the gallery (Android 10 or newer is needed): use Share to keep it"
	elif MTStorage.is_web():
		MTStorage.web_download(FileAccess.get_file_as_bytes(result.path), result.path.get_file())
		note = "Downloaded"
	var share_dialog := preload("res://UI/windows/share_dialog/share_dialog.gd").new()
	add_child(share_dialog)
	share_dialog.show_file("Timelapse video ready", result.path, mime,
		"%s · %d × %d · %.1f s" % [result.path.get_file(), result.width, result.height, result.seconds], note)

## Where phones and browsers make timelapse videos (the last one is kept, to share it).
const TIMELAPSE_EXPORTS := "user://timelapse_exports"

## A small window with the export's progress and a Cancel button, updated every frame.
func _timelapse_progress_popup(export : TimelapseExport) -> PopupPanel:
	var popup := PopupPanel.new()
	popup.exclusive = true
	var box := VBoxContainer.new()
	popup.add_child(box)
	var label := Label.new()
	label.text = "Making the timelapse video..."
	box.add_child(label)
	var bar := ProgressBar.new()
	bar.custom_minimum_size.x = 320
	bar.max_value = 1.0
	bar.step = 0.001
	box.add_child(bar)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_END
	box.add_child(cancel)
	cancel.pressed.connect(export.cancel)
	popup.popup_hide.connect(export.cancel) # (Escape)
	add_child(popup)
	popup.popup_centered()
	var update := func(): bar.value = export.progress
	get_tree().process_frame.connect(update)
	popup.tree_exiting.connect(func(): get_tree().process_frame.disconnect(update))
	return popup

## Project name with [param extension], used for web downloads.
func get_export_file_name(extension: String) -> String:
	var project_name := MTStorage.display_name(ProjectsManager.current_project.save_path).trim_suffix(".mt.tres")
	return (project_name if project_name != "" else "image") + "." + extension

## File > Open File Location: the file manager at the project's file, selected. Drafts and
## unsaved projects live in the app data (user://), which the system only knows by its real path.
func open_file_location():
	var project := ProjectsManager.current_project
	if project == null or project.save_path == "" or MTStorage.is_saf(project.save_path):
		return
	var path := ProjectSettings.globalize_path(project.save_path)
	if !FileAccess.file_exists(path): # Never saved yet: its folder
		path = path.get_base_dir()
	if OS.shell_show_in_file_manager(path) != OK:
		OS.shell_open(path if DirAccess.dir_exists_absolute(path) else path.get_base_dir())
func close_project() -> void:
	ProjectsManager.close_project(ProjectsManager.projects.find(ProjectsManager.current_project))

func quit() -> void:
	if quitting:
		return
	quitting = true
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	dialog.dialog_text = "Quit My Touch?"
	dialog.add_cancel_button("Cancel")
	add_child(dialog)
	if mt_globals.get_config("confirm_quit"):
		var result = await dialog.ask()
		print(result)
		if result == "cancel":
			quitting = false
			return
	if mt_globals.get_config("confirm_close_project"):
		var result = await $VBoxContainer/ProjectTabs.check_save_tabs()
		if !result:
			quitting = false
			return
	dim_window()
	# Save the window position and size to remember it when restarting the application
	mt_globals.config.set_value("window", "screen", DisplayServer.window_get_current_screen())
	mt_globals.config.set_value("window", "maximized", DisplayServer.window_get_mode())
	mt_globals.config.set_value("window", "position", DisplayServer.window_get_position())
	mt_globals.config.set_value("window", "size", DisplayServer.window_get_size())
	# Whatever layout is in use comes back next time (built-in ones too, else an older saved
	# layout would win, and changes made to Default would be lost)
	ResourceSaver.save(get_layout_to_save(), SAVED_LAYOUT_PATH)
	ProjectLayouts.remember(ProjectsManager.current_project, get_layout_to_save())
	ProjectsManager.save_pending_drafts()
	get_tree().quit()
	quitting = false

func dim_window() -> void:
	# Darken the UI to denote that the application is currently exiting
	# (it won't respond to user input in this state).
	modulate = Color(0.5, 0.5, 0.5)

# -----------------------------------------------------------------------
#                             Edit menu
# -----------------------------------------------------------------------
func edit_undo() -> void:
	ProjectsManager.undo()

func edit_undo_is_disabled() -> bool:
	return !ProjectsManager.can_undo()

func edit_redo() -> void:
	ProjectsManager.redo()

func edit_redo_is_disabled() ->  bool:
	return !ProjectsManager.can_redo()

func edit_cut() -> void:
	ProjectsManager.cut()
func edit_copy() -> void:
	ProjectsManager.copy()

func edit_paste() -> void:
	if DisplayServer.clipboard_has_image():
		ProjectsManager.on_import_image_clipboard()
		return
	# Copied files (paths or file:// URIs, e.g. "Copy path" in a file manager) import like dropped ones
	var paths := importable_paths(DisplayServer.clipboard_get())
	if !paths.is_empty():
		open_files(paths)
		return
	ProjectsManager.paste()

const IMPORTABLE_EXTENSIONS := ["tres", "zip", "jpg", "jpeg", "png", "svg", "webp"]

## The existing files My Touch can open in some text: one path or file:// URI per line, quotes allowed.
func importable_paths(text : String) -> PackedStringArray:
	var paths := PackedStringArray()
	for line in text.split("\n", false):
		var path := line.strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
		if path.begins_with("file://"):
			path = path.trim_prefix("file://").uri_decode()
		if path == "" or path.length() > 4096:
			continue
		if MTStorage.is_saf(path):
			if MTStorage.file_exists(path):
				paths.append(path)
		elif path.get_extension().to_lower() in IMPORTABLE_EXTENSIONS and FileAccess.file_exists(path):
			paths.append(path)
	return paths

## Edit > Duplicate / Select All / Select None act on the current tool's selection when it has one
## (Stroke Edit: strokes), else on layers and pixels as before.
func edit_duplicate() -> void:
	if ToolsManager.current_tool_owns_edit_keys() and ToolsManager.current_tool.has_method("duplicate_selection"):
		ToolsManager.current_tool.duplicate_selection()
		return
	ProjectsManager.duplicate_selected()

## The current tool's presets and quick actions at the mouse (Ctrl+A, as Blender's context menus).
func quick_actions() -> void:
	QuickActionsMenu.open_for_current_tool()

func edit_select_all() -> void:
	if ToolsManager.current_tool and ToolsManager.current_tool.has_method("select_all_strokes") and ToolsManager.current_tool.select_all_strokes():
		return
	ProjectsManager.select_all()

func edit_select_none() -> void:
	if ToolsManager.current_tool_owns_edit_keys() and ToolsManager.current_tool.has_method("select_all_strokes"):
		ToolsManager.current_tool._set_selection([])
		return
	ProjectsManager.select_none()

func edit_select_invert() -> void:
	ProjectsManager.select_invert()
func parent_layer() -> void:
	var selected_layers = ProjectsManager.current_project.layers_container.selected_layers
	
	if selected_layers.size() < 2:
		return
	
	for i in selected_layers.size():
		if i == 0:
			continue
		ProjectsManager.current_project.layers_container.add_layer(selected_layers[i], selected_layers[0])
func edit_load_selection() -> void:
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.add_filter("*.mt.tres;My Touch text files")
	add_child(dialog)
	
	dialog.current_dir = get_project_dialog_dir()
	var files = await dialog.select_files()
	if files.size() > 0:
		ProjectsManager.load_selection(files)

func edit_save_selection():
	return await ProjectsManager.save_selection()

func edit_load_project_as_image() -> void:
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.add_filter("*.mt.tres;My Touch text files")
	add_child(dialog)
	dialog.current_dir = get_project_dialog_dir()
	var files = await dialog.select_files()
	if files.size() > 0:
		ProjectsManager.load_project_layer(files)

func set_app_theme(theme_name : String) -> void:
	theme = load("res://UI/theme/"+theme_name+".tres")

func _on_SetTheme_id_pressed(id) -> void:
	var theme_name : String = THEMES[id].to_lower()
	set_app_theme(theme_name)
	mt_globals.config.set_value("window", "theme", theme_name)

func create_menu_set_theme(menu) -> void:
	menu.clear()
	var current : String = mt_globals.config.get_value("window", "theme", "dark")
	for t in THEMES:
		menu.add_radio_check_item(t)
		menu.set_item_checked(menu.item_count - 1, t.to_lower() == current)
	if !menu.is_connected("id_pressed", _on_SetTheme_id_pressed):
		menu.connect("id_pressed", _on_SetTheme_id_pressed)

func edit_preferences() -> void:
	var dialog = load("res://UI/windows/preferences/preferences.tscn").instantiate()
	add_child(dialog)
	dialog.connect("config_changed", on_config_changed)
	dialog.edit_preferences(mt_globals.config)


# -----------------------------------------------------------------------
#                             View menu
# -----------------------------------------------------------------------
signal signal_view_center
signal signal_view_reset_zoom

func view_center() -> void:
	signal_view_center.emit()

func view_reset_zoom() -> void:
	signal_view_reset_zoom.emit()

## The layout as it was before painting mode hid the panels, put back when it ends.
var _layout_before_painting : DockableLayout

## View > Painting mode.
func toggle_painting_mode() -> void:
	set_painting_mode(!ToolsManager.painting_mode)

## Painting mode: only the canvas (no other panels, project tabs or rulers), a toolbar with Draw,
## Erase, undo / redo, the layers and drawer buttons and the colors, and the size and strength
## sliders. Remembered for the next start.
func set_painting_mode(on : bool) -> void:
	if on == ToolsManager.painting_mode:
		return
	if on:
		_layout_before_painting = layout.layout.clone()
		var graph_kept := false
		for tab in layout.get_tabs():
			# The first canvas stays, the other panels hide (dock windows too)
			var is_graph : bool = tab is window_manager and tab.window_button.get_selected_id() == 2 # "Graph"
			layout.set_control_hidden(tab, graph_kept or !is_graph)
			if is_graph and !graph_kept:
				graph_kept = true
		layout.tabs_visible = false
	else:
		layout.tabs_visible = true
		if _layout_before_painting:
			use_layout(_layout_before_painting)
			_layout_before_painting = null
	ToolsManager.painting_mode = on
	mt_globals.set_config("painting_mode", on)
	# The view changes size once the layout has sorted itself (a frame or two): fit after that
	await get_tree().process_frame
	await get_tree().process_frame
	view_center()

func graph_only_mode() -> void:
	set_painting_mode(false) # Picking a layout brings the panels back
	var saved_layout : DockableLayout = load("res://graph_only_layout.tres")
	if saved_layout:
		var clone = saved_layout.clone()
		clone.resource_name = "graph_only_layout"
		use_layout(clone)
	else:
		print("Error: Can't Load Layout")
	view_center()

func touch_mode_switch() -> void:
	set_painting_mode(false)
	var saved_layout : DockableLayout = load("res://touch_editor_layout.tres")
	var saved_layout_vertical : DockableLayout = load("res://vertical_touch_editor_layout.tres")
	if saved_layout and saved_layout_vertical:
		if size.x > size.y and layout._layout.resource_name != "touch_layout":
			var clone = saved_layout.clone()
			clone.resource_name = "touch_layout"
			use_layout(clone)
			view_center()
		if size.x < size.y and layout._layout.resource_name != "vertical_touch_layout":
			var clone = saved_layout_vertical.clone()
			clone.resource_name = "vertical_touch_layout"
			use_layout(clone)
			view_center()
	else:
		print("Error: Can't Load Layout")
## Switches to a built-in layout stored as a file (named so it isn't taken for a user layout).
func apply_layout_file(path : String, layout_name : String) -> void:
	set_painting_mode(false)
	var saved_layout : DockableLayout = load(path)
	if saved_layout == null:
		print("Error: Can't Load Layout ", path)
		return
	var clone := saved_layout.clone()
	clone.resource_name = layout_name
	use_layout(clone)
	# The view changes size once the layout has sorted itself: fit after that
	await get_tree().process_frame
	await get_tree().process_frame
	view_center()

func default_mode_switch() -> void:
	set_painting_mode(false)
	var saved_layout : DockableLayout = load("res://normal_editor_layout.tres")
	if saved_layout:
		var clone = saved_layout.clone()
		clone.resource_name = "default_layout"
		use_layout(clone)
	else:
		print("Error: Can't Load Layout")
	view_center()
## Each project keeps the layout it was last used with: the one being left is remembered, the
## one switched to brings its own back (a project that never had one keeps the current layout).
func _on_project_switched(previous : Project, current : Project) -> void:
	if previous:
		ProjectLayouts.remember(previous, get_layout_to_save())
	if current:
		if !current.project_saved.is_connected(_on_project_saved):
			current.project_saved.connect(_on_project_saved.bind(current))
		_apply_project_layout(current)

func _on_project_saved(project : Project) -> void:
	# Saving may have given it a new path: remember the layout under that one too
	if project == ProjectsManager.current_project:
		ProjectLayouts.remember(project, get_layout_to_save())

func _apply_project_layout(project : Project) -> void:
	var stored := ProjectLayouts.recall(project)
	if stored == null:
		return
	if ToolsManager.painting_mode:
		_layout_before_painting = stored # Shown when painting mode ends
	else:
		use_layout(stored)

## Shows a layout with exactly its panels: the ones it names that aren't open yet are made (a
## Node Editor in the Blender-like layout, a panel closed before), the ones it leaves out are
## closed. Panels are window_managers named after what they show ("Graph", "Graph2"...).
func use_layout(new_layout : DockableLayout) -> void:
	var wanted := Array(DockableLayout.renamed_panels(new_layout.get_names()))
	var panel_names : Array = window_manager.WINDOWS.map(func(w): return w.name)
	var open := {}
	for child in layout.get_children():
		if child is window_manager:
			open[String(child.name)] = child
	# Never left without a canvas: if the layout has none, the open ones stay
	var keeps_graph := wanted.any(func(n): return _panel_kind(n, panel_names) == "Graph")
	for panel_name in open:
		var panel : window_manager = open[panel_name]
		if !wanted.has(panel_name) and !panel.is_queued_for_deletion() and (keeps_graph or _panel_kind(panel_name, panel_names) != "Graph"):
			layout.remove_child(panel)
			panel.queue_free()
	for panel_name in wanted:
		var kind := _panel_kind(panel_name, panel_names)
		if open.has(panel_name) or kind == "":
			continue
		var panel : window_manager = preload("res://UI/windows/windows_manager/WindowsManager.tscn").instantiate()
		panel.init_window = panel_names.find(kind)
		panel.name = panel_name
		layout.add_child(panel)
	layout.set_layout(new_layout)

## What a panel name shows ("Graph2" -> "Graph"), "" if it's no panel's.
static func _panel_kind(panel_name : String, panel_names : Array) -> String:
	var base := panel_name
	while base.length() > 0 and base[-1] >= "0" and base[-1] <= "9":
		base = base.left(-1)
	return base if panel_names.has(base) else ""

## The layout the user arranged: in painting mode the panels are hidden, so the one from before.
func get_layout_to_save() -> DockableLayout:
	return _layout_before_painting if ToolsManager.painting_mode and _layout_before_painting else layout.layout

# View > Layouts: the built-in and saved layouts (MTLayouts), save the current one, delete one.
const LAYOUT_MENU_SAVE := 1000
const LAYOUT_MENU_DELETE := 2000

func create_menu_layouts(menu : PopupMenu) -> void:
	menu.clear()
	for child in menu.get_children(): # The delete submenu from last time
		child.free()
	var names := MTLayouts.list()
	for i in names.size():
		if i == MTLayouts.BUILTIN.size():
			menu.add_separator()
		menu.add_item(names[i], i)
	menu.add_separator()
	menu.add_item("Save current layout as...", LAYOUT_MENU_SAVE)
	var saved := MTLayouts.saved()
	var delete_menu := PopupMenu.new()
	for i in saved.size():
		delete_menu.add_item(saved[i], LAYOUT_MENU_DELETE + i)
	delete_menu.id_pressed.connect(func(id): _delete_layout(saved[id - LAYOUT_MENU_DELETE]))
	menu.add_submenu_node_item("Delete a saved layout", delete_menu)
	menu.set_item_disabled(menu.item_count - 1, saved.is_empty())
	if !menu.id_pressed.is_connected(_on_layouts_menu_id_pressed):
		menu.id_pressed.connect(_on_layouts_menu_id_pressed)

func _on_layouts_menu_id_pressed(id : int) -> void:
	if id == LAYOUT_MENU_SAVE:
		var dialog = load("res://UI/windows/line_dialog/line_dialog.tscn").instantiate()
		add_child(dialog)
		var result : Dictionary = await dialog.enter_text("Save Layout", "Layout name:", "")
		if result.get("ok", false):
			var saved_name := MTLayouts.save(result.text)
			$MessageLabel.show_message("Layout saved: " + saved_name if saved_name != "" else "Not saved: give it a name that isn't a built-in layout's")
	elif id < LAYOUT_MENU_SAVE:
		var names := MTLayouts.list()
		if id < names.size():
			MTLayouts.apply(names[id])

func _delete_layout(layout_name : String) -> void:
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	dialog.dialog_text = "Delete the layout \"%s\"?" % layout_name
	dialog.get_ok_button().text = "Delete"
	dialog.add_cancel_button("Cancel")
	add_child(dialog)
	if await dialog.ask() == "ok":
		MTLayouts.delete(layout_name)

var window_packed_scene = preload("res://UI/windows/undocked_window/undocked_window.tscn")
func new_window():
	if !DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS): # Web/Android/iOS: no separate windows, and it would break all popups
		return
	get_viewport().gui_embed_subwindows = false
	var window : Window = window_packed_scene.instantiate()
	add_child(window)
func new_dock_window():
	var control := preload("res://UI/windows/windows_manager/WindowsManager.tscn").instantiate()
	layout.add_child(control, true)
	await layout.sort_children
	layout.set_control_as_current_tab(control)

## Opens the shading reference (a lit model to study light and shadow) in a new docked panel.
func new_shading_reference_window():
	var control : window_manager = preload("res://UI/windows/windows_manager/WindowsManager.tscn").instantiate()
	control.init_window = control.windows.map(func(w): return w.name).find("Shading Reference")
	layout.add_child(control, true)
	await layout.sort_children
	layout.set_control_as_current_tab(control)
func fullscreen():
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
# -----------------------------------------------------------------------
#                             Help menu
# -----------------------------------------------------------------------
func get_doc_dir() -> String:
	var base_dir = MTPaths.get_resource_dir().replace("\\", "/")
	# In release builds, documentation is expected to be located in
	# a subdirectory of the program directory
	var release_doc_path = base_dir.plus_file("doc")
	# In development, documentation is part of the project files.
	# We can use a globalized `res://` path here as the project isn't exported.
	var devel_doc_path = ProjectSettings.globalize_path("res://doc/_build/html")
	for p in [ release_doc_path, devel_doc_path ]:
		if FileAccess.file_exists(p+"/index.html"):
			return p
	return ""

func show_doc() -> void:
	var doc_dir = get_doc_dir()
	if doc_dir != "":
		OS.shell_open(doc_dir+"/index.html")

func bug_report() -> void:
	OS.shell_open("https://github.com/ywmaa/My-Touch/issues")

## Help > Tutorials: the built-in tutorials (see Tutorials).
func create_menu_tutorials(menu : PopupMenu) -> void:
	menu.clear()
	var tutorials := Tutorials.list()
	for i in tutorials.size():
		menu.add_item(tutorials[i].title, i)
		menu.set_item_tooltip(i, tutorials[i].description)
	if !menu.id_pressed.is_connected(_on_tutorial_picked):
		menu.id_pressed.connect(_on_tutorial_picked)

func _on_tutorial_picked(index : int) -> void:
	show_tutorial(Tutorials.list()[index].id)

## Starts a built-in tutorial by its id ("painting", "phone"). False if there's none.
func show_tutorial(id : String) -> bool:
	return TutorialOverlay.start(id) != null

func about() -> void:
	#replace with preload
	var about_box = load("res://UI/windows/about/about.tscn").instantiate()
	add_child(about_box)
	about_box.connect("popup_hide", about_box.queue_free)
	about_box.popup_centered()



## File > Projects: drafts kept automatically and recent projects.
## File > Projects...: the start window.
func show_projects_window() -> void:
	StartWindow.open()

## The start window (artwork, drafts, recent projects, examples), over the canvas at startup.
func start_screen() -> void:
	StartWindow.open()




#image import
func import_image() -> void:
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.add_filter("*.jpg,*.jpeg;JPEG Image")
	dialog.add_filter("*.png;PNG Image")
	dialog.add_filter("*.svg;SVG Image")
	dialog.add_filter("*.tga;TGA Image")
	dialog.add_filter("*.webp;WebP Image")
	dialog.system_picker = true # Photos come from the system picker, no storage permission needed
	add_child(dialog)
	var files = await dialog.select_files()
	if files.size() > 0:
		open_files(files)

#Handle dropped files
func on_files_dropped(files : PackedStringArray) -> void:
	# Images dropped on a Reference Panel go into it
	var at := get_drop_position()
	for panel in find_children("*", "PanelContainer", true, false):
		if panel.has_method("add_files") and panel.is_visible_in_tree() and panel.get_global_rect().has_point(at):
			panel.add_files(files, at)
			return
	# Images dropped on the project tabs open as new projects instead of layers.
	open_files(files, $VBoxContainer/ProjectTabs.get_global_rect().has_point(get_drop_position()))

func open_files(files : PackedStringArray, as_new_projects : bool = false) -> void:
	for f in files:
		var extension : String
		if MTStorage.is_saf(f):
			if !MTStorage.file_exists(f):
				continue
			extension = f.get_extension() if f.ends_with(".tres") or f.ends_with(".zip") else MTStorage.image_file_name(f).get_extension().to_lower()
		else:
			var file = FileAccess.open(f, FileAccess.READ)
			if file == null:
				continue
			f = file.get_path_absolute()
			extension = f.get_extension().to_lower()
		match extension:
			"tres", "zip":
				do_load_project(f)
			"jpg", "jpeg", "png", "svg", "webp":
				if as_new_projects:
					ProjectsManager.new_project_from_image(f)
				else:
					ProjectsManager.on_import_image_file(f)

## Where files were dropped, in this window's canvas coordinates.
## Asks the OS for the pointer since the window may not get mouse motion during a drag.
func get_drop_position() -> Vector2:
	var window_pos := Vector2(DisplayServer.mouse_get_position() - get_window().position)
	return get_viewport().get_canvas_transform().affine_inverse() * (window_pos / get_tree().root.content_scale_factor)

## Disconnects the collapsible tween_completed signal to continous_completed
## making the continous opening/closing toggle stop.
#func toggle_collapsible(open:bool) -> void:
#	if open and !collapsible.is_opened() and !collapsible.is_closing():
#		print("open")
#		collapsible.open_tween()
#	if !open and !collapsible.is_closed() and !collapsible.is_opening():
#		print("close")
#		collapsible.close_tween()

## View > Show rulers: the rulers along the canvas (remembered).
func toggle_rulers() -> void:
	mt_globals.set_config("show_rulers", !mt_globals.get_config("show_rulers"))

## View > guides (remembered): drag guides out of the rulers.
func toggle_guides() -> void:
	mt_globals.set_config("show_guides", !mt_globals.get_config("show_guides"))

func toggle_lock_guides() -> void:
	mt_globals.set_config("lock_guides", !mt_globals.get_config("lock_guides"))

func toggle_snap_to_guides() -> void:
	mt_globals.set_config("snap_to_guides", !mt_globals.get_config("snap_to_guides"))

## File > Auto Save: the "Save every change automatically" preference (saved projects save after
## every change).
func toggle_auto_save() -> void:
	mt_globals.set_config("save_every_change", !mt_globals.get_config("save_every_change"))

## File > Record Timelapse: the current project records its timelapse or stops (frames are kept).
func toggle_record_timelapse() -> void:
	var project := ProjectsManager.current_project
	if project:
		project.record_timelapse = !project.record_timelapse
		project.need_save = true
		$MessageLabel.show_message("Timelapse: recording" if project.record_timelapse else "Timelapse: not recording (its frames are kept)")

## File > Delete Timelapse...: deletes the current project's timelapse frames, after asking.
func delete_timelapse() -> void:
	var project := ProjectsManager.current_project
	if project == null:
		return
	var count := Timelapse.frame_count(project)
	if count == 0:
		$MessageLabel.show_message("This project has no timelapse frames")
		return
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	dialog.dialog_text = "Delete this project's timelapse (%d frames, %.1f MB)? It can't be undone." % [count, Timelapse.size_on_disk(project) / 1048576.0]
	dialog.get_ok_button().text = "Delete"
	dialog.add_cancel_button("Cancel")
	add_child(dialog)
	if await dialog.ask() == "ok" and is_instance_valid(project):
		Timelapse.delete_frames(project)
		$MessageLabel.show_message("Timelapse deleted")

# The states the menu's check marks show (MENU entries with checked="...")
func rulers_shown() -> bool:
	return mt_globals.get_config("show_rulers")

func guides_shown() -> bool:
	return mt_globals.get_config("show_guides")

func guides_locked() -> bool:
	return mt_globals.get_config("lock_guides")

func guides_snap() -> bool:
	return mt_globals.get_config("snap_to_guides")

func auto_save_on() -> bool:
	return mt_globals.get_config("save_every_change")

func timelapse_recording() -> bool:
	return ProjectsManager.current_project != null and ProjectsManager.current_project.record_timelapse

func painting_mode_on() -> bool:
	return ToolsManager.painting_mode

func is_fullscreen() -> bool:
	return DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN

## Shrinks the active paint layer's pixels back to what's painted (they grow when painted past
## the edge, see raster_layer.trim_to_content).
func trim_paint_layer() -> void:
	var layer = ProjectsManager.current_project.layers_container.get_active_layer() if ProjectsManager.current_project else null
	if layer is base_layer and layer.type == base_layer.LAYER_TYPE.RASTER:
		await layer.trim_to_content()

# Image menu: scaling, flips and turns of the canvas or the active layer, crop (see ImageTransforms)

func image_scale() -> void:
	var project := ProjectsManager.current_project
	if project == null:
		return
	var dialog := preload("res://UI/windows/scale_image_dialog/scale_image_dialog.gd").new()
	add_child(dialog)
	var result : Dictionary = await dialog.ask(project.canvas_size)
	if result.ok and is_instance_valid(project):
		await ImageTransforms.scale_image(project, result.size, result.interpolation)

func image_scale_is_disabled() -> bool:
	return ProjectsManager.current_project == null

func image_crop_to_selection() -> void:
	var project := ProjectsManager.current_project
	if project and project.selection.has_selection():
		ImageTransforms.crop_canvas(project, project.selection.get_bounds())

func image_crop_to_selection_is_disabled() -> bool:
	return ProjectsManager.current_project == null or !ProjectsManager.current_project.selection.has_selection()

func image_flip_canvas_horizontally() -> void:
	if ProjectsManager.current_project:
		ImageTransforms.flip_canvas(ProjectsManager.current_project, false)

func image_flip_canvas_vertically() -> void:
	if ProjectsManager.current_project:
		ImageTransforms.flip_canvas(ProjectsManager.current_project, true)

func image_rotate_canvas_clockwise() -> void:
	if ProjectsManager.current_project:
		ImageTransforms.rotate_canvas(ProjectsManager.current_project, 90)

func image_rotate_canvas_counterclockwise() -> void:
	if ProjectsManager.current_project:
		ImageTransforms.rotate_canvas(ProjectsManager.current_project, -90)

func image_rotate_canvas_half() -> void:
	if ProjectsManager.current_project:
		ImageTransforms.rotate_canvas(ProjectsManager.current_project, 180)

## The active layer, for the Image menu's layer items (null: none).
func _image_menu_layer() -> base_layer:
	var project := ProjectsManager.current_project
	return project.layers_container.get_active_layer() if project else null

func image_flip_layer_horizontally() -> void:
	if _image_menu_layer():
		ImageTransforms.flip_layer(ProjectsManager.current_project, _image_menu_layer(), false)

func image_flip_layer_horizontally_is_disabled() -> bool:
	return _image_menu_layer() == null

func image_flip_layer_vertically() -> void:
	if _image_menu_layer():
		ImageTransforms.flip_layer(ProjectsManager.current_project, _image_menu_layer(), true)

func image_flip_layer_vertically_is_disabled() -> bool:
	return _image_menu_layer() == null

func image_rotate_layer_clockwise() -> void:
	if _image_menu_layer():
		ImageTransforms.rotate_layer(ProjectsManager.current_project, _image_menu_layer(), 90)

func image_rotate_layer_clockwise_is_disabled() -> bool:
	return _image_menu_layer() == null

func image_rotate_layer_counterclockwise() -> void:
	if _image_menu_layer():
		ImageTransforms.rotate_layer(ProjectsManager.current_project, _image_menu_layer(), -90)

func image_rotate_layer_counterclockwise_is_disabled() -> bool:
	return _image_menu_layer() == null

func clear_guides() -> void:
	var project := ProjectsManager.current_project
	if project == null or project.guides.is_empty():
		return
	project.history.create_action("Clear Guides")
	project.history.add_do_property(project, "guides", [])
	project.history.add_undo_property(project, "guides", project.guides.duplicate(true))
	project.history.commit_action()
	project.need_save = true

## File > Examples: built-in example projects (see BuiltinExamples).
func create_menu_examples(menu) -> void:
	menu.clear()
	for example in BuiltinExamples.list():
		menu.add_item(example.title, example.index)
		menu.set_item_tooltip(menu.get_item_index(example.index), example.description)
	if !menu.is_connected("id_pressed", open_example):
		menu.connect("id_pressed", open_example)

func open_example(index : int) -> void:
	var result : Dictionary = await BuiltinExamples.open(index)
	if !result.ok:
		push_warning("The example couldn't be built: %s" % result.get("error", ""))
