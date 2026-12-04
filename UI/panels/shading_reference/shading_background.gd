class_name ShadingBackground

## The Shading Reference on the canvas, as a drawing reference: a reference_layer (see there),
## never part of the picture. Dropping the Shading Reference view on the canvas (or tapping its
## "Drag onto the canvas" handle) adds one.
##
## Each reference layer is rendered by a hidden Shading Reference panel (background mode) made
## from the layer's settings, which follows the panel it came from while that panel is open.

const PANEL_SCENE := "res://UI/panels/shading_reference/shading_reference.tscn"
const LAYER_NAME := "Shading reference"

static var _renderers : Dictionary = {} # layer instance id -> hidden panel
static var _links : Dictionary = {} # layer instance id -> [panel, callable]

## Adds a reference layer centered at a canvas position, from a panel's settings, under all the
## other layers (behind the painting; move it up to show it above some). One undo step.
static func place(project : Project, source_panel, canvas_center : Vector2) -> reference_layer:
	var settings : Dictionary = source_panel.get_settings() if source_panel else {}
	var container := project.layers_container
	var layer := reference_layer.new()
	layer.init(unused_name(project), project, settings)
	container._place_layer(layer, null, 0) # Bottom: behind the painting
	layer.position = canvas_center
	var fit := minf(project.canvas_size.x, project.canvas_size.y) * 0.66 / reference_layer.BASE_SIZE
	layer.scale = Vector2(fit, fit) # About two thirds of the canvas
	container.record_added_layer(layer, "Add Shading Reference")
	container.selected_layers.clear() # The new reference is the active layer
	container.select_layer(layer)
	if source_panel:
		_link(layer, source_panel)
	return layer

## "Shading reference", "Shading reference 2"...
static func unused_name(project : Project) -> String:
	var taken := {}
	for layer in reference_layers(project, true):
		taken[layer.name] = true
	var candidate := LAYER_NAME
	var count := 1
	while taken.has(candidate):
		count += 1
		candidate = "%s %d" % [LAYER_NAME, count]
	return candidate

## The project's reference layers, in drawing order (bottom first). With [param any_layer], all
## its layers instead (for names).
static func reference_layers(project : Project, any_layer := false) -> Array:
	var result : Array = []
	if project:
		_collect(project.layers_container.layers, result, any_layer)
	return result

static func _collect(layers : Array, result : Array, any_layer : bool) -> void:
	for layer in layers:
		if any_layer or layer is reference_layer:
			result.append(layer)
		_collect(layer.children, result, any_layer)

## Whether the canvas view has a reference to show (then it renders the view separately).
static func has_shown_reference(project : Project) -> bool:
	for layer in reference_layers(project):
		if !layer.hidden:
			return true
	return false

## Saved projects from before reference layers kept one background in reference_background:
## turn it into a reference layer.
static func migrate(project : Project) -> void:
	var data : Dictionary = project.reference_background
	if data.is_empty():
		return
	project.reference_background = {}
	var layer := reference_layer.new()
	layer.init(unused_name(project), project, data.get("settings", {}))
	project.layers_container._place_layer(layer, null, 0)
	layer.position = data.get("position", project.canvas_size * 0.5)
	var scale : float = data.get("scale", 1.0)
	layer.scale = Vector2(scale, scale)
	layer.opacity = data.get("opacity", 1.0)
	layer.hidden = !data.get("visible", true)

## What the layer shows.
static func texture_for(layer : reference_layer) -> Texture2D:
	var renderer := renderer_for(layer)
	return renderer.viewport.get_texture() if renderer and renderer.viewport else null

## The hidden panel rendering a reference layer, made from its settings if needed.
static func renderer_for(layer : reference_layer) -> Control:
	var id := layer.get_instance_id()
	if _renderers.has(id) and is_instance_valid(_renderers[id]):
		return _renderers[id]
	if mt_globals.main_window == null:
		return null
	var renderer : Control = load(PANEL_SCENE).instantiate()
	renderer.background_mode = true
	renderer.visible = false
	mt_globals.main_window.add_child(renderer)
	renderer.apply_settings(layer.settings)
	_renderers[id] = renderer
	return renderer

static func apply_settings(layer : reference_layer) -> void:
	var renderer := renderer_for(layer)
	if renderer:
		renderer.apply_settings(layer.settings)

## Renders only while the layer is in the canvas: a deleted layer (kept for undo) costs nothing.
static func set_rendering(layer : reference_layer, on : bool) -> void:
	var id := layer.get_instance_id()
	if _renderers.has(id) and is_instance_valid(_renderers[id]) and _renderers[id].viewport:
		_renderers[id].viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

## While the panel the reference came from is open, the reference follows its changes.
static func _link(layer : reference_layer, panel) -> void:
	_unlink(layer)
	var layer_ref : WeakRef = weakref(layer)
	var follow := func():
		var linked : reference_layer = layer_ref.get_ref()
		if linked != null and is_instance_valid(panel):
			linked.apply_settings(panel.call("get_settings"))
			if linked.parent_project:
				linked.parent_project.need_save = true
	panel.settings_changed.connect(follow)
	_links[layer.get_instance_id()] = [panel, follow]

static func _unlink(layer : reference_layer) -> void:
	var id := layer.get_instance_id()
	if _links.has(id):
		var panel = _links[id][0]
		if is_instance_valid(panel) and panel.settings_changed.is_connected(_links[id][1]):
			panel.settings_changed.disconnect(_links[id][1])
		_links.erase(id)
