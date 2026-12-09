extends base_layer
class_name light_layer

## A light on the canvas: lights the layers (a point light, or a sun-like directional light) and
## can cast shadows from layers set to "From lights" (their opaque pixels block it). Move it like
## any layer; a directional light points where the layer is rotated.
## "Ambient" darkens what the lights don't reach (the topmost visible light layer's is used).

enum E_TYPE { POINT, DIRECTIONAL }
## A point light's shape (its texture). Only append: saved projects store the index.
enum E_SHAPE { SOFT, HARD, SPOT, LAYER }
## How the light adds to what it lights. Only append.
enum E_BLEND { ADD, SUBTRACT, MIX }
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
## A point light's shape: soft, a hard-edged disc, a spot (a cone pointing where the layer is
## rotated), or a texture from another layer (light_texture_layer).
@export var light_shape : E_SHAPE = E_SHAPE.SOFT:
	set(v):
		light_shape = v
		_apply()
## How wide a Spot light's cone is, in degrees.
@export var spot_angle : float = 60.0:
	set(v):
		spot_angle = clampf(v, 1.0, 180.0)
		_apply()
## How soft a Spot light's sides are (0: sharp, 1: fading from the middle of the cone).
@export var spot_softness : float = 0.3:
	set(v):
		spot_softness = clampf(v, 0.0, 1.0)
		_apply()
## How soft a Hard light's rim is: the part of its radius that fades (0: a sharp edge).
@export var hard_softness : float = 0.03:
	set(v):
		hard_softness = clampf(v, 0.0, 1.0)
		_apply()
## The paint or image layer whose pixels shape a "From a layer" point light (a light cookie): its
## colors tint the light, transparent parts stay dark. Usually hidden. Paint layers follow painting.
@export var light_texture_layer : String = "":
	set(v):
		light_texture_layer = v
		_apply()
## The Properties panel picks the texture from a list of the paint and image layers (0: none).
var light_texture : int:
	get:
		return _pixel_layer_choices().find(light_texture_layer) + 1
	set(v):
		var choices := _pixel_layer_choices()
		light_texture_layer = choices[v - 1] if v >= 1 and v <= choices.size() else ""
## Add brightens, Subtract darkens (a "dark light"), Mix tints toward the light's color.
@export var light_blend : E_BLEND = E_BLEND.ADD:
	set(v):
		light_blend = v
		_apply()
## What the lights don't reach looks like this (white: no darkening).
@export var ambient_color : Color = Color(0.35, 0.37, 0.45):
	set(v):
		ambient_color = v
		emit_changed()

var holder : _LightHolder = _LightHolder.new()
var light : Light2D
static var _shape_textures : Dictionary = {} # E_SHAPE -> Texture2D, made on first use
## A paint layer's pixels as the light's texture: lights can't use its viewport texture, so a copy,
## updated when the pixels change.
var _cookie_source : WeakRef
var _cookie_texture : ImageTexture
var _cookie_refresh_queued := false

func init(_name: String, project: Project, parent_layer: base_layer = null):
	name = _name
	parent_project = project
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

## (No effects: a light draws no picture of its own.)
func supports_effects() -> bool:
	return false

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
	if light_shape == E_SHAPE.LAYER:
		_apply.call_deferred() # The texture's layer may load after this one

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
		light = PointLight2D.new()
	light.shadow_filter = Light2D.SHADOW_FILTER_PCF13
	holder.add_child(light)
	_apply()

func _cookie_from_pixels(source : base_layer) -> Texture2D:
	var current : base_layer = _cookie_source.get_ref() if _cookie_source else null
	if current != source:
		if current and current.pixels_changed.is_connected(_queue_cookie_refresh):
			current.pixels_changed.disconnect(_queue_cookie_refresh)
		source.pixels_changed.connect(_queue_cookie_refresh)
		_cookie_source = weakref(source)
		_cookie_texture = null
	if _cookie_texture == null:
		var image := source.get_image()
		if image == null or image.is_empty():
			return _shape_texture(E_SHAPE.SOFT)
		_cookie_texture = ImageTexture.create_from_image(image)
	return _cookie_texture

func _queue_cookie_refresh() -> void:
	if !_cookie_refresh_queued:
		_cookie_refresh_queued = true
		_refresh_cookie.call_deferred()

## Once per frame at most, however many changes landed.
func _refresh_cookie() -> void:
	_cookie_refresh_queued = false
	var source : base_layer = _cookie_source.get_ref() if _cookie_source else null
	if source == null or _cookie_texture == null:
		return
	var image := source.get_image()
	if image and !image.is_empty():
		_cookie_texture.set_image(image)
		_apply() # Its size may have changed (grown pixels): the scale follows

## The built-in shapes' textures (white, alpha = how much light), centered on the light.
## (Shared by lights with the same settings, see _shape_textures.)
static func _shape_texture(shape : E_SHAPE, angle := 60.0, softness := 0.0) -> Texture2D:
	var key := [shape, snappedf(angle, 0.5), snappedf(softness, 0.01)] if shape != E_SHAPE.SOFT else [shape]
	if _shape_textures.has(key):
		return _shape_textures[key]
	if _shape_textures.size() > 32: # Dragging a slider makes many: keep the cache small
		_shape_textures.clear()
	var texture : Texture2D
	if shape == E_SHAPE.SPOT:
		# A cone toward +x (the layer's rotation turns it), fading with distance and at its sides
		var image := Image.create(LIGHT_TEXTURE_SIZE, LIGHT_TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
		var center := Vector2.ONE * LIGHT_TEXTURE_SIZE * 0.5
		var half_angle := deg_to_rad(key[1]) * 0.5
		var soft_from := 1.0 - maxf(key[2], 0.001)
		for y in LIGHT_TEXTURE_SIZE:
			for x in LIGHT_TEXTURE_SIZE:
				var offset := (Vector2(x, y) + Vector2(0.5, 0.5) - center) / center.x
				var distance := offset.length()
				var side := absf(offset.angle()) / half_angle # 1 at the cone's edge
				var amount := clampf(1.0 - distance, 0.0, 1.0) * (1.0 - smoothstep(soft_from, 1.0, side))
				image.set_pixel(x, y, Color(1, 1, 1, amount))
		texture = ImageTexture.create_from_image(image)
	else:
		var gradient := Gradient.new()
		if shape == E_SHAPE.HARD:
			var fade_from : float = clampf(1.0 - key[2], 0.0, 0.999)
			gradient.offsets = PackedFloat32Array([0.0, fade_from, 1.0])
			gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
		else:
			gradient.set_color(0, Color.WHITE)
			gradient.set_color(1, Color(1, 1, 1, 0))
		var radial := GradientTexture2D.new()
		radial.gradient = gradient
		radial.fill = GradientTexture2D.FILL_RADIAL
		radial.fill_from = Vector2(0.5, 0.5)
		radial.fill_to = Vector2(1.0, 0.5)
		radial.width = LIGHT_TEXTURE_SIZE
		radial.height = LIGHT_TEXTURE_SIZE
		texture = radial
	_shape_textures[key] = texture
	return texture

func _layer_renamed(old_name : String, new_name : String) -> void:
	super._layer_renamed(old_name, new_name)
	if light_texture_layer == old_name:
		light_texture_layer = new_name

## The point light's texture: the shape's, or the chosen layer's pixels (soft until there is one).
func _point_texture() -> Texture2D:
	if light_shape == E_SHAPE.LAYER:
		var source := _pixel_layer_named(light_texture_layer)
		if source and source.has_pixels():
			return _cookie_from_pixels(source)
		if source:
			return source.get_normal_source_texture()
		return _shape_texture(E_SHAPE.SOFT)
	match light_shape:
		E_SHAPE.SPOT:
			return _shape_texture(light_shape, spot_angle, spot_softness)
		E_SHAPE.HARD:
			return _shape_texture(light_shape, 0.0, hard_softness)
	return _shape_texture(light_shape)

func _apply():
	if !is_instance_valid(light):
		return
	light.color = light_color
	light.energy = energy
	light.blend_mode = [Light2D.BLEND_MODE_ADD, Light2D.BLEND_MODE_SUB, Light2D.BLEND_MODE_MIX][light_blend]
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
		var point := light as PointLight2D
		point.texture = _point_texture()
		# Its longest side spans the range's diameter
		var longest : float = maxf(point.texture.get_width(), point.texture.get_height()) if point.texture else LIGHT_TEXTURE_SIZE
		point.texture_scale = light_range * 2.0 / maxf(longest, 1.0)
	emit_changed()

# -----------------------------------------------------------------------
#    Gizmo: the light's symbol, range, height, direction and cone on the canvas
# -----------------------------------------------------------------------

## How long the height pole is per canvas pixel of height.
const HEIGHT_POLE_SCALE := 1.0

func get_gizmo(per_pixel : float) -> Dictionary:
	var to_canvas := parent_to_canvas()
	var center := to_canvas * position
	var turn := to_canvas.get_rotation() + deg_to_rad(rotation)
	var gizmo := {symbol = "bulb", at = center, color = light_color, handles = [], rings = [], lines = []}
	if light_type == E_TYPE.DIRECTIONAL:
		gizmo.symbol = "sun"
		# It travels toward its rotation's +y: it comes from the other way
		gimbal_gizmo(gizmo, center, Vector2(0, -1).rotated(turn).angle(), light_elevation, per_pixel)
		return gizmo
	if light_shape == E_SHAPE.SPOT:
		gizmo.symbol = "spot"
		var tip := center + Vector2.from_angle(turn) * light_range
		var half := deg_to_rad(spot_angle) * 0.5
		var edge := center + Vector2.from_angle(turn + half) * light_range
		gizmo.lines.append_array([[center, tip], [center, edge], [center, center + Vector2.from_angle(turn - half) * light_range]])
		gizmo.handles.append({id = "spot", at = tip, label = "range %d" % roundi(light_range)})
		gizmo.handles.append({id = "spot_angle", at = edge, label = "cone %d°" % roundi(spot_angle)})
	else:
		gizmo.rings.append([center, light_range])
		gizmo.handles.append({id = "range", at = center + Vector2.from_angle(turn - PI * 0.25) * light_range, label = "range %d" % roundi(light_range)})
	var top := center + Vector2(0, -light_height * HEIGHT_POLE_SCALE)
	gizmo.lines.append([center, top])
	gizmo.handles.append({id = "height", at = top, label = "height %d" % roundi(light_height)})
	return gizmo

func drag_gizmo(id : String, at : Vector2, per_pixel : float) -> void:
	var to_canvas := parent_to_canvas()
	var center := to_canvas * position
	var offset := at - center
	match id:
		"range":
			light_range = maxf(roundf(offset.length()), 1.0)
		"height":
			light_height = maxf(roundf(-offset.y / HEIGHT_POLE_SCALE), 0.0)
		"spot":
			light_range = maxf(roundf(offset.length()), 1.0)
			if offset.length() > 0.001:
				rotation = rad_to_deg(offset.angle() - to_canvas.get_rotation())
		"spot_angle":
			var turn := to_canvas.get_rotation() + deg_to_rad(rotation)
			spot_angle = roundf(rad_to_deg(absf(angle_difference(turn, offset.angle()))) * 2.0)
		"direction":
			var picked := gimbal_drag(center, at, per_pixel)
			if !picked.is_empty():
				light_elevation = roundf(clampf(picked[1], 0.0, 89.9))
				# From picked[0]: it travels the other way, its rotation's +y
				rotation = rad_to_deg(Vector2.from_angle(picked[0] + PI).angle() - PI * 0.5 - to_canvas.get_rotation())
		_:
			super.drag_gizmo(id, at, per_pixel)

func get_gizmo_properties() -> Array:
	return ["position", "rotation", "light_range", "light_height", "light_elevation", "spot_angle"]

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
		view[1]["light_shape,Soft,Hard,Spot,From a layer"] = "Light"
		if light_shape == E_SHAPE.SPOT:
			view[1]["spot_angle:minvalue:1:maxvalue:180:step:1"] = "Light"
			view[1]["spot_softness:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Light"
		elif light_shape == E_SHAPE.HARD:
			view[1]["hard_softness:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Light"
		if light_shape == E_SHAPE.LAYER:
			view[1]["light_texture," + ",".join(["(none)"] + _pixel_layer_choices().map(func(n): return n.replace(",", " ")))] = "Light"
	else:
		view[1]["light_elevation:minvalue:0:maxvalue:90:step:1"] = "Light"
	view[1]["light_blend,Add,Subtract,Mix"] = "Light"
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
		"light_shape": "a point light's shape: Soft fades out, Hard is an even disc, Spot a cone (spot_angle) pointing where the layer is rotated, From a layer uses another layer's pixels (light_texture)",
		"light_texture": "with light_shape \"From a layer\": the paint or image layer shaping the light (its colors tint it, transparent parts get no light); usually hidden",
		"spot_angle": "how wide a Spot light's cone is, degrees",
		"spot_softness": "how soft a Spot light's sides are: 0 sharp, 1 fading from the middle of the cone",
		"hard_softness": "how soft a Hard light's rim is: the part of its radius that fades (0: sharp)",
		"light_blend": "Add brightens, Subtract darkens (a dark light), Mix tints toward the light's color",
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
