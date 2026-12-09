extends base_layer
class_name text_layer

## A template, not a kind of drawing of its own (Phase 9, "nodes behind every layer", see
## base_layer's Templates): a layer whose effect graph starts as Layer Input -> Text -> Layer
## Output, the Text node's settings exposed on the Layer Input node as the layer's settings (text,
## text_color, font_size, font, font_weight; the Properties panel groups them under "Text
## Properties", where text layers had them). Everything else is the graph's: rename, remove or
## relink them in the Node Editor like on any layer. The layer's node draws nothing itself: it
## marks the area the text covers, so the graph draws there (and holds the layer's children, and
## received shadows: the Text node draws under them, "Under the input").

## The layer's node: an invisible rectangle over the text (only for the effect group), and the
## layer's clock (base_layer._follow_template every frame).
class TextArea extends Node2D:
	var bounds := Rect2()
	var layer_ref : WeakRef
	func get_rect() -> Rect2: # (base_layer.size reads it)
		return bounds
	func _process(_delta : float) -> void:
		var owner_layer = layer_ref.get_ref() if layer_ref else null
		if owner_layer:
			owner_layer._follow_template()
	func _draw() -> void:
		var owner_layer = layer_ref.get_ref() if layer_ref else null
		if owner_layer and !owner_layer.has_active_effects():
			return # Drawn directly (a sprite of the text): no group needs the area, nor a draw call for it
		if bounds.has_area(): # Transparent, yet the effect group counts it as drawn: the text shows there
			draw_rect(bounds, Color(0, 0, 0, 0))

var area := TextArea.new()

func _init():
	type = LAYER_TYPE.TEXT
	affect_children_opacity = true
	area.layer_ref = weakref(self)

func init(_name: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	_old_template_values["text"] = "Hello World"
	ensure_template()
	parent_project.layers_container.add_layer(self, parent_layer)

func template_type() -> String:
	return "text"

## ("color" names the Layer Input's picture, so the color is text_color; "color" still works, see
## setting_alias.)
func template_settings() -> Array:
	return [["text", "text"], ["text_color", "text_color"], ["font_size", "font_size"], ["font", "font"], ["font_weight", "font_weight"]]

func template_group() -> String:
	return "Text Properties"

## What text layers had before they were templates (projects saved then leave defaults out).
func template_old_defaults() -> Dictionary:
	return {text = "", text_color = Color.WHITE, font_size = 16.0, font = "", font_weight = 400.0}

## Under: the children and received shadows land on the text, as before.
func template_node_values() -> Dictionary:
	return {draw = 1}

## Text layers had "color" before it became text_color (scripts, saved projects): still accepted.
func setting_alias(property : String) -> String:
	return "text_color" if property == "color" else property

func refresh():
	pass

func get_canvas_node() -> Node:
	ensure_template() # (A project from before, with neither effects nor text saved)
	return area

## The text's area, from the Text nodes' pictures, and how many times they were drawn (LayerEffects
## tells it every frame, or the direct drawing).
func _set_source_bounds(bounds : Rect2, drawn : int) -> void:
	if bounds != area.bounds:
		area.bounds = bounds
		area.queue_redraw()
		emit_changed()
	if drawn != _drawn and (cast_shadow or receive_shadows) and !RenderingServer.frame_post_draw.is_connected(shadow_content_changed):
		# The shadow comes from the text's picture: again once the new drawing is done
		RenderingServer.frame_post_draw.connect(shadow_content_changed, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	_drawn = drawn
var _drawn := -1

func get_local_bounds() -> Rect2:
	return area.bounds

func get_rect() -> Rect2:
	return Rect2(position + area.bounds.position * scale, area.bounds.size * scale)

# -----------------------------------------------------------------------
#   Drawn directly: while the graph is only the template, a sprite of the text
# -----------------------------------------------------------------------

## The Text node's picture and the sprite showing it, while drawn directly.
var _direct : TextSource
var _direct_sprite : Sprite2D

func _template_mode_changed(direct : bool) -> void:
	area.queue_redraw() # (Its rectangle: only for the group)
	if direct:
		return
	if _direct:
		_direct.free_viewport()
		_direct = null
	if is_instance_valid(_direct_sprite):
		_direct_sprite.visible = false

func _draw_template_directly(text : int) -> void:
	if _direct == null:
		_direct = TextSource.new()
	var settings := {}
	for setting in ["text", "text_color", "font_size", "font", "font_weight"]:
		settings[setting] = EffectGraph.value_of(effect_graph, text, setting)
	_direct.set_settings(settings)
	_direct.check_size()
	if !is_instance_valid(_direct_sprite):
		_direct_sprite = Sprite2D.new()
		_direct_sprite.centered = false
		_direct_sprite.set_meta(HELPER_META, true)
		var premultiplied := CanvasItemMaterial.new() # (A viewport's pixels)
		premultiplied.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		_direct_sprite.material = premultiplied
		area.add_child(_direct_sprite)
	var offset := Vector2(float(EffectGraph.value_of(effect_graph, text, "offset_x")), float(EffectGraph.value_of(effect_graph, text, "offset_y")))
	_direct_sprite.texture = _direct.texture()
	_direct_sprite.position = offset
	_direct_sprite.visible = true
	_set_source_bounds(Rect2(offset, _direct.size()), _direct.version)

# -----------------------------------------------------------------------

## Its text casts shadows, also before the Text node's first drawing.
func supports_fake_shadow() -> bool:
	return true

## Shadows and Layer nodes reading it: the first Text node's picture, placed by a sprite.
var _source_sprite : Sprite2D

func get_shadow_source() -> Array:
	if _direct and is_instance_valid(_direct_sprite) and _direct_sprite.visible:
		return [_direct.texture(), _direct_sprite, area]
	var found : Array = _effects.first_text() if _effects else []
	if found.is_empty():
		return []
	if !is_instance_valid(_source_sprite):
		_source_sprite = Sprite2D.new()
		_source_sprite.visible = false
		_source_sprite.centered = false
		_source_sprite.set_meta(HELPER_META, true)
		area.add_child(_source_sprite)
	_source_sprite.position = found[1]
	return [(found[0] as TextSource).texture(), _source_sprite, area]

func get_copy(_name: String = "copy"):
	var layer = text_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties (exposed inputs among them)
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		if !(get(property) is Callable):
			layer.set(property, get(property))
	layer.effect_graph = effect_graph.duplicate(true)
	return layer
