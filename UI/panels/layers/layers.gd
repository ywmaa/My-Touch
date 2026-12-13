extends VBoxContainer

# The layer object
var layers : layers_manager
var has_focus
@onready var tree = $Tree
func _ready():
	tree.connect("selection_changed",_on_Tree_selection_changed)
	self.connect("mouse_entered",_on_mouse_entered)
	self.connect("mouse_exited",_on_mouse_exited)
## The buttons' white icons follow the theme (dark on a light one).
func _notification(what : int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and has_node("Buttons"):
		for button in $Buttons.get_children():
			if button is TextureButton:
				button.self_modulate = ThemeIcons.tint(self)

func _process(_delta):
	if !ProjectsManager.current_project:
		visible = false
		return
	visible = true
	if ProjectsManager.current_project:
		set_layers(ProjectsManager.current_project.layers_container)
	else:
		set_layers([])
func set_layers(_layers) -> void:
	layers = _layers
	tree.layers = layers
	if layers:
#		layers.load_layers()
		tree.update_from_layers(layers.layers, layers.selected_layers)
	else:
		tree.update_from_layers([], [])

func _on_Tree_selection_changed(new_selected) -> void:
	var empty_layers_array : Array[base_layer] = []
	ProjectsManager.current_project.layers_container.selected_layers = empty_layers_array
	for item in new_selected:
		ProjectsManager.current_project.layers_container.select_layer(item.get_meta("layer"))

## A new layer above the selected one (drawn above it, same parent), of the same type. Layers
## that need a source (images, projects) get a paint layer instead. With nothing selected it goes
## on top.
func _on_Add_pressed():
	var project : Project = ProjectsManager.current_project
	if project == null:
		return
	var container : layers_manager = project.layers_container
	var selected : base_layer = container.get_active_layer()
	# A layer of the active one's kind (a paint layer when it has none to make more of)
	var layer : base_layer = object_layer.new(base_layer.LAYER_TYPE.RASTER)
	if selected is object_layer and selected.type != base_layer.LAYER_TYPE.IMAGE:
		layer = object_layer.new(selected.type)
	elif selected is light_layer or selected is post_process_layer:
		layer = selected.get_script().new()
	layer.init(container.get_unused_layer_name(), project)
	if selected:
		var siblings : Array = container.find_parent_array(selected)
		container._place_layer(layer, selected.parent, siblings.find(selected) + 1)
	container.record_added_layer(layer)
	ProjectsManager.select_none()
	container.select_layer(layer)

func _on_add_layer_menu(id):
	layers.add_layer(id)
	layers.get_parent().initialize_layers_history()

func _on_Duplicate_pressed():
	var current = tree.get_selected()
	if current != null:
		layers.duplicate_layer(current.get_meta("layer"))

func _on_Remove_pressed():
	ProjectsManager.remove_selection()


# Up in the list is drawn higher: later in the array. The active layer (the tree's own selection
# can be a frame old, it's rebuilt every frame).
func _on_Up_pressed():
	var current : base_layer = layers.get_active_layer() if layers else null
	if current != null:
		layers.move_layer_down(current)

func _on_Down_pressed():
	var current : base_layer = layers.get_active_layer() if layers else null
	if current != null:
		layers.move_layer_up(current)

func _on_Config_pressed():
	pass

func _input(_event):
	# Over the Node Editor, Delete removes nodes, not layers; with strokes selected (Stroke Edit),
	# the strokes
	if Input.is_action_just_pressed("delete") and !NodeGraphPanel.mouse_over_any(get_tree()) \
			and !ToolsManager.current_tool_owns_edit_keys():
		_on_Remove_pressed()

func _on_mouse_entered():
	has_focus = true


func _on_mouse_exited():
	has_focus = false
