class_name ReferenceImages

## The images in the Reference Panel: kept with the project (copied into its data folder's
## "references" folder; older projects have them at the top of it) in
## project.reference_images = [{file, zoom, center}], plus the colors picked from them in
## project.reference_colors (newest first). zoom 1 = the whole image fits; center = the image
## point (0..1) in the middle of the view.

const MAX_COLORS := 8

static var _textures : Dictionary = {} # absolute path -> ImageTexture
static var _images : Dictionary = {} # absolute path -> Image (for picking colors)

## Adds an image file (copied into the project). Returns its index, or -1 if it can't be read.
static func add_file(project : Project, path : String) -> int:
	var image := MTStorage.load_image(path)
	if image == null or image.is_empty():
		return -1
	var file := _unused_file_name(project, MTStorage.image_file_name(path).get_basename(), "png")
	_save(project, image, file)
	return _add_entry(project, file)

## Adds an image (e.g. pasted). Returns its index.
static func add_image(project : Project, image : Image, base_name := "pasted") -> int:
	var file := _unused_file_name(project, base_name, "png")
	_save(project, image, file)
	return _add_entry(project, file)

static func _save(project : Project, image : Image, file : String) -> void:
	var path := project.data_file_path(Project.REFERENCES_FOLDER, file)
	MTStorage.make_dir(path.get_base_dir())
	image.save_png(path)

static func _add_entry(project : Project, file : String) -> int:
	var entries : Array = project.reference_images.duplicate(true)
	entries.append({"file": file, "zoom": 1.0, "center": Vector2(0.5, 0.5)})
	_commit(project, entries, "Add Reference Image")
	return entries.size() - 1

## Removes an image from the panel (one undo step; its file stays for undo).
static func remove(project : Project, index : int) -> bool:
	if index < 0 or index >= project.reference_images.size():
		return false
	var entries : Array = project.reference_images.duplicate(true)
	entries.remove_at(index)
	_commit(project, entries, "Remove Reference Image")
	return true

static func _commit(project : Project, entries : Array, action : String) -> void:
	project.history.create_action(action)
	project.history.add_do_property(project, "reference_images", entries)
	project.history.add_undo_property(project, "reference_images", project.reference_images.duplicate(true))
	project.history.commit_action()
	project.need_save = true

## "reference sky.png", "reference sky 2.png"... in the project's data folder.
static func _unused_file_name(project : Project, base_name : String, extension : String) -> String:
	var stem := "reference " + MTStorage.sanitize_file_name(base_name)
	var candidate := "%s.%s" % [stem, extension]
	var count := 1
	while FileAccess.file_exists(project.data_file_path(Project.REFERENCES_FOLDER, candidate, true)):
		count += 1
		candidate = "%s %d.%s" % [stem, count, extension]
	return candidate

static func _path(project : Project, index : int) -> String:
	return project.data_file_path(Project.REFERENCES_FOLDER, str(project.reference_images[index].file), true)

static func image(project : Project, index : int) -> Image:
	var path := _path(project, index)
	if !_images.has(path):
		var loaded := Image.load_from_file(path)
		if loaded == null or loaded.is_empty():
			return null
		if loaded.is_compressed():
			loaded.decompress()
		_images[path] = loaded
	return _images[path]

static func texture(project : Project, index : int) -> Texture2D:
	var path := _path(project, index)
	if !_textures.has(path):
		var source := image(project, index)
		if source == null:
			return null
		_textures[path] = ImageTexture.create_from_image(source)
	return _textures[path]

## Remembers a picked color (newest first, no repeats).
static func add_color(project : Project, color : Color) -> void:
	var colors : Array = project.reference_colors.duplicate()
	for i in range(colors.size() - 1, -1, -1):
		if (colors[i] as Color).is_equal_approx(color):
			colors.remove_at(i)
	colors.insert(0, color)
	if colors.size() > MAX_COLORS:
		colors.resize(MAX_COLORS)
	project.reference_colors = colors
	project.need_save = true
