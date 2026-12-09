extends base_layer
class_name object_layer

## A Layer Object: a layer with no kind of its own, only its node graph (Layer Input -> Layer Output
## to start). What it shows and what tools do with it come from the nodes added in the Node Editor:
## a Paint node gives it pixels to paint, fill and erase, a Text node text, a Gradient node a
## gradient the Gradient tool edits, an Image node an image file. With none it shows only its
## children (a group). The other kinds are the same with a node already in place (templates).

var node := base_layer.LayerNode.new()

func _init():
	type = LAYER_TYPE.OBJECT
	node.layer_ref = weakref(self)

func init(_name : String, project : Project, parent_layer : base_layer = null):
	name = _name
	parent_project = project
	effect_graph = EffectGraph.make_empty()
	parent_project.layers_container.add_layer(self, parent_layer)

func get_canvas_node() -> Node:
	return node

## Also after the canvas re-adds the layers (it strips their children).
func refresh():
	update_shadow()
	_follow_template()

func get_local_bounds() -> Rect2:
	return drawings_bounds()

## Its drawings' area on the canvas (picking layers by clicking).
func get_rect() -> Rect2:
	var to_canvas := node.get_global_transform() if node.is_inside_tree() else node.transform
	return to_canvas * get_local_bounds()

## Shadows and Layer nodes reading it: its drawing's picture.
func get_shadow_source() -> Array:
	return drawings_picture()

## Its pixels while it has a Paint node (a live texture), else its type icon.
func get_thumbnail() -> Texture2D:
	return layer_pixels.pixels.get_texture() if layer_pixels and has_pixels() else null

func get_copy(_name : String = "copy"):
	var layer := object_layer.new()
	layer.pixel_rect = pixel_rect
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys():
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		var value = get(property)
		if !(value is Callable):
			layer.set(property, value.duplicate() if value is Gradient else value)
	layer.effect_graph = effect_graph.duplicate(true)
	_copy_pixels_to(layer)
	return layer

## Nodes aren't freed with the resource: free the layer's node when it goes away.
func _notification(what):
	if what == NOTIFICATION_PREDELETE and is_instance_valid(node):
		node.queue_free()
