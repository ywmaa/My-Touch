extends base_layer
class_name light_layer

## A light on the canvas: lights the layers (a point light, or a sun-like directional light) and
## can cast shadows from layers set to "From lights" (their opaque pixels block it). Move it like
## any layer; a directional light points where the layer is rotated.
## "Ambient" darkens what the lights don't reach (the topmost visible light layer's is used).

enum E_TYPE { POINT, DIRECTIONAL }
const LIGHT_TEXTURE_SIZE := 256

@export var light_type : E_TYPE = E_TYPE.POINT:
	set(v):
		light_type = v
		_rebuild_light()
		emit_changed()
@export var light_color : Color = Color(1.0, 0.92, 0.75):
	set(v):
		light_color = v
		_apply()
@export var energy : float = 1.2:
	set(v):
		energy = v
		_apply()
## Radius of a point light, in canvas pixels.
@export var light_range : float = 400.0:
	set(v):
		light_range = v
		_apply()
## How high a point light is above the canvas, in canvas pixels (for normal maps).
@export var light_height : float = 64.0:
	set(v):
		light_height = v
		_apply()
@export var cast_shadows : bool = true:
	set(v):
		cast_shadows = v
		_apply()
@export var light_shadow_color : Color = Color(0.0, 0.0, 0.0, 0.85):
	set(v):
		light_shadow_color = v
		_apply()
## Softness of the shadow edges.
@export var shadow_smoothing : float = 2.0:
	set(v):
		shadow_smoothing = v
		_apply()
## How high a directional light (the sun) stands, in degrees: 0 along the canvas, 90 straight
## above (for normal maps).
@export var light_elevation : float = 45.0:
	set(v):
		light_elevation = v
		_apply()
## What the lights don't reach looks like this (white: no darkening).
@export var ambient_color : Color = Color(0.35, 0.37, 0.45):
	set(v):
		ambient_color = v
		emit_changed()

var holder : _LightHolder = _LightHolder.new()
var light : Light2D
static var _light_texture : GradientTexture2D

func init(_name: String, project: Project, parent_layer: base_layer = null):
	name = _name
	parent_project = project
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func _init():
	type = LAYER_TYPE.LIGHT
	holder.layer_ref = weakref(self)
	_rebuild_light()

func get_canvas_node() -> Node:
	return holder

func refresh():
	if light and light.get_parent() != holder:
		if light.get_parent():
			light.get_parent().remove_child(light)
		holder.add_child(light) # The canvas strips the holder's children when it re-adds layers

func get_size():
	return Vector2(light_range, light_range) * 2.0

func get_local_bounds() -> Rect2:
	return Rect2(-Vector2(light_range, light_range), Vector2(light_range, light_range) * 2.0)

func get_rect() -> Rect2:
	return Rect2(position - Vector2(light_range, light_range), Vector2(light_range, light_range) * 2.0)

func _rebuild_light():
	if is_instance_valid(light):
		light.queue_free()
	if light_type == E_TYPE.DIRECTIONAL:
		var sun := DirectionalLight2D.new()
		sun.max_distance = 100000.0
		light = sun
	else:
		var point := PointLight2D.new()
		point.texture = _get_light_texture()
		light = point
	light.shadow_filter = Light2D.SHADOW_FILTER_PCF13
	holder.add_child(light)
	_apply()

static func _get_light_texture() -> GradientTexture2D:
	if _light_texture == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color.WHITE)
		gradient.set_color(1, Color(1, 1, 1, 0))
		_light_texture = GradientTexture2D.new()
		_light_texture.gradient = gradient
		_light_texture.fill = GradientTexture2D.FILL_RADIAL
		_light_texture.fill_from = Vector2(0.5, 0.5)
		_light_texture.fill_to = Vector2(1.0, 0.5)
		_light_texture.width = LIGHT_TEXTURE_SIZE
		_light_texture.height = LIGHT_TEXTURE_SIZE
	return _light_texture

func _apply():
	if !is_instance_valid(light):
		return
	light.color = light_color
	light.energy = energy
	if light is DirectionalLight2D:
		# Godot's directional height is a mix between along the canvas (0) and straight down (1),
		# normalized: this mix gives the light that elevation
		var t := tan(deg_to_rad(clampf(light_elevation, 0.0, 89.9)))
		light.height = t / (1.0 + t)
		light.shadow_item_cull_mask = base_layer.OCCLUDERS_FOR_DIRECTIONAL_LIGHTS
	else:
		light.height = light_height
		light.shadow_item_cull_mask = base_layer.OCCLUDERS_FOR_POINT_LIGHTS
	light.shadow_enabled = cast_shadows
	light.shadow_color = light_shadow_color
	light.shadow_filter_smooth = shadow_smoothing
	if light is PointLight2D:
		(light as PointLight2D).texture_scale = light_range / (LIGHT_TEXTURE_SIZE * 0.5)
	emit_changed()

func get_copy(_name: String = "copy"):
	var layer := light_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys():
		var property : String = k.split(":")[0].split(",")[0]
		if !(get(property) is Callable):
			layer.set(property, get(property))
	return layer

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	view[0].append("Light")
	view[1]["light_type,Point,Directional"] = "Light"
	view[1]["light_color"] = "Light"
	view[1]["energy:minvalue:0.0:maxvalue:16.0:step:0.05"] = "Light"
	if light_type == E_TYPE.POINT:
		view[1]["light_range:minvalue:1:maxvalue:8000:step:1"] = "Light"
	if light_type == E_TYPE.POINT:
		view[1]["light_height:minvalue:0:maxvalue:2000:step:1"] = "Light"
	else:
		view[1]["light_elevation:minvalue:0:maxvalue:90:step:1"] = "Light"
	view[1]["cast_shadows"] = "Light"
	if cast_shadows:
		view[1]["light_shadow_color"] = "Light"
		view[1]["shadow_smoothing:minvalue:0.0:maxvalue:10.0:step:0.1"] = "Light"
	view[1]["ambient_color"] = "Light"
	return view

func get_property_descriptions() -> Dictionary:
	return {
		"light_type": "Point: shines around its position; Directional: like the sun, everywhere, from the layer's rotation",
		"light_range": "radius of a point light, canvas pixels",
		"light_height": "a point light's height above the canvas, canvas pixels (for normal maps)",
		"light_elevation": "a directional light's height in degrees: 0 along the canvas, 90 straight above (for normal maps)",
		"cast_shadows": "layers set to cast shadows \"From lights\" block this light",
		"ambient_color": "what the lights don't reach looks like this (white: no darkening); the topmost visible light layer's is used",
	}

# -----------------------------------------------------------------------
#        Ambient: one darkening for the whole canvas (CanvasModulate)
# -----------------------------------------------------------------------

## Sets the canvas darkening from the topmost visible light layer (white without lights).
static func update_ambient():
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null or tree.root.get_node_or_null("mt_globals") == null: # Closing the app
		return
	var editor = mt_globals.main_window
	if editor == null or editor.app_render == null:
		return
	var modulate := editor.app_render.get_node_or_null("LightAmbient") as CanvasModulate
	if modulate == null:
		modulate = CanvasModulate.new()
		modulate.name = "LightAmbient"
		editor.app_render.add_child(modulate) # Next to the canvas (it strips its own children)
	var color := Color.WHITE
	var project := ProjectsManager.current_project
	if project:
		var lights := project._all_layers(project.layers_container.layers).filter(func(l): return l is light_layer and !l.hidden)
		if !lights.is_empty():
			color = lights[-1].ambient_color # Drawn last: on top
	modulate.color = color

## The light's node in the canvas. Keeps the ambient up to date while lights exist.
class _LightHolder extends Node2D:
	var layer_ref : WeakRef

	func _process(_delta):
		light_layer.update_ambient()

	func _exit_tree():
		light_layer.update_ambient.call_deferred() # The last light gone: back to no darkening
