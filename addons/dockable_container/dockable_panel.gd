@tool
extends TabContainer

signal tab_layout_changed(tab)

var leaf: DockableLayoutPanel:
	get:
		return get_leaf()
	set(value):
		set_leaf(value)

var _leaf: DockableLayoutPanel


func _ready() -> void:
	drag_to_rearrange_enabled = true
	get_tab_bar().tab_rmb_clicked.connect(_on_tab_rmb_clicked)


## Right-click on a tab (long press on touch screens): a menu to close that panel, when its
## control can close (close_panel(), can_close()).
func _on_tab_rmb_clicked(tab: int) -> void:
	if Engine.is_editor_hint():
		return
	var ref := get_tab_control(tab) as DockableReferenceControl
	var control: Control = ref.reference_to if ref else null
	if control == null or !control.has_method("close_panel"):
		return
	var menu := PopupMenu.new()
	menu.add_item("Close " + str(control.name))
	menu.set_item_disabled(0, control.has_method("can_close") and !control.can_close())
	menu.id_pressed.connect(func(_id): control.close_panel())
	menu.popup_hide.connect(menu.queue_free)
	get_window().add_child(menu) # (Not a child here: the tab container takes its children for tabs)
	menu.popup_on_parent(Rect2i(Vector2i(get_global_mouse_position()), Vector2i.ZERO)) # (Its window may be a floating one)


func _enter_tree() -> void:
	active_tab_rearranged.connect(_on_tab_changed)
	tab_selected.connect(_on_tab_selected)
	tab_changed.connect(_on_tab_changed)


func _exit_tree() -> void:
	active_tab_rearranged.disconnect(_on_tab_changed)
	tab_selected.disconnect(_on_tab_selected)
	tab_changed.disconnect(_on_tab_changed)


func track_nodes(nodes: Array[Control], new_leaf: DockableLayoutPanel) -> void:
	_leaf = null  # avoid using previous leaf in tab_changed signals
	var min_size := mini(nodes.size(), get_child_count())
	# remove spare children
	for i in range(min_size, get_child_count()):
		var child := get_child(min_size) as DockableReferenceControl
		child.reference_to = null
		remove_child(child)
		child.queue_free()
	# add missing children
	for i in range(min_size, nodes.size()):
		var ref_control := DockableReferenceControl.new()
		add_child(ref_control)
	assert(nodes.size() == get_child_count(), "FIXME")
	# setup children
	for i in nodes.size():
		var ref_control := get_child(i) as DockableReferenceControl
		ref_control.reference_to = nodes[i]
		set_tab_title(i, nodes[i].name)
	set_leaf(new_leaf)


func get_child_rect() -> Rect2:
	var control := get_current_tab_control()
	return Rect2(position + control.position, control.size)


func set_leaf(value: DockableLayoutPanel) -> void:
	if get_tab_count() > 0 and value:
		current_tab = clampi(value.current_tab, 0, get_tab_count() - 1)
	_leaf = value
	_update_popup()


## The menu button at the right of the tabs (like the Godot editor's docks): the current tab's
## own menu, when its control has one (get_tab_menu() -> PopupMenu).
func _update_popup() -> void:
	if Engine.is_editor_hint():
		return # The panels' scripts don't run in the editor
	var ref := get_current_tab_control() as DockableReferenceControl
	var control: Control = ref.reference_to if ref else null
	set_popup(control.get_tab_menu() if control and control.has_method("get_tab_menu") else null)


func get_leaf() -> DockableLayoutPanel:
	return _leaf


func get_layout_minimum_size() -> Vector2:
	return get_combined_minimum_size()


func _on_tab_selected(tab: int) -> void:
	_update_popup()
	if _leaf:
		_leaf.current_tab = tab


func _on_tab_changed(tab: int) -> void:
	_update_popup()
	if not _leaf:
		return
	var control := get_tab_control(tab)
	if not control:
		return
	var tab_name := control.name
	var name_index_in_leaf := _leaf.find_name(tab_name)
	if name_index_in_leaf != tab:  # NOTE: this handles added tabs (index == -1)
		tab_layout_changed.emit(tab)
