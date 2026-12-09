extends LayerDrawing
class_name ImageDrawing

## An Image node's picture: its file (image_layer.texture_for, shared) shown by a sprite centered on
## the layer's origin plus the node's offset. While drawn by the layer it takes the layer's material
## (an image layer's normal map, see base_layer.drawing_material).

var sprite := Sprite2D.new()
var texture : Texture2D
var _path := "\n" # (None yet)

func _init(owner_layer : base_layer, node_id : int) -> void:
	super(owner_layer, node_id)
	sprite.material = LayerDrawing.area_material()

func canvas_item() -> CanvasItem:
	return sprite

func update(graph : Dictionary, own : bool) -> void:
	var layer := get_layer()
	var path := str(EffectGraph.value_of(graph, id, "image"))
	if path != _path and layer:
		_path = path
		texture = image_layer.texture_for(layer.parent_project, path)
		sprite.texture = texture
		layer.shadow_content_changed.call_deferred()
		layer.emit_changed()
	sprite.offset = Vector2(float(EffectGraph.value_of(graph, id, "offset_x")), float(EffectGraph.value_of(graph, id, "offset_y")))
	var wanted : Material = (layer.drawing_material(self) if layer else null) if own else LayerDrawing.area_material()
	if sprite.material != wanted:
		sprite.material = wanted

func local_bounds() -> Rect2:
	return sprite.get_rect() if texture else Rect2()

func picture_source() -> Array:
	return [texture, sprite, sprite.get_parent()] if texture and sprite.get_parent() else []

func premultiplied() -> bool:
	return false # An image file's colors
