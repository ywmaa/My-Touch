class_name Canvas
extends Node2D

@onready var animation_player = $AnimationPlayer
#@onready var pixel_grid = $PixelGrid
var sprites : Array[Node]
var current_project : Project
func _ready() -> void:
	pass
func _draw() -> void:

	if current_project == null:
		return
	
	var position_tmp := position
	var scale_tmp := scale
	if mt_globals.mirror_view:
		position_tmp.x = position_tmp.x + ProjectsManager.current_project.canvas_size.x
		scale_tmp.x = -1
	draw_set_transform(position_tmp, rotation, scale_tmp)
	
	# Draw current frame layers
		
	draw_set_transform(position, rotation, scale)

## The layer nodes placed by the last render, to take off again before the next one.
var _placed : Array[Node] = []

func rerender():
	remove_children(self)
	if current_project == null:
		return
	render(self, current_project.layers_container.layers)

## Takes off the layer nodes (and whatever else sits directly on the canvas), but not what's inside
## a layer's node: its light occluders, shadow sprite, display... stay with it.
func remove_children(node: Node):
	for placed in _placed:
		if is_instance_valid(placed) and placed.get_parent():
			placed.get_parent().remove_child(placed)
	_placed.clear()
	for child in node.get_children():
		node.remove_child(child)

func _process(_delta):
#	if Input.is_action_just_pressed("mouse_left"):
#		for image in get_children():
#			if image.get_rect().has_point(image.to_local(get_global_mouse_position())):
#				pass
#				print("A click!")
	if current_project != ProjectsManager.current_project:
		current_project = ProjectsManager.current_project
		rerender()
	if current_project and current_project.layers_container.layers.size() != get_child_count():
		rerender()
	ReceivedShadows.update(self, current_project)
	queue_redraw()
	
	if !ProjectsManager.current_project:
		return
	get_parent().size = ProjectsManager.current_project.canvas_size
	if get_parent().msaa_2d != get_viewport().msaa_2d:
		get_parent().msaa_2d = get_viewport().msaa_2d

func render(p:Node, layers_array:Array[base_layer], _parent_layer:base_layer=null):
	for layer in layers_array:
		var instance = layer.get_canvas_node()
		var placed = layer.get_render_node() # The node, or the effect groups holding it
		if placed.get_parent():
			placed.get_parent().remove_child(placed)
		p.add_child(placed)
		_placed.append(placed)
		layer.refresh()
		render(instance, layer.children, layer) # Add Children
		instance.owner = self
		if layer is project_layer:
			render(instance, layer.project.layers_container.layers)
