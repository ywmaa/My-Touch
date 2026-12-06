extends base_resource
class_name brush_texture_resource

## The tip's image: a full path for the app's brush library (user://brushes/..., see
## BrushLibrary), or a file name in the project's data folder (older projects, which copied the
## built-in brushes there).
@export var image_path : String:
	set(v):
		image_path = v if v.contains("://") else v.get_file()
		texture = ImageTexture.new()
		_load_image()
		emit_changed()
var texture = ImageTexture.new()

## Where the image is: the library path, the project's copy, else the library brush with the same
## file name (a stroke saved on another device, or an older project missing its copy). "" if not
## found (yet: an older project's brush finds its file once it knows its project).
func _image_file() -> String:
	if image_path == "":
		return ""
	if image_path.contains("://"):
		if FileAccess.file_exists(image_path):
			return image_path
	elif parent_project and FileAccess.file_exists(parent_project.project_folder_abs_path.path_join(image_path)):
		return parent_project.project_folder_abs_path.path_join(image_path)
	var library := BrushLibrary.find_file(image_path.get_file())
	return library.image_path if library else ""

func _load_image() -> void:
	var file := _image_file()
	if file == "":
		return
	var image := Image.load_from_file(file)
	if image:
		texture.set_image(image)
		icon = texture

func init(_name: String, p_group_name:String, path: String, project:Project):
	name = _name
	group_name = p_group_name
	image_path = path
	parent_project = project
	parent_project.resources_container.add_resource(self)

func refresh():
	if !texture.get_image():
		_load_image()

func get_copy(_name: String = "copy"):
	var resource = brush_texture_resource.new()
	resource.init(_name, group_name, image_path, parent_project)
	for k in get_inspector_properties()[1].keys(): # Copy Properties
		resource.set(k, get(k))
	return resource

func get_inspector_properties() -> Array:
	var PropertiesView : Array = super.get_inspector_properties()
	#PropertiesView[0].append("New Category")
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["image_path"] = "Resource"
	PropertiesView[1].merge(PropertiesToShow)
	return PropertiesView
