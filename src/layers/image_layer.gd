extends base_layer
class_name image_layer

## A template (Phase 9, "nodes behind every layer", see base_layer's Templates): a layer whose
## effect graph starts as Layer Input -> Image -> Layer Output, the Image node's file exposed as
## the layer's image_path (the Properties panel shows it under "Image"). The layer's node is a
## sprite of that file, centered on the layer's origin: it draws the image while the graph is only
## the template, else it only marks the area (the graph draws the image), and it's always the
## picture shadows, normal maps and Layer nodes read.

const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga"]
## Group mode: the sprite draws nothing, yet the effect group counts its area as drawn.
const AREA_SHADER_CODE := "shader_type canvas_item;\nvoid fragment() { COLOR = vec4(0.0); }"
static var _area_shader : Shader

## The layer's node: the image (drawn directly) or its area, and the layer's clock
## (base_layer._follow_template every frame).
class ImageArea extends Sprite2D:
	var layer_ref : WeakRef
	func _process(_delta : float) -> void:
		var owner_layer = layer_ref.get_ref() if layer_ref else null
		if owner_layer:
			owner_layer._follow_template()

var image := ImageArea.new()
## The image file: a name in the project's folder (imported images are copied there) or a full
## path. The exposed setting (the graph keeps it; scripts and older code use this name).
var image_path : String:
	get: return template_value("image_path")
	set(v): set_template_value("image_path", v)
var texture : Texture2D

func init(_name: String, path: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	image_path = path
	ensure_template()
	_follow_image()
	parent_project.layers_container.add_layer(self, parent_layer)

func _init():
	type = LAYER_TYPE.IMAGE
	image.layer_ref = weakref(self)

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
	_follow_image()
	return image

func refresh():
	update_shadow.call_deferred() # The canvas strips the sprite's children when it re-adds layers
	_apply_normal_map.call_deferred() # The other layer may load after this one
	_follow_image()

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

## The file and place of the template's Image node (the first one): [path, center offset].
func _template_image() -> Array:
	var id := EffectGraph.find_type(effect_graph, "image")
	if id < 0:
		return ["", Vector2.ZERO]
	return [str(EffectGraph.value_of(effect_graph, id, "image")),
		Vector2(float(EffectGraph.value_of(effect_graph, id, "offset_x")), float(EffectGraph.value_of(effect_graph, id, "offset_y")))]

var _shown_path := "\n" # (Nothing yet)

## Keeps the sprite showing the Image node's file, where it is.
func _follow_image() -> void:
	var found := _template_image()
	image.offset = found[1]
	var full := full_path(parent_project, found[0])
	if full == _shown_path:
		return
	_shown_path = full
	texture = texture_for(parent_project, found[0])
	image.texture = texture
	image.name = name
	shadow_content_changed.call_deferred()
	emit_changed()

func _follow_template() -> void:
	_follow_image()
	super._follow_template()

func _template_mode_changed(direct : bool) -> void:
	if direct:
		_apply_normal_map()
		return
	if _area_shader == null:
		_area_shader = Shader.new()
		_area_shader.code = AREA_SHADER_CODE
	var area := ShaderMaterial.new()
	area.shader = _area_shader
	image.material = area

func get_copy(_name: String = "copy"):
	var layer = image_layer.new()
	layer.init(_name, image_path, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties (exposed inputs among them)
		var property : String = k.get_slice(",", 0).get_slice(":", 0)
		if !(get(property) is Callable):
			layer.set(property, get(property))
	layer.effect_graph = effect_graph.duplicate(true)
	return layer

# Normal map: another layer's pixels shade this one (see base_layer)

const NORMAL_SHADER : Shader = preload("res://src/layers/shaders/image_normal.gdshader")

func supports_normal_map() -> bool:
	return true

func uv_to_canvas() -> Transform2D:
	if image == null or image.texture == null:
		return Transform2D()
	var texture_size := image.texture.get_size()
	var top_left := image.offset - (texture_size * 0.5 if image.centered else Vector2.ZERO)
	var to_canvas := image.get_global_transform() if image.is_inside_tree() else image.transform
	return to_canvas * Transform2D(0.0, texture_size, 0.0, top_left)

func get_normal_source_texture() -> Texture2D:
	return texture if texture and texture.get_width() > 0 else null

## The shader only while a normal map is picked: the image draws as usual otherwise. (Only while
## drawn directly: through effects the sprite only marks the area.)
func _apply_normal_map():
	if image == null or (_direct_known and !_was_drawing):
		return
	var source := _normal_map_source()
	if source == null:
		image.material = null
		return
	if !(image.material is ShaderMaterial) or (image.material as ShaderMaterial).shader != NORMAL_SHADER:
		image.material = ShaderMaterial.new()
		(image.material as ShaderMaterial).shader = NORMAL_SHADER
	_set_normal_uniforms(image.material, source)

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	_normal_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	var descriptions := _effect_descriptions() # (image_path among them)
	descriptions.merge({"normal_map": NORMAL_MAP_DESCRIPTION, "normal_map_kind": NORMAL_MAP_KIND_DESCRIPTION, "height_strength": HEIGHT_STRENGTH_DESCRIPTION}, true)
	return descriptions

## The image casts the fake shadow (see base_layer.update_shadow).
func get_shadow_source() -> Array:
	return [image.texture, image, image] if image and image.texture else []

func picture_is_premultiplied() -> bool:
	return false # An image file's colors

func get_thumbnail() -> Texture2D:
	return texture if texture and texture.get_width() > 0 else null
