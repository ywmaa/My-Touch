extends base_layer
class_name light_3d_layer

## A light in 3D that casts real shadows, like a paper diorama: the layers below it are flat cards
## standing in front of a backdrop (a plane behind them covering the canvas), each at its depth
## (Depth, plus the backdrop distance). A layer is a card when its shadow is set to "3D light"
## (Shadow: Cast shadow, mode 3D light) or it receives shadows (Receive shadows); the cards cast
## shadows from their opaque pixels onto the backdrop and onto the cards behind them (those set to
## receive). Everything that isn't a card is the backdrop (the background shows the shadows).
## The light is a point (where the layer is moved, at a height over the canvas) or a directional
## light (an angle across the canvas and an elevation). Layers above this one aren't affected.
## Cards with a normal or height map (Lighting: Normal map) are shaded by it too: slopes turned
## away from the light darken, those facing it brighten (Highlight); flat parts stay as they are.
##
## How: a small 3D scene of its own (one quad per card, textured with the layer's picture, alpha
## cut at half), rendered from straight in front with an orthographic camera into a viewport,
## giving how lit each pixel of the canvas is; the layer draws that as shadows of a color. It
## renders again only when something changes (layers moved or repainted, the light).

## Only append: saved projects store the index.
enum E_KIND { POINT, DIRECTIONAL }

const CARD_SHADER : Shader = preload("res://src/layers/shaders/card_3d.gdshader")
const SHADOWS_SHADER : Shader = preload("res://src/layers/shaders/light_3d_shadows.gdshader")
## The 3D render's longest side at most (the shadows are soft, a smaller render looks the same).
const MAX_RENDER_SIZE := 2048
## Cards with the same depth are this far apart (canvas pixels), in drawing order, so the one
## drawn on top is in front.
const CARD_SPACING := 4.0

@export var light_kind : E_KIND = E_KIND.POINT:
	set(v):
		light_kind = v
		_rebuild_light()
		emit_changed()
## Where a point light is over the canvas (the layer's position).
@export var light_position : Vector2 = Vector2(200, 150):
	set(v):
		light_position = v
		emit_changed()
## How far a point light is in front of the backdrop, canvas pixels.
@export var light_height : float = 900.0:
	set(v):
		light_height = maxf(v, 1.0)
		emit_changed()
## Where a directional light comes from across the canvas, degrees: 0 from the right, 90 from
## below, 180 from the left, 270 from above.
@export var light_angle : float = 225.0:
	set(v):
		light_angle = v
		emit_changed()
## How high a directional light stands over the canvas, degrees: 90 straight from the viewer (the
## shadows hide right behind the cards), low: long shadows.
@export var light_elevation : float = 50.0:
	set(v):
		light_elevation = clampf(v, 1.0, 90.0)
		emit_changed()
## The shadows' color; its alpha is how dark they are.
@export var shadow_tint : Color = Color(0.05, 0.05, 0.12, 0.6):
	set(v):
		shadow_tint = v
		emit_changed()
## The color slopes facing the light (with a normal or height map) brighten to; its alpha is how
## much.
@export var highlight : Color = Color(1.0, 0.95, 0.85, 0.5):
	set(v):
		highlight = v
		emit_changed()
## How soft the shadows' edges are (the light's size): 0 sharp.
@export var softness : float = 0.3:
	set(v):
		softness = clampf(v, 0.0, 1.0)
		emit_changed()
## How far in front of the backdrop the layers at depth 0 stand, canvas pixels: farther, longer
## shadows on the backdrop.
@export var backdrop_distance : float = 60.0:
	set(v):
		backdrop_distance = maxf(v, 0.0)
		emit_changed()
## The backdrop shows shadows (off: only the cards that receive do).
@export var backdrop : bool = true:
	set(v):
		backdrop = v
		emit_changed()

var holder : _Holder = _Holder.new()
var overlay := Sprite2D.new()
var viewport : SubViewport
var _camera : Camera3D
var _light : Light3D
var _backdrop : MeshInstance3D
## Cards by layer: {layer: MeshInstance3D}.
var _cards := {}
## What the last render showed (see _state), and frames still to render.
var _shown_state : Array = []
var _render_frames := 0
## Paint layers repainted since the last render (their pixels_changed).
var _repainted := false
static var _white : ImageTexture

func _init():
	type = LAYER_TYPE.LIGHT_3D
	affect_children_opacity = true # The opacity reaches the shadows
	holder.layer_ref = weakref(self)
	holder.name = "Light3D"
	overlay.centered = false
	var material := ShaderMaterial.new()
	material.shader = SHADOWS_SHADER
	overlay.material = material
	holder.add_child(overlay)

func init(_name : String, project : Project, parent_layer : base_layer = null):
	name = _name
	parent_project = project
	light_position = project.canvas_size * Vector2(0.25, 0.2)
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func get_canvas_node() -> Node:
	return holder

func refresh():
	if overlay.get_parent() != holder: # The canvas strips layer nodes' children when it places them
		if overlay.get_parent():
			overlay.get_parent().remove_child(overlay)
		holder.add_child(overlay)

# The holder stays at the canvas's origin (the shadows cover the canvas): the position is the light's.
func set_position(v):
	light_position = v
func get_position():
	return light_position
func set_rotation(_v):
	pass
func get_rotation():
	return 0.0
func set_scale(_v):
	pass
func get_scale():
	return Vector2.ONE
func get_size():
	return Vector2.ZERO

func get_local_bounds() -> Rect2:
	return Rect2(light_position - Vector2(16, 16), Vector2(32, 32))

func get_rect() -> Rect2:
	return get_local_bounds()

func supports_effects() -> bool:
	return false

func accepts_children() -> bool:
	return false

func get_copy(_name : String = "copy"):
	var layer := light_3d_layer.new()
	layer.init(_name, parent_project, parent)
	for k in ["light_kind", "light_position", "light_height", "light_angle", "light_elevation", "shadow_tint", "highlight", "softness", "backdrop_distance", "backdrop", "opacity"]:
		layer.set(k, get(k))
	return layer

# -----------------------------------------------------------------------
#                                The scene
# -----------------------------------------------------------------------

func _make_scene() -> void:
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.world_3d = World3D.new()
	viewport.transparent_bg = false
	viewport.disable_3d = false
	viewport.positional_shadow_atlas_size = 4096
	viewport.positional_shadow_atlas_16_bits = false # Flat cards facing the light at a slant show rings at 16 bits
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.near = 1.0
	viewport.add_child(_camera)
	_backdrop = MeshInstance3D.new()
	_backdrop.mesh = QuadMesh.new()
	_backdrop.material_override = _card_material(_white_texture())
	_backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(_backdrop)
	_rebuild_light()
	overlay.texture = viewport.get_texture()

func _rebuild_light() -> void:
	if viewport == null:
		return
	if is_instance_valid(_light):
		_light.queue_free()
	if light_kind == E_KIND.DIRECTIONAL:
		var sun := DirectionalLight3D.new()
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_blend_splits = false
		_light = sun
	else:
		var omni := OmniLight3D.new()
		omni.omni_attenuation = 0.0 # The same light everywhere: only the shadows matter
		omni.omni_shadow_mode = OmniLight3D.SHADOW_CUBE
		_light = omni
	_light.shadow_enabled = true
	_light.light_specular = 0.0
	viewport.add_child(_light)
	_shown_state = []

static func _white_texture() -> ImageTexture:
	if _white == null:
		var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		_white = ImageTexture.create_from_image(image)
	return _white

static func _card_material(texture : Texture2D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = CARD_SHADER
	material.set_shader_parameter("picture", texture)
	return material

## Follows the project every frame (from the holder, while it's on the canvas).
func sync() -> void:
	var canvas := _find_canvas()
	if canvas == null or parent_project == null or hidden or mt_globals.main_window == null:
		_pause()
		return
	if viewport == null:
		_make_scene()
	if viewport.get_parent() == null:
		mt_globals.main_window.app_render.add_child(viewport) # Renders before the canvas, as paint layers do
		_shown_state = []
	var canvas_size : Vector2 = parent_project.canvas_size
	var fit := minf(1.0, MAX_RENDER_SIZE / maxf(canvas_size.x, canvas_size.y))
	var render_size := Vector2i((canvas_size * fit).round().max(Vector2.ONE))
	if viewport.size != render_size:
		viewport.size = render_size
	overlay.visible = true
	overlay.scale = canvas_size / Vector2(render_size)
	(overlay.material as ShaderMaterial).set_shader_parameter("tint", shadow_tint)
	(overlay.material as ShaderMaterial).set_shader_parameter("highlight", highlight)
	var cards := _place_cards(canvas)
	_place_scene(canvas_size, cards)
	var state := _state(canvas_size, cards)
	if state != _shown_state or _repainted:
		_shown_state = state
		_repainted = false
		_render_frames = 2 # The next frame too: textures drawn this frame may land late
	if _render_frames > 0:
		_render_frames -= 1
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _pause() -> void:
	overlay.visible = false
	if viewport:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

## The Canvas node above the holder (its space is the canvas's).
func _find_canvas() -> Node2D:
	var node : Node = holder.get_parent()
	while node != null and !(node is Canvas):
		node = node.get_parent()
	return node as Node2D

## The layers below this one that are cards: [[layer, source (get_shadow_source), z], ...],
## back to front. Updates the card meshes.
func _place_cards(canvas : Node2D) -> Array:
	var all : Array = parent_project._all_layers(parent_project.layers_container.layers) # Drawing order
	var mine := all.find(self)
	var canvas_inverse := canvas.get_global_transform().affine_inverse()
	var cards : Array = []
	var wanted := {}
	for i in maxi(mine, 0):
		var layer : base_layer = all[i]
		var casts : bool = layer.cast_shadow and layer.shadow_mode == E_SHADOW_MODE.FROM_3D_LIGHT
		var normals : base_layer = layer._normal_map_source() if layer.supports_normal_map() else null
		if !(casts or layer.receive_shadows or normals) or layer.main_object == null:
			continue
		if !(layer.main_object is CanvasItem) or !(layer.main_object as CanvasItem).is_visible_in_tree():
			continue
		var source : Array = layer.get_shadow_source()
		if source.is_empty() or source[0] == null or !(source[1] as Node).is_inside_tree():
			continue
		var z := maxf(backdrop_distance + layer.get_height() + cards.size() * CARD_SPACING, CARD_SPACING)
		var card : MeshInstance3D = _cards.get(layer)
		if !is_instance_valid(card):
			card = MeshInstance3D.new()
			card.mesh = QuadMesh.new()
			card.material_override = _card_material(source[0])
			viewport.add_child(card)
			_cards[layer] = card
			if layer is raster_layer and !layer.pixels_changed.is_connected(_on_repainted):
				layer.pixels_changed.connect(_on_repainted)
		var material := card.material_override as ShaderMaterial
		material.set_shader_parameter("picture", source[0])
		material.set_shader_parameter("receives", layer.receive_shadows)
		layer._set_normal_uniforms(material, normals) # Shaded by its normal or height map, as 2D lights do
		if normals is raster_layer and !normals.pixels_changed.is_connected(_on_repainted):
			normals.pixels_changed.connect(_on_repainted)
		card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		card.transform = _card_transform(base_layer.shape_uv_to_canvas(source, canvas_inverse), z)
		wanted[layer] = true
		cards.append([layer, source, z])
	for layer in _cards.keys():
		if !wanted.has(layer):
			if is_instance_valid(_cards[layer]):
				_cards[layer].queue_free()
			if is_instance_valid(layer) and layer is raster_layer and layer.pixels_changed.is_connected(_on_repainted):
				layer.pixels_changed.disconnect(_on_repainted)
			_cards.erase(layer)
	return cards

func _on_repainted() -> void:
	_repainted = true

## The quad (1 x 1, centered, UV 0,0 at its top left) placed where the picture is on the canvas
## ([param uv_to_canvas]), [param z] in front of the backdrop. 3D: x right, y up (canvas y down), z
## toward the viewer.
static func _card_transform(uv_to_canvas : Transform2D, z : float) -> Transform3D:
	var center := uv_to_canvas * Vector2(0.5, 0.5)
	var across := uv_to_canvas.x # Per unit of u
	var down := uv_to_canvas.y # Per unit of v (the quad's y goes up as v goes down)
	var basis := Basis(Vector3(across.x, -across.y, 0.0), Vector3(-down.x, down.y, 0.0), Vector3(0.0, 0.0, 1.0))
	return Transform3D(basis, Vector3(center.x, -center.y, z))

func _place_scene(canvas_size : Vector2, cards : Array) -> void:
	var front := backdrop_distance
	for card in cards:
		front = maxf(front, card[2])
	var camera_z := front + light_height + 1000.0
	_camera.size = canvas_size.y
	_camera.far = camera_z + 1000.0
	_camera.position = Vector3(canvas_size.x * 0.5, -canvas_size.y * 0.5, camera_z)
	_backdrop.transform = Transform3D(Basis.from_scale(Vector3(canvas_size.x * 1.05, canvas_size.y * 1.05, 1.0)),
		Vector3(canvas_size.x * 0.5, -canvas_size.y * 0.5, 0.0))
	(_backdrop.material_override as ShaderMaterial).set_shader_parameter("receives", backdrop)
	var reach := canvas_size.length() + light_height + front
	if _light is OmniLight3D:
		var omni := _light as OmniLight3D
		omni.position = Vector3(light_position.x, -light_position.y, light_height)
		omni.omni_range = reach * 1.1 # Past everything (no fading), but no farther: the shadows' depth precision spreads over the range
		omni.light_size = softness * 60.0
		omni.shadow_bias = 0.1
		omni.shadow_normal_bias = 2.0
	elif _light is DirectionalLight3D:
		var sun := _light as DirectionalLight3D
		var angle := deg_to_rad(light_angle)
		var elevation := deg_to_rad(light_elevation)
		var toward := Vector3(cos(angle) * cos(elevation), -sin(angle) * cos(elevation), sin(elevation)) # Toward the light
		var at := Vector3(canvas_size.x * 0.5, -canvas_size.y * 0.5, 0.0)
		var up := Vector3.UP if absf(toward.y) < 0.99 else Vector3.RIGHT
		sun.transform = Transform3D(Basis.looking_at(-toward, up), at)
		sun.directional_shadow_max_distance = camera_z + reach
		sun.light_angular_distance = softness * 4.0
		sun.shadow_bias = 0.05
		sun.shadow_normal_bias = 1.0

## Everything a render depends on, to render again only when it changes.
func _state(canvas_size : Vector2, cards : Array) -> Array:
	var state : Array = [canvas_size, light_kind, light_position, light_height, light_angle, light_elevation,
		softness, backdrop_distance, backdrop, highlight]
	for card in cards:
		var layer : base_layer = card[0]
		state.append_array([layer.get_instance_id(), (_cards[layer] as MeshInstance3D).transform,
			(card[1][0] as Texture2D).get_rid(), layer.receive_shadows, layer.cast_shadow, layer.get_shape_signature()])
		var normals : base_layer = layer._normal_map_source() if layer.supports_normal_map() else null
		if normals:
			state.append_array([normals.get_instance_id(), normals.uv_to_canvas(), layer.normal_map_kind, layer.height_strength])
	return state

## Leaves the canvas (removed, project closed): its viewport stops and leaves too.
func _left_canvas() -> void:
	_pause()
	if viewport and viewport.get_parent():
		viewport.get_parent().remove_child.call_deferred(viewport)

func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		for node in [holder, viewport]:
			if is_instance_valid(node):
				node.queue_free()

class _Holder extends Node2D:
	var layer_ref : WeakRef

	func _process(_delta):
		var layer : light_3d_layer = layer_ref.get_ref() if layer_ref else null
		if layer:
			layer.sync()

	func _exit_tree():
		var layer : light_3d_layer = layer_ref.get_ref() if layer_ref else null
		if layer:
			layer._left_canvas()

# -----------------------------------------------------------------------
#    Gizmo: the light's symbol, height (point) or direction (directional)
# -----------------------------------------------------------------------

## How long the height pole is per canvas pixel of height (heights are big here).
const HEIGHT_POLE_SCALE := 0.25

func get_gizmo(per_pixel : float) -> Dictionary:
	var center := parent_to_canvas() * light_position
	var gizmo := {symbol = "light3d", at = center, color = Color(1.0, 0.9, 0.6), handles = [], rings = [], lines = []}
	if light_kind == E_KIND.DIRECTIONAL:
		gimbal_gizmo(gizmo, center, deg_to_rad(light_angle), light_elevation, per_pixel)
	else:
		var top := center + Vector2(0, -light_height * HEIGHT_POLE_SCALE)
		gizmo.lines.append([center, top])
		gizmo.handles.append({id = "height", at = top, label = "height %d" % roundi(light_height)})
	return gizmo

func drag_gizmo(id : String, at : Vector2, per_pixel : float) -> void:
	var center := parent_to_canvas() * light_position
	match id:
		"height":
			light_height = maxf(roundf((center.y - at.y) / HEIGHT_POLE_SCALE), 1.0)
		"direction":
			var picked := gimbal_drag(center, at, per_pixel)
			if !picked.is_empty():
				light_angle = roundf(fposmod(rad_to_deg(picked[0]), 360.0))
				light_elevation = roundf(clampf(picked[1], 1.0, 90.0))
		_:
			super.drag_gizmo(id, at, per_pixel)

func get_gizmo_properties() -> Array:
	return ["light_position", "light_height", "light_angle", "light_elevation"]

# -----------------------------------------------------------------------
#                                Inspector
# -----------------------------------------------------------------------

func get_inspector_properties() -> Array:
	var view : Array = [["3D Light", "Visibility"] as Array[String], {}]
	view[1]["light_kind,Point,Directional"] = "3D Light"
	if light_kind == E_KIND.POINT:
		view[1]["position"] = "3D Light"
		view[1]["light_height:minvalue:1:maxvalue:10000:step:1"] = "3D Light"
	else:
		view[1]["light_angle:minvalue:0:maxvalue:360:step:1"] = "3D Light"
		view[1]["light_elevation:minvalue:1:maxvalue:90:step:1"] = "3D Light"
	view[1]["shadow_tint"] = "3D Light"
	view[1]["highlight"] = "3D Light"
	view[1]["softness:minvalue:0.0:maxvalue:1.0:step:0.01"] = "3D Light"
	view[1]["backdrop_distance:minvalue:0:maxvalue:2000:step:1"] = "3D Light"
	view[1]["backdrop"] = "3D Light"
	view[1]["opacity:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Visibility"
	return view

func get_property_descriptions() -> Dictionary:
	return {
		"light_kind": "Point: a light at a place over the canvas (position, height); Directional: like the sun, from an angle and an elevation",
		"position": "where the point light is over the canvas",
		"light_height": "how far the point light is in front of the backdrop, canvas pixels (nearer: bigger shadows)",
		"light_angle": "where the directional light comes from across the canvas, degrees: 0 from the right, 90 from below, 180 from the left, 270 from above",
		"light_elevation": "how high the directional light stands over the canvas, degrees (90: straight from the viewer; low: long shadows)",
		"shadow_tint": "the shadows' color; its alpha is how dark they are",
		"highlight": "the color that slopes facing the light brighten to, on layers with a normal or height map (Lighting: Normal map); its alpha is how much",
		"softness": "how soft the shadows' edges are (the light's size), 0 sharp to 1 very soft",
		"backdrop_distance": "how far in front of the backdrop the layers at depth 0 stand, canvas pixels (farther: shadows fall farther away). Each layer's Depth adds to it",
		"backdrop": "the backdrop behind the layers shows shadows (off: only layers set to receive shadows do)",
		"opacity": "how strong the shadows are",
	}
