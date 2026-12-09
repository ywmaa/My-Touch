extends base_layer
class_name gradient_layer

## A template (Phase 9, "nodes behind every layer", see base_layer's Templates and Drawing nodes):
## a layer whose effect graph starts as Layer Input -> Gradient -> Layer Output, the Gradient node's
## settings exposed as the layer's (ramp, start_point, end_point, shape, under "Gradient" in the
## Properties panel). Drag its handles with the Gradient tool, or change them in the Properties panel
## or the Node Editor. The Gradient node's part (GradientDrawing) draws it, covering the canvas.

enum MODE { DRAW, ERASE }
enum SHAPE { LINEAR, RADIAL, REFLECTED }

var node := base_layer.LayerNode.new()

## Start and end in the layer's own space (canvas pixels when the layer isn't moved). These and
## the next two are the exposed settings (the graph keeps them; scripts and the Gradient tool use
## these names).
var start_point : Vector2:
	get: return template_value("start_point")
	set(v): set_template_value("start_point", v)
var end_point : Vector2:
	get: return template_value("end_point")
	set(v): set_template_value("end_point", v)
## The colors along the gradient, any number of stops, like Blender's Color Ramp (Linear,
## Constant or Smooth between them). Replaced as a whole when edited (undo keeps the old one).
var color_ramp : Gradient:
	get: return template_value("color_ramp")
	set(v): set_template_value("color_ramp", v if v else GradientText.two_colors(Color.BLACK, Color.WHITE))
var shape : SHAPE:
	get: return template_value("shape")
	set(v): set_template_value("shape", v)
## The first and last stops' colors (projects from before color ramps saved only these two).
var start_color : Color:
	get:
		return color_ramp.get_color(0)
	set(v):
		_set_end_color(0, v)
var end_color : Color:
	get:
		return color_ramp.get_color(color_ramp.get_point_count() - 1)
	set(v):
		_set_end_color(color_ramp.get_point_count() - 1, v)

func _set_end_color(index : int, color : Color) -> void:
	var ramp : Gradient = color_ramp.duplicate()
	ramp.set_color(index, color)
	color_ramp = ramp

## Erase fades out the layers below it: fully at the start, not at all at the end (strength from
## the colors' alpha). While the layer draws its Gradient node itself (see own_drawn_nodes).
@export var mode : MODE = MODE.DRAW:
	set(v):
		mode = v
		emit_changed()

func _init():
	type = LAYER_TYPE.GRADIENT
	node.layer_ref = weakref(self)

func init(_name: String, project: Project, parent_layer: base_layer = null):
	name = _name
	parent_project = project
	if project:
		# Default: across the canvas, left to right
		start_point = Vector2(0, project.canvas_size.y * 0.5)
		end_point = Vector2(project.canvas_size.x, project.canvas_size.y * 0.5)
	ensure_template()
	parent_project.layers_container.add_layer(self, parent_layer)

func template_type() -> String:
	return "gradient"

func template_settings() -> Array:
	return [["ramp", "color_ramp"], ["start_point", "start_point"], ["end_point", "end_point"], ["shape", "shape"]]

func template_group() -> String:
	return "Gradient"

## What gradient layers had before they were templates (projects saved then leave defaults out).
func template_old_defaults() -> Dictionary:
	return {color_ramp = "0:#000000 1:#ffffff", start_point = Vector2.ZERO, end_point = Vector2(100, 0), shape = 0}

## Under: the layer's children land on the gradient.
func template_node_values() -> Dictionary:
	return {draw = 1}

func get_inspector_properties() -> Array:
	var PropertiesView : Array = super.get_inspector_properties()
	PropertiesView[1].erase("size") # The gradient has no size of its own
	if !PropertiesView[0].has("Gradient"):
		PropertiesView[0].append("Gradient")
	PropertiesView[1]["mode,Draw,Erase"] = "Gradient"
	return PropertiesView

func get_canvas_node() -> Node:
	ensure_template() # (A project from before, which saved no graph)
	return node

func refresh():
	pass

func get_size():
	return parent_project.canvas_size if parent_project else Vector2.ZERO

func get_rect() -> Rect2:
	return Rect2(position, get_size())

func uses_shape_snapshot() -> bool:
	return true

func get_shape_signature():
	return [effect_graph.hash(), mode]

## The canvas area, where the gradient is visible.
func get_local_bounds() -> Rect2:
	return Rect2(Vector2.ZERO, get_size())

func get_copy(_name: String = "copy"):
	var layer = gradient_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties (exposed inputs among them)
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		var value = get(property)
		if !(value is Callable):
			layer.set(property, value.duplicate() if value is Gradient else value)
	layer.effect_graph = effect_graph.duplicate(true)
	_copy_pixels_to(layer)
	return layer

## The gradient's start/end in canvas pixels, following the layer's position/rotation/scale.
func point_to_canvas(point: Vector2) -> Vector2:
	if node.is_inside_tree():
		return node.get_global_transform_with_canvas() * point
	return point

func point_from_canvas(canvas_point: Vector2) -> Vector2:
	if node.is_inside_tree():
		return node.get_global_transform_with_canvas().affine_inverse() * canvas_point
	return canvas_point
