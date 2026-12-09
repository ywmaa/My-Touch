extends base_layer
class_name post_process_layer

## A layer with no picture of its own: its effects (Add Effect in the Properties panel, or
## layer.effect_add) change everything drawn below it. Layers above it aren't changed. Opacity is
## how strongly the effects apply. At the top of the layers tree it changes the layers below it; inside
## another layer, the layers below it in that layer (see use_nested).
##
## How: the layers below it draw into its own viewport instead of the canvas (the same scene,
## World2D shared, but only the layers whose canvas node is on its visibility bit, see
## assign_groups). Its node shows that picture through its effect group, like any layer with
## effects. Lights still light them (same scene), and their own effect groups still work (they
## aren't inside this one). Back buffer copies would be cheaper, but they lose the alpha on the
## Mobile renderer, so transparent parts of the canvas would turn black.

## Visibility bits (Godot has 20): bit 1 every node keeps (descendants of the canvas's children
## never change it), reference_layer.RENDER_LAYER (2), POST_FIRST_BIT.. for the post-process
## layers' groups, MAIN_BIT for the canvas's children drawn straight into the canvas.
const POST_FIRST_BIT := 1 << 2
const POST_COUNT := 17
const MAIN_BIT := 1 << 19
## Every post-process group's bit, which the canvas render skips.
const ALL_POST_BITS := ((1 << POST_COUNT) - 1) * POST_FIRST_BIT

var holder := Node2D.new()
var sprite := Sprite2D.new()
var viewport := SubViewport.new()
## This layer's group bit, 0 while it doesn't work (hidden, no effect on, inside a layer, too many).
var bit := 0
## Its viewport drew since it joined the tree. Until then it doesn't take the layers below (a new
## viewport's first picture can be blank: they draw as they are for that frame instead).
var _drawn := false
var _warming := false

func _init():
	type = LAYER_TYPE.POST_PROCESS
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	sprite.centered = false
	var premultiplied := CanvasItemMaterial.new() # The viewport keeps premultiplied pixels
	premultiplied.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	premultiplied.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED # Lit already, in the viewport
	sprite.material = premultiplied
	holder.add_child(sprite)
	_effects = LayerEffects.new(self)
	_effects.post = true

func init(_name: String, project: Project, parent_layer: base_layer = null):
	name = _name
	parent_project = project
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func get_canvas_node() -> Node:
	return holder

## Whether it can work now (the canvas gives it a bit if so): shown, an effect on, at the top level.
func can_work() -> bool:
	return !hidden and parent == null and _effects.active()

## Inside another layer (Canvas.render): the layers below it there draw in a render of their own
## (IsolatedEffects, own World2D: 2D lights don't reach them), shown here through its effects.
var nested_render : IsolatedEffects
var nested := false

## Whether it works inside another layer now: shown, an effect on.
func can_work_nested() -> bool:
	return !hidden and parent != null and _effects.active()

## Shows [param below] (the nested render's sprite) through its effects, instead of its own viewport.
func use_nested(below : Sprite2D) -> void:
	nested = true
	sprite.visible = false
	holder.transform = Transform2D.IDENTITY # (The top-level way follows the canvas instead)
	if below.get_parent() != holder:
		if below.get_parent():
			below.get_parent().remove_child(below)
		holder.add_child(below)
	_effects.set_amount(opacity)

## Not nested and working anymore: its render goes.
func stop_nested() -> void:
	nested = false
	if nested_render:
		nested_render.release()
		nested_render = null

## Its effect group while it works, else its empty node.
func get_render_node() -> Node:
	if bit != 0 or nested:
		return _effects.wrap(holder)
	_effects.unwrap(holder)
	return holder

func refresh():
	if sprite.get_parent() != holder: # The canvas strips layer nodes' children when it places them
		if sprite.get_parent():
			sprite.get_parent().remove_child(sprite)
		holder.add_child(sprite)
	_effects.update()

## Follows the canvas each frame: its picture lines up with the canvas render whatever the canvas
## node's transform, and the opacity sets how much of the effects shows.
func sync(canvas : Node2D) -> void:
	var render := canvas.get_viewport() as SubViewport
	var working := bit != 0 and viewport.is_inside_tree()
	sprite.visible = working
	if _warming:
		return
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if working else SubViewport.UPDATE_DISABLED
	# Its texture only while the viewport is in the tree (out of it, the texture can't be drawn)
	if !working or render == null:
		sprite.texture = null
		return
	if sprite.texture == null:
		sprite.texture = viewport.get_texture()
	if viewport.size != render.size:
		viewport.size = render.size
	viewport.msaa_2d = render.msaa_2d
	viewport.snap_2d_transforms_to_pixel = render.snap_2d_transforms_to_pixel
	viewport.snap_2d_vertices_to_pixel = render.snap_2d_vertices_to_pixel
	holder.transform = canvas.transform.affine_inverse() # (The holder is the canvas's child)
	_effects.set_amount(opacity)

func accepts_children() -> bool:
	return false

## (It has no area of its own to outline or pick.)
func get_local_bounds() -> Rect2:
	return Rect2()

func get_size():
	return parent_project.canvas_size if parent_project else Vector2.ZERO

func get_rect() -> Rect2:
	return Rect2(Vector2.ZERO, get_size())

## The opacity is stored on the holder's self_modulate (base_layer does that), which draws
## nothing: the shader reads it instead (sync).
func get_inspector_properties() -> Array:
	var view : Array = [[] as Array[String], {}]
	view[0].append("Visibility")
	view[1]["opacity:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Visibility"
	_effects_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	return {"opacity": "how strongly the effects apply to the layers below (0: not at all, 1: fully)"}

func get_copy(_name: String = "copy"):
	var layer := post_process_layer.new()
	layer.init(_name, parent_project, parent)
	layer.opacity = opacity
	layer.effect_graph = effect_graph.duplicate(true)
	return layer

# -----------------------------------------------------------------------
#        Groups: which canvas nodes draw into which post-process layer
# -----------------------------------------------------------------------

## Gives the post-process layers that can work their bits (top level layers, bottom to top), before
## the canvas places them (their node depends on it). Returns them.
static func pick_working(canvas : Node2D, layers : Array) -> Array:
	var working : Array = []
	for layer in layers:
		if layer is post_process_layer:
			layer.bit = 0
			if !layer._drawn or !layer.viewport.is_inside_tree():
				layer._warm_up(canvas) # Even before it has an effect: ready when it gets one
			elif layer.can_work() and working.size() < POST_COUNT:
				working.append(layer)
	for i in working.size():
		working[i].bit = POST_FIRST_BIT << i
	return working

## Takes its viewport out of the canvas render (the layer left the project, or the project closed).
func release() -> void:
	if viewport.get_parent():
		viewport.get_parent().remove_child(viewport)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	sprite.texture = null
	_drawn = false
	bit = 0

## Puts its viewport in the tree and lets it draw once, then has the canvas place the layers again.
func _warm_up(canvas : Node2D) -> void:
	if _warming:
		return
	_warming = true
	_drawn = false
	var render := canvas.get_viewport() as SubViewport
	if viewport.get_parent() != render:
		if viewport.get_parent():
			viewport.get_parent().remove_child(viewport)
		render.add_child(viewport)
	viewport.world_2d = render.world_2d
	viewport.canvas_cull_mask = 1 # (Nothing of the canvas is on bit 1 alone yet)
	viewport.size = render.size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await RenderingServer.frame_post_draw
	_warming = false
	_drawn = viewport.is_inside_tree()
	if is_instance_valid(canvas) and canvas.current_project == parent_project:
		canvas.rerender()

## After the canvas placed its layers: sets the visibility bits of its top-level nodes and the
## post-process viewports. Each node draws into the first working post-process layer above it, or
## straight into the canvas. Returns {node: bit} so the canvas can keep them (and give MAIN_BIT to
## anything else on it).
static func assign_groups(canvas : Node2D, layers : Array, working : Array) -> Dictionary:
	var render := canvas.get_viewport() as SubViewport
	var bits := {}
	var current := MAIN_BIT
	for i in range(layers.size() - 1, -1, -1): # Top to bottom
		var layer : base_layer = layers[i]
		var node := layer.get_render_node() as CanvasItem
		if node and !(layer is reference_layer): # (References keep their own bit: never exported)
			node.visibility_layer = current
			bits[node] = current
		if layer is post_process_layer and layer.bit != 0:
			current = layer.bit
	canvas.visibility_layer = 1 | MAIN_BIT | ALL_POST_BITS # Its children draw in every render
	# Viewports render their child viewports first: the lowest post-process layer's viewport deepest,
	# so each one's picture is ready before the one above draws it, and before the canvas
	var outer : Node = render
	for i in range(working.size() - 1, -1, -1):
		var layer : post_process_layer = working[i]
		layer.viewport.world_2d = render.world_2d
		layer.viewport.canvas_cull_mask = 1 | layer.bit
		if layer.viewport.get_parent() != outer:
			if layer.viewport.get_parent():
				layer.viewport.get_parent().remove_child(layer.viewport)
			outer.add_child(layer.viewport)
		outer = layer.viewport
	for layer in layers: # Not working now: kept (still drawn once) but not drawing
		if layer is post_process_layer and layer.bit == 0 and !layer._warming and layer.viewport.get_parent() and layer.viewport.get_parent() != render:
			layer.viewport.get_parent().remove_child(layer.viewport)
			render.add_child(layer.viewport) # Out of the chain (it may hold others), drawn still
	for layer in layers: # Right away, so the next frame already shows them
		if layer is post_process_layer:
			layer.sync(canvas)
	return bits
