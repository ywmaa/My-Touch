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

## Marks nodes the canvas made for one render only (freed at the next).
const FREE_ON_RERENDER := "mt_free_on_rerender"
## The layer nodes placed by the last render, to take off again before the next one.
var _placed : Array[Node] = []

func rerender():
	remove_children(self)
	_group_bits.clear()
	var layers : Array[base_layer] = []
	if current_project:
		layers = current_project.layers_container.layers
	# Post-process layers no longer at the top of the shown project give their viewport back
	var posts := layers.filter(func(layer): return layer is post_process_layer)
	for layer in _post_layers:
		if !posts.has(layer):
			layer.release()
	_post_layers = posts
	if current_project == null:
		for layer in _isolated:
			if is_instance_valid(layer) and layer.isolated_effects:
				layer.isolated_effects.release()
				layer.isolated_effects = null
		for layer in _nested_posts:
			if is_instance_valid(layer):
				layer.stop_nested()
		_nested_posts = []
		_isolated = []
		return
	var isolated_before := _isolated
	_isolated = []
	var nested_before := _nested_posts
	_nested_posts = []
	var working := post_process_layer.pick_working(self, layers) # Before placing: their nodes depend on it
	render(self, layers)
	for layer in nested_before: # Post-process layers not working inside a layer anymore
		if is_instance_valid(layer) and !_nested_posts.has(layer):
			layer.stop_nested()
	for layer in isolated_before: # Not nested in effects anymore, deleted, or in a closed project
		if is_instance_valid(layer) and !_isolated.has(layer) and layer.isolated_effects:
			layer.isolated_effects.release()
			layer.isolated_effects = null
	_group_bits = post_process_layer.assign_groups(self, layers, working)
	_draw_others_in_canvas()
	_post_state = _post_process_state()

## The layers the last render drew on their own (IsolatedEffects).
var _isolated : Array = []
## The post-process layers inside other layers the last render used (post_process_layer.use_nested).
var _nested_posts : Array = []
## The top-level post-process layers of the last render.
var _post_layers : Array = []
## Which canvas render or post-process layer each top-level node draws into (its visibility bit).
var _group_bits := {}
## Which post-process layers could work at the last render: a change places the layers again.
var _post_state : Array = []

func _post_process_state() -> Array:
	var state := []
	for layer in current_project.layers_container.layers:
		if layer is post_process_layer:
			state.append(layer.can_work())
	for layer in current_project._all_layers(current_project.layers_container.layers):
		if layer is post_process_layer and layer.parent != null:
			state.append(layer.can_work_nested())
	return state

## Every frame: post-process layers follow the canvas, and nodes put on the canvas by others since
## the last render draw straight into it (not into the post-process layers' renders too).
func _update_post_processing() -> void:
	if _post_process_state() != _post_state:
		rerender()
	for layer in current_project.layers_container.layers:
		if layer is post_process_layer:
			layer.sync(self)
	_draw_others_in_canvas()
	for layer in _nested_posts:
		if is_instance_valid(layer):
			layer._effects.set_amount(layer.opacity)

## Nodes on the canvas that aren't layers (put there by others: backgrounds, guides...) draw
## straight into the canvas render, not into the post-process layers' renders too.
func _draw_others_in_canvas() -> void:
	for child in get_children():
		if child is CanvasItem and !_group_bits.has(child) and child.visibility_layer & 1:
			child.visibility_layer = post_process_layer.MAIN_BIT

## Takes off the layer nodes (and whatever else sits directly on the canvas), but not what's inside
## a layer's node: its light occluders, shadow sprite, display... stay with it.
func remove_children(node: Node):
	for placed in _placed:
		if is_instance_valid(placed) and placed.get_parent():
			placed.get_parent().remove_child(placed)
		if is_instance_valid(placed) and placed.has_meta(FREE_ON_RERENDER):
			placed.queue_free() # (Its layer nodes come off it in this loop too, before it goes)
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
	if current_project:
		_update_post_processing()
	queue_redraw()
	
	if !ProjectsManager.current_project:
		return
	get_parent().size = ProjectsManager.current_project.canvas_size
	if get_parent().msaa_2d != get_viewport().msaa_2d:
		get_parent().msaa_2d = get_viewport().msaa_2d

## Whether [param layer] or a layer it's in draws through effects (an effect group).
static func _inside_effects(layer : base_layer) -> bool:
	while layer:
		if layer.has_active_effects():
			return true
		layer = layer.parent
	return false

func render(p:Node, layers_array:Array[base_layer], _parent_layer:base_layer=null):
	# Inside a layer, post-process layers take the layers below them there (see post_process_layer.use_nested):
	# each layer goes into the render of the first one above it, else into p
	var destinations : Array = []
	destinations.resize(layers_array.size())
	var into : Node = p
	for i in range(layers_array.size() - 1, -1, -1):
		destinations[i] = into
		var post = layers_array[i]
		if _parent_layer != null and post is post_process_layer and post.can_work_nested():
			if post.nested_render == null:
				post.nested_render = IsolatedEffects.new()
			var below := Node2D.new() # A new one each time (remove_children frees the old one)
			below.set_meta(FREE_ON_RERENDER, true)
			post.nested = true
			post.use_nested(post.nested_render.place(below, p, self, current_project))
			_placed.append(below)
			_nested_posts.append(post)
			into = below
		elif post is post_process_layer:
			post.nested = false
	for index in layers_array.size():
		var layer : base_layer = layers_array[index]
		var dest : Node = destinations[index]
		var instance = layer.get_canvas_node()
		var placed = layer.get_render_node() # The node, or the effect groups holding it
		# Bit 1, drawn by every render: a node that was on the canvas may be inside another one now
		# (an effect group, a parent layer). Top-level ones get their group's bit after (see
		# post_process_layer.assign_groups)
		for item in [instance, placed]:
			if item is CanvasItem:
				item.visibility_layer = 1
		if layer.has_active_effects() and _inside_effects(_parent_layer):
			# Its effect group would be ignored inside the parent's: it renders on its own
			if layer.isolated_effects == null:
				layer.isolated_effects = IsolatedEffects.new()
			placed = layer.isolated_effects.place(placed, dest, self, current_project)
			_isolated.append(layer)
		elif layer.isolated_effects:
			layer.isolated_effects.release()
			layer.isolated_effects = null
		if placed.get_parent():
			placed.get_parent().remove_child(placed)
		dest.add_child(placed)
		_placed.append(placed)
		layer.refresh()
		render(instance, layer.children, layer) # Add Children
		if is_ancestor_of(instance): # (Not when it renders on its own, see IsolatedEffects)
			instance.owner = self
		if layer is project_layer:
			render(instance, layer.project.layers_container.layers)
