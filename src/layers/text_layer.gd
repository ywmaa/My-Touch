extends base_layer
class_name text_layer

## A template, not a kind of drawing of its own (Phase 9, "nodes behind every layer"): a layer
## whose effect graph starts as Layer Input -> Text -> Layer Output, the Text node's settings
## exposed on the Layer Input node as the layer's settings (text, color, font_size, font,
## font_weight; the Properties panel groups them under "Text Properties", where text layers had
## them). Everything else is the graph's: rename, remove or relink them in the Node Editor like on
## any layer. The layer's node draws nothing itself: it marks the area the text covers, so the
## graph draws there (and holds the layer's children, and received shadows: the Text node draws
## under them, "Under the input").

## The template's exposed inputs: [Text node setting, layer setting name]. ("color" names the Layer
## Input's picture, so the color is text_color; "color" still works, see setting_alias.)
const TEMPLATE_SETTINGS := [["text", "text"], ["text_color", "text_color"], ["font_size", "font_size"], ["font", "font"], ["font_weight", "font_weight"]]
const TEMPLATE_GROUP := "Text Properties"
## What text layers had before they were templates (projects saved then leave defaults out).
const OLD_DEFAULTS := {text = "", text_color = Color.WHITE, font_size = 16.0, font = "", font_weight = 400.0}

## The layer's node: an invisible rectangle over the text (see _init).
class TextArea extends Node2D:
	var bounds := Rect2()
	func get_rect() -> Rect2: # (base_layer.size reads it)
		return bounds
	func _draw() -> void:
		if bounds.has_area(): # Transparent, yet the effect group counts it as drawn: the text shows there
			draw_rect(bounds, Color(0, 0, 0, 0))

var area := TextArea.new()
## Settings of projects saved before the template that came in before the graph (see _set).
var _old_values := {}

func _init():
	type = LAYER_TYPE.TEXT
	affect_children_opacity = true

func init(_name: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	effect_graph = template_graph({}, {text = "Hello World"})
	parent_project.layers_container.add_layer(self, parent_layer)

## [param graph] with the template put in: a Text node starting the chain (what read the Layer
## Input's picture reads the Text node's now: projects with effects on a text layer keep them),
## its settings exposed under the old names, set from [param values] (else the old defaults).
## Marked "template" so it's done once: a Text node removed later stays removed.
static func template_graph(graph : Dictionary, values : Dictionary) -> Dictionary:
	var result := EffectGraph.make_empty() if EffectGraph.is_empty(graph) else graph.duplicate(true)
	var input := EffectGraph.find_type(result, "input")
	var output := EffectGraph.find_type(result, "output")
	var added := EffectGraph.add_node(result, "text", result.nodes[input].pos + Vector2(220, 0))
	result = added[0]
	var text : int = added[1]
	result = EffectGraph.set_value(result, text, "draw", 1) # Under: the children and received shadows land on the text, as before
	for link in result.links: # The Layer Input's picture was the text: now it comes from the Text node
		if link[0] == input and link[1] in ["color", "alpha"]:
			link[0] = text
	for id in EffectGraph.nodes(result): # So do inputs reading the picture unlinked (a Blur, the output)
		if id == text:
			continue
		for port in EffectGraph.TYPES.get(result.nodes[id].type, {}).get("inputs", []):
			if EffectGraph.is_port(port) and port.get("value") is String and EffectGraph.link_into(result, id, port.name).is_empty():
				result = EffectGraph.connect_ports(result, text, "color" if port.value == "layer" else "alpha", id, port.name)
	result = EffectGraph.connect_ports(result, input, "color", text, "color")
	result = EffectGraph.connect_ports(result, input, "alpha", text, "alpha")
	result.nodes[output].pos = result.nodes[output].pos.max(result.nodes[text].pos + Vector2(260, 0))
	for pair in TEMPLATE_SETTINGS:
		var exposed := EffectGraph.expose(result, text, pair[0], pair[1])
		result = EffectGraph.set_input_group(exposed[0], exposed[1], TEMPLATE_GROUP)
		var value = values.get(pair[1], values.get("color", OLD_DEFAULTS[pair[1]]) if pair[1] == "text_color" else OLD_DEFAULTS[pair[1]])
		result = EffectGraph.set_input_value(result, exposed[1], _effect_value(EffectGraph.exposed(result, exposed[1]), value))
	result.template = "text"
	return result

func _template_graph(graph : Dictionary) -> Dictionary:
	if graph.has("template"):
		return graph
	var values := _old_values
	_old_values = {}
	if values.is_empty(): # Again (an old project's saved undo steps set its old graphs): the text stays
		for pair in TEMPLATE_SETTINGS:
			var current := EffectGraph.exposed(effect_graph, pair[1])
			if !current.is_empty():
				values[pair[1]] = current.value
	return template_graph(graph, values)

## Text layers had "color" before it became text_color (scripts, saved projects): still accepted.
func setting_alias(property : String) -> String:
	return "text_color" if property == "color" and !EffectGraph.exposed(effect_graph, "text_color").is_empty() else property

func _get(property : StringName):
	if property == &"color" and !EffectGraph.exposed(effect_graph, "text_color").is_empty():
		return super._get(&"text_color")
	return super._get(property)

## Projects saved before the template have text, color... as properties: kept until the graph
## comes (whichever comes first while loading), then they're the template's values.
func _set(property : StringName, value) -> bool:
	if (OLD_DEFAULTS.has(String(property)) or property == &"color") and !effect_graph.has("template"):
		_old_values[String(property)] = value
		return true
	return super._set(StringName(setting_alias(property)), value)

func get_canvas_node() -> Node:
	if !effect_graph.has("template"): # (A project from before, with neither effects nor text saved)
		effect_graph = _template_graph(effect_graph)
	return area

## The text's area, from the Text nodes' pictures, and how many times they were drawn (LayerEffects
## tells it every frame).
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

## Shadows and Layer nodes reading it: the first Text node's picture, placed by an invisible sprite.
var _source_sprite : Sprite2D

## Its text casts shadows, also before the Text node's first drawing.
func supports_fake_shadow() -> bool:
	return true

func get_shadow_source() -> Array:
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
