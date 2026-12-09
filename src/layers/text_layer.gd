extends base_layer
class_name text_layer

## A template (Phase 9, "nodes behind every layer", see base_layer's Templates and Drawing nodes):
## a layer whose effect graph starts as Layer Input -> Text -> Layer Output, the Text node's settings
## exposed as the layer's (text, text_color, font_size, font, font_weight, under "Text Properties"
## in the Properties panel). The Text node's part (TextDrawing) draws the text; everything else is
## the graph's, as on any layer.

var area := base_layer.LayerNode.new()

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

func get_local_bounds() -> Rect2:
	return drawings_bounds()

func get_rect() -> Rect2:
	var bounds := drawings_bounds()
	return Rect2(position + bounds.position * scale, bounds.size * scale)

## Its text casts shadows, also before the Text node's first drawing.
func supports_fake_shadow() -> bool:
	return true

## Shadows and Layer nodes reading it: the text's picture.
func get_shadow_source() -> Array:
	return drawings_picture()

func get_copy(_name: String = "copy"):
	var layer = text_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties (exposed inputs among them)
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		if !(get(property) is Callable):
			layer.set(property, get(property))
	layer.effect_graph = effect_graph.duplicate(true)
	_copy_pixels_to(layer)
	return layer
