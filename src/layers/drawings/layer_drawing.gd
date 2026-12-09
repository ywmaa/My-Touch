extends RefCounted
class_name LayerDrawing

## What a drawing node (Text, Gradient, Image, Paint) keeps and draws for its layer. Any layer whose
## graph has such a node gets one per node (base_layer.drawings): a layer is what its nodes make it.
## While the layer draws the node itself (wired from the Layer Input and drawn under it, see
## base_layer.own_drawn_nodes) its canvas item shows the node's picture in the layer's node, under
## the layer's children, so lights, normal maps and the like shade it; else the item only marks the
## picture's area (transparent: the effect group draws there) and the graph's shader draws it.

var layer_ref : WeakRef
## The node's id in the layer's graph.
var id : int

func _init(owner_layer : base_layer, node_id : int) -> void:
	layer_ref = weakref(owner_layer)
	id = node_id

func get_layer() -> base_layer:
	return layer_ref.get_ref() if layer_ref else null

## Its canvas item, placed in the layer's node under the layer's children (null: placed by the layer).
func canvas_item() -> CanvasItem:
	return null

## Every frame: follows the node's settings, drawing its picture ([param own]) or marking its area.
func update(_graph : Dictionary, _own : bool) -> void:
	pass

## Its picture's area in the layer's own space.
func local_bounds() -> Rect2:
	return Rect2()

## [texture, the sprite placing it, its parent] (shadows and Layer nodes read it), or [].
func picture_source() -> Array:
	return []

## Whether picture_source's colors are premultiplied.
func premultiplied() -> bool:
	return true

## Draws nothing of its own while it's a node's area only... (see update), or the node went: frees
## what it holds.
func release() -> void:
	var item := canvas_item()
	if is_instance_valid(item):
		item.queue_free()

## The part for a drawing node of [param type] on [param owner_layer], or null.
static func make(type : String, owner_layer : base_layer, node_id : int) -> LayerDrawing:
	match type:
		"gradient": return GradientDrawing.new(owner_layer, node_id)
		"text": return TextDrawing.new(owner_layer, node_id)
		"image": return ImageDrawing.new(owner_layer, node_id)
		"paint": return PaintDrawing.new(owner_layer, node_id)
		"strokes": return StrokesDrawing.new(owner_layer, node_id)
		"selection": return SelectionDrawing.new(owner_layer, node_id)
	return null

## Marking an area: draws nothing, yet an effect group counts it as drawn.
static var _area_material : ShaderMaterial

static func area_material() -> ShaderMaterial:
	if _area_material == null:
		var shader := Shader.new()
		shader.code = "shader_type canvas_item;\nvoid fragment() { COLOR = vec4(0.0); }"
		_area_material = ShaderMaterial.new()
		_area_material.shader = shader
	return _area_material
