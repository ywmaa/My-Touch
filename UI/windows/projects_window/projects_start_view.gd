class_name ProjectsStartView
extends PanelContainer

## What the app opens with when there are drafts or recent projects: only the projects (no menus,
## no panels), plus New canvas and Open file. Goes away as soon as a project is open, however it
## was opened (here, a script, an agent...).

func _ready():
	top_level = true # Over the whole window, not laid out by the editor
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Hides the editor completely, in the theme's background color
	var background := get_theme_stylebox("panel", "Panel").duplicate()
	if background is StyleBoxFlat:
		background.bg_color.a = 1.0
	else:
		background = StyleBoxFlat.new()
		background.bg_color = Color(0.13, 0.13, 0.13)
	add_theme_stylebox_override("panel", background)
	var touch := OS.get_name() == "Android" or OS.get_name() == "iOS"
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48 if touch else 32)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	box.add_child(header)
	var title := Label.new()
	title.text = "My Touch"
	title.add_theme_font_size_override("font_size", 40 if touch else 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	for item in [["New canvas", func(): mt_globals.main_window.new_project()],
			["Open file...", func(): mt_globals.main_window.load_project()]]:
		var button := Button.new()
		button.text = item[0]
		button.custom_minimum_size = Vector2(160, 56) if touch else Vector2(130, 36)
		button.pressed.connect(item[1])
		header.add_child(button)

	var browser := ProjectsBrowser.new()
	browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(browser)
	browser.close_button.hide() # Something has to be chosen (or New canvas)

func _process(_delta):
	if ProjectsManager.current_project != null:
		queue_free()

## Whether there's anything to show: drafts, or recent projects that are still there.
static func has_projects() -> bool:
	if !MTStorage.list_drafts().is_empty():
		return true
	for path in mt_globals.main_window.recent_files:
		if MTStorage.is_saf(path) or FileAccess.file_exists(path):
			return true
	return false
