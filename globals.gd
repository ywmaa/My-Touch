extends Node

# warning-ignore:unused_class_variable
@onready var menu_manager = $MenuManager

# warning-ignore:unused_class_variable
var main_window : MainWindow
var show_left_tool_icon := true
var config : ConfigFile = ConfigFile.new()

#enum GridTypes { CARTESIAN, ISOMETRIC, ALL }
enum PressureSensitivity { NONE, ALPHA, SIZE, ALPHA_AND_SIZE }


var default_width := 1920
var default_height := 1080
var default_fill_color := Color(0, 0, 0, 0)
var pixel_grid_show_at_zoom := 150.0  # percentage
var pixel_grid_color := Color(91212121)
var guide_color := Color.PURPLE
var checker_size := 10
var checker_color_1 := Color(0.47, 0.47, 0.47, 1)
var checker_color_2 := Color(0.34, 0.35, 0.34, 1)
var checker_follow_movement := false
var checker_follow_scale := false
var tilemode_opacity := 1.0

# View menu options
var greyscale_view := false
var mirror_view := false
var draw_pixel_grid := false
var show_rulers := true
var show_guides := true

# Canvas related stuff
var can_draw := true
var move_guides_on_canvas := false

var show_x_symmetry_axis := false
var show_y_symmetry_axis := false

# Preferences
var pressure_sensitivity_mode = PressureSensitivity.NONE
var smooth_zoom := true
var zoom_speed : float = 0.06

const DEFAULT_CONFIG = {
	locale = "",
	confirm_quit = true,
	confirm_close_project = true,
	save_inactive_project = true,
	use_drawer = true,
	keep_drawer_open = false,
	animate_fill = true,
	keep_drafts = true,
	save_every_change = false,
	timelapse_new_projects = true, # New projects record a timelapse (Project.record_timelapse)
	show_rulers = true,
	painting_mode = false,
	live_server = false,
	live_server_port = 7464,
	live_server_ask_before_writing = true,
	live_server_remember_approval = true,
	show_guides = true,
	lock_guides = false,
	snap_to_guides = true,
	use_native_file_dialog = false,
	vsync = true,
	fps_limit = 145,
	idle_fps_limit = 20,
	ui_scale = 0,
	saved_undo_steps = 100,
	show_paint_layer_borders = false,
	toolbar_side = 0,
	tool_button_size = 0,
	show_toolbar = true,
	project_tabs = true, # Off by default on phones, see default_config()
	show_node_timings = true,
	show_transform_axes = true, # The red and green axis lines while moving or scaling a layer
	show_light_gizmos = true, # Light layers' symbols and handles over the canvas
	palette = "", # The app palette (MTPalette), as hex codes
	palette_scope = 0, # Which palette the Palette panel shows (MTPalette.SCOPE)
}


func _enter_tree():
	config.load("user://cache.ini")
	for k in DEFAULT_CONFIG.keys():
		if ! config.has_section_key("config", k):
			config.set_value("config", k, default_config(k))

func _exit_tree():
	config.save("user://cache.ini")

## Saves the config now-ish (once per frame at most). Mobile apps are often killed without
## a clean exit, so settings must not wait for _exit_tree.
var _save_queued : bool = false
func save_config() -> void:
	if _save_queued:
		return
	_save_queued = true
	_do_save_config.call_deferred()

func _do_save_config() -> void:
	_save_queued = false
	config.save("user://cache.ini")

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST:
			config.save("user://cache.ini") # Also keeps window size, recent folders... set elsewhere

func _ready():
	# Phones: bigger touch targets, popups that fit the screen, held tabs drag (--touch-ui tries it
	# on a computer)
	if TouchUI.is_touch_device() or OS.get_cmdline_user_args().has("--touch-ui"):
		var touch_ui := TouchUI.new()
		add_child(touch_ui)
		touch_ui.setup([load("res://UI/theme/dark.tres") as Theme, load("res://UI/theme/light.tres") as Theme, load("res://UI/theme/blue.tres") as Theme, load("res://UI/theme/oled.tres") as Theme])
	# Every color picker opens as an HSV wheel (also those Godot makes inside color buttons),
	# set once when it's made, so a shape picked in it afterwards stays
	get_tree().node_added.connect(func(node : Node):
		if node is ColorPicker:
			node.picker_shape = ColorPicker.SHAPE_HSV_WHEEL)


func has_config(key : String) -> bool:
	return config.has_section_key("config", key)

## A setting's default on this device: phones open one project at a time (no project tabs).
static func default_config(key : String):
	if key == "project_tabs" and TouchUI.is_touch_device():
		return false
	return DEFAULT_CONFIG[key]

func get_config(key : String):
	if !config.has_section_key("config", key):
		return default_config(key)
	return config.get_value("config", key)

func set_config(key : String, value):
	config.set_value("config", key, value)
	save_config()
