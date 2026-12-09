extends base_layer
class_name paint_layer

## A vector brush layer: a template (see base_layer's Templates) whose graph starts as Layer Input ->
## Brush Strokes -> Layer Output. The Brush Strokes node brings the layer's vector strokes (see
## base_layer's Strokes), which any layer gets with that node; this kind is the ready-made graph for
## them. It isn't moved, rotated or scaled (strokes are in canvas pixels).

var node := base_layer.LayerNode.new()

func set_position(_v):
	pass

func set_rotation(_v):
	pass

func set_size(_v):
	pass
func get_size():
	return Vector2.ZERO
func set_scale(_v):
	pass

func init(_name: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	ensure_template()
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func _init():
	type = LAYER_TYPE.BRUSH
	affect_children_opacity = true
	node.layer_ref = weakref(self)

func template_type() -> String:
	return "strokes"

## Under: the children land on the strokes, as before.
func template_node_values() -> Dictionary:
	return {draw = 1}

func get_canvas_node() -> Node:
	ensure_template() # (A project from before, which saved no graph)
	return node

## Also after the canvas re-adds the layers (it strips their children).
func refresh():
	refresh_strokes()
	_follow_template()

func get_copy(_name: String = "copy"):
	var layer = paint_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties
		if !(get(k) is Callable): # Buttons belong to their own layer
			layer.set(k, get(k))
	layer.effect_graph = effect_graph.duplicate(true)
	layer.strokes = strokes.duplicate(true)
	_copy_pixels_to(layer)
	return layer

func get_rect() -> Rect2:
	return Rect2()

func uses_shape_snapshot() -> bool:
	return true

func get_shape_signature():
	var points := 0
	for stroke in strokes:
		points = points * 31 + stroke.points.size() + int(stroke.size * 8.0) + stroke.mode
	return [strokes.size(), points, effect_graph.hash()]

## Area covered by its drawings (the strokes; gradients cover the whole canvas).
func get_local_bounds() -> Rect2:
	return drawings_bounds()

## Properties panel button: turns this vector layer into a paint (raster) layer.
var convert_to_raster_function : Callable = func(): raster_layer.convert_from(self)

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	view[0].append("Convert")
	view[1]["convert_to_raster_function"] = "Convert"
	return view

## Nodes aren't freed with the resource: free the layer's node when it goes away.
func _notification(what):
	if what == NOTIFICATION_PREDELETE and is_instance_valid(node):
		node.queue_free()
