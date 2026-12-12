extends Panel
class_name window_manager

@export_enum("Layers Panel", "Properties", "Graph", "Tool Settings", "Project Settings", "Reference Panel", "Content Browser", "Shading Reference", "Live Server", "Node Editor", "History", "Palette")\
var init_window : int = 0


## The panels a dock tab can show (their names are the tabs' names).
const WINDOWS := [
	{scene=preload("res://UI/panels/layers/layers.tscn"),name="Layers Panel"},
	{scene=preload("res://UI/panels/layer_inspector/LayerInspector.tscn"),name="Properties"},
	{scene=preload("res://UI/panels/graph/graph.tscn"),name="Graph"},
	{scene=preload("res://UI/panels/tools bar/tool_settings.tscn"),name="Tool Settings"},
	{scene=preload("res://UI/panels/graph/GraphSettings.tscn"),name="Project Settings"},
	{scene=preload("res://UI/panels/reference/reference_panel.tscn"),name="Reference Panel"},
	{scene=preload("res://UI/panels/content_browser/content_browser.tscn"),name="Content Browser"},
	{scene=preload("res://UI/panels/shading_reference/shading_reference.tscn"),name="Shading Reference"},
	{scene=preload("res://UI/widgets/live_server/live_server_status.tscn"),name="Live Server"},
	{scene=preload("res://UI/panels/node_graph/node_graph_panel.tscn"),name="Node Editor"},
	{scene=preload("res://UI/panels/history/history_panel.tscn"),name="History"},
	{scene=preload("res://UI/panels/palette/palette_panel.tscn"),name="Palette"},
]
var windows : Array = WINDOWS

@onready var window_button : OptionButton = $VBoxContainer/WindowOptions
@onready var panel : PanelContainer = $VBoxContainer/PanelContainer
## Picks the panel shown here: the menu button at the right of the tabs (see DockablePanel). The
## option button keeps the choice, hidden, so the tabs are the only row above the panel.
var _menu := PopupMenu.new()

func _process(_delta):
	if $VBoxContainer/PanelContainer.get_child_count() == 0:
		change_window(window_button.get_selected_id())
	if name != windows[window_button.get_selected_id()].name:
		name = windows[window_button.get_selected_id()].name
func _ready():
	window_button.visible = false
	window_button.connect("item_selected",change_window)
	for window in windows:
		window_button.add_item(window.name)
		_menu.add_radio_check_item(window.name)
	_menu.add_separator()
	_menu.add_item("Close", CLOSE_ID)
	_menu.id_pressed.connect(func(id): close_panel() if id == CLOSE_ID else change_window(id))
	_menu.about_to_popup.connect(func(): _menu.set_item_disabled(_menu.get_item_index(CLOSE_ID), !can_close()))
	add_child(_menu)
	change_window(init_window)


func change_window(index:int):
	if panel.get_child_count() > 0:
		var child = panel.get_child(0)
		panel.remove_child(child)
		child.queue_free()
	panel.add_child(windows[index].scene.instantiate())
	window_button.select(index)
	for i in _menu.item_count:
		_menu.set_item_checked(i, i == index)

## The dock's tab menu (DockablePanel shows it at the right of the tabs).
func get_tab_menu() -> PopupMenu:
	return _menu

const CLOSE_ID := 1000

## Every panel can close but the last canvas (Graph): the app needs one.
func can_close() -> bool:
	if windows[window_button.get_selected_id()].name != "Graph":
		return true
	for sibling in get_parent().get_children():
		if sibling != self and sibling is window_manager and !sibling.is_queued_for_deletion() \
				and sibling.windows[sibling.window_button.get_selected_id()].name == "Graph":
			return true
	return false

## Closes this panel (its tab's menu, or right-click on the tab). Layouts that name it open it again.
func close_panel() -> void:
	if !can_close():
		return
	var container := get_parent()
	container.remove_child(self)
	queue_free()
	
