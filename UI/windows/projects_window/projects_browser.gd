class_name ProjectsBrowser
extends VBoxContainer

## The drafts the app kept automatically (unsaved projects with enough work in
## them) and the recent projects. Open them, save a draft somewhere, or delete drafts.
## Shown by File > Projects (ProjectsWindow) and at startup (ProjectsStartView).

## Something was opened, or Close was pressed: the window around it can go.
signal done

var drafts_list : ItemList
var recent_list : ItemList
var examples_list : ItemList
var open_button : Button
var save_as_button : Button
var delete_button : Button
var info_label : Label
var close_button : Button

func _ready():
	var touch := OS.get_name() == "Android" or OS.get_name() == "iOS"
	var box := self
	box.add_theme_constant_override("separation", 8)

	var drafts_title := Label.new()
	drafts_title.text = "Drafts (kept automatically, not saved anywhere yet)"
	box.add_child(drafts_title)
	drafts_list = ItemList.new()
	drafts_list.max_columns = 0
	drafts_list.icon_mode = ItemList.ICON_MODE_TOP
	drafts_list.fixed_icon_size = Vector2i(128, 128) * (2 if touch else 1)
	drafts_list.fixed_column_width = 230 * (2 if touch else 1)
	drafts_list.max_text_lines = 2
	drafts_list.same_column_width = true
	drafts_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	drafts_list.size_flags_stretch_ratio = 2.0
	drafts_list.item_selected.connect(func(_i): recent_list.deselect_all(); examples_list.deselect_all(); _update_buttons())
	drafts_list.item_activated.connect(func(_i): _open_selected())
	box.add_child(drafts_list)

	var recent_title := Label.new()
	recent_title.text = "Recent projects"
	box.add_child(recent_title)
	recent_list = ItemList.new()
	recent_list.max_columns = 0
	recent_list.icon_mode = ItemList.ICON_MODE_TOP
	recent_list.fixed_icon_size = Vector2i(96, 96) * (2 if touch else 1)
	recent_list.fixed_column_width = 200 * (2 if touch else 1)
	recent_list.max_text_lines = 2
	recent_list.same_column_width = true
	recent_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	recent_list.item_selected.connect(func(_i): drafts_list.deselect_all(); examples_list.deselect_all(); _update_buttons())
	recent_list.item_activated.connect(func(_i): _open_selected())
	box.add_child(recent_list)

	var examples_title := Label.new()
	examples_title.text = "Examples (built in, see how features work)"
	box.add_child(examples_title)
	examples_list = ItemList.new()
	examples_list.auto_height = true
	for example in BuiltinExamples.list():
		var index := examples_list.add_item(example.title)
		examples_list.set_item_tooltip(index, example.description)
		examples_list.set_item_metadata(index, example.index)
	examples_list.item_activated.connect(_open_example)
	examples_list.item_selected.connect(func(_i): drafts_list.deselect_all(); recent_list.deselect_all(); _update_buttons())
	box.add_child(examples_list)

	info_label = Label.new()
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(info_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(buttons)
	open_button = _add_button(buttons, "Open", _open_selected)
	save_as_button = _add_button(buttons, "Save as...", _save_selected_as)
	delete_button = _add_button(buttons, "Delete draft", _delete_selected)
	close_button = _add_button(buttons, "Close", done.emit)
	refresh()

func _add_button(parent : Control, text : String, action : Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func refresh():
	drafts_list.clear()
	for path in MTStorage.list_drafts():
		var thumbnail := MTStorage.load_thumbnail(path)
		var modified := Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(path), true)
		var index := drafts_list.add_item(MTStorage.display_path(path), thumbnail)
		drafts_list.set_item_tooltip(index, "Last changed " + modified)
		drafts_list.set_item_metadata(index, path)
		if _is_open(path):
			drafts_list.set_item_custom_fg_color(index, ToolsManager.active_layer_color)
	recent_list.clear()
	for path in mt_globals.main_window.recent_files:
		if MTStorage.is_draft_path(path):
			continue # Listed with the drafts
		# The name under the thumbnail (long paths get cut and look alike), the path in the tooltip
		var index := recent_list.add_item(MTStorage.display_name(path).trim_suffix(MTStorage.PROJECT_EXTENSION), MTStorage.load_thumbnail(path))
		recent_list.set_item_metadata(index, path)
		recent_list.set_item_tooltip(index, MTStorage.display_path(path))
		if !MTStorage.is_saf(path) and !FileAccess.file_exists(path):
			recent_list.set_item_disabled(index, true)
			recent_list.set_item_tooltip(index, "Not found: " + MTStorage.display_path(path))
	info_label.text = "No drafts: projects you don't save are kept here once they have a few changes." if drafts_list.item_count == 0 else ""
	_update_buttons()

func _selected_path() -> String:
	for list in [drafts_list, recent_list]:
		var selected : PackedInt32Array = list.get_selected_items()
		if !selected.is_empty():
			return list.get_item_metadata(selected[0])
	return ""

func _is_open(path : String) -> bool:
	return ProjectsManager.projects.any(func(p): return p.save_path == path)

func _update_buttons():
	var path := _selected_path()
	var example_selected : bool = examples_list != null and !examples_list.get_selected_items().is_empty()
	open_button.disabled = path == "" and !example_selected
	save_as_button.disabled = !MTStorage.is_draft_path(path)
	delete_button.disabled = !MTStorage.is_draft_path(path)

func _open_selected():
	if examples_list and !examples_list.get_selected_items().is_empty():
		_open_example(examples_list.get_selected_items()[0])
		return
	var path := _selected_path()
	if path == "":
		return
	if mt_globals.main_window.do_load_project(path):
		done.emit()

func _save_selected_as():
	var path := _selected_path()
	if !MTStorage.is_draft_path(path):
		return
	if !_is_open(path):
		mt_globals.main_window.do_load_project(path)
	done.emit()
	await ProjectsManager.save_as()

func _delete_selected():
	var path := _selected_path()
	if !MTStorage.is_draft_path(path):
		return
	if _is_open(path):
		info_label.text = "Close this draft's tab first."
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

func _open_example(item : int):
	done.emit()
	await BuiltinExamples.open(examples_list.get_item_metadata(item))
