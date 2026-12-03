class_name ShadingBackground

## The Shading Reference shown behind the painting as a drawing reference. It is drawn in the
## canvas view, under the layers but outside the canvas render, so it's never part of the picture
## (exports, the bucket fill and the color picker don't see it).
##
## Each project keeps its background in project.reference_background:
##   {settings: the panel's settings, position: canvas center, scale, opacity, visible}
## A hidden Shading Reference (background mode) renders it, following the panel it came from
## while that panel is open.

const PANEL_SCENE := "res://UI/panels/shading_reference/shading_reference.tscn"

static var _renderers : Dictionary = {} # project instance id -> hidden panel
static var _links : Dictionary = {} # project instance id -> [panel, callable]

## Shows the reference at a canvas position, from a panel's settings (or the saved ones).
static func place(project : Project, source_panel, canvas_center : Vector2) -> void:
	var data : Dictionary = project.reference_background.duplicate()
	if source_panel:
		data.settings = source_panel.get_settings()
	data.position = canvas_center
	if !data.has("scale"): # First time: about two thirds of the canvas height
		data.scale = minf(project.canvas_size.x, project.canvas_size.y) * 0.66 / 900.0
	data.opacity = data.get("opacity", 1.0)
	data.visible = true
	project.reference_background = data
	var renderer := renderer_for(project)
	if renderer:
		renderer.apply_settings(data.get("settings", {}))
	if source_panel:
		_link(project, source_panel)
	project.need_save = true

## Changes opacity, scale, position (canvas center) or visible.
static func set_options(project : Project, options : Dictionary) -> void:
	if project == null or project.reference_background.is_empty():
		return
	var data : Dictionary = project.reference_background.duplicate()
	data.merge(options, true)
	project.reference_background = data
	project.need_save = true

static func remove(project : Project) -> void:
	if project == null:
		return
	project.reference_background = {}
	project.need_save = true
	_unlink(project)
	var id := project.get_instance_id()
	if _renderers.has(id) and is_instance_valid(_renderers[id]):
		_renderers[id].queue_free()
	_renderers.erase(id)

## What to draw for the project (null without a background).
static func texture_for(project : Project) -> Texture2D:
	if project == null or project.reference_background.is_empty():
		return null
	var renderer := renderer_for(project)
	return renderer.viewport.get_texture() if renderer and renderer.viewport else null

## The hidden panel rendering the project's background, made from the saved settings if needed
## (e.g. after loading the project).
static func renderer_for(project : Project) -> Control:
	var id := project.get_instance_id()
	if _renderers.has(id) and is_instance_valid(_renderers[id]):
		return _renderers[id]
	if mt_globals.main_window == null:
		return null
	var renderer : Control = load(PANEL_SCENE).instantiate()
	renderer.background_mode = true
	renderer.visible = false
	mt_globals.main_window.add_child(renderer)
	renderer.apply_settings(project.reference_background.get("settings", {}))
	_renderers[id] = renderer
	return renderer

## While the panel the background came from is open, the background follows its changes.
static func _link(project : Project, panel) -> void:
	_unlink(project)
	var project_ref : WeakRef = weakref(project)
	var follow := func():
		var linked_project : Project = project_ref.get_ref()
		if linked_project == null or linked_project.reference_background.is_empty() or !is_instance_valid(panel):
			return
		var settings : Dictionary = panel.call("get_settings")
		linked_project.reference_background.settings = settings
		var renderer : Control = renderer_for(linked_project)
		if renderer:
			renderer.apply_settings(settings)
	panel.settings_changed.connect(follow)
	_links[project.get_instance_id()] = [panel, follow]

static func _unlink(project : Project) -> void:
	var id := project.get_instance_id()
	if _links.has(id):
		var panel = _links[id][0]
		if is_instance_valid(panel) and panel.settings_changed.is_connected(_links[id][1]):
			panel.settings_changed.disconnect(_links[id][1])
		_links.erase(id)
