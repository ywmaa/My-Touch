extends base_layer
class_name image_layer

var image : Sprite2D = Sprite2D.new()
@export var image_path : String
var texture = ImageTexture.new()

func init(_name: String, path: String, project:Project, parent_layer:base_layer=null):
	name = _name
	image_path = path
	parent_project = project
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func _init():
	type = LAYER_TYPE.IMAGE

func get_canvas_node() -> Node:
	if image == null:
		return null
	return image

func refresh():
	update_shadow.call_deferred() # The canvas strips the sprite's children when it re-adds layers
	_apply_normal_map.call_deferred() # The other layer may load after this one
	if !texture.get_image() and parent_project:
		var load_image = Image.load_from_file(parent_project.project_folder_abs_path + "/" + image_path)
		texture.set_image(load_image)
		if image:
			image.texture = texture
			image.name = name

func get_copy(_name: String = "copy"):
	var layer = image_layer.new()
	layer.init(_name, image_path, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties
		layer.set(k, get(k))
	return layer

# Normal map: another layer's pixels shade this one (see base_layer)

const NORMAL_SHADER : Shader = preload("res://src/layers/shaders/image_normal.gdshader")

func supports_normal_map() -> bool:
	return true

func uv_to_canvas() -> Transform2D:
	if image == null or image.texture == null:
		return Transform2D()
	var texture_size := image.texture.get_size()
	var top_left := -texture_size * 0.5 if image.centered else Vector2.ZERO
	var to_canvas := image.get_global_transform() if image.is_inside_tree() else image.transform
	return to_canvas * Transform2D(0.0, texture_size, 0.0, top_left)

func get_normal_source_texture() -> Texture2D:
	return texture if texture and texture.get_width() > 0 else null

## The shader only while a normal map is picked: the image draws as usual otherwise.
func _apply_normal_map():
	if image == null:
		return
	var source := _normal_map_source()
	if source == null:
		image.material = null
		return
	if !(image.material is ShaderMaterial):
		image.material = ShaderMaterial.new()
		(image.material as ShaderMaterial).shader = NORMAL_SHADER
	_set_normal_uniforms(image.material, source)

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	_normal_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	return {"normal_map": NORMAL_MAP_DESCRIPTION, "normal_map_kind": NORMAL_MAP_KIND_DESCRIPTION, "height_strength": HEIGHT_STRENGTH_DESCRIPTION}

## The image casts the fake shadow (see base_layer.update_shadow).
func get_shadow_source() -> Array:
	return [image.texture, image, image] if image and image.texture else []

func picture_is_premultiplied() -> bool:
	return false # An image file's colors

func get_thumbnail() -> Texture2D:
	return texture if texture and texture.get_width() > 0 else null
