class_name BevelNormals
extends RefCounted

## A normal map made from a layer's shape: a rounded bevel along its edge, for layers whose normal
## map is "Bevel from the shape". Two passes into viewports the size of the source's pixels: the
## distance to the edge (bevel_distance.gdshader), then normals from its slopes
## (bevel_normals.gdshader). Drawn again only when the pixels change (pixels_changed) or the
## settings do: lights read the result as a texture every frame.

const DISTANCE_SHADER : Shader = preload("res://src/layers/shaders/bevel_distance.gdshader")
const NORMALS_SHADER : Shader = preload("res://src/layers/shaders/bevel_normals.gdshader")

## The normals (its texture is the normal map).
var viewport : SubViewport
## The distances, inside the normals viewport so it renders first.
var _distances : SubViewport
var _distance_sprite : Sprite2D
var _normals_sprite : Sprite2D
var _shown_key : Array = []
var _dirty := true
var _source_ref : WeakRef

func _init() -> void:
	viewport = _make_viewport()
	_distances = _make_viewport()
	viewport.add_child(_distances)
	_distance_sprite = _make_sprite(DISTANCE_SHADER)
	_distances.add_child(_distance_sprite)
	_normals_sprite = _make_sprite(NORMALS_SHADER)
	_normals_sprite.texture = _distances.get_texture()
	viewport.add_child(_normals_sprite)

static func _make_viewport() -> SubViewport:
	var made := SubViewport.new()
	made.transparent_bg = true
	made.disable_3d = true
	made.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	made.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return made

static func _make_sprite(shader : Shader) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material := ShaderMaterial.new()
	material.shader = shader
	sprite.material = material
	return sprite

## The normals for [param source] (its pixels' shape), drawn again when something changed.
func texture_for(source : base_layer, width : float, shape : int) -> Texture2D:
	var picture : Texture2D = source.get_normal_source_texture()
	if picture == null:
		return null
	if viewport.get_parent() == null and is_instance_valid(mt_globals.main_window):
		mt_globals.main_window.app_render.add_child(viewport) # Renders before the canvas, like paint pixels
	var previous : Object = _source_ref.get_ref() if _source_ref else null
	if previous != source:
		if previous is base_layer and previous.pixels_changed.is_connected(_on_changed):
			previous.pixels_changed.disconnect(_on_changed)
		if !source.pixels_changed.is_connected(_on_changed):
			source.pixels_changed.connect(_on_changed)
		_source_ref = weakref(source)
	var key : Array = [picture.get_rid(), picture.get_size(), width, shape]
	if key != _shown_key or _dirty:
		_shown_key = key
		_dirty = false
		var size := Vector2i(picture.get_size()).max(Vector2i.ONE)
		viewport.size = size
		_distances.size = size
		_distance_sprite.texture = picture
		var distance := _distance_sprite.material as ShaderMaterial
		distance.set_shader_parameter("source", picture)
		distance.set_shader_parameter("source_smooth", picture)
		distance.set_shader_parameter("width", width)
		distance.set_shader_parameter("shape", shape)
		var normals := _normals_sprite.material as ShaderMaterial
		normals.set_shader_parameter("distances", _distances.get_texture())
		normals.set_shader_parameter("source", picture)
		normals.set_shader_parameter("width", clampf(width, 1.0, 64.0))
		_distances.render_target_update_mode = SubViewport.UPDATE_ONCE
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	return viewport.get_texture()

func _on_changed() -> void:
	_dirty = true

## The viewports are nodes: freed with this (the layer going away).
func _notification(what : int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(viewport):
		viewport.queue_free()
