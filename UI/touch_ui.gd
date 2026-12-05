class_name TouchUI
extends Node

## Phones and tablets (mobile builds): the UI adapted to fingers. Added by mt_globals at start.
## - Bigger icons for small touch targets: check boxes, switches, spin box and dropdown arrows,
##   slider grabbers, tab scroll arrows, menu checks (scaled copies in the app's theme and in
##   Godot's default theme, in memory only).
## - Popups and dialogs fit the screen: one bigger than the screen is scaled down to fit (its
##   content too, so nothing is cut off), and kept inside it. Color pickers are scaled up, their
##   sliders and wheel are small for fingers.
## - Holding a tab still drags it, like dragging it at once. Android turns a long press into a
##   right click (it cancels the press), so the drag is started here, and lifting the finger
##   drops it (the GUI drops on a left release).

const ICON_SCALE := 2.0
## Room (UI pixels) kept between a popup and the screen's edges.
const SCREEN_MARGIN := 8.0
## Color pickers grow up to this much (still fitting the screen).
const COLOR_PICKER_MAX_SCALE := 1.8
## Theme icons made bigger, by type.
const ENLARGED_ICONS := {
	"CheckBox": ["checked", "unchecked", "radio_checked", "radio_unchecked", "checked_disabled",
		"unchecked_disabled", "radio_checked_disabled", "radio_unchecked_disabled"],
	"CheckButton": ["on", "off", "on_disabled", "off_disabled", "on_mirrored", "off_mirrored",
		"on_disabled_mirrored", "off_disabled_mirrored"],
	"SpinBox": ["updown", "up", "up_hover", "up_pressed", "up_disabled", "down", "down_hover",
		"down_pressed", "down_disabled"],
	"OptionButton": ["arrow"],
	"TabBar": ["increment", "increment_highlight", "decrement", "decrement_highlight"],
	"TabContainer": ["increment", "increment_highlight", "decrement", "decrement_highlight", "menu", "menu_highlight"],
	"HSlider": ["grabber", "grabber_highlight", "grabber_disabled"],
	"VSlider": ["grabber", "grabber_highlight", "grabber_disabled"],
	"PopupMenu": ["checked", "unchecked", "radio_checked", "radio_unchecked", "checked_disabled",
		"unchecked_disabled", "radio_checked_disabled", "radio_unchecked_disabled", "submenu"],
}

## The drag of a held tab waits for Android's right button release to drop.
var _tab_drag_by_long_press := false

static func is_touch_device() -> bool:
	return OS.has_feature("mobile")

## Enlarges the icons of these themes (and the default theme) and starts fitting popups.
func setup(themes : Array[Theme]) -> void:
	themes.append(ThemeDB.get_default_theme())
	for theme in themes:
		_enlarge_icons(theme)
	get_tree().node_added.connect(_on_node_added)

func _enlarge_icons(theme : Theme) -> void:
	for type in ENLARGED_ICONS:
		for icon_name in ENLARGED_ICONS[type]:
			if !theme.has_icon(icon_name, type):
				continue
			var texture := theme.get_icon(icon_name, type)
			var image := texture.get_image() if texture else null
			if image == null or image.is_empty():
				continue
			if image.is_compressed():
				image.decompress()
			image.resize(roundi(image.get_width() * ICON_SCALE), roundi(image.get_height() * ICON_SCALE), Image.INTERPOLATE_LANCZOS)
			theme.set_icon(icon_name, type, ImageTexture.create_from_image(image))

# -----------------------------------------------------------------------
#                       Popups fit the screen
# -----------------------------------------------------------------------

func _on_node_added(node : Node) -> void:
	if node is Window:
		var window := node as Window
		window.about_to_popup.connect(_unscale.bind(window))
		window.visibility_changed.connect(_fit.bind(window), CONNECT_DEFERRED)
		window.size_changed.connect(_fit.bind(window), CONNECT_DEFERRED)

## Shown again: at its own size first, it's fitted once it's laid out.
func _unscale(window : Window) -> void:
	window.content_scale_factor = 1.0
	window.remove_meta("touch_fitted_size")
	window.remove_meta("touch_natural_size")

## Scales the popup so it fits the screen (color pickers: up too), and moves it inside it.
func _fit(window : Window) -> void:
	if !is_instance_valid(window) or !window.visible or !window.is_embedded():
		return
	if window.size == window.get_meta("touch_fitted_size", Vector2i(-1, -1)):
		return # Our own resize
	# Its own size: as it opened (unscaled then), or what its content needs now, whichever is
	# bigger. The content's minimum doesn't change with the scale (the window's size does: going
	# by it, every refit would shrink it more)
	var natural : Vector2 = window.get_contents_minimum_size()
	if !window.has_meta("touch_natural_size"):
		window.set_meta("touch_natural_size", Vector2(window.size) / window.content_scale_factor)
	natural = natural.max(window.get_meta("touch_natural_size"))
	if natural.x < 1.0 or natural.y < 1.0:
		return
	var area : Rect2 = get_tree().root.get_visible_rect() # Popups are embedded in the main window
	var editor := mt_globals.main_window as Control
	if editor: # Not under the camera cutout or the system bars (the editor's safe area margins)
		area = area.grow_individual(-editor.get_theme_constant("margin_left"), -editor.get_theme_constant("margin_top"),
			-editor.get_theme_constant("margin_right"), -editor.get_theme_constant("margin_bottom"))
	var title := 0.0 if window.borderless else float(window.get_theme_constant("title_height"))
	var room : Vector2 = area.size - Vector2(SCREEN_MARGIN, SCREEN_MARGIN) * 2.0 - Vector2(0.0, title)
	var factor := minf(room.x / natural.x, room.y / natural.y)
	factor = minf(factor, COLOR_PICKER_MAX_SCALE if _has_color_picker(window) else 1.0)
	window.content_scale_factor = factor
	var fitted := Vector2i((natural * factor).floor())
	window.set_meta("touch_fitted_size", fitted)
	window.size = fitted
	var lowest : Vector2 = area.position + Vector2(SCREEN_MARGIN, SCREEN_MARGIN + title)
	var highest : Vector2 = area.end - Vector2(SCREEN_MARGIN, SCREEN_MARGIN) - Vector2(fitted)
	window.position = Vector2i(Vector2(window.position).clamp(lowest, highest.max(lowest)))

static func _has_color_picker(window : Window) -> bool:
	return !window.find_children("*", "ColorPicker", true, false).is_empty()

# -----------------------------------------------------------------------
#                       Holding a tab drags it
# -----------------------------------------------------------------------

func _input(event : InputEvent) -> void:
	if !(event is InputEventMouseButton):
		return
	if event.button_index == MOUSE_BUTTON_LEFT and !event.pressed and event.canceled:
		var tab_bar := _tab_bar_at(event.position)
		if tab_bar == null:
			return
		var index := tab_bar.get_tab_idx_at_point(tab_bar.get_global_transform_with_canvas().affine_inverse() * event.position)
		if index < 0:
			return
		get_viewport().set_input_as_handled() # Not a release: the drag would drop right here
		# The same data as Godot's own tab drag, so every tab drop (and the docks) takes it
		var preview := Label.new()
		preview.text = tab_bar.get_tab_title(index)
		tab_bar.force_drag({"type": "tab", "tab_index": index, "from_path": tab_bar.get_path()}, preview)
		_tab_drag_by_long_press = true
		return
	if _tab_drag_by_long_press and event.button_index == MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled()
		if !event.pressed: # The finger is lifted: drop the tab there
			_tab_drag_by_long_press = false
			var release := InputEventMouseButton.new()
			release.button_index = MOUSE_BUTTON_LEFT
			release.pressed = false
			release.position = event.position
			release.global_position = event.global_position
			Input.parse_input_event(release)

## The tab bar under a window position (main window only) whose tabs can be dragged, or null.
func _tab_bar_at(at : Vector2) -> TabBar:
	var tab_bars : Array = []
	for node in get_tree().root.find_children("*", "TabBar", true, false):
		if node.drag_to_rearrange_enabled:
			tab_bars.append(node)
	for container in get_tree().root.find_children("*", "TabContainer", true, false):
		if container.drag_to_rearrange_enabled: # Its tab bar is internal (find_children skips it)
			tab_bars.append((container as TabContainer).get_tab_bar())
	for node in tab_bars:
		var tab_bar := node as TabBar
		if tab_bar.is_visible_in_tree() and tab_bar.get_global_rect().has_point(at) and tab_bar.get_viewport() == get_viewport():
			return tab_bar
	return null
