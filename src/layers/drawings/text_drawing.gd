extends LayerDrawing
class_name TextDrawing

## A Text node's picture: its text drawn into a viewport sized to it (TextSource), shown by a sprite
## at the node's offset. The graph's shader reads the same picture when it draws the text itself.

const SETTINGS := ["text", "text_color", "font_size", "font", "font_weight"]

var source := TextSource.new()
var sprite := Sprite2D.new()
var _premultiplied := CanvasItemMaterial.new()
var _drawn := -1 # The source's drawings counted (a shadow follows them)

func _init(owner_layer : base_layer, node_id : int) -> void:
	super(owner_layer, node_id)
	sprite.centered = false
	_premultiplied.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA # (A viewport's pixels)
	sprite.material = LayerDrawing.area_material()

func canvas_item() -> CanvasItem:
	return sprite

func update(graph : Dictionary, own : bool) -> void:
	var settings := {}
	for setting in SETTINGS:
		settings[setting] = EffectGraph.value_of(graph, id, setting)
	source.set_settings(settings)
	source.check_size()
	sprite.texture = source.texture()
	sprite.position = offset(graph)
	sprite.material = _premultiplied if own else LayerDrawing.area_material()
	var layer := get_layer()
	if source.version != _drawn and layer and (layer.cast_shadow or layer.receive_shadows) and !RenderingServer.frame_post_draw.is_connected(layer.shadow_content_changed):
		# The shadow comes from the text's picture: again once the new drawing is done
		RenderingServer.frame_post_draw.connect(layer.shadow_content_changed, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	_drawn = source.version

## Where the text's top left is in the layer's own space.
func offset(graph : Dictionary) -> Vector2:
	return Vector2(float(EffectGraph.value_of(graph, id, "offset_x")), float(EffectGraph.value_of(graph, id, "offset_y")))

func local_bounds() -> Rect2:
	return Rect2(sprite.position, source.size())

func picture_source() -> Array:
	return [source.texture(), sprite, sprite.get_parent()] if sprite.get_parent() else []

func release() -> void:
	source.free_viewport()
	super()
