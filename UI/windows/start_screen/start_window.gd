class_name StartWindow
extends PopupPanel

## The start window (also File > Projects...), like Blender's: the artworks on top with the app's
## name and version, below it New canvas / Open file, the drafts and recent projects, and the
## built-in examples when there's room. A click opens a project; right-click (a long press on
## phones) a draft or project for Open / Save as / Delete draft, or Remove from list / Delete project. Always in the middle of the
## window and as big as fits (up to MAX_SIZE), following it when it's resized or turned. Goes
## away when a project is opened (here or any other way) or on a click outside it.

## The artworks shown side by side on top: the picture, its artist's credit, and the part of the
## file to show (empty: all of it; the first is a screenshot of the app around the painting).
const ARTWORKS := [
	[preload("res://UI/windows/start_screen/My-Touch_Artwork.png"), "Artwork by Artist Somaiya", Rect2(44, 52, 602, 332)],
	[preload("res://UI/windows/start_screen/My-Touch_Artwork2.jpg"), "Artwork by Artist Rokaya", Rect2()],
]
const MAX_SIZE := Vector2(900, 780)
## The part of the window it may take at most.
const MAX_SHARE := 0.92
## The part of its height the artwork takes.
const ARTWORK_SHARE := 0.4
## Narrower than this, the columns go one under the other (and the examples are left out).
const NARROW := 600.0
## Lower than this, the examples are left out.
const EXAMPLES_MIN_HEIGHT := 620.0

var _columns : BoxContainer
var _artwork : Control
var _projects : ItemList
var _examples_box : VBoxContainer
var _examples : ItemList
var _start_projects : Array # The projects open when it was shown: it closes when that changes

## Shows the start window over the editor.
static func open() -> StartWindow:
	for child in mt_globals.main_window.get_children():
		if child is StartWindow:
			child.queue_free()
	var window := StartWindow.new()
	mt_globals.main_window.add_child(window)
	window.show_centered()
	return window

func _ready() -> void:
	popup_hide.connect(queue_free)
	var touch := TouchUI.is_touch_device()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# The artworks side by side, covering their band, with the name and version over its lower left corner
	_artwork = Control.new()
	root.add_child(_artwork)
	var pictures := HBoxContainer.new()
	pictures.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pictures.add_theme_constant_override("separation", 0)
	_artwork.add_child(pictures)
	for artwork in ARTWORKS:
		pictures.add_child(_artwork_picture(artwork[0], artwork[1], artwork[2]))
	var shade := ColorRect.new() # Keeps the name readable on any part of the picture
	shade.color = Color(0, 0, 0, 0.45)
	shade.anchor_top = 1.0
	shade.anchor_right = 1.0
	shade.anchor_bottom = 1.0
	shade.offset_top = -56
	_artwork.add_child(shade)
	var header := HBoxContainer.new()
	header.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	header.offset_left = 12
	header.offset_right = -12
	header.add_theme_constant_override("separation", 10)
	shade.add_child(header)
	var badge := PanelContainer.new() # The icon is a black hand: on a light round badge
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color(1, 1, 1, 0.9)
	badge_style.set_corner_radius_all(22)
	badge_style.set_content_margin_all(3)
	badge.add_theme_stylebox_override("panel", badge_style)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(badge)
	var logo := TextureRect.new()
	logo.texture = preload("res://icon.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(38, 38)
	badge.add_child(logo)
	var title := Label.new()
	title.text = "My-Touch  V%s" % str(ProjectSettings.get_setting("application/config/version"))
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size.x = 60
	header.add_child(title)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(margin)
	_columns = BoxContainer.new()
	_columns.add_theme_constant_override("separation", 16)
	margin.add_child(_columns)

	# Left: start something new, and the examples
	var start := VBoxContainer.new()
	start.add_theme_constant_override("separation", 6)
	start.custom_minimum_size.x = 200
	_columns.add_child(start)
	start.add_child(_heading("Start"))
	var buttons := HBoxContainer.new() # Side by side when stacked, one per line otherwise (see fit)
	buttons.name = "Buttons"
	start.add_child(buttons)
	for item in [["New canvas", _new_canvas], ["Open file...", _open_file]]:
		var button := Button.new()
		button.text = item[0]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 48 if touch else 32
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(item[1])
		buttons.add_child(button)
	_examples_box = VBoxContainer.new()
	_examples_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	start.add_child(_examples_box)
	_examples_box.add_child(_heading("Examples"))
	_examples = ItemList.new()
	_examples.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for example in BuiltinExamples.list():
		var index := _examples.add_item(example.title)
		_examples.set_item_tooltip(index, example.description)
		_examples.set_item_metadata(index, example.index)
	_examples.item_clicked.connect(_on_example_clicked)
	_examples_box.add_child(_examples)

	# Right: the drafts and recent projects, newest first
	var recent := VBoxContainer.new()
	recent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	recent.size_flags_stretch_ratio = 1.6
	_columns.add_child(recent)
	recent.add_child(_heading("Drafts and recent projects"))
	_projects = ItemList.new()
	_projects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_projects.fixed_icon_size = Vector2i(40, 40) if touch else Vector2i(32, 32)
	_projects.item_clicked.connect(_on_project_clicked)
	recent.add_child(_projects)
	var hint := _heading("Right-click a project (long press on a phone) to delete it or remove it from the list")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	recent.add_child(hint)
	refresh()
	get_tree().root.size_changed.connect(fit)

func _heading(text : String) -> Label:
	var label := Label.new()
	label.text = text
	label.modulate.a = 0.7
	return label

## Lists the drafts and the recent projects (drafts first, each newest first).
func refresh() -> void:
	_projects.clear()
	for path in MTStorage.list_drafts():
		var modified := Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(path), true)
		_add_project(path, MTStorage.display_path(path), "Draft, last changed " + modified)
	for path in mt_globals.main_window.recent_files:
		if MTStorage.is_draft_path(path):
			continue # Listed with the drafts
		var index := _add_project(path, MTStorage.display_name(path).trim_suffix(MTStorage.PROJECT_EXTENSION), MTStorage.display_path(path))
		if !MTStorage.is_saf(path) and !FileAccess.file_exists(path):
			_projects.set_item_disabled(index, true)
			_projects.set_item_tooltip(index, "Not found: " + MTStorage.display_path(path))
	if _projects.item_count == 0:
		var index := _projects.add_item("Nothing yet: unsaved work is kept here as a draft once it has a few changes")
		_projects.set_item_disabled(index, true)
		_projects.set_item_selectable(index, false)

func _add_project(path : String, text : String, tooltip : String) -> int:
	var index := _projects.add_item(text, MTStorage.load_thumbnail(path))
	_projects.set_item_metadata(index, path)
	_projects.set_item_tooltip(index, tooltip)
	return index

## Shows it, fitted and centered.
func show_centered() -> void:
	_start_projects = ProjectsManager.projects.duplicate()
	fit()
	popup()
	fit() # (Popups size themselves when shown)

## As big as fits in the window (up to MAX_SIZE), in its middle; narrow: one column, no examples.
func fit() -> void:
	if !is_inside_tree():
		return
	var room := get_tree().root.get_visible_rect().size
	var fitted := Vector2(minf(MAX_SIZE.x, room.x * MAX_SHARE), minf(MAX_SIZE.y, room.y * MAX_SHARE)).floor()
	min_size = Vector2i.ONE
	size = Vector2i(fitted)
	position = Vector2i(((room - fitted) * 0.5).floor())
	var narrow := fitted.x < NARROW
	_columns.vertical = narrow
	_examples_box.visible = !narrow and fitted.y >= EXAMPLES_MIN_HEIGHT
	_artwork.custom_minimum_size.y = floorf(fitted.y * ARTWORK_SHARE)
	var buttons := _columns.get_child(0).get_node("Buttons") as Control
	if narrow != (buttons is HBoxContainer): # Buttons side by side when stacked
		var replacement : BoxContainer = HBoxContainer.new() if narrow else VBoxContainer.new()
		replacement.name = "Buttons"
		for button in buttons.get_children():
			buttons.remove_child(button)
			replacement.add_child(button)
		buttons.replace_by(replacement)
		buttons.queue_free()

func _process(_delta) -> void:
	# A project opened or closed some other way (a script, the File menu...): not needed now
	if is_visible() and ProjectsManager.projects != _start_projects:
		hide()

func _new_canvas() -> void:
	hide()
	mt_globals.main_window.new_project()

func _open_file() -> void:
	hide()
	mt_globals.main_window.load_project()

func _open(path : String) -> void:
	hide()
	mt_globals.main_window.do_load_project(path)

func _on_example_clicked(index : int, _at : Vector2, button : int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		return
	hide()
	await BuiltinExamples.open(_examples.get_item_metadata(index))

func _on_project_clicked(index : int, at : Vector2, button : int) -> void:
	var path = _projects.get_item_metadata(index)
	if !(path is String) or _projects.is_item_disabled(index):
		return
	if button == MOUSE_BUTTON_LEFT:
		_open(path)
	elif button == MOUSE_BUTTON_RIGHT: # (A long press on phones)
		_project_menu(path, _projects.get_screen_position() + at)

## Open / Save as... / Delete draft for a draft; Open / Remove from list / Delete project for a project.
func _project_menu(path : String, at : Vector2) -> void:
	var menu := PopupMenu.new()
	menu.add_item("Open", 0)
	if MTStorage.is_draft_path(path):
		menu.add_item("Save as...", 1)
		menu.add_item("Delete draft", 2)
	else:
		menu.add_item("Remove from list", 3)
		if MTStorage.can_delete_project(path):
			menu.add_item("Delete project...", 4)
	menu.id_pressed.connect(_on_project_menu.bind(path))
	menu.popup_hide.connect(menu.queue_free)
	add_child(menu)
	menu.popup(Rect2i(Vector2i(at), Vector2i.ZERO))

func _on_project_menu(id : int, path : String) -> void:
	match id:
		0: _open(path)
		1: _save_draft_as(path)
		2: _delete_draft(path)
		3:
			mt_globals.main_window.remove_recent(path)
			refresh()
		4: _delete_project(path)

func _save_draft_as(path : String) -> void:
	hide()
	if !ProjectsManager.projects.any(func(p): return p.save_path == path):
		mt_globals.main_window.do_load_project(path)
	await ProjectsManager.save_as()

func _delete_draft(path : String) -> void:
	if ProjectsManager.projects.any(func(p): return p.save_path == path):
		var note := AcceptDialog.new()
		note.dialog_text = "This draft is open: close it first."
		note.confirmed.connect(note.queue_free)
		add_child(note)
		note.popup_centered()
		return
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	dialog.dialog_text = "Delete the draft \"%s\"? This can't be undone." % MTStorage.display_path(path)
	dialog.get_ok_button().text = "Delete"
	dialog.add_cancel_button("Cancel")
	add_child(dialog)
	if await dialog.ask() == "ok":
		MTStorage.delete_draft(path)
		mt_globals.main_window.remove_recent(path)
		refresh()

func _delete_project(path : String) -> void:
	if ProjectsManager.projects.any(func(p): return p.save_path == path):
		var note := AcceptDialog.new()
		note.dialog_text = "This project is open: close it first."
		note.confirmed.connect(note.queue_free)
		add_child(note)
		note.popup_centered()
		return
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	var project_name := MTStorage.display_name(path).trim_suffix(MTStorage.PROJECT_EXTENSION)
	if MTStorage.deletes_to_trash():
		dialog.dialog_text = "Move the project \"%s\" and its data folder to the trash?\n%s" % [project_name, MTStorage.display_path(path)]
		dialog.get_ok_button().text = "Move to Trash"
	else:
		dialog.dialog_text = "Delete the project \"%s\" and its data folder? This can't be undone.\n%s" % [project_name, MTStorage.display_path(path)]
		dialog.get_ok_button().text = "Delete"
	dialog.add_cancel_button("Cancel")
	add_child(dialog)
	if await dialog.ask() == "ok":
		if MTStorage.delete_project(path):
			mt_globals.main_window.remove_recent(path)
		else:
			var note := AcceptDialog.new()
			note.dialog_text = "Couldn't delete " + MTStorage.display_path(path)
			note.confirmed.connect(note.queue_free)
			add_child(note)
			note.popup_centered()
		refresh()

## One artwork covering its part of the band, its artist's credit in its top right corner.
func _artwork_picture(texture : Texture2D, credit_text : String, region : Rect2) -> TextureRect:
	var picture := TextureRect.new()
	if region.has_area():
		var part := AtlasTexture.new()
		part.atlas = texture
		part.region = region
		texture = part
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.clip_contents = true
	picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var credit := Label.new()
	credit.text = credit_text
	credit.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	credit.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	credit.add_theme_font_size_override("font_size", 13)
	credit.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	credit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	credit.offset_left = -8
	credit.offset_right = -8
	credit.offset_top = 6
	picture.add_child(credit)
	return picture
