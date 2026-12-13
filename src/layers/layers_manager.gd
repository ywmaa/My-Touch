extends Resource
class_name layers_manager

@export var layers : Array[base_layer]
var selected_layers : Array[base_layer] = []
var canvas: Node 

signal layers_changed
func add_layer(new_layer:base_layer, parent:base_layer=null):
	if parent and !parent.accepts_children(): # e.g. a reference layer
		if find_parent_array(new_layer) != null:
			return # Already in the tree: stays where it is
		parent = null # New: at the top level instead
	if parent:
		remove_layer(new_layer)
		parent.add_child(new_layer)
	else:
		if !layers.has(new_layer):
			layers.append(new_layer)
	_on_layers_changed()

## Makes adding [param layer] (already added) one undo step: undo removes it, redo puts it back
## at the same place.
func record_added_layer(layer : base_layer, action_name := "Add Layer") -> void:
	var project : Project = layer.parent_project if layer.parent_project else ToolsManager.current_project
	var siblings = find_parent_array(layer)
	if project == null or project.undo_redo == null or siblings == null:
		return
	var history : ProjectHistory = project.history
	history.create_action(action_name)
	history.add_do_method(_place_layer.bind(layer, layer.parent, siblings.find(layer)))
	history.add_undo_method(remove_layer.bind(layer))
	history.add_do_reference(layer)
	history.commit_action(false) # Already added
	project.need_save = true

## Deletes [param layer] as one undo step; undo puts it back where it was.
func delete_layer_with_undo(layer : base_layer) -> void:
	var project : Project = layer.parent_project if layer.parent_project else ToolsManager.current_project
	var siblings = find_parent_array(layer)
	if project == null or siblings == null:
		return
	var history : ProjectHistory = project.history
	history.create_action("Delete Layer")
	history.add_do_method(remove_layer.bind(layer))
	history.add_undo_method(_place_layer.bind(layer, layer.parent, siblings.find(layer)))
	history.add_undo_reference(layer)
	history.commit_action()

func remove_layer(layer : base_layer) -> void:
	var layers_array = find_parent_array(layer)
	if layers_array:
		deselect_layer(layer)
		layers_array.erase(layer)
		_on_layers_changed()

func select_layer_name(layer_name):
	if find_layer(layer_name) == null:
		return
	if !selected_layers.has(find_layer(layer_name)):
		selected_layers.append(find_layer(layer_name)) 
	_on_layers_changed()
func find_layer(name:String):
	for l in layers:
		if l.name == name:
			return l
	return null

func select_layer(layer : base_layer) -> void:
	#if layers.has(layer):
	if !selected_layers.has(layer):
		selected_layers.append(layer)
	_on_layers_changed()

## The layer tools apply to: the first selected one (see ToolsManager.handle_image_input).
func get_active_layer() -> base_layer:
	return selected_layers[0] if !selected_layers.is_empty() else null

func deselect_layer(layer : base_layer) -> void:
	if selected_layers.has(layer):
		selected_layers.erase(layer)
	_on_layers_changed()

func _on_layers_changed() -> void:
	emit_signal("layers_changed")
	ProjectsManager.refresh()
	

func duplicate_layer(source_layer, parent:base_layer=null) -> void:
	ProjectsManager.select_none()
	source_layer.parent = parent
	source_layer.parent_project = ToolsManager.current_project
	var layer = source_layer.get_copy(get_unused_layer_name())
	layer.effect_graph = source_layer.effect_graph.duplicate(true)
	if source_layer == parent:
		layer.children.clear()
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action("Layer duplication/paste action")
	history.add_do_method(add_layer.bind(layer, parent))
	history.add_do_method(select_layer.bind(layer))
	#history.add_do_reference(layer)
	
	history.add_undo_method(remove_layer.bind(layer))
	history.commit_action(true)



## Moves [param layer] into [param target_parent] (null for the top level) before the layer
## currently at [param index] (-1 to add it last). Returns false if the move isn't possible,
## like moving a layer into itself or one of its children.
func move_layer_into(layer : base_layer, target_parent : base_layer, index : int = -1, with_undo : bool = true) -> bool:
	assert(layer != null)
	if target_parent == layer or is_ancestor_of(layer, target_parent):
		return false
	if target_parent and !target_parent.accepts_children():
		return false
	var from_array : Array = find_parent_array(layer)
	if from_array == null:
		return false
	var from_parent : base_layer = layer.parent
	var from_index : int = from_array.find(layer)
	var to_array : Array = target_parent.children if target_parent else layers
	if index < 0 or index > to_array.size():
		index = to_array.size()
	if to_array == from_array and index > from_index:
		index -= 1 # The layer itself is removed first
	if to_array == from_array and index == from_index:
		return false # Nothing changes
	if with_undo:
		var history : ProjectHistory = ToolsManager.current_project.history
		history.create_action("Move Layer")
		history.add_do_method(_place_layer.bind(layer, target_parent, index))
		history.add_undo_method(_place_layer.bind(layer, from_parent, from_index))
		history.commit_action()
	else:
		_place_layer(layer, target_parent, index)
	return true

## Puts [param layer] at exactly [param index] of [param parent]'s children (or the top level).
func _place_layer(layer : base_layer, parent : base_layer, index : int) -> void:
	if parent and is_ancestor_of(layer, parent):
		# Into itself or its own child: a loop (the layer would contain itself). Undo steps saved
		# by projects before relink_parents may ask for it: the layer stays where it is
		push_warning("Not moving layer \"%s\" into \"%s\": it would be inside itself" % [layer.name, parent.name])
		return
	var from_array = find_parent_array(layer) # null for a layer not placed yet (new, or deleted)
	if from_array != null:
		from_array.erase(layer)
	var to_array : Array = parent.children if parent else layers
	to_array.insert(clampi(index, 0, to_array.size()), layer)
	layer.parent = parent
	if parent:
		layer.parent_project = parent.parent_project
	if ProjectsManager.current_project:
		ProjectsManager.current_project.need_save = true
	_on_layers_changed()

## True if [param layer] is [param other] or one of its parents. Looks through the children
## lists, not the parent links (which a project file doesn't keep, see relink_parents).
func is_ancestor_of(layer : base_layer, other : base_layer) -> bool:
	if other == null or layer == null:
		return false
	if other == layer:
		return true
	for child in layer.children:
		if is_ancestor_of(child, other):
			return true
	return false

## Sets every layer's parent from the children lists. A project file can't keep the parent links
## (a parent and its children pointing at each other is a loop Godot doesn't save): without this,
## a reopened project's nested layers had none, so moving one failed, and the check against moving
## a layer into its own child let it through (the layer then contained itself). A layer listed
## twice stays only at its first place.
func relink_parents() -> void:
	var seen := {}
	_relink(layers, null, seen)

func _relink(array : Array, parent_layer : base_layer, seen : Dictionary) -> void:
	for layer in array.duplicate():
		if layer == null or seen.has(layer):
			array.erase(layer)
			continue
		seen[layer] = true
		layer.parent = parent_layer
		_relink(layer.children, layer, seen)

func move_layer_up(layer : base_layer) -> void:
	var array : Array = find_parent_array(layer)
	var orig_index = array.find(layer)
	if orig_index > 0:
		array.erase(layer)
		array.insert(orig_index-1, layer)
		_on_layers_changed()

func move_layer_down(layer : base_layer) -> void:
	var array : Array = find_parent_array(layer)
	var orig_index = array.find(layer)
	if orig_index < array.size()-1:
		array.erase(layer)
		array.insert(orig_index+1, layer)
		_on_layers_changed()



## The list [param layer] is in (its parent's children, or the top level), or null if it isn't in
## the project. Searches the tree when the parent link is missing or wrong (and fixes it).
func find_parent_array(layer : base_layer, layer_array : Array = layers):
	if layer.parent and layer.parent.children.has(layer):
		return layer.parent.children
	var found = _find_array(layer, layer_array, null)
	if found != null:
		layer.parent = found[1]
		return found[0]
	return null

## [the list holding layer, its parent layer (null at the top)], or null.
func _find_array(layer : base_layer, array : Array, parent_layer : base_layer):
	if array.has(layer):
		return [array, parent_layer]
	for other in array:
		var found = _find_array(layer, other.children, other)
		if found != null:
			return found
	return null


## "new_layer", or "new_layer N" with the lowest N no layer (child layers too) is named yet.
## Checks every name: new layers can go anywhere in the list, so the names aren't in order.
func get_unused_layer_name() -> String:
	var taken := {}
	_collect_names(layers, taken)
	var return_name := "new_layer"
	var count := 0
	while taken.has(return_name):
		count += 1
		return_name = "new_layer " + str(count)
	return return_name

func _collect_names(array : Array, taken : Dictionary) -> void:
	for layer in array:
		taken[layer.name] = true
		_collect_names(layer.children, taken)
