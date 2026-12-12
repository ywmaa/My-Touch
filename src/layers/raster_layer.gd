extends base_layer
class_name raster_layer

## A paint layer: a template (see base_layer's Templates) whose graph starts as Layer Input -> Paint
## -> Layer Output. The Paint node brings the layer's pixels (LayerPixels, see base_layer's Pixels),
## which any layer gets with a Paint node; this kind is the ready-made graph for painting, with a
## normal map and conversions from other layers.

## The pixels' file, as paint layers saved it before any layer could have pixels (pixels_file).
var image_path : String:
	get: return pixels_file
	set(v): pixels_file = v

var node := base_layer.LayerNode.new()

func _init():
	type = LAYER_TYPE.RASTER
	node.layer_ref = weakref(self)

func init(_name: String, project: Project, parent_layer: base_layer = null):
	name = _name
	parent_project = project
	ensure_template()
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func get_canvas_node() -> Node:
	ensure_template() # (A project from before)
	return node

## Also called after the canvas re-adds the layers (it strips their children).
func refresh():
	if has_template_node():
		get_layer_pixels() # (Loaded now: a project's paint layers show at once)
	update_shadow() # Re-added too (the canvas strips the node's children)
	_apply_normal_map.call_deferred() # The other layer may load after this one
	_follow_template()

# Moved, rotated and scaled like other layers (through its node). The size is the canvas's.
func set_size(_v): pass
func get_size(): return Vector2(parent_project.canvas_size) if parent_project else Vector2.ZERO

func get_local_bounds() -> Rect2:
	return Rect2(get_pixel_area())

## The layer's area on the canvas (used to pick layers by clicking).
func get_rect() -> Rect2:
	var to_canvas := node.get_global_transform() if node.is_inside_tree() else node.transform
	return to_canvas * get_local_bounds()

func get_copy(_name: String = "copy"):
	var layer := raster_layer.new()
	layer.pixel_rect = pixel_rect # Before init sizes the pixels
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys():
		layer.set(k, get(k))
	layer.effect_graph = effect_graph.duplicate(true)
	_copy_pixels_to(layer)
	return layer

# -----------------------------------------------------------------------
#                       Converting other layers to pixels
# -----------------------------------------------------------------------

## Replaces a layer (e.g. a vector brush layer) with a raster layer holding what it shows, in the
## same place, with the same name, opacity and children. One undo step. Returns the new layer.
static func convert_from(source : base_layer) -> raster_layer:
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
	var image : Image = mt_globals.main_window.app_render.get_texture().get_image()
	for layer in hidden_before:
		layer.hidden = hidden_before[layer]
	source.opacity = opacity_before

	var converted := raster_layer.new()
	converted.name = source.name
	converted.parent_project = project
	converted.opacity = opacity_before
	converted.hidden = hidden_before[source]
	converted.ensure_template()
	await converted.get_layer_pixels().start_with(image)

	var parent := source.parent
	var index : int = container.find_parent_array(source).find(source)
	var children : Array = source.children.duplicate()
	var history : ProjectHistory = project.history
	history.create_action("Convert to Raster Layer")
	history.add_do_method(container._place_layer.bind(converted, parent, index))
	for i in children.size():
		history.add_do_method(container._place_layer.bind(children[i], converted, i))
	history.add_do_method(container.remove_layer.bind(source))
	history.add_undo_method(container._place_layer.bind(source, parent, index))
	for i in children.size():
		history.add_undo_method(container._place_layer.bind(children[i], source, i))
	history.add_undo_method(container.remove_layer.bind(converted))
	history.add_do_reference(converted)
	history.add_undo_reference(source)
	history.commit_action()
	container.selected_layers.erase(converted)
	container.selected_layers.insert(0, converted)
	container._on_layers_changed()
	return converted

## Nodes aren't freed with the resource: free the layer's node when it goes away.
func _notification(what):
	if what == NOTIFICATION_PREDELETE and is_instance_valid(node):
		node.queue_free()

func template_type() -> String:
	return "paint"

## Under: the children and received shadows land on the pixels, as before.
func template_node_values() -> Dictionary:
	return {draw = 1}

## The pixels cast the fake shadow (see base_layer.update_shadow).
func get_shadow_source() -> Array:
	return drawings_picture()

# -----------------------------------------------------------------------
#    Normal map: another layer's pixels shade this one (see base_layer)
# -----------------------------------------------------------------------

func supports_normal_map() -> bool:
	return true

func uv_to_canvas() -> Transform2D:
	var found := get_layer_pixels()
	return found.uv_to_canvas() if found else Transform2D()

func get_normal_source_texture() -> Texture2D:
	var found := get_layer_pixels()
	return found.pixels.get_texture() if found else null

func normal_source_premultiplied() -> bool:
	return true

func _apply_normal_map():
	var found := layer_pixels
	if found == null or !is_instance_valid(found.display): # (A queued update can come after the app freed its nodes, on quit)
		return
	_set_normal_uniforms(found.display.material, _normal_map_source())

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	_normal_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	return {"normal_map": NORMAL_MAP_DESCRIPTION, "normal_map_kind": NORMAL_MAP_KIND_DESCRIPTION, "height_strength": HEIGHT_STRENGTH_DESCRIPTION, "bevel_width": BEVEL_WIDTH_DESCRIPTION, "bevel_shape": BEVEL_SHAPE_DESCRIPTION}

## The pixels themselves (a live texture: the layers list follows painting). None without its
## Paint node: the pixels don't show then (a plain layer).
func get_thumbnail() -> Texture2D:
	return layer_pixels.pixels.get_texture() if layer_pixels and has_template_node() else null
