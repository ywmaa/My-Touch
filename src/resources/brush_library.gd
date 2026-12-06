class_name BrushLibrary

## The brush tips, kept for the user in the app data folder (user://brushes/<group>/<name>.png),
## not in each project: the built-in ones (copied there from res://builtins/brushes the first time),
## and custom ones (user://brushes/custom). Every project offers them all; a project's own brushes
## (older projects copied the built-in ones into their data folder) are listed after them.
## A brush's image_path is its full user:// path, so a stroke saved with it finds it again.

const FOLDER := "user://brushes"
const BUILTINS := "res://builtins/brushes"
const CUSTOM_GROUP := "custom"

## Sent when a brush is added (the content browser and the brush pickers list them again).
static var events := Events.new()

class Events:
	signal changed

static var _brushes : Array[brush_texture_resource] = []
static var _loaded := false

## The library's brushes, by group then name (made once, then kept).
static func brushes() -> Array[brush_texture_resource]:
	if !_loaded:
		_loaded = true
		install_builtins()
		_brushes.clear()
		for group in _sorted(DirAccess.get_directories_at(FOLDER)):
			for file in _sorted(DirAccess.get_files_at(FOLDER.path_join(group))):
				if file.get_extension().to_lower() == "png":
					_brushes.append(_make(group, FOLDER.path_join(group).path_join(file)))
	return _brushes

## Copies the built-in brushes that aren't in the library yet (a new app version may add some).
## A brush the user deleted from the library comes back: they're the app's.
static func install_builtins() -> void:
	for group in DirAccess.get_directories_at(BUILTINS):
		var target := FOLDER.path_join(group)
		DirAccess.make_dir_recursive_absolute(target)
		for file in DirAccess.get_files_at(BUILTINS.path_join(group)):
			if file.get_extension() == "png" and !FileAccess.file_exists(target.path_join(file)):
				_copy_raw(BUILTINS.path_join(group).path_join(file), target.path_join(file))

## The brushes a project offers: the library's, then the project's own (not the copies of the
## built-in ones older projects have, which the library has too).
static func available(project : Project) -> Array[base_resource]:
	var result : Array[base_resource] = []
	result.append_array(brushes())
	if project and project.resources_container:
		var library_files := {}
		for brush in brushes():
			library_files[brush.image_path.get_file()] = true
		for resource in project.resources_container.resources:
			if resource is brush_texture_resource and resource.group_name.begins_with("default") \
					and library_files.has(resource.image_path.get_file()):
				continue
			result.append(resource)
	return result

## Adds an image as a custom brush (saved in the library) and returns it.
static func add_custom(image : Image, brush_name : String) -> brush_texture_resource:
	brushes()
	var folder := FOLDER.path_join(CUSTOM_GROUP)
	DirAccess.make_dir_recursive_absolute(folder)
	var stem := MTStorage.sanitize_file_name(brush_name.strip_edges())
	if stem == "":
		stem = "brush"
	var path := folder.path_join(stem + ".png")
	var count := 2
	while FileAccess.file_exists(path):
		path = folder.path_join("%s %d.png" % [stem, count])
		count += 1
	image.save_png(path)
	var brush := _make(CUSTOM_GROUP, path)
	_brushes.append(brush)
	events.changed.emit()
	return brush

## The library brush with this image file name ("cloud-1.png"), or null: brushes saved with older
## projects, or in a project from another device, find theirs this way.
static func find_file(file : String) -> brush_texture_resource:
	for brush in brushes():
		if brush.image_path.get_file() == file:
			return brush
	return null

static func _make(group : String, path : String) -> brush_texture_resource:
	var brush := brush_texture_resource.new()
	brush.name = path.get_file().get_basename()
	brush.group_name = group
	brush.image_path = path
	return brush

static func _sorted(names : PackedStringArray) -> Array:
	var list := Array(names)
	list.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return list

## res:// files are packed in exports: read their bytes (Image.load can't read imported PNGs).
static func _copy_raw(from : String, to : String) -> void:
	var data := FileAccess.get_file_as_bytes(from)
	if data.is_empty():
		return
	var output := FileAccess.open(to, FileAccess.WRITE)
	if output:
		output.store_buffer(data)
		output.close()
