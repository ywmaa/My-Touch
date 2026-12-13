extends base_layer
class_name object_layer

## The one layer class for layers drawn by their nodes: a layer is what its node graph makes it
## (Phase 9, "nodes behind every layer"). Its type picks a ready-made graph (KINDS): a paint layer
## starts as Layer Input -> Paint -> Layer Output, a text layer with a Text node, and so on, the
## node's settings exposed as the layer's. A Layer Object (OBJECT) starts with no node: what it
## shows comes from the nodes added in the Node Editor (a Paint node gives it pixels to paint, fill
## and erase, a Text node text, a Gradient node a gradient the Gradient tool edits, an Image node an
## image file); with none it shows only its children (a group).
## Projects saved before there was one class name the old kinds' files (raster_layer.gd...), which
## are only this class with their type now.

## The ready-made graphs, by type: the node behind the layer, its settings exposed as the layer's
## ([node setting, layer setting]), the Properties panel group they show in, what the layer had
## by default before it was a template (projects saved then leave defaults out), and the node's own
## settings (drawn under the layer's children: draw = 1).
const KINDS := {
	LAYER_TYPE.RASTER: {node = "paint", node_values = {draw = 1}},
	LAYER_TYPE.BRUSH: {node = "strokes", node_values = {draw = 1}, children_opacity = true},
	LAYER_TYPE.GRADIENT: {node = "gradient", group = "Gradient", node_values = {draw = 1},
		settings = [["ramp", "color_ramp"], ["start_point", "start_point"], ["end_point", "end_point"], ["shape", "shape"]],
		old_defaults = {color_ramp = "0:#000000 1:#ffffff", start_point = Vector2.ZERO, end_point = Vector2(100, 0), shape = 0}},
	LAYER_TYPE.TEXT: {node = "text", group = "Text Properties", node_values = {draw = 1}, children_opacity = true,
		# ("color" names the Layer Input's picture, so the color is text_color; "color" still works, see setting_alias.)
		settings = [["text", "text"], ["text_color", "text_color"], ["font_size", "font_size"], ["font", "font"], ["font_weight", "font_weight"]],
		old_defaults = {text = "", text_color = Color.WHITE, font_size = 16.0, font = "", font_weight = 400.0}},
	LAYER_TYPE.IMAGE: {node = "image", group = "Image", node_values = {draw = 1},
		settings = [["image", "image_path"]], old_defaults = {image_path = ""}},
	LAYER_TYPE.OBJECT: {},
}

var node := base_layer.LayerNode.new()

func _init(kind : LAYER_TYPE = LAYER_TYPE.OBJECT):
	type = kind
	affect_children_opacity = _kind().get("children_opacity", false)
	node.layer_ref = weakref(self)

func _kind() -> Dictionary:
	return KINDS.get(type, {})

## A new layer of [param kind] (one of KINDS) added to [param project], with template settings
## [param values] (e.g. {text = "Hi"}) in place of the kind's starting ones.
static func create(kind : LAYER_TYPE, layer_name : String, project : Project, parent_layer : base_layer = null, values := {}) -> object_layer:
	var layer := object_layer.new(kind)
	layer.init(layer_name, project, parent_layer, values)
	return layer

func init(_name : String, project : Project, parent_layer : base_layer = null, values := {}):
	name = _name
	parent_project = project
	var starting := {}
	match type:
		LAYER_TYPE.TEXT:
			starting.text = "Hello World"
		LAYER_TYPE.GRADIENT:
			if project: # Across the canvas, left to right
				starting.start_point = Vector2(0, project.canvas_size.y * 0.5)
				starting.end_point = Vector2(project.canvas_size.x, project.canvas_size.y * 0.5)
	starting.merge(values, true)
	if template_type() == "":
		effect_graph = EffectGraph.make_empty()
	_old_template_values.merge(starting, true) # Taken when the template goes in
	ensure_template()
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

# -----------------------------------------------------------------------
#                    The ready-made graph (base_layer's Templates)
# -----------------------------------------------------------------------

func template_type() -> String:
	return _kind().get("node", "")

func template_settings() -> Array:
	return _kind().get("settings", []).duplicate(true) # (Copies: KINDS is constant)

func template_group() -> String:
	return _kind().get("group", "")

func template_old_defaults() -> Dictionary:
	return _kind().get("old_defaults", {}).duplicate(true)

func template_node_values() -> Dictionary:
	return _kind().get("node_values", {}).duplicate(true)

## Text layers had "color" before it became text_color (scripts, saved projects): still accepted.
func setting_alias(property : String) -> String:
	return "text_color" if type == LAYER_TYPE.TEXT and property == "color" else property

## A template setting, or [param fallback] on layers without it.
func _setting_or(layer_setting : String, fallback):
	var value = template_value(layer_setting)
	return value if typeof(value) == typeof(fallback) or (fallback is Object and value is Object) else fallback

# Gradient layers: the exposed settings by their names (the graph keeps them; scripts and the
# Gradient tool use these names). Points are in the layer's own space (canvas pixels when the layer
# isn't moved); the ramp has any number of stops, like Blender's Color Ramp, replaced as a whole
# when edited (undo keeps the old one).
var start_point : Vector2:
	get: return _setting_or("start_point", Vector2.ZERO)
	set(v): set_template_value("start_point", v)
var end_point : Vector2:
	get: return _setting_or("end_point", Vector2.ZERO)
	set(v): set_template_value("end_point", v)
var color_ramp : Gradient:
	get: return _setting_or("color_ramp", GradientText.two_colors(Color.BLACK, Color.WHITE))
	set(v): set_template_value("color_ramp", v if v else GradientText.two_colors(Color.BLACK, Color.WHITE))
var shape : int:
	get: return _setting_or("shape", 0)
	set(v): set_template_value("shape", v)
## The first and last stops' colors (projects from before color ramps saved only these two).
var start_color : Color:
	get: return color_ramp.get_color(0)
	set(v): _set_end_color(0, v)
var end_color : Color:
	get: return color_ramp.get_color(color_ramp.get_point_count() - 1)
	set(v): _set_end_color(color_ramp.get_point_count() - 1, v)

func _set_end_color(index : int, color : Color) -> void:
	var ramp : Gradient = color_ramp.duplicate()
	ramp.set_color(index, color)
	color_ramp = ramp

enum MODE { DRAW, ERASE }
## Gradient layers: Erase fades out the layers below it, fully at the start, not at all at the end
## (strength from the colors' alpha). While the layer draws its Gradient node itself (see
## own_drawn_nodes).
@export var mode : MODE = MODE.DRAW:
	set(v):
		mode = v
		emit_changed()

## Image layers: the image file, a name in the project's folder (imported images are copied there)
## or a full path. Paint layers: the pixels' file, as they saved it before any layer could have
## pixels (pixels_file).
var image_path : String:
	get: return pixels_file if type == LAYER_TYPE.RASTER else _setting_or("image_path", "")
	set(v):
		if type == LAYER_TYPE.RASTER:
			pixels_file = v
		else:
			set_template_value("image_path", v)

## The image's sprite (its Image node's part), or null.
var image : Sprite2D:
	get:
		var part := first_drawing("image") as ImageDrawing
		return part.sprite if part else null
## The image's texture, or null.
var texture : Texture2D:
	get:
		var part := first_drawing("image") as ImageDrawing
		return part.texture if part else null

# -----------------------------------------------------------------------
#                         Place, size and the canvas node
# -----------------------------------------------------------------------

func get_canvas_node() -> Node:
	ensure_template() # (A project from before, which saved no graph)
	return node

## Also after the canvas re-adds the layers (it strips their children).
func refresh():
	if has_pixels():
		get_layer_pixels() # (Loaded now: a project's paint layers show at once)
	if has_strokes():
		refresh_strokes()
	if type == LAYER_TYPE.IMAGE:
		update_shadow.call_deferred() # The canvas strips the sprite's children when it re-adds layers
	else:
		update_shadow()
	if supports_normal_map():
		_apply_normal_map.call_deferred() # The other layer may load after this one
	_follow_template()

# Vector brush layers aren't moved, rotated or scaled: their strokes are in canvas pixels.
func set_position(v):
	if type != LAYER_TYPE.BRUSH:
		super.set_position(v)

func set_rotation(v):
	if type != LAYER_TYPE.BRUSH:
		super.set_rotation(v)

func set_scale(v):
	if type != LAYER_TYPE.BRUSH:
		super.set_scale(v)

func set_size(_v):
	pass

## Paint and gradient layers are the canvas's size (gradients show over all of it).
func get_size():
	match type:
		LAYER_TYPE.RASTER, LAYER_TYPE.GRADIENT:
			return Vector2(parent_project.canvas_size) if parent_project else Vector2.ZERO
		LAYER_TYPE.BRUSH:
			return Vector2.ZERO
	return super.get_size()

func get_local_bounds() -> Rect2:
	match type:
		LAYER_TYPE.RASTER:
			return Rect2(get_pixel_area())
		LAYER_TYPE.GRADIENT: # The canvas area, where the gradient is visible
			return Rect2(Vector2.ZERO, get_size())
	return drawings_bounds() # (Vector strokes: their area; gradients cover the canvas)

## The layer's area on the canvas (picking layers by clicking).
func get_rect() -> Rect2:
	match type:
		LAYER_TYPE.BRUSH:
			return Rect2()
		LAYER_TYPE.GRADIENT:
			return Rect2(position, get_size())
		LAYER_TYPE.TEXT:
			var bounds := drawings_bounds()
			return Rect2(position + bounds.position * scale, bounds.size * scale)
	var to_canvas := node.get_global_transform() if node.is_inside_tree() else node.transform
	return to_canvas * get_local_bounds()

## Its pixels while it has a Paint node (a live texture: the layers list follows painting), an image
## layer its image, else its type icon.
func get_thumbnail() -> Texture2D:
	if type == LAYER_TYPE.IMAGE:
		var found := texture
		return found if found and found.get_width() > 0 else null
	if layer_pixels and has_pixels() and type in [LAYER_TYPE.RASTER, LAYER_TYPE.OBJECT]:
		return layer_pixels.pixels.get_texture()
	return null

func get_copy(_name : String = "copy"):
	var layer := object_layer.new(type)
	layer.pixel_rect = pixel_rect # Before init sizes the pixels
	layer.init(_name, parent_project, parent, {image_path = image_path} if type == LAYER_TYPE.IMAGE else {})
	for k in get_inspector_properties()[1].keys(): # Its settings (exposed inputs among them)
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		var value = get(property)
		if !(value is Callable): # Buttons belong to their own layer
			layer.set(property, value.duplicate() if value is Gradient else value)
	layer.effect_graph = effect_graph.duplicate(true)
	if !strokes.is_empty():
		layer.strokes = strokes.duplicate(true)
	_copy_pixels_to(layer)
	return layer

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	match type:
		LAYER_TYPE.GRADIENT:
			view[1].erase("size") # The gradient has no size of its own
			if !view[0].has("Gradient"):
				view[0].append("Gradient")
			view[1]["mode,Draw,Erase"] = "Gradient"
		LAYER_TYPE.BRUSH:
			view[0].append("Convert")
			view[1]["convert_to_raster_function"] = "Convert"
	if supports_normal_map():
		_normal_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	var descriptions := _effect_descriptions()
	if supports_normal_map():
		descriptions.merge({"normal_map": NORMAL_MAP_DESCRIPTION, "normal_map_kind": NORMAL_MAP_KIND_DESCRIPTION, "height_strength": HEIGHT_STRENGTH_DESCRIPTION, "bevel_width": BEVEL_WIDTH_DESCRIPTION, "bevel_shape": BEVEL_SHAPE_DESCRIPTION}, true)
	if type == LAYER_TYPE.GRADIENT:
		descriptions["mode"] = "Draw: the gradient's colors; Erase: the layers below fade out along it (fully at the start)"
	return descriptions

## Nodes aren't freed with the resource: free the layer's node when it goes away.
func _notification(what):
	if what == NOTIFICATION_PREDELETE and is_instance_valid(node):
		node.queue_free()

# -----------------------------------------------------------------------
#                    Shadows and the picture other nodes read
# -----------------------------------------------------------------------

## Vector strokes and gradients cast shadows from a drawing of them (base_layer's ShapeSnapshot).
func uses_shape_snapshot() -> bool:
	return type in [LAYER_TYPE.BRUSH, LAYER_TYPE.GRADIENT]

func get_shape_signature():
	if type == LAYER_TYPE.GRADIENT:
		return [effect_graph.hash(), mode]
	return super.get_shape_signature()

## Shadows and Layer nodes reading it: its drawing's picture.
func get_shadow_source() -> Array:
	if uses_shape_snapshot():
		return super.get_shadow_source()
	return drawings_picture()

## Text casts shadows also before the Text node's first drawing.
func supports_fake_shadow() -> bool:
	return type == LAYER_TYPE.TEXT or super.supports_fake_shadow()

func picture_is_premultiplied() -> bool:
	return type != LAYER_TYPE.IMAGE # (An image file's colors aren't)

# -----------------------------------------------------------------------
#    Normal map: another layer's pixels shade paint and image layers (see base_layer)
# -----------------------------------------------------------------------

const NORMAL_SHADER : Shader = preload("res://src/layers/shaders/image_normal.gdshader")

## The image's material while the layer draws it: the normal map shader while one is picked.
var _normal_material : ShaderMaterial

func supports_normal_map() -> bool:
	return type in [LAYER_TYPE.RASTER, LAYER_TYPE.IMAGE]

func drawing_material(part : LayerDrawing) -> Material:
	return _normal_material if type == LAYER_TYPE.IMAGE and part is ImageDrawing else null

func uv_to_canvas() -> Transform2D:
	if type == LAYER_TYPE.RASTER:
		var found := get_layer_pixels()
		return found.uv_to_canvas() if found else Transform2D()
	var sprite := image
	if sprite == null or sprite.texture == null:
		return Transform2D()
	var texture_size := sprite.texture.get_size()
	var top_left := sprite.offset - (texture_size * 0.5 if sprite.centered else Vector2.ZERO)
	var to_canvas := sprite.get_global_transform() if sprite.is_inside_tree() else node.transform * sprite.transform
	return to_canvas * Transform2D(0.0, texture_size, 0.0, top_left)

func get_normal_source_texture() -> Texture2D:
	if type == LAYER_TYPE.RASTER:
		var pixels_node := get_layer_pixels()
		return pixels_node.pixels.get_texture() if pixels_node else null
	var picture := texture
	return picture if picture and picture.get_width() > 0 else null

func normal_source_premultiplied() -> bool:
	return type == LAYER_TYPE.RASTER

## Paint layers: their pixels' display shader takes it. Image layers: the normal map shader only
## while a normal map is picked (the image draws as usual otherwise).
func _apply_normal_map():
	if type == LAYER_TYPE.RASTER:
		var found := layer_pixels
		if found == null or !is_instance_valid(found.display): # (A queued update can come after the app freed its nodes, on quit)
			return
		_set_normal_uniforms(found.display.material, _normal_map_source())
		return
	if type != LAYER_TYPE.IMAGE:
		return
	var source := _normal_map_source()
	if source == null:
		_normal_material = null
		return
	if _normal_material == null:
		_normal_material = ShaderMaterial.new()
		_normal_material.shader = NORMAL_SHADER
	_set_normal_uniforms(_normal_material, source)

# -----------------------------------------------------------------------
#                       Converting other layers to pixels
# -----------------------------------------------------------------------

## Properties panel button of vector brush layers: turns it into a paint layer.
var convert_to_raster_function : Callable = func(): object_layer.convert_to_paint(self)

## Replaces a layer (e.g. a vector brush layer) with a paint layer holding what it shows, in the
## same place, with the same name, opacity and children. One undo step. Returns the new layer.
static func convert_to_paint(source : base_layer) -> object_layer:
	var project := source.parent_project
	var container := project.layers_container
	# Render the source alone: hide everything else (and its children), at full opacity
	var hidden_before := {}
	for layer in project._all_layers(container.layers):
		hidden_before[layer] = layer.hidden
		if layer != source and !container.is_ancestor_of(layer, source):
			layer.hidden = true
	source.hidden = false
	var opacity_before : float = source.opacity
	source.opacity = 1.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var picture : Image = mt_globals.main_window.app_render.get_texture().get_image()
	for layer in hidden_before:
		layer.hidden = hidden_before[layer]
	source.opacity = opacity_before

	var converted := object_layer.new(LAYER_TYPE.RASTER)
	converted.name = source.name
	converted.parent_project = project
	converted.opacity = opacity_before
	converted.hidden = hidden_before[source]
	converted.ensure_template()
	await converted.get_layer_pixels().start_with(picture)

	var parent_layer := source.parent
	var index : int = container.find_parent_array(source).find(source)
	var children_before : Array = source.children.duplicate()
	var history : ProjectHistory = project.history
	history.create_action("Convert to Raster Layer")
	history.add_do_method(container._place_layer.bind(converted, parent_layer, index))
	for i in children_before.size():
		history.add_do_method(container._place_layer.bind(children_before[i], converted, i))
	history.add_do_method(container.remove_layer.bind(source))
	history.add_undo_method(container._place_layer.bind(source, parent_layer, index))
	for i in children_before.size():
		history.add_undo_method(container._place_layer.bind(children_before[i], source, i))
	history.add_undo_method(container.remove_layer.bind(converted))
	history.add_do_reference(converted)
	history.add_undo_reference(source)
	history.commit_action()
	container.selected_layers.erase(converted)
	container.selected_layers.insert(0, converted)
	container._on_layers_changed()
	return converted
