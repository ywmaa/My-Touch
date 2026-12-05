extends PopupPanel

var config : ConfigFile

signal config_changed()

## The options by category: one category shows at a time, the categories are in a column on the
## left. Made from the scene's flat list of options (by node name) when the dialog opens: a new
## option goes in one of these (options in none land in General).
const CATEGORIES := [
	["General", ["HBoxContainer", "ConfirmQuit", "ConfirmCloseProject", "ProjectTabs", "UseNativeFileDialog"]],
	["Interface", ["GuiScale", "ShowToolbar", "ToolbarSide", "ToolButtonSize", "SaveInactiveProject2", "KeepDrawerOpen"]],
	["Canvas", ["AnimateFill", "ShowPaintLayerBorders"]],
	["Saving", ["SaveInactiveProject", "KeepDrafts", "SaveEveryChange", "SavedUndoSteps"]],
	["Performance", ["EnableVSync", "FPSLimit"]],
	["Live server", ["LiveServer", "LiveServerPort", "LiveServerAsk", "LiveServerRemember"]],
]
## The category shown last time, shown again.
static var _last_category := 0
var _categories : HBoxContainer
var _pages : Array[Control] = []
var _pages_holder : MarginContainer

func _ready() -> void:
	_make_categories()

func _make_categories() -> void:
	var tabs : TabContainer = $VBoxContainer/TabContainer
	var general : Control = tabs.get_node("General")
	_categories = HBoxContainer.new()
	_categories.name = "Categories"
	_categories.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	_categories.add_child(list)
	_categories.add_child(VSeparator.new())
	_pages_holder = MarginContainer.new()
	_pages_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_categories.add_child(_pages_holder)
	var group := ButtonGroup.new()
	for i in CATEGORIES.size():
		var page := VBoxContainer.new()
		page.name = CATEGORIES[i][0]
		for option_name in CATEGORIES[i][1]:
			var option := general.get_node_or_null(option_name)
			if option:
				option.reparent(page)
		_pages_holder.add_child(page)
		_pages.append(page)
		var button := Button.new()
		button.text = CATEGORIES[i][0]
		button.toggle_mode = true
		button.button_group = group
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_show_category.bind(i))
		list.add_child(button)
	for option in general.get_children(): # Not in a category yet
		if !String(option.name).begins_with("Space"):
			option.reparent(_pages[0])
	$VBoxContainer.add_child(_categories)
	$VBoxContainer.move_child(_categories, tabs.get_index())
	tabs.free()
	_show_category(clampi(_last_category, 0, _pages.size() - 1))

func _show_category(index : int) -> void:
	_last_category = index
	for i in _pages.size():
		_pages[i].visible = i == index
	(_categories.get_child(0).get_child(index) as Button).button_pressed = true

## As big as the biggest category, so the dialog keeps its size from one to the next.
func _fit_pages() -> void:
	var biggest := Vector2.ZERO
	for page in _pages:
		biggest = biggest.max(page.get_combined_minimum_size())
	_pages_holder.custom_minimum_size = biggest

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		queue_free()

func edit_preferences(c : ConfigFile) -> void:
	config = c
	update_controls(_categories)
	popup_centered()

func update_controls(p : Node) -> void:
	for c in p.get_children():
		if c.has_method("init_from_config"):
			c.init_from_config(config)
			_connect_option(c)
		update_controls(c)

## Every option applies and saves as soon as it changes, no Apply/OK needed.
func _connect_option(option : Node) -> void:
	var callback := _on_option_changed.bind(option).unbind(1)
	if option is BaseButton and option.toggle_mode and !option.toggled.is_connected(callback):
		option.toggled.connect(callback)
	elif option is OptionButton and !option.item_selected.is_connected(callback):
		option.item_selected.connect(callback)
	elif option is Range and !option.value_changed.is_connected(callback):
		option.value_changed.connect(callback)

# Options waiting to be applied (number sliders apply once released)
var _pending_options : Array[Node] = []

func _on_option_changed(option : Node) -> void:
	if !_pending_options.has(option):
		_pending_options.append(option)
	set_process(true)

func _process(_delta : float) -> void:
	if _pending_options.is_empty():
		set_process(false)
		return
	for option in _pending_options:
		if "sliding" in option and option.sliding:
			return # Rescaling the UI under the finger while dragging would make the value jump
	for option in _pending_options:
		option.update_config(config)
	_pending_options.clear()
	set_process(false)
	emit_signal("config_changed")
	mt_globals.save_config()

func update_config(p : Node) -> void:
	for c in p.get_children():
		if c.has_method("update_config"):
			c.update_config(config)
		update_config(c)


func _on_Preferences_about_to_show():
	await get_tree().process_frame
	_fit_pages()
	_on_VBoxContainer_minimum_size_changed()

func _on_VBoxContainer_minimum_size_changed():
	size = $VBoxContainer.get_rect().size+Vector2(4, 4)
	


func _on_InstallLanguage_pressed():
	var dialog = load("res://UI/windows/file_dialog/file_dialog.tscn").instance()
	add_child(dialog)
	dialog.rect_min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.add_filter("*.po,*.translation,*.csv;Translation file")
	var files = await dialog.select_files()
	if files.size() > 0:
		var locale = load("res://locale/locale.gd").new()
		locale.install_translation(files[0])
		update_language_list()

func update_language_list():
	var language = find_child("Language", true, false)
	language.init_from_locales()
	language.init_from_config(config)

func _on_DownloadLanguage_pressed():
	var download_popup = load("res://UI/windows/preferences/language_download.tscn").instance()
	mt_globals.main_window.add_child(download_popup)
	download_popup.connect("tree_exited", self, "_on_DownloadLanguage_closed")

func _on_DownloadLanguage_closed():
	var locale = load("res://locale/locale.gd").new()
	locale.read_translations()
	update_language_list()
