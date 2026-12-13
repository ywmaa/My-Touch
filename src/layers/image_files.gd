class_name ImageFiles

## Image files shown by Image nodes: one texture per file, shared by everything showing it.

const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga"]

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
