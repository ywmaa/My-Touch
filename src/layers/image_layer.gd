extends base_layer
class_name image_layer

## A template (Phase 9, "nodes behind every layer", see base_layer's Templates and Drawing nodes):
## a layer whose effect graph starts as Layer Input -> Image -> Layer Output, the Image node's file
## exposed as the layer's image_path (under "Image" in the Properties panel). The Image node's part
## (ImageDrawing) shows the file centered on the layer's origin; while the layer draws it, it takes
## the layer's normal map.

const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga"]

var node := base_layer.LayerNode.new()
## The image file: a name in the project's folder (imported images are copied there) or a full
## path. The exposed setting (the graph keeps it; scripts and older code use this name).
var image_path : String:
	get: return template_value("image_path")
	set(v): set_template_value("image_path", v)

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

func init(_name: String, path: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	image_path = path
	ensure_template()
	_follow_template() # (Its size known at once)
	parent_project.layers_container.add_layer(self, parent_layer)

func _init():
	type = LAYER_TYPE.IMAGE
	node.layer_ref = weakref(self)

func template_type() -> String:
	return "image"

func template_settings() -> Array:
	return [["image", "image_path"]]

func template_group() -> String:
	return "Image"

func template_old_defaults() -> Dictionary:
	return {image_path = ""}

## Under: the children and received shadows land on the image, as before.
func template_node_values() -> Dictionary:
	return {draw = 1}

func get_canvas_node() -> Node:
	ensure_template() # (A project from before)
	return node

func refresh():
	update_shadow.call_deferred() # The canvas strips the sprite's children when it re-adds layers
	_apply_normal_map.call_deferred() # The other layer may load after this one
	_follow_template()

func get_local_bounds() -> Rect2:
	return drawings_bounds()

# -----------------------------------------------------------------------
#   The image file: one texture per file, shared
# -----------------------------------------------------------------------

static var _textures := {} # Full path -> WeakRef of its texture (alive while something shows it)

## The full path of an image setting ([param path]: a name in the project's folder or a full path).
static func full_path(project : Project, path : String) -> String:
	if path == "" or path.is_absolute_path() or project == null:
		return path
	return project.project_folder_abs_path.path_join(path)

## The texture of an image file (null when it can't be read), shared by everything showing it.
static func texture_for(project : Project, path : String) -> Texture2D:
	var full := full_path(project, path)
	if full == "":
		return null
	var cached : WeakRef = _textures.get(full)
	var found : Texture2D = cached.get_ref() if cached else null
	if found:
		return found
	var loaded := Image.load_from_file(full) if FileAccess.file_exists(full) else null
	if loaded == null or loaded.is_empty():
		return null
	found = ImageTexture.create_from_image(loaded)
	_textures[full] = weakref(found)
	return found

## The image files in the project's folder (the Image node's list).
static func project_images(project : Project) -> Array:
	if project == null:
		return []
	var files := Array(DirAccess.get_files_at(project.project_folder_abs_path))
	return files.filter(func(f): return f.get_extension().to_lower() in IMAGE_EXTENSIONS)

func get_copy(_name: String = "copy"):
	var layer = image_layer.new()
	layer.init(_name, image_path, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties (exposed inputs among them)
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		if !(get(property) is Callable):
			layer.set(property, get(property))
	layer.effect_graph = effect_graph.duplicate(true)
	_copy_pixels_to(layer)
	return layer

# Normal map: another layer's pixels shade this one (see base_layer)

const NORMAL_SHADER : Shader = preload("res://src/layers/shaders/image_normal.gdshader")

## The image's material while the layer draws it: the normal map shader while one is picked.
var _normal_material : ShaderMaterial

func supports_normal_map() -> bool:
	return true

func drawing_material(part : LayerDrawing) -> Material:
	return _normal_material if part is ImageDrawing else null

func uv_to_canvas() -> Transform2D:
	var sprite := image
	if sprite == null or sprite.texture == null:
		return Transform2D()
	var texture_size := sprite.texture.get_size()
	var top_left := sprite.offset - (texture_size * 0.5 if sprite.centered else Vector2.ZERO)
	var to_canvas := sprite.get_global_transform() if sprite.is_inside_tree() else node.transform * sprite.transform
	return to_canvas * Transform2D(0.0, texture_size, 0.0, top_left)

func get_normal_source_texture() -> Texture2D:
	var found := texture
	return found if found and found.get_width() > 0 else null

## The normal map shader only while a normal map is picked: the image draws as usual otherwise.
func _apply_normal_map():
	var source := _normal_map_source()
	if source == null:
		_normal_material = null
		return
	if _normal_material == null:
		_normal_material = ShaderMaterial.new()
		_normal_material.shader = NORMAL_SHADER
	_set_normal_uniforms(_normal_material, source)

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	_normal_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	var descriptions := _effect_descriptions() # (image_path among them)
	descriptions.merge({"normal_map": NORMAL_MAP_DESCRIPTION, "normal_map_kind": NORMAL_MAP_KIND_DESCRIPTION, "height_strength": HEIGHT_STRENGTH_DESCRIPTION, "bevel_width": BEVEL_WIDTH_DESCRIPTION, "bevel_shape": BEVEL_SHAPE_DESCRIPTION}, true)
	return descriptions

## The image casts the fake shadow (see base_layer.update_shadow).
func get_shadow_source() -> Array:
	return drawings_picture()

func picture_is_premultiplied() -> bool:
	return false # An image file's colors

func get_thumbnail() -> Texture2D:
	var found := texture
	return found if found and found.get_width() > 0 else null
