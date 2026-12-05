extends InspectorBase

var current_project : Project 
var _built_selection : Array[base_layer] = []

func _process(_delta):
	if !ProjectsManager.current_project:
		visible = false
		current_object = null
		current_object_changed.emit()
		return
	if !current_project or current_project != ProjectsManager.current_project:
		visible = false
		current_project = ProjectsManager.current_project
		return
	if current_project.layers_container.selected_layers.is_empty():
		current_object = null
		current_object_changed.emit()
		visible = false
		return
	
	var selected := current_project.layers_container.selected_layers
	if current_object != selected.front() or selected != _built_selection:
		current_object = selected.front()
		_built_selection = selected.duplicate() # Rebuilt when other layers join or leave too
		current_object_changed.emit()
	if current_object.main_object == null:
		return
	visible = true
	if !current_object.changed.is_connected(update):
		current_object.connect("changed",update)

# -----------------------------------------------------------------------
#       Several layers selected (Blender style): shared properties,
#       the active layer's values, Alt (or the toggle) edits them all
# -----------------------------------------------------------------------

## Touch screens have no Alt: this makes every edit apply to all selected layers.
var apply_to_all : bool = false
var _last_edit : Array = []
var _last_edit_time : int = 0

func _selected() -> Array[base_layer]:
	return current_project.layers_container.selected_layers if current_project else [] as Array[base_layer]

## Only the properties every selected layer has (same key), in the active layer's order. The
## effects' groups come last, after the layer type's own settings.
func _get_view():
	var view = current_object.get_inspector_properties()
	if view is Array:
		var groups : Array[String] = view[0].filter(func(g): return !g.begins_with("Effect"))
		groups.append_array(view[0].filter(func(g): return g.begins_with("Effect")))
		view[0] = groups
	var selected := _selected()
	if selected.size() < 2 or !(view is Array):
		return view
	var shared := {}
	var groups : Array[String] = []
	for key in view[1]:
		var everywhere := true
		for layer in selected:
			var other = layer.get_inspector_properties()
			if !(other is Array) or !other[1].has(key):
				everywhere = false
				break
		if everywhere:
			shared[key] = view[1][key]
			if !groups.has(view[1][key]):
				groups.append(view[1][key])
	return [groups, shared]

static func _property_name(key : String) -> String:
	return key.split(":")[0].split(",")[0]

func create_ui():
	super.create_ui()
	if current_object == null:
		return
	_add_parent_row()
	var selected := _selected()
	if selected.size() < 2:
		return
	# A header saying what edits change, with the toggle for touch screens
	var header := VBoxContainer.new()
	var label := Label.new()
	label.text = "%d layers selected: edits change \"%s\" (hold Alt for all)" % [selected.size(), current_object.name]
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(label)
	var toggle := CheckBox.new()
	toggle.text = "Apply to all selected"
	toggle.button_pressed = apply_to_all
	toggle.toggled.connect(func(on): apply_to_all = on)
	header.add_child(toggle)
	properties_box.add_child(header)
	properties_box.move_child(header, 0)
	_mark_mixed_values()

func update():
	super.update()
	_mark_mixed_values()

## "≈" before the names of properties whose values differ between the selected layers.
func _mark_mixed_values():
	var selected := _selected()
	var index := 0
	for key in properties_box._keys:
		var editor : Control = properties_box._editors[index]
		index += 1
		if !is_instance_valid(editor) or editor.get_parent() == null:
			continue
		var name_label := editor.get_parent().get_child(0) as Label
		if name_label == null:
			continue
		var mixed := false
		if selected.size() > 1 and !(current_object.get(key) is Callable):
			for layer in selected:
				if !_same_value(layer.get(key), current_object.get(key)):
					mixed = true
					break
		var plain := name_label.text.trim_prefix("≈ ")
		name_label.text = ("≈ " + plain) if mixed else plain
		name_label.tooltip_text = "The selected layers have different values (showing the active layer's)" if mixed else ""

func value_changed(property : String, value):
	# The inspector refreshing its fields (the layer changed elsewhere, e.g. while rotating) sets
	# them to the layer's own values: not an edit, no undo step
	if _refreshing or (!(value is Callable) and _same_value(current_object.get(property), value)):
		return
	var selected := _selected()
	var targets : Array = [current_object]
	if selected.size() > 1 and (apply_to_all or Input.is_key_pressed(KEY_ALT)):
		targets = selected.filter(func(layer): return _view_has(layer, property))
	if value is Callable: # A button: it already ran for the active layer, run it for the others
		for layer in targets:
			if layer != current_object:
				var action = layer.get(property)
				if action is Callable:
					action.call()
		return
	current_object.disconnect("changed", update)
	var history : ProjectHistory = current_project.history
	# Dragging a slider is one undo step: edits of the same property on the same layers within half
	# a second merge (merging other edits would undo the wrong layers)
	var edit := [property, targets]
	var now := Time.get_ticks_msec()
	var merge : bool = edit == _last_edit and now - _last_edit_time < 500
	_last_edit = edit
	_last_edit_time = now
	history.create_action("Set " + property.capitalize(), UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	for layer in targets:
		history.add_do_property(layer, property, value)
		history.add_undo_property(layer, property, layer.get(property))
	history.commit_action()
	current_object.connect("changed", update)
	ProjectsManager.send_changed_signal()
	var view = _get_view()
	if view is Array and view[1].size() != properties_box._editors.size():
		current_object_changed.emit()
	else:
		_mark_mixed_values()

func _view_has(layer : base_layer, property : String) -> bool:
	var view = layer.get_inspector_properties()
	if !(view is Array):
		return false
	for key in view[1]:
		if _property_name(key) == property or key.split(":").has(property): # e.g. scale:lock_aspect
			return true
	return false

# -----------------------------------------------------------------------
#      Parent: pick the layer to move this one into, from the tree
# -----------------------------------------------------------------------

func _add_parent_row():
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "Parent"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var button := Button.new()
	button.text = (current_object.parent.name if current_object.parent else "(none: top level)") + "  ▾"
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.tooltip_text = "Move this layer into another one (Alt: all selected layers)"
	button.pressed.connect(_open_parent_picker.bind(button))
	row.add_child(button)
	properties_box.add_child(row)
	properties_box.move_child(row, 0)

## A popup with the layers tree: picking one moves the layer into it.
func _open_parent_picker(button : Button):
	var move_all : bool = _selected().size() > 1 and (apply_to_all or Input.is_key_pressed(KEY_ALT))
	var moving : Array = _selected().duplicate() if move_all else [current_object]
	var container := current_project.layers_container
	var popup := PopupPanel.new()
	var tree := Tree.new()
	tree.custom_minimum_size = Vector2(260, 320)
	tree.hide_root = true
	var root := tree.create_item()
	var none := tree.create_item(root)
	none.set_text(0, "(none: top level)")
	none.set_metadata(0, null)
	_fill_parent_tree(tree, root, container.layers, moving)
	tree.item_activated.connect(func(): _pick_parent(tree.get_selected(), moving, popup))
	tree.item_selected.connect(func(): _pick_parent(tree.get_selected(), moving, popup))
	popup.add_child(tree)
	add_child(popup)
	popup.popup_hide.connect(popup.queue_free)
	var at := Vector2i(button.get_screen_position() + Vector2(0, button.size.y))
	var window_size := DisplayServer.window_get_size()
	at.x = clampi(at.x, 0, maxi(window_size.x - 270, 0)) # Kept inside the window
	at.y = clampi(at.y, 0, maxi(window_size.y - 330, 0))
	popup.popup(Rect2i(at, Vector2i(260, 320)))

func _fill_parent_tree(tree : Tree, parent_item : TreeItem, layers : Array, moving : Array):
	for layer in layers:
		var item := tree.create_item(parent_item)
		item.set_text(0, layer.name)
		item.set_metadata(0, layer)
		# A layer can't go into itself or into its own children
		var blocked := moving.any(func(m): return m == layer or current_project.layers_container.is_ancestor_of(m, layer))
		item.set_selectable(0, !blocked)
		if blocked:
			item.set_custom_color(0, Color(1, 1, 1, 0.35))
		_fill_parent_tree(tree, item, layer.children, moving)

func _pick_parent(item : TreeItem, moving : Array, popup : PopupPanel):
	if item == null:
		return
	var target = item.get_metadata(0)
	var container := current_project.layers_container
	for layer in moving:
		if layer.parent != target:
			container.move_layer_into(layer, target) # Undoable
	popup.hide()
	current_object_changed.emit() # Shows the new parent

static func _same_value(a, b) -> bool:
	if typeof(a) != typeof(b):
		return (a is float or a is int) and (b is float or b is int) and is_equal_approx(float(a), float(b))
	if a is float:
		return is_equal_approx(a, b)
	if a is Vector2 or a is Color:
		return a.is_equal_approx(b)
	if a is Gradient and b is Gradient: # Ramps are replaced on each edit: compare the stops
		return a.offsets == b.offsets and a.colors == b.colors and a.interpolation_mode == b.interpolation_mode
	return a == b
