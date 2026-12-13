extends Resource
class_name base_layer

enum LAYER_TYPE {BRUSH, IMAGE, PROJECT, MASK, TEXT, LIGHT, POST_PROCESS, BASE, GRADIENT, RASTER, REFERENCE, LIGHT_3D, OBJECT} # Only append, saved projects store the index

var parent_project : Project:
	set(v):
		parent_project = v
		for child in children:
			child.parent_project = parent_project

var main_object : Node = null:
	set(_v):
		pass
	get: return get_canvas_node()

@export var position : Vector2:
	set(v):
		set_position(v)
	get:
		return get_position()
func set_position(v):
	if !main_object:
		return
	main_object.position = v
	emit_changed()

func get_position():
	if !main_object:
		return Vector2.ZERO
	return main_object.position

@export var rotation : float:
	set(v):
		set_rotation(v)
	get:
		return get_rotation()

func set_rotation(v):
	if !main_object:
		return
	main_object.rotation_degrees = v
	emit_changed()

func get_rotation():
	if !main_object:
		return 0.0
	return main_object.rotation_degrees


@export var size : Vector2:
	set(v):
		set_size(v)
	get:
		return get_size()
func set_size(_v):
	return
func get_size():
	if !main_object:
		return Vector2.ZERO
	return main_object.get_rect().size

@export var scale : Vector2:
	set(v):
		set_scale(v)
	get:
		return get_scale()
func set_scale(v):
	if !main_object:
		return
	main_object.scale = v
	emit_changed()
func get_scale():
	if !main_object:
		return Vector2.ZERO
	return main_object.scale


## Other layers link to this one by name (normal maps, light textures): a rename updates them.
@export var name : String:
	set(v):
		var old_name := name
		name = v
		if old_name != "" and old_name != v and parent_project and parent_project.layers_container:
			for layer in parent_project._all_layers(parent_project.layers_container.layers):
				if layer != self:
					layer._layer_renamed(old_name, v)
@export var type : LAYER_TYPE = LAYER_TYPE.BASE
@export var hidden : bool :
	set(new_hidden):
		hidden = new_hidden
		emit_changed()
		if main_object:
			main_object.visible = !hidden
@export var parent: base_layer
@export var children : Array[base_layer]
@export var opacity : float:
	set(new_opacity):
		new_opacity = clamp(new_opacity,0.0,1.0)
		if main_object:
			if affect_children_opacity:
				main_object.modulate.a = new_opacity
			main_object.self_modulate.a = new_opacity
		opacity = new_opacity
	get:
		if main_object:
			if affect_children_opacity:
				return main_object.modulate.a
			return main_object.self_modulate.a
		
		return opacity
## Depth: a real 3D height for the layer. On: it sets the drawing order (higher draws on top,
## whatever the layers tree says), and the 3D shadows and lights will use it as the height above
## the ground. Off: tree order, and the layer lies on the ground.
@export var use_depth : bool = false:
	set(v):
		use_depth = v
		_apply_depth()
		emit_changed()
@export var depth : float = 0.0:
	set(v):
		depth = v
		_apply_depth()
		emit_changed()

func _apply_depth():
	var node := main_object as CanvasItem
	if node:
		node.z_index = clampi(int(round(depth)), RenderingServer.CANVAS_ITEM_Z_MIN, RenderingServer.CANVAS_ITEM_Z_MAX) if use_depth else 0
	if cast_shadow and shadow_effect == E_SHADOW_EFFECT.THREE_D:
		update_shadow()

## The height the 3D effects use (0 when depth is off).
func get_height() -> float:
	return depth if use_depth else 0.0

@export var lock_aspect : bool = false
@export var affect_children_opacity :bool = false



func get_inspector_properties() -> Array:
	var PropertiesView : Array = []
	var PropertiesGroups : Array[String] = []
	PropertiesGroups.append("Transform")
	PropertiesGroups.append("Visibility")
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["position"] = "Transform"
	PropertiesToShow["rotation"] = "Transform"
	PropertiesToShow["size"] = "Transform"
	PropertiesToShow["scale:lock_aspect"] = "Transform"
	
	PropertiesToShow["opacity:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Visibility"
	PropertiesToShow["affect_children_opacity"] = "Visibility"
	PropertiesGroups.append("Depth")
	PropertiesToShow["use_depth"] = "Depth"
	if use_depth:
		PropertiesToShow["depth:minvalue:-1000:maxvalue:1000:step:1"] = "Depth"
	
	
	PropertiesView.append(PropertiesGroups)
	PropertiesView.append(PropertiesToShow)
	_shadow_inspector_properties(PropertiesView)
	_effects_inspector_properties(PropertiesView)
	return PropertiesView

## Init Functions used for creating a new layer out of this layer type
#func init(_name: String, project:Project):
	#name = _name
	#parent_project = project
	#type = LAYER_TYPE.BASE
	#refresh()
	#parent_project.layers_container.add_layer(self)


## A picture of the layer for the layers list (live textures update by themselves), or null to
## show its type icon.
func get_thumbnail() -> Texture2D:
	return null

## Whether other layers can be put inside this one.
func accepts_children() -> bool:
	return true

func get_canvas_node() -> Node:
	printerr("Not implemented: get_canvas_node! (" + get_script().resource_path.get_file() + ")")
	return null

func refresh():
	printerr("Not implemented: refresh! (" + get_script().resource_path.get_file() + ")")
	return null

func get_copy(_name: String = "copy"):
	var layer = base_layer.new()
	layer.init(_name, parent_project)
	return layer


func add_child(child:base_layer):
	if child == self:
		return
	#print("added child", child)
	children.append(child)
	child.parent = self
	child.parent_project = parent_project
	

func remove_child(child:base_layer):
	var index = children.find(child)
	if index == -1:
		return
	remove_child_index(index)

func remove_child_index(index:int):
	children.remove_at(index)


func get_rect() -> Rect2:
	return Rect2(position-(size*scale)/2, size*scale)

## Bounds in the canvas node's own space (before its position/rotation/scale),
## used to draw the selection outline. Empty when the layer has no visible area.
func get_local_bounds() -> Rect2:
	if main_object is Sprite2D:
		return (main_object as Sprite2D).get_rect()
	if main_object is Control:
		return Rect2(Vector2.ZERO, (main_object as Control).size)
	return Rect2()

# -----------------------------------------------------------------------
#        Cast shadow without a light (fake shadow): layers with pixels
# -----------------------------------------------------------------------

const FAKE_SHADOW_SHADER : Shader = preload("res://src/layers/shaders/fake_shadow.gdshader")

## Draws the layer's silhouette as a shadow on the ground behind it (no light needed).
@export var cast_shadow : bool = false:
	set(v):
		cast_shadow = v
		update_shadow()
		emit_changed()
@export var shadow_color : Color = Color(0.0, 0.0, 0.0, 0.6):
	set(v):
		shadow_color = v
		update_shadow()
## Which way the shadow falls, degrees: 270 straight back (up), 90 toward the viewer (down),
## 0 to the right.
@export var shadow_direction : float = 300.0:
	set(v):
		shadow_direction = v
		update_shadow()
## How long the shadow is, compared to the shape's height.
@export var shadow_length : float = 0.6:
	set(v):
		shadow_length = v
		update_shadow()
@export var shadow_offset : Vector2 = Vector2.ZERO:
	set(v):
		shadow_offset = v
		update_shadow()
## The turn (or flip) the fake shadow is drawn in, for layers whose node doesn't turn when the
## image does (vector brush layers: their strokes turn): the shadow turns with the picture.
@export var shadow_frame : Transform2D = Transform2D.IDENTITY:
	set(v):
		shadow_frame = v
		update_shadow()
## Blur, in pixels.
@export var shadow_softness : float = 4.0:
	set(v):
		shadow_softness = v
		update_shadow()
## 0: the same darkness all along; 1: fades out toward the far end.
@export var shadow_fade : float = 0.5:
	set(v):
		shadow_fade = v
		update_shadow()

var _shadow_sprite : Sprite2D
var _shadow_bounds := Rect2i() # The opaque part of the texture (its bottom is the base line)

## Marks the shadow's own nodes inside a layer's node (left out of ShapeSnapshot's copies).
const HELPER_META := "mt_shadow_helper"

## The texture whose alpha is the layer's shape, and the sprite showing it (for its placement).
## Layers made of pixels return theirs; layers drawn by nodes (uses_shape_snapshot) a drawing of
## their nodes, made while they cast a shadow ([] until it's drawn).
func get_shadow_source() -> Array:
	if !uses_shape_snapshot() or !(cast_shadow or receive_shadows):
		return []
	if !is_instance_valid(_shape_snapshot):
		_shape_snapshot = ShapeSnapshot.new(self)
	return _shape_snapshot.source()

func supports_fake_shadow() -> bool:
	return uses_shape_snapshot() or !get_shadow_source().is_empty()

## Layers drawn by nodes (vector strokes, text, gradients) cast shadows from a drawing of them.
func uses_shape_snapshot() -> bool:
	return false

## Changes whenever the layer's shape does (ShapeSnapshot redraws it then). Cheap: checked often.
func get_shape_signature():
	var points := 0
	for stroke in strokes:
		points = points * 31 + stroke.points.size() + int(stroke.size * 8.0) + stroke.mode
	return [effect_graph.hash(), pixels_version, strokes.size(), points]

## Counts changes of the layer's pixels (a drawing of its shape follows them, see drawings_picture).
var pixels_version := 0

var _shape_snapshot : ShapeSnapshot
## When a Layer node last read the picture (frames): the shape's drawing stays while they do.
var _picture_read_frame := -1000

## The layer's picture for nodes reading it (the Layer node): [texture, the sprite placing it, whether
## its colors are premultiplied], [] when it has none (yet). Without the layer's effects.
func get_picture_source() -> Array:
	if uses_shape_snapshot(): # Drawn by nodes: a drawing of them (also when it casts no shadow)
		_picture_read_frame = Engine.get_process_frames()
		if !is_instance_valid(_shape_snapshot):
			_shape_snapshot = ShapeSnapshot.new(self)
		var drawn : Array = _shape_snapshot.source()
		return [drawn[0], drawn[1], true] if !drawn.is_empty() else []
	var source := get_shadow_source()
	if source.is_empty() or source[0] == null:
		return []
	return [source[0], source[1], picture_is_premultiplied()]

## Whether get_picture_source's texture has premultiplied colors (viewport drawings do, image files don't).
func picture_is_premultiplied() -> bool:
	return true

## Whether the layer has a picture other layers' nodes can read (lights and effect layers don't).
func has_picture() -> bool:
	return !(type in [LAYER_TYPE.LIGHT, LAYER_TYPE.POST_PROCESS, LAYER_TYPE.REFERENCE, LAYER_TYPE.LIGHT_3D])

## Forgets the shape's bounds: call when the pixels changed.
func shadow_content_changed():
	_shadow_bounds = Rect2i()
	_occluders_dirty = true
	update_shadow()

func update_shadow():
	var source := get_shadow_source() # [texture, sprite drawing it, parent node for the shadow]
	_update_occluders(source)
	var read_lately := Engine.get_process_frames() - _picture_read_frame < 30 # By a Layer node (get_picture_source)
	if !cast_shadow and !receive_shadows and !read_lately and is_instance_valid(_shape_snapshot): # Not needed: no drawing of the shape either
		_shape_snapshot.queue_free()
		_shape_snapshot = null
	if !cast_shadow or shadow_mode != E_SHADOW_MODE.FAKE or source.is_empty() or source[0] == null:
		if is_instance_valid(_shadow_sprite):
			_shadow_sprite.queue_free()
		_shadow_sprite = null
		return
	var texture : Texture2D = source[0]
	var sprite : Sprite2D = source[1]
	var parent : Node = source[2]
	if !is_instance_valid(_shadow_sprite):
		_shadow_sprite = Sprite2D.new()
		_shadow_sprite.set_meta(HELPER_META, true)
		_shadow_sprite.show_behind_parent = true
		_shadow_sprite.material = ShaderMaterial.new()
		(_shadow_sprite.material as ShaderMaterial).shader = FAKE_SHADOW_SHADER
	if _shadow_sprite.get_parent() != parent:
		if _shadow_sprite.get_parent():
			_shadow_sprite.get_parent().remove_child(_shadow_sprite)
		parent.add_child(_shadow_sprite)
		parent.move_child(_shadow_sprite, 0) # Behind what the layer draws
	_shadow_sprite.texture = texture
	_shadow_sprite.centered = sprite.centered
	_shadow_sprite.offset = sprite.offset
	shape_bounds(texture)
	var texture_size := Vector2(texture.get_size())
	var top_left := sprite.offset - (texture_size * 0.5 if sprite.centered else Vector2.ZERO)
	# Laid on the ground from the base line: a point h above the base goes h * length along the
	# shadow's direction
	var sprite_transform := sprite.transform if sprite != parent else Transform2D.IDENTITY
	# The base line in the parent's space (the texture may sit anywhere in it, e.g. ShapeSnapshot)
	var base := Vector2(0.0, (sprite_transform * Vector2(0.0, top_left.y + _shadow_bounds.end.y)).y)
	# The height above the base line at each texture UV (0 at the base, 1 at the top), for the fade
	var base_v := float(_shadow_bounds.end.y) / texture_size.y
	var span_v := maxf(base_v - float(_shadow_bounds.position.y) / texture_size.y, 0.0001)
	var height_row := Vector3(0.0, -1.0 / span_v, base_v / span_v)
	var ground := _shadow_ground_transform()
	if shadow_frame == Transform2D.IDENTITY:
		_shadow_sprite.transform = Transform2D(0.0, base + shadow_offset) * ground * Transform2D(0.0, -base) * sprite_transform
	else:
		# Laid as if the picture weren't turned, then turned with it: the base line is the shape's
		# lowest point there
		var unturned := shadow_frame.affine_inverse() * sprite_transform
		var shape := Rect2(top_left + Vector2(_shadow_bounds.position), Vector2(_shadow_bounds.size))
		var lowest := -INF
		var highest := INF
		for corner in [shape.position, Vector2(shape.end.x, shape.position.y), Vector2(shape.position.x, shape.end.y), shape.end]:
			lowest = maxf(lowest, (unturned * corner).y)
			highest = minf(highest, (unturned * corner).y)
		# Unturned y at a UV: through the texture's pixels (top_left + uv * size)
		var span := maxf(lowest - highest, 0.0001)
		var at_origin := (unturned * top_left).y
		height_row = Vector3(-unturned.x.y * texture_size.x, -unturned.y.y * texture_size.y, lowest - at_origin) / span
		base = Vector2(0.0, lowest)
		_shadow_sprite.transform = shadow_frame * Transform2D(0.0, base + shadow_offset) * ground * Transform2D(0.0, -base) * unturned
	var material := _shadow_sprite.material as ShaderMaterial
	material.set_shader_parameter("shadow_color", shadow_color)
	material.set_shader_parameter("softness", shadow_softness)
	material.set_shader_parameter("fade", shadow_fade)
	material.set_shader_parameter("softness_growth", 1.0 if shadow_effect == E_SHADOW_EFFECT.THREE_D else 0.0)
	material.set_shader_parameter("height_row", height_row)

func _shadow_inspector_properties(view : Array) -> void:
	if !supports_fake_shadow():
		return
	view[0].append("Shadow")
	view[1]["cast_shadow"] = "Shadow"
	view[1]["receive_shadows"] = "Shadow"
	if cast_shadow:
		view[1]["shadow_mode,Fake (no light),From lights,3D light"] = "Shadow"
	if cast_shadow and shadow_mode == E_SHADOW_MODE.FAKE:
		view[1]["shadow_effect,2D (shape),3D (light)"] = "Shadow"
		view[1]["shadow_color"] = "Shadow"
		if shadow_effect == E_SHADOW_EFFECT.TWO_D:
			view[1]["shadow_direction:minvalue:0:maxvalue:360:step:1"] = "Shadow"
			view[1]["shadow_length:minvalue:0.0:maxvalue:3.0:step:0.01"] = "Shadow"
		else:
			view[1]["shadow_light_azimuth:minvalue:0:maxvalue:360:step:1"] = "Shadow"
			view[1]["shadow_light_elevation:minvalue:1:maxvalue:89:step:1"] = "Shadow"
			view[1]["shadow_ground_tilt:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Shadow"
		view[1]["shadow_offset"] = "Shadow"
		view[1]["shadow_softness:minvalue:0.0:maxvalue:64.0:step:0.5"] = "Shadow"
		view[1]["shadow_fade:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Shadow"

# -----------------------------------------------------------------------
#      Shadows from light layers: the opaque pixels block the lights
# -----------------------------------------------------------------------

enum E_SHADOW_MODE { FAKE, FROM_LIGHTS, FROM_3D_LIGHT } # Only append
## Fake: a silhouette laid on the ground, no light needed. From lights: blocks light layers
## (their shadows), built from the layer's opaque pixels. 3D light: a card in front of a backdrop,
## lit by 3D light layers above it (light_3d_layer).
@export var shadow_mode : E_SHADOW_MODE = E_SHADOW_MODE.FAKE:
	set(v):
		shadow_mode = v
		_occluders_dirty = true
		update_shadow()
		emit_changed()

var _occluders : Node2D
var _occluders_dirty : bool = true
## Light occluder sets (occluder_light_mask / a light's shadow_item_cull_mask): point and
## directional lights need the shape's opposite sides culled to keep the shape itself lit. Point lights
## stay on the default bit 1: in Godot 4.7 they cast nothing from occluders on other bits.
const OCCLUDERS_FOR_POINT_LIGHTS := 1
const OCCLUDERS_FOR_DIRECTIONAL_LIGHTS := 4

## Builds (or removes) the light occluders from the texture's opaque pixels.
func _update_occluders(source : Array) -> void:
	var wanted : bool = cast_shadow and shadow_mode == E_SHADOW_MODE.FROM_LIGHTS and !source.is_empty() and source[0] != null
	if !wanted:
		if is_instance_valid(_occluders):
			_occluders.queue_free()
		_occluders = null
		_follow_occluder_mirroring(false)
		return
	var texture : Texture2D = source[0]
	var sprite : Sprite2D = source[1]
	var parent : Node = source[2]
	if !is_instance_valid(_occluders):
		_occluders = Node2D.new()
		_occluders.set_meta(HELPER_META, true)
		_occluders_dirty = true
		_follow_occluder_mirroring(true)
	if _occluders.get_parent() != parent:
		if _occluders.get_parent():
			_occluders.get_parent().remove_child(_occluders)
		parent.add_child(_occluders)
	var texture_size := Vector2(texture.get_size())
	var top_left := sprite.offset - (texture_size * 0.5 if sprite.centered else Vector2.ZERO)
	var sprite_transform := sprite.transform if sprite != parent else Transform2D.IDENTITY
	_occluders.transform = sprite_transform * Transform2D(0.0, top_left)
	if !_occluders_dirty:
		return
	_occluders_dirty = false
	for child in _occluders.get_children():
		child.queue_free()
	_occluders_mirrored = _occluders.is_inside_tree() and _occluders.get_global_transform().determinant() < 0.0
	var image := texture.get_image()
	if image == null or image.is_empty():
		return
	var bitmap := BitMap.new()
	bitmap.create_from_image_alpha(image, 0.5)
	for outline in bitmap.opaque_to_polygons(Rect2i(Vector2i.ZERO, image.get_size()), 1.5):
		# Only the far side casts, so the shape itself stays lit. Which side is "far" comes out
		# opposite for point and directional lights: one set for each
		for culling in [[OccluderPolygon2D.CULL_CLOCKWISE, OCCLUDERS_FOR_POINT_LIGHTS],
				[OccluderPolygon2D.CULL_COUNTER_CLOCKWISE, OCCLUDERS_FOR_DIRECTIONAL_LIGHTS]]:
			var occluder := LightOccluder2D.new()
			var polygon := OccluderPolygon2D.new()
			polygon.polygon = outline
			polygon.cull_mode = _mirrored_cull(culling[0]) if _occluders_mirrored and culling[1] == OCCLUDERS_FOR_DIRECTIONAL_LIGHTS else culling[0]
			occluder.occluder = polygon
			occluder.occluder_light_mask = culling[1]
			_occluders.add_child(occluder)

## Whether the occluders are mirrored on the canvas (a flipped layer or group): for directional
## lights their far side is the other winding then.
var _occluders_mirrored := false

func _follow_occluder_mirroring(on : bool) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree and on != tree.process_frame.is_connected(_check_occluder_mirroring):
		if on:
			tree.process_frame.connect(_check_occluder_mirroring)
		else:
			tree.process_frame.disconnect(_check_occluder_mirroring)

## Every frame while there are occluders (a flip can come from any parent): swaps their culling
## when they become mirrored or stop being, so the shape stays lit.
func _check_occluder_mirroring() -> void:
	if !is_instance_valid(_occluders):
		_follow_occluder_mirroring(false)
		return
	if !_occluders.is_inside_tree():
		return
	var mirrored := _occluders.get_global_transform().determinant() < 0.0
	if mirrored == _occluders_mirrored:
		return
	_occluders_mirrored = mirrored
	for occluder in _occluders.get_children():
		# (Point lights see the winding on the canvas already, directional lights the occluder's own)
		if occluder is LightOccluder2D and occluder.occluder and occluder.occluder_light_mask == OCCLUDERS_FOR_DIRECTIONAL_LIGHTS:
			occluder.occluder.cull_mode = _mirrored_cull(occluder.occluder.cull_mode)

static func _mirrored_cull(mode : OccluderPolygon2D.CullMode) -> OccluderPolygon2D.CullMode:
	match mode:
		OccluderPolygon2D.CULL_CLOCKWISE: return OccluderPolygon2D.CULL_COUNTER_CLOCKWISE
		OccluderPolygon2D.CULL_COUNTER_CLOCKWISE: return OccluderPolygon2D.CULL_CLOCKWISE
	return mode

# -----------------------------------------------------------------------
#   3D shadow effect: the shadow a real light casts on the ground, with the
#   layer standing upright on it (at its depth height)
# -----------------------------------------------------------------------

enum E_SHADOW_EFFECT { TWO_D, THREE_D }
## 2D: shaped directly (direction, length). 3D: from a light's direction, the ground's tilt and
## the layer's height (depth), softer away from where it touches the ground.
@export var shadow_effect : E_SHADOW_EFFECT = E_SHADOW_EFFECT.TWO_D:
	set(v):
		shadow_effect = v
		update_shadow()
		emit_changed()
## Where the light comes from, degrees around the layer: 0 from the front (the viewer), 90 from
## the right, 180 from behind, 270 from the left.
@export var shadow_light_azimuth : float = 315.0:
	set(v):
		shadow_light_azimuth = v
		update_shadow()
## How high the light is, degrees above the ground (low light: long shadows).
@export var shadow_light_elevation : float = 40.0:
	set(v):
		shadow_light_elevation = v
		update_shadow()
## How much of the ground the picture shows: 0 seen edge-on, 1 seen from straight above.
@export var shadow_ground_tilt : float = 0.5:
	set(v):
		shadow_ground_tilt = v
		update_shadow()

## The 3D effect's direction toward the light: x right, y up, z toward the viewer.
func shadow_light() -> Vector3:
	var azimuth := deg_to_rad(shadow_light_azimuth)
	var elevation := deg_to_rad(clampf(shadow_light_elevation, 1.0, 89.0))
	return Vector3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation))

## Casts the 3D shadow, which can fall onto other upright layers (see ReceivedShadows).
func casts_3d_shadow() -> bool:
	return cast_shadow and shadow_mode == E_SHADOW_MODE.FAKE and shadow_effect == E_SHADOW_EFFECT.THREE_D

## Other layers' 3D shadows fall on this one where it stands in their way: the layer stands
## upright on its base line, like the casters (see ReceivedShadows).
@export var receive_shadows : bool = false:
	set(v):
		receive_shadows = v
		if !v:
			clear_received_shadows()
		update_shadow() # Vector layers need the drawing of their shape for it
		emit_changed()

## The shadow sprites other layers cast on this one, by caster (ReceivedShadows keeps them).
var received_shadows : Dictionary = {}

func clear_received_shadows() -> void:
	for sprite in received_shadows.values():
		if is_instance_valid(sprite):
			sprite.queue_free()
	received_shadows.clear()

## The used part of the shape's texture (its bottom is the base line), measured once per change.
func shape_bounds(texture : Texture2D) -> Rect2i:
	if _shadow_bounds.size == Vector2i.ZERO and texture:
		var image := texture.get_image()
		_shadow_bounds = image.get_used_rect() if image else Rect2i()
	return _shadow_bounds

## From the shape texture's UV (0..1) to the canvas (canvas_inverse: the canvas node's global
## transform, inverted). source: get_shadow_source().
static func shape_uv_to_canvas(source : Array, canvas_inverse : Transform2D) -> Transform2D:
	var texture : Texture2D = source[0]
	var sprite : Sprite2D = source[1]
	var size := Vector2(texture.get_size())
	var top_left := sprite.offset - (size * 0.5 if sprite.centered else Vector2.ZERO)
	return canvas_inverse * sprite.get_global_transform() * Transform2D(0.0, size, 0.0, top_left)

## Where the layer touches the ground on the canvas (a y): its base line, and lower when lifted
## (depth), as the ground under a lifted point shows below it.
func ground_line(uv_to_canvas : Transform2D, bounds : Rect2i, texture_size : Vector2) -> float:
	var base := Vector2((bounds.position.x + bounds.size.x * 0.5) / texture_size.x, bounds.end.y / texture_size.y)
	return (uv_to_canvas * base).y + get_height()

## The shadow's placement, around the base line point (x, base): 2D shapes it directly, 3D projects
## the upright layer onto the ground along the light (see the 3D settings above).
func _shadow_ground_transform() -> Transform2D:
	if shadow_effect == E_SHADOW_EFFECT.TWO_D:
		var direction := Vector2.from_angle(deg_to_rad(shadow_direction))
		return Transform2D(Vector2(1, 0), -direction * shadow_length, Vector2.ZERO)
	var light := shadow_light()
	# A point h above the ground lands h * light.xz / light.y away from below it; on the picture
	# the ground's depth is squashed by the tilt. Lifted layers (depth) cast from h + height.
	var across := light.x / light.y
	var away := shadow_ground_tilt * light.z / light.y
	var lift := get_height()
	# Picture y grows downward: height above the base is -y
	return Transform2D(Vector2(1, 0), Vector2(across, away), Vector2(-across * lift, lift - away * lift))


# -----------------------------------------------------------------------
#    Canvas gizmo: a symbol and handles over the canvas (lights), drawn and
#    dragged by LightGizmos (UI/panels/graph/light_gizmos.gd)
# -----------------------------------------------------------------------

## The layer's gizmo over the canvas, in canvas pixels ({}: none). {symbol: "bulb", "sun", "spot" or
## "light3d"; at: where the symbol is; color; handles: [{id, at, label}]; rings: [[center, radius]];
## lines: [[from, to]]}. Handles show (and drag) only while the layer is selected; the symbol
## always shows and drags the layer ("move"). [param per_pixel]: canvas pixels per screen pixel,
## for parts sized on screen.
func get_gizmo(_per_pixel : float) -> Dictionary:
	return {}

## A gizmo handle ([param id], "move" for the symbol) dragged to [param at] (canvas pixels).
func drag_gizmo(id : String, at : Vector2, _per_pixel : float) -> void:
	if id == "move":
		position = parent_to_canvas().affine_inverse() * at

## The properties gizmo drags change: one undo step puts them back.
func get_gizmo_properties() -> Array:
	return ["position"]

## From the layer's parent space (where its position is) to the canvas.
func parent_to_canvas() -> Transform2D:
	var node := main_object as CanvasItem
	if node == null or !node.is_inside_tree() or !(node.get_parent() is CanvasItem):
		return Transform2D.IDENTITY
	var canvas : Node = node.get_parent()
	while canvas != null and !(canvas is Canvas):
		canvas = canvas.get_parent()
	if canvas == null:
		return Transform2D.IDENTITY
	return (canvas as Node2D).get_global_transform().affine_inverse() * (node.get_parent() as CanvasItem).get_global_transform()

## The gimbal of a directional light: a circle (the horizon, [constant GIMBAL_RADIUS] screen pixels)
## around [param center] with a handle where the light comes from: its angle across the canvas
## ([param from_angle], radians, canvas y down), nearer the middle the higher it stands
## ([param elevation], degrees: 90 in the middle).
static func gimbal_gizmo(gizmo : Dictionary, center : Vector2, from_angle : float, elevation : float, per_pixel : float) -> void:
	var radius := GIMBAL_RADIUS * per_pixel
	var handle := center + Vector2.from_angle(from_angle) * cos(deg_to_rad(elevation)) * radius
	gizmo.rings.append([center, radius])
	gizmo.lines.append([handle, center])
	gizmo.handles.append({id = "direction", at = handle, label = "from %d°, %d° high" % [roundi(fposmod(rad_to_deg(from_angle), 360.0)), roundi(elevation)]})

## A gimbal handle dragged to [param at]: [from angle (radians), elevation (degrees)], or [] when
## it's on the middle (no direction).
static func gimbal_drag(center : Vector2, at : Vector2, per_pixel : float) -> Array:
	var offset := at - center
	var radius := GIMBAL_RADIUS * per_pixel
	var elevation := rad_to_deg(acos(clampf(offset.length() / radius, 0.0, 1.0)))
	if offset.length() < 0.001:
		return []
	return [offset.angle(), elevation]

const GIMBAL_RADIUS := 60.0

# -----------------------------------------------------------------------
#    Normal map: another layer's pixels shade this one under lights
#    (paint and image layers: see supports_normal_map)
# -----------------------------------------------------------------------

const NORMAL_MAP_KIND_DESCRIPTION := "how the normal map layer is read: Colors are surface directions (a normal map), Brightness is height (a height map: paint white for high, its slopes shade), Bevel from the shape makes a rounded bevel along the edge of its shape (this layer's own shape when no normal map layer is picked: no painting needed)"
const BEVEL_WIDTH_DESCRIPTION := "Bevel from the shape: how far in from the edge the bevel reaches, in pixels (1 to 64)"
const BEVEL_SHAPE_DESCRIPTION := "Bevel from the shape: how its corners turn: round, square (sharp corners) or diamond (cut corners)"
const HEIGHT_STRENGTH_DESCRIPTION := "with a height map: how steep its slopes look"
const NORMAL_MAP_DESCRIPTION := "another paint layer (painted with the normal map brush) or image layer (an imported normal map) whose colors are this layer's surface directions: light layers shade it. It's placed where that layer is on the canvas; usually hide it"

## The name of the paint or image layer used as this layer's normal map ("" for none). Paint it
## with the normal map brush, or import a normal map image, and usually hide it.
@export var normal_map_layer : String = "":
	set(v):
		normal_map_layer = v
		_follow_normal_map_source()
		_apply_normal_map()
		emit_changed()

## How the normal map layer is read. Only append: saved projects store the index.
enum E_NORMAL_KIND { COLORS, HEIGHT, BEVEL }
## COLORS: a normal map (painted with the normal map brush, or an imported one); HEIGHT: a height
## map, its brightness is how high the surface is (paint white for high), its slopes shade.
@export var normal_map_kind : E_NORMAL_KIND = E_NORMAL_KIND.COLORS:
	set(v):
		normal_map_kind = v
		_follow_normal_map_source()
		_apply_normal_map()
		emit_changed()
## Bevel from the shape: how far in from the edge it reaches (the source's pixels).
@export var bevel_width : float = 8.0:
	set(v):
		bevel_width = v
		_apply_normal_map()
		emit_changed()
## Bevel from the shape: how its corners turn. Only append: saved projects store the index.
enum E_BEVEL_SHAPE { ROUND, SQUARE, DIAMOND }
@export var bevel_shape : E_BEVEL_SHAPE = E_BEVEL_SHAPE.ROUND:
	set(v):
		bevel_shape = v
		_apply_normal_map()
		emit_changed()
## The bevel's normals, made when first needed.
var _bevel : BevelNormals
## How steep a height map's slopes look.
@export var height_strength : float = 8.0:
	set(v):
		height_strength = v
		_apply_normal_map()
		emit_changed()

## The Properties panel picks the normal map from a list of the other paint and image layers (0: none).
var normal_map : int:
	get:
		return _normal_map_choices().find(normal_map_layer) + 1
	set(v):
		var choices := _normal_map_choices()
		normal_map_layer = choices[v - 1] if v >= 1 and v <= choices.size() else ""

## Another layer was renamed: links to it follow.
func _layer_renamed(old_name : String, new_name : String) -> void:
	if normal_map_layer == old_name:
		normal_map_layer = new_name
	var renamed := EffectGraph.rename_layer_refs(effect_graph, old_name, new_name) # Selection Mask nodes
	if renamed != effect_graph:
		effect_graph = renamed

## Paint and image layers can have a normal map and be one.
func supports_normal_map() -> bool:
	return false

## Where the layer's texture is on the canvas: from its UV (0 to 1) to canvas pixels.
func uv_to_canvas() -> Transform2D:
	return Transform2D()

## This layer's pixels, as another layer's normal map.
func get_normal_source_texture() -> Texture2D:
	return null

func normal_source_premultiplied() -> bool:
	return false

## Puts the normal map in the layer's shader (paint and image layers).
func _apply_normal_map():
	pass

func _normal_map_choices() -> Array:
	return _pixel_layer_choices()

## The layer whose pixels give the normals: the picked one, or for a bevel without one this layer.
func _normal_map_source() -> base_layer:
	if normal_map_kind == E_NORMAL_KIND.BEVEL and normal_map_layer == "":
		return self if supports_normal_map() and get_normal_source_texture() else null
	return _pixel_layer_named(normal_map_layer)

## The names of the other layers with pixels (paint and image layers), for picking one.
func _pixel_layer_choices() -> Array:
	if parent_project == null:
		return []
	return parent_project._all_layers(parent_project.layers_container.layers) \
		.filter(func(l): return l != self and l.supports_normal_map()).map(func(l): return l.name)

## Another paint or image layer by name, once it has pixels (null: none).
func _pixel_layer_named(layer_name : String) -> base_layer:
	if layer_name == "" or parent_project == null:
		return null
	for layer in parent_project._all_layers(parent_project.layers_container.layers):
		if layer != self and layer.name == layer_name and layer.supports_normal_map():
			return layer if layer.get_normal_source_texture() else null
	return null

## Either layer may move (or a paint layer grow): the mapping is updated every frame while a
## normal map is picked.
func _follow_normal_map_source() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var following := tree.process_frame.is_connected(_apply_normal_map)
	var wanted := normal_map_layer != "" or normal_map_kind == E_NORMAL_KIND.BEVEL
	if wanted and !following:
		tree.process_frame.connect(_apply_normal_map)
	elif !wanted and following:
		tree.process_frame.disconnect(_apply_normal_map)

## Gives a shader using normal_from_layer.gdshaderinc the source layer's pixels (null: none),
## placed from this layer's UV to the source's.
func _set_normal_uniforms(material : ShaderMaterial, source : base_layer) -> void:
	material.set_shader_parameter("use_normal_map", source != null)
	if source == null:
		material.set_shader_parameter("normal_texture", null)
		return
	if normal_map_kind == E_NORMAL_KIND.BEVEL:
		if _bevel == null:
			_bevel = BevelNormals.new()
		material.set_shader_parameter("normal_texture", _bevel.texture_for(source, bevel_width, bevel_shape))
		material.set_shader_parameter("normal_premultiplied", false) # Opaque, straight normals
	else:
		material.set_shader_parameter("normal_texture", source.get_normal_source_texture())
		material.set_shader_parameter("normal_premultiplied", source.normal_source_premultiplied())
	material.set_shader_parameter("normal_from_height", normal_map_kind == E_NORMAL_KIND.HEIGHT)
	material.set_shader_parameter("height_strength", height_strength)
	var to_source := source.uv_to_canvas().affine_inverse() * uv_to_canvas()
	material.set_shader_parameter("normal_uv_x", to_source.x)
	material.set_shader_parameter("normal_uv_y", to_source.y)
	material.set_shader_parameter("normal_uv_origin", to_source.origin)

func _normal_inspector_properties(view : Array) -> void:
	var choices := _normal_map_choices()
	view[0].append("Lighting")
	if !choices.is_empty() or normal_map_layer != "":
		view[1]["normal_map," + ",".join(["(none)"] + choices.map(func(n): return n.replace(",", " ")))] = "Lighting"
	# (A bevel needs no normal map layer: from this layer's own shape)
	view[1]["normal_map_kind,Colors (normal map),Brightness (height map),Bevel from the shape"] = "Lighting"
	if normal_map_kind == E_NORMAL_KIND.HEIGHT:
		view[1]["height_strength:minvalue:0.5:maxvalue:64.0:step:0.5"] = "Lighting"
	elif normal_map_kind == E_NORMAL_KIND.BEVEL:
		view[1]["bevel_width:minvalue:1.0:maxvalue:64.0:step:1.0"] = "Lighting"
		view[1]["bevel_shape,Round,Square,Diamond"] = "Lighting"

# -----------------------------------------------------------------------
#        Effects: a node graph on the layer's picture (Phase 9)
# -----------------------------------------------------------------------

## Sent when the effect graph changes (the node editor follows it).
signal effect_graph_changed

## The layer's effects as a node graph (see EffectGraph; {} for none). They change the layer as
## drawn (with its children), not its pixels. Set the whole graph to change it (that's how undo
## does it). Its exposed inputs (EffectGraph.inputs, like a Blender node group's) are also layer
## settings, by name: the Properties panel shows them, layer.set changes them.
@export var effect_graph : Dictionary = {}:
	set(v):
		var was_active := _effects != null and _effects.active()
		effect_graph = _template_graph(EffectGraph.upgrade(v)) # (Graphs saved before exposed inputs)
		if _effects == null and !EffectGraph.is_empty(effect_graph):
			_effects = LayerEffects.new(self)
		if _effects:
			_effects.update()
			if _effects.active() != was_active:
				_effects_placement_changed()
		effect_graph_changed.emit()
		emit_changed()
var _effects : LayerEffects

## The setting a name means (a text layer's "color" is its text_color): commands accept old names.
func setting_alias(property : String) -> String:
	return property

# -----------------------------------------------------------------------
#   Templates ("nodes behind every layer"): a layer kind is a node set up in its graph
# -----------------------------------------------------------------------
# A template layer (text, gradient) holds little of its own: its graph starts as Layer Input ->
# its node -> Layer Output, the node's settings exposed as the layer's settings (the Properties
# panel groups them under template_group()). While the graph is only that and nothing comes in
# (no children, no received shadows), the layer draws the node itself, without an effect group
# (a group costs a buffer and a copy every frame).

## The node type behind the layer ("" for kinds that aren't templates yet).
func template_type() -> String:
	return ""

## Its settings exposed as the layer's: [[node setting, layer setting name]].
func template_settings() -> Array:
	return []

## The Properties panel group they show in (where the layer had them).
func template_group() -> String:
	return ""

## Values the layer had by default before it was a template (projects saved then leave them out).
func template_old_defaults() -> Dictionary:
	return {}

## The node's own settings in the template (e.g. drawn under the layer's children).
func template_node_values() -> Dictionary:
	return {}

## Template settings that came before the graph (loading a project from before): {name: value}.
var _old_template_values := {}

func _template_setting(layer_setting : String) -> String:
	for pair in template_settings():
		if pair[1] == layer_setting:
			return pair[0]
	return ""

## [param graph] with the template put in, once (marked "template"). Values: the ones that came
## before it, else the current ones (an old project's undo steps set its old graphs again), else
## the old defaults.
func _template_graph(graph : Dictionary) -> Dictionary:
	if template_type() == "" or graph.has("template"):
		return graph
	var values := template_old_defaults()
	for pair in template_settings():
		var current := EffectGraph.exposed(effect_graph, pair[1])
		if !current.is_empty():
			values[pair[1]] = current.value
	values.merge(_old_template_values, true)
	_old_template_values = {}
	for name_set in values.keys(): # Made valid for their kind
		values[name_set] = _effect_value(EffectGraph.input_def(template_type(), _template_setting(name_set)), values[name_set])
	return EffectGraph.apply_template(graph, template_type(), template_settings(), template_group(), values, template_node_values())

## Puts the template in when the graph hasn't got it (a new layer, or a project from before that
## saved no graph).
func ensure_template() -> void:
	if template_type() != "" and !effect_graph.has("template"):
		effect_graph = _template_graph(effect_graph)

## Whether the layer has its kind's node (a paint layer its Paint node...). Layers are what their
## nodes make them: without it (removed in the Node Editor) the layer is a plain one, drawing nothing
## of its own (its children, received shadows), and tools for that kind leave it alone; adding the
## node back makes it that kind again. True for kinds that aren't templates.
func has_template_node() -> bool:
	return template_type() == "" or EffectGraph.find_type(effect_graph, template_type()) >= 0

## A template setting's value: the exposed input's (as _get gives it), else what came before the
## graph, else the old default.
func template_value(layer_setting : String):
	var input := EffectGraph.exposed(effect_graph, layer_setting)
	if !input.is_empty():
		return _get(StringName(layer_setting))
	var def := EffectGraph.input_def(template_type(), _template_setting(layer_setting))
	var value = _old_template_values.get(layer_setting, template_old_defaults().get(layer_setting, EffectGraph.default_value(def) if !def.is_empty() else null))
	return _effect_output(def, _effect_value(def, value)) if !def.is_empty() else value

## Sets a template setting (kept for later while the graph hasn't come yet).
func set_template_value(layer_setting : String, value) -> void:
	_set(StringName(layer_setting), value)

# -----------------------------------------------------------------------
#   Drawing nodes (Text, Gradient, Image, Paint): a layer is what its nodes make it
# -----------------------------------------------------------------------
# Each drawing node in the graph gets a part (LayerDrawing) that keeps and draws its picture, on
# any layer. The nodes in a chain from the Layer Input, each fed only by the one before (its color
# and alpha), each drawing under what comes in, are drawn by the layer itself (own_drawn_nodes):
# their canvas items in the layer's node, under its children and received shadows, inside the
# effect group if there is one (lights, normal maps and a paint layer's live stroke shade them
# there; the group's own drawing is unlit). Those nodes then pass their input on in the shader.
# Other drawing nodes are drawn by the shader, their items marking only their area.

## The layer's node for layers drawn by their nodes: holds their canvas items and runs the layer's
## frame (_follow_template).
class LayerNode extends Node2D:
	var layer_ref : WeakRef
	func get_rect() -> Rect2: # (base_layer.size reads it)
		var owner_layer = layer_ref.get_ref() if layer_ref else null
		return owner_layer.drawings_bounds() if owner_layer else Rect2()
	func _process(_delta : float) -> void:
		var owner_layer = layer_ref.get_ref() if layer_ref else null
		if owner_layer:
			owner_layer._follow_template()
			if owner_layer.layer_pixels:
				owner_layer.layer_pixels.process()

## The drawing nodes' parts: {node id: LayerDrawing}.
var drawings := {}

## Whether a drawing node of [param node_type] can draw on this layer (layers with a picture; Paint
## and Brush Strokes on layers whose node is a LayerNode, which runs their frame; Saved Selection only
## on selection layers, which keep its boundary and picture).
func can_draw(node_type : String) -> bool:
	if node_type == "selection":
		return type == LAYER_TYPE.MASK
	return has_picture() and (!(node_type in ["paint", "strokes"]) or get_canvas_node() is LayerNode)

## The part of drawing node [param id] (made as needed), or null.
func drawing(id : int) -> LayerDrawing:
	if drawings.has(id):
		return drawings[id]
	var node : Dictionary = EffectGraph.nodes(effect_graph).get(id, {})
	if node.is_empty() or !(node.type in EffectGraph.DRAWING_NODES) or !can_draw(node.type):
		return null
	var made := LayerDrawing.make(node.type, self, id)
	if made:
		drawings[id] = made
	return made

## The first drawing node of [param node_type]'s part, or null.
func first_drawing(node_type : String) -> LayerDrawing:
	var found := EffectGraph.find_type(effect_graph, node_type)
	return drawing(found) if found >= 0 else null

## The material a drawing takes while drawn by the layer (an image layer's normal map), or null.
func drawing_material(_part : LayerDrawing) -> Material:
	return null

## Where the drawings' pictures are, together (layer space).
func drawings_bounds() -> Rect2:
	var bounds := Rect2()
	var first := true
	for id in drawings:
		var rect : Rect2 = drawings[id].local_bounds()
		if rect.has_area():
			bounds = rect if first else bounds.merge(rect)
			first = false
	return bounds

## The drawing nodes the layer draws itself, from the Layer Input on (see above).
func own_drawn_nodes() -> Array:
	_update_template_state()
	return _template_state[1]

## Whether the layer draws drawing node [param id] itself.
func draws_node(id : int) -> bool:
	return own_drawn_nodes().has(id)

## The template node, when the graph is only Layer Input -> drawing nodes drawn by the layer ->
## Layer Output and nothing comes into it (no children, no received shadows): the layer shows them
## without an effect group. Else -1.
func simple_template_node() -> int:
	_update_template_state()
	return _template_state[0]

## Whether the layer shows its graph without an effect group (see simple_template_node).
func draws_graph_itself() -> bool:
	return simple_template_node() >= 0

## [the first node when simple (else -1), the nodes drawn by the layer], worked out again when the
## graph, the children or receive_shadows change (they're asked every frame).
var _template_state := [-1, []]
var _template_state_of := []

func _update_template_state() -> void:
	var key := [effect_graph, children.size(), receive_shadows]
	if !_template_state_of.is_empty() and is_same(key[0], _template_state_of[0]) and key[1] == _template_state_of[1] and key[2] == _template_state_of[2]:
		return
	_template_state_of = key
	_template_state = [-1, []]
	var nodes := EffectGraph.nodes(effect_graph)
	var input := EffectGraph.find_type(effect_graph, "input")
	if input < 0:
		return
	var chain : Array = []
	var at := input
	while true:
		var color_to : Array = EffectGraph.links(effect_graph).filter(func(l): return l[0] == at and l[1] == "color")
		var alpha_to : Array = EffectGraph.links(effect_graph).filter(func(l): return l[0] == at and l[1] == "alpha")
		if color_to.size() != 1 or alpha_to.size() != 1 or color_to[0][2] != alpha_to[0][2] or color_to[0][3] != "color" or alpha_to[0][3] != "alpha":
			break
		var next : int = color_to[0][2]
		var node : Dictionary = nodes.get(next, {})
		if !(node.get("type", "") in EffectGraph.DRAWING_NODES) or !can_draw(node.type) or node.get("muted", false) \
				or int(EffectGraph.value_of(effect_graph, next, "draw")) != 1 or chain.has(next):
			break
		chain.append(next)
		at = next
	_template_state[1] = chain
	if chain.is_empty() or !children.is_empty() or receive_shadows:
		return
	var others := nodes.keys().filter(func(n): return !(nodes[n].type in ["input", "output"]) and !chain.has(n))
	var output := EffectGraph.find_type(effect_graph, "output")
	if !others.is_empty() or output < 0:
		return
	var out_color := EffectGraph.link_into(effect_graph, output, "color")
	var out_alpha := EffectGraph.link_into(effect_graph, output, "alpha")
	if out_color.size() == 4 and out_alpha.size() == 4 and out_color[0] == at and out_color[1] == "color" and out_alpha[0] == at and out_alpha[1] == "alpha":
		_template_state[0] = chain[0]

var _was_direct := false
var _direct_known := false # (The first frame: placed as it should be already)
var _placed_order := []

## Every frame, from the layer's node: keeps a part for each drawing node (dropping those of removed
## nodes), updates them (drawn by the layer or marking their area), keeps their items in the layer's
## node in order (the last of the chain at the bottom), and switches between the layer showing its
## graph without and with the effect group when children or received shadows come or go (graph
## changes place the layer themselves).
func _follow_template() -> void:
	var chain := own_drawn_nodes()
	var nodes := EffectGraph.nodes(effect_graph)
	for id in drawings.keys():
		if !nodes.has(id) or nodes[id].type != _drawing_type(drawings[id]):
			drawings[id].release()
			drawings.erase(id)
	var order : Array = chain.duplicate()
	order.reverse()
	for id in nodes:
		if nodes[id].type in EffectGraph.DRAWING_NODES and !chain.has(id) and can_draw(nodes[id].type):
			order.append(id)
	for id in order:
		var part := drawing(id)
		if part:
			part.update(effect_graph, chain.has(id))
	_place_drawings(order)
	var direct := simple_template_node() >= 0
	if direct != _was_direct and _direct_known:
		_effects_placement_changed() # The canvas places the layer again: with or without the group
	_was_direct = direct
	_direct_known = true

static func _drawing_type(part : LayerDrawing) -> String:
	if part is GradientDrawing: return "gradient"
	if part is TextDrawing: return "text"
	if part is ImageDrawing: return "image"
	if part is PaintDrawing: return "paint"
	if part is StrokesDrawing: return "strokes"
	if part is SelectionDrawing: return "selection"
	return ""

## Puts the drawings' items first in the layer's node, in [param order] (under the children).
func _place_drawings(order : Array) -> void:
	var node := get_canvas_node()
	if node == null:
		return
	var items : Array = []
	var moved := _placed_order != order
	for id in order:
		var item : CanvasItem = drawings[id].canvas_item() if drawings.has(id) else null
		if item == null:
			continue
		items.append(item)
		if item.get_parent() != node:
			if item.get_parent():
				item.get_parent().remove_child(item)
			node.add_child(item)
			moved = true
	if moved:
		for index in items.size():
			node.move_child(items[index], index)
	_placed_order = order

## The picture of the layer's drawings (shadows, Layer nodes). While the layer draws one drawing
## itself, that one's picture; while it draws several (paint with text over it...) or one without a
## picture of its own (a gradient, strokes), a drawing of its node (ShapeSnapshot, [] until drawn).
## Else (drawn by the shader) the one drawing with a picture, or [].
func drawings_picture() -> Array:
	var chain := own_drawn_nodes()
	if chain.size() == 1 and drawings.has(chain[0]):
		var own : Array = drawings[chain[0]].picture_source()
		if !own.is_empty():
			return own
	if !chain.is_empty():
		if !is_instance_valid(_shape_snapshot):
			_shape_snapshot = ShapeSnapshot.new(self)
		return _shape_snapshot.source()
	var found : Array = []
	for id in drawings:
		var source : Array = drawings[id].picture_source()
		if !source.is_empty():
			if !found.is_empty():
				return [] # Several, none drawn by the layer
			found = source
	return found

# -----------------------------------------------------------------------
#   Pixels: what a Paint node brings (LayerPixels), on any layer
# -----------------------------------------------------------------------
# A layer with a Paint node in its graph has pixels: tools paint, fill and erase them, whatever kind
# the layer started as. They're made when first needed and kept with the layer, also while the node
# is removed (undo brings it back with them). Undo steps call the layer (write_region), which the
# project's history can save.

## The pixels' file (premultiplied PNG) in the project's folder, written when the project is saved.
@export var pixels_file : String
## Where the pixels are in the layer's own space. Empty: the canvas (0, 0, canvas size), following
## its size. Painting past the edge (e.g. of a moved or rotated layer) grows it, and from then on
## it only grows (with the canvas too).
@export var pixel_rect : Rect2i

## Emitted when a finished stroke has been merged into the pixels (and its undo step added).
signal stroke_merged
## Emitted when the pixels changed (painting, fills, undo, loading, growing), once drawn.
signal pixels_changed

## The pixels, once made (see get_layer_pixels), else null.
var layer_pixels : LayerPixels

## Whether tools can paint this layer's pixels: it has a Paint node.
func has_pixels() -> bool:
	return EffectGraph.find_type(effect_graph, "paint") >= 0 and can_draw("paint")

## The layer's pixels (made, and loaded from pixels_file, the first time), or null where a Paint node
## can't draw.
func get_layer_pixels() -> LayerPixels:
	if layer_pixels == null and can_draw("paint"):
		layer_pixels = LayerPixels.new(self, get_canvas_node())
		layer_pixels.attach()
	return layer_pixels

## The pixels' area in the layer's own space.
func get_pixel_area() -> Rect2i:
	if pixel_rect.has_area():
		return pixel_rect
	return Rect2i(Vector2i.ZERO, Vector2i(parent_project.canvas_size)) if parent_project else Rect2i()

## From canvas pixels to the layer's own pixels.
func canvas_to_local(canvas_position : Vector2) -> Vector2:
	var found := get_layer_pixels()
	return found.canvas_to_local(canvas_position) if found else canvas_position

## The current pixels (premultiplied), read back from the GPU (not every frame), or null.
func get_image() -> Image:
	var found := get_layer_pixels()
	return found.get_image() if found else null

## Writes the pixels next to the project file when they changed (the project calls it when saving).
func save_pixels(background := false) -> void:
	if layer_pixels:
		layer_pixels.save(background)

## The pixels and their place, for a copy of this layer.
func _copy_pixels_to(copy : base_layer) -> void:
	if layer_pixels == null:
		return
	copy.pixel_rect = pixel_rect
	var into := copy.get_layer_pixels()
	if into:
		into.start_with(get_image())

# Painting (see LayerPixels for what each does). Nothing happens without pixels.

func begin_stroke(erase : bool, stroke_opacity : float, hardness : float, tip : Texture2D = null, pixel_hard : bool = false,
		clone_source : Texture2D = null, clone_offset := Vector2.ZERO, options := {}):
	var found := get_layer_pixels()
	if found:
		found.begin_stroke(erase, stroke_opacity, hardness, tip, pixel_hard, clone_source, clone_offset, options)

func add_dab(at : Vector2, dab_size : float, color : Color, angle := 0.0):
	if layer_pixels:
		layer_pixels.add_dab(at, dab_size, color, angle)

func end_stroke():
	if layer_pixels:
		await layer_pixels.end_stroke()

func restart_stroke():
	if layer_pixels:
		layer_pixels.restart_stroke()

func cancel_stroke():
	if layer_pixels:
		layer_pixels.cancel_stroke()

func set_stroke_mask(mask : Image, at : Vector2i, token : int) -> void:
	if layer_pixels:
		layer_pixels.set_stroke_mask(mask, at, token)

func stroke_token() -> int:
	return layer_pixels.stroke_token() if layer_pixels else 0

func set_stroke_pigment(on : bool) -> void:
	if layer_pixels:
		layer_pixels.set_stroke_pigment(on)

func apply_fill(mask : Image, at : Vector2i, color : Color, grow : int, animation_center := Vector2.INF, gradient := {}):
	var found := get_layer_pixels()
	if found:
		await found.apply_fill(mask, at, color, grow, animation_center, gradient)

## Reads only rect of the pixels (premultiplied), with the next frame.
func read_region(rect : Rect2i) -> Image:
	var found := get_layer_pixels()
	return await found.read_region(rect) if found else null

## Puts back pixels saved by undo/redo (at: in the layer's own space).
func write_region(image : Image, at : Vector2i):
	var found := get_layer_pixels()
	if found:
		await found.write_region(image, at)

## See LayerPixels.apply_masks.
func apply_masks(entries : Array, action_name : String) -> void:
	var found := get_layer_pixels()
	if found:
		await found.apply_masks(entries, action_name)

## Erases the selected pixels (undoable). False without a selection or pixels.
func clear_selected() -> bool:
	var found := get_layer_pixels()
	return await found.clear_selected() if found else false

## Fills the selection with a color (undoable). False without a selection or pixels.
func fill_selected(color : Color) -> bool:
	var found := get_layer_pixels()
	return await found.fill_selected(color) if found else false

## Shrinks the pixels to what's painted (never smaller than the canvas). The new area.
func trim_to_content() -> Rect2i:
	var found := get_layer_pixels()
	return await found.trim_to_content() if found else get_pixel_area()

## Where the pixels are now (their viewport's area), in the layer's own space.
func pinned_pixel_area() -> Rect2i:
	if pixel_rect.has_area():
		return pixel_rect
	var found := get_layer_pixels()
	return Rect2i(Vector2i.ZERO, found.pixels.size) if found else Rect2i()

## Pixels following the canvas stay where they are from now on (before the canvas shrinks or
## everything on it moves: nothing is cut off). Undo: follow_canvas_if.
func pin_pixels() -> void:
	if !pixel_rect.has_area():
		pixel_rect = pinned_pixel_area()

## The pixels follow the canvas again, if they're still where pin_pixels left them (not grown since).
func follow_canvas_if(area : Rect2i) -> void:
	if pixel_rect == area:
		pixel_rect = Rect2i()

## Moves (or copies) the selected pixels by [param offset] canvas pixels, the selection with them
## (see LayerPixels.move_selected). False without a selection or pixels.
func move_selected(offset : Vector2, copy : bool, leave := Color(0, 0, 0, 0)) -> bool:
	var found := get_layer_pixels()
	return await found.move_selected(offset, copy, leave) if found else false

## The pixels once nothing is drawing into them (loaded first if needed), or null without pixels.
func read_pixels_when_ready() -> Image:
	var found := get_layer_pixels()
	return await found.read_when_ready() if found else null

## Replaces all the pixels (see LayerPixels.replace_all): Image > Scale Image, saved with the undo
## history.
func replace_pixels(image : Image, area : Rect2i) -> void:
	var found := get_layer_pixels()
	if found and image:
		found.replace_all(image, area)

## Puts back every pixel saved before a canvas size change, once the frame's other changes are done.
## (Canvas size changes pin the pixels now; kept for undo histories saved before that.)
func restore_all_pixels_later(image : Image):
	var found := get_layer_pixels()
	if found:
		found.restore_all_pixels_later(image)

# -----------------------------------------------------------------------
#   Strokes: what a Brush Strokes node brings (vector strokes), on any layer
# -----------------------------------------------------------------------
# A layer with a Brush Strokes node keeps vector strokes (lines, fills, gradients: Stroke), which
# the Brush paints and the Stroke Edit tool edits, whatever kind the layer started as. They draw in
# a CanvasGroup (erasing strokes erase only them), made when first needed and kept with the layer,
# also while the node is removed; inside the layer's effect group (itself a CanvasGroup, which
# keeps erasing inside the layer) they draw in a plain node instead: a CanvasGroup inside another
# draws a box. Undo sets the whole list (the setter syncs the nodes).

## The layer's vector strokes, bottom to top.
@export var strokes : Array[Stroke]:
	set(value):
		# Strokes no longer in the list leave the group, the others are put back in order
		# (_draw_strokes makes the nodes of new ones)
		var group := strokes_container()
		if group:
			for stroke in strokes:
				if stroke.stroke_node and stroke.stroke_node.get_parent() == group and !value.has(stroke):
					group.remove_child(stroke.stroke_node)
		strokes = value
		if group:
			var index := 0
			for stroke in strokes:
				if stroke.stroke_node:
					if stroke.stroke_node.get_parent() == null:
						group.add_child(stroke.stroke_node)
					if stroke.stroke_node.get_parent() == group:
						group.move_child(stroke.stroke_node, index)
						index += 1
			group.queue_redraw()

## The strokes' group, once made (see get_strokes_group), else null.
var strokes_group : CanvasGroup
## Where the strokes draw inside the layer's effect group (see above).
var _strokes_plain : Node2D
var _strokes_in_plain := false

## What holds the strokes' nodes now: the group, or the plain node inside an effect group.
func strokes_container() -> CanvasItem:
	return _strokes_plain if _strokes_in_plain else strokes_group

## Moves the strokes' nodes into the plain node ([param on]) or back into the group, in order; the
## new holder takes the old one's place in the layer's node.
func _use_plain_strokes(on : bool) -> void:
	if on == _strokes_in_plain or strokes_group == null:
		return
	if _strokes_plain == null:
		_strokes_plain = Node2D.new()
		_strokes_plain.draw.connect(_draw_strokes)
	var from := strokes_container()
	_strokes_in_plain = on
	var to := strokes_container()
	for child in from.get_children():
		from.remove_child(child)
		to.add_child(child)
	var parent_node := from.get_parent()
	if parent_node:
		var index := from.get_index()
		parent_node.remove_child(from)
		parent_node.add_child(to)
		parent_node.move_child(to, index)

## Whether the Brush paints vector strokes on this layer: it has a Brush Strokes node.
func has_strokes() -> bool:
	return EffectGraph.find_type(effect_graph, "strokes") >= 0 and can_draw("strokes")

## The group the strokes draw in (made the first time), or null where the node can't draw.
func get_strokes_group() -> CanvasGroup:
	if strokes_group == null and can_draw("strokes"):
		strokes_group = CanvasGroup.new()
		strokes_group.draw.connect(_draw_strokes)
		strokes_group.process_thread_group = Node.PROCESS_THREAD_GROUP_SUB_THREAD
		strokes_group.process_thread_messages = Node.FLAG_PROCESS_THREAD_MESSAGES_ALL
		strokes = strokes # (Puts the nodes of strokes made before in it)
		strokes_group.queue_redraw()
	return strokes_group

## The strokes changed (one added, its points...): their nodes follow with the next frame.
func refresh_strokes() -> void:
	var holder := strokes_container()
	if holder:
		holder.queue_redraw() # (Its draw makes the nodes, see _draw_strokes)

## Makes the nodes of new strokes and redraws the changed ones (the group's draw).
func _draw_strokes() -> void:
	var group := strokes_container()
	for stroke in strokes:
		if stroke.stroke_node and !stroke.stroke_node.get_parent():
			group.add_child(stroke.stroke_node) # Back from the canvas stripping it
		if !stroke.need_redraw:
			continue
		if !stroke.stroke_node:
			stroke.stroke_node = stroke._create_stroke_node()
			group.add_child(stroke.stroke_node)
		stroke.update_line2D()
		stroke.need_redraw = false

## The area the strokes cover in the layer's own space (gradient strokes cover the canvas).
func strokes_bounds() -> Rect2:
	var bounds := Rect2()
	var has_bounds := false
	for stroke in strokes:
		if stroke.type == Stroke.TYPE.GRADIANT:
			if parent_project:
				return Rect2(Vector2.ZERO, parent_project.canvas_size)
			continue
		if stroke.mode == Stroke.MODE.ERASE:
			continue
		if stroke.type == Stroke.TYPE.FILL:
			if stroke.points.is_empty():
				continue
			var fill_rect := Rect2(stroke.points[0], stroke.fill_size).grow(stroke.fill_grow)
			bounds = fill_rect if !has_bounds else bounds.merge(fill_rect)
			has_bounds = true
			continue
		var half := stroke.size * 0.5
		for point in stroke.points:
			var point_rect := Rect2(point - Vector2(half, half), Vector2(stroke.size, stroke.size))
			bounds = point_rect if !has_bounds else bounds.merge(point_rect)
			has_bounds = true
	return bounds

## Nodes aren't freed with the resource: the strokes' group goes with the layer.
func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		for holder in [strokes_group, _strokes_plain]:
			if is_instance_valid(holder):
				holder.queue_free()

# -----------------------------------------------------------------------
#   Node settings by type: what tools edit (the Gradient tool: any layer with a Gradient node)
# -----------------------------------------------------------------------

## A setting of the layer's first node of [param node_type] (its exposed input's value when one
## feeds it, as on a gradient layer), as the layer shows it (color ramps as Gradient). null without
## such a node.
func node_setting(node_type : String, setting : String):
	var id := EffectGraph.find_type(effect_graph, node_type)
	if id < 0:
		return null
	var spec := EffectGraph.input_def(node_type, setting)
	return _effect_output(spec, _effect_value(spec, EffectGraph.value_of(effect_graph, id, setting)))

## Sets that setting (on the exposed input feeding it, if one does). Undo steps call this: plain
## values, so they're saved with the project.
func set_node_setting(node_type : String, setting : String, value) -> void:
	var id := EffectGraph.find_type(effect_graph, node_type)
	if id < 0:
		return
	var valid = _effect_value(EffectGraph.input_def(node_type, setting), value)
	var exposed_input := EffectGraph.exposed_into(effect_graph, id, setting)
	if !exposed_input.is_empty():
		effect_graph = EffectGraph.set_input_value(effect_graph, exposed_input.name, valid)
	else:
		effect_graph = EffectGraph.set_value(effect_graph, id, setting, valid)

## A point in the layer's own space on the canvas (canvas pixels), following its position,
## rotation and scale.
func point_to_canvas(point : Vector2) -> Vector2:
	var node := get_canvas_node() as CanvasItem
	return node.get_global_transform_with_canvas() * point if node and node.is_inside_tree() else point

func point_from_canvas(canvas_point : Vector2) -> Vector2:
	var node := get_canvas_node() as CanvasItem
	return node.get_global_transform_with_canvas().affine_inverse() * canvas_point if node and node.is_inside_tree() else canvas_point

## Whether effects can go on this layer (not on lights, which draw no picture of their own).
func supports_effects() -> bool:
	return true

## Whether the layer draws through its effects (an effect group).
func has_active_effects() -> bool:
	return _effects != null and _effects.active()

## While nested in a layer with effects (see IsolatedEffects): its own render, or null.
var isolated_effects : IsolatedEffects

## What the canvas places for this layer: its node, or the effect group holding it.
func get_render_node() -> Node:
	var node := get_canvas_node()
	if _effects and _effects.active():
		return _effects.wrap(node)
	if _effects:
		_effects.unwrap(node)
	return node

## The layer went from no effects to effects (or back): the canvas places it again.
func _effects_placement_changed() -> void:
	if !parent_project or ProjectsManager.current_project != parent_project:
		return
	var canvas = mt_globals.main_window.get_node_or_null("AppRender/Canvas") if mt_globals.main_window else null
	if canvas:
		canvas.rerender.call_deferred()

## Adds an effect at the end of the chain (one undo step) and returns its node's name. Its
## settings get exposed (Blender's quick way: they show in the Properties panel right away), the
## main one named like the node ("blur"), the others <node>_<setting>. value: its main setting
## (null: the type's default), already checked.
func add_effect(type : String, value = null) -> String:
	var added := EffectGraph.add_to_chain(effect_graph, type)
	var graph : Dictionary = added[0]
	if value != null:
		graph = EffectGraph.set_value(graph, added[1], EffectGraph.TYPES[type].main, _effect_value(EffectGraph.input_def(type, EffectGraph.TYPES[type].main), value))
	graph = EffectGraph.expose_settings(graph, added[1], effect_names_taken())
	set_effect_graph_with_undo(graph, "Add " + EffectGraph.TYPES[type].label)
	return EffectGraph.names(graph)[added[1]]

## Removes the node with this name (one undo step), the chain closing up. False if there's none.
func remove_effect(node_name : String) -> bool:
	var id := EffectGraph.id_named(effect_graph, node_name)
	if id < 0 or EffectGraph.nodes(effect_graph)[id].type in ["input", "output"]:
		return false
	set_effect_graph_with_undo(EffectGraph.remove_node(effect_graph, id), "Remove " + node_name.capitalize())
	return true

## Sets the graph as one undo step. merge: joins the previous step of the same name (dragging).
func set_effect_graph_with_undo(graph : Dictionary, action_name : String, merge := false) -> void:
	if !parent_project:
		effect_graph = graph
		return
	var history : ProjectHistory = parent_project.history
	history.create_action(action_name, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	history.add_do_property(self, "effect_graph", graph)
	history.add_undo_property(self, "effect_graph", effect_graph.duplicate(true))
	history.commit_action()

## Names an exposed input can't take: the layer's own properties (they'd hide it).
func effect_names_taken() -> Array:
	return get_property_list().map(func(p): return p.name)

func _get(property : StringName):
	if property == &"add_effect_function":
		return _open_add_effect_menu if supports_effects() else null
	property = StringName(setting_alias(property))
	var input := EffectGraph.exposed(effect_graph, property)
	if input.is_empty():
		return null
	return _effect_output(input, _effect_value(input, input.value))

func _set(property : StringName, value) -> bool:
	if property == &"effects": # Projects from before the graph: an effect list
		effect_graph = EffectGraph.from_list(value if value is Array else [])
		return true
	property = StringName(setting_alias(property))
	if template_type() != "" and !effect_graph.has("template") and _template_setting(property) != "":
		_old_template_values[String(property)] = value # (Loading a project from before: the graph comes later)
		return true
	var input := EffectGraph.exposed(effect_graph, property)
	if input.is_empty():
		return false
	effect_graph = EffectGraph.set_input_value(effect_graph, property, _effect_value(input, value))
	return true

## A value for an exposed input (or a node setting) of this kind, made valid.
static func _effect_value(input : Dictionary, value):
	match input.type:
		EffectGraph.GRADIENT:
			if value is Gradient:
				return GradientText.to_text(value)
			return str(value) if GradientText.from_text(str(value))[0] != null else str(input.get("value", "0:#000000 1:#ffffff"))
		EffectGraph.VEC2: return Vector2(value) if (value is Vector2 or value is Vector2i) else input.get("value", Vector2.ZERO)
		EffectGraph.CURVES: return LayerCurves.normalize(value)
		EffectGraph.ENUM: return clampi(int(value), 0, input.get("options", [""]).size() - 1)
		EffectGraph.FLOAT: return clampf(float(value), input.get("min", -INF), input.get("max", INF))
		EffectGraph.LAYER_REF: return str(value)
		EffectGraph.STRING: return str(value)
	return value if value is Color else Color(0.5, 0.5, 0.5)

static var _ramps := {} # Ramp text -> Gradient (settings are read often: one object per ramp)

## A setting as the layer shows it: color ramps as Gradient objects (they're text in the graph).
static func _effect_output(input : Dictionary, value):
	if input.get("type", "") == EffectGraph.GRADIENT:
		if !_ramps.has(value):
			if _ramps.size() > 256:
				_ramps.clear()
			_ramps[value] = GradientText.from_text(str(value))[0]
		return _ramps[value]
	return value

## The "Add effect" button: a menu of the effects at the pointer.
func _open_add_effect_menu() -> void:
	var menu := PopupMenu.new()
	var types := EffectGraph.chain_types()
	for type in types:
		menu.add_item(EffectGraph.TYPES[type].label)
	menu.id_pressed.connect(func(id): add_effect(types[id]))
	menu.popup_hide.connect(menu.queue_free)
	mt_globals.main_window.add_child(menu)
	menu.popup(Rect2i(Vector2i(mt_globals.main_window.get_global_mouse_position()), Vector2i.ZERO))

## The exposed inputs (only they: the nodes' own values are edited in the Node Editor, as in
## Blender's modifier panel), then "Add effect". The group starts with "Effect" (the Properties
## panel shows it last).
func _effects_inspector_properties(view : Array) -> void:
	if !supports_effects():
		return
	for input in EffectGraph.inputs(effect_graph): # Their groups (a template's), then "Effects"
		var group : String = input.get("group", "Effects")
		if group != "Effects" and !view[0].has(group):
			view[0].append(group)
	view[0].append("Effects")
	for input in EffectGraph.inputs(effect_graph):
		var group : String = input.get("group", "Effects")
		match input.type:
			EffectGraph.FLOAT:
				view[1]["%s:minvalue:%s:maxvalue:%s:step:%s" % [input.name, input.get("min", -100.0), input.get("max", 100.0), input.get("step", 0.01)]] = group
			EffectGraph.ENUM: # A row of buttons for a few options, a list for many (blend modes)
				view[1][input.name + (":dropdown," if input.get("options", []).size() > 3 else ",") + ",".join(input.get("options", []))] = group
			EffectGraph.STRING when input.get("choices", "") != "":
				view[1][input.name + ":choices"] = group
			_:
				view[1][input.name] = group
	view[1]["add_effect_function"] = "Effects"

## A text setting's list (an exposed input's "choices": "fonts", the installed fonts; "images", the
## image files in the project's folder).
func get_property_choices(property : String) -> Array:
	return choices_of(EffectGraph.exposed(effect_graph, property).get("choices", ""), parent_project)

## The first entry of such a list, emptying the field.
func get_empty_choice_label(property : String) -> String:
	return empty_choice_label(EffectGraph.exposed(effect_graph, property).get("choices", ""))

static func choices_of(kind : String, project : Project) -> Array:
	match kind:
		"fonts": return TextSource.system_fonts()
		"images": return image_layer.project_images(project)
	return []

static func empty_choice_label(kind : String) -> String:
	return "(App font)" if kind == "fonts" else "(None)"

## Descriptions of the exposed inputs, for get_property_descriptions().
func _effect_descriptions() -> Dictionary:
	var result := {}
	var source := EffectGraph.find_type(effect_graph, "input")
	var all := EffectGraph.names(effect_graph)
	for input in EffectGraph.inputs(effect_graph):
		var targets : Array = EffectGraph.links(effect_graph).filter(func(l): return l[0] == source and l[1] == input.name) \
			.map(func(l): return "%s.%s" % [all.get(l[2], "?"), l[3]])
		result[input.name] = "%s (effect input%s)" % [input.get("desc", input.name), (" into " + ", ".join(targets)) if !targets.is_empty() else ", not linked"]
	return result
