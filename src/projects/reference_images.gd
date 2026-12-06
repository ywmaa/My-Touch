class_name ReferenceImages

## The images on the Reference Panel's board: kept with the project (copied into its data
## folder's "references" folder; older projects have them at the top of it) in
## project.reference_images = [{file, position, scale, size}]: where the image's top-left corner
## is on the board, its scale (board units per image pixel) and its size in pixels. Later ones are
## drawn on top. The board's view is project.reference_view = {offset, zoom} (the board point in
## the middle of the panel). Plus the colors picked from them in project.reference_colors (newest
## first).

const MAX_COLORS := 8
## New images are scaled down to this longest side (board units), so huge photos don't fill the board.
const PLACE_SIZE := 600.0
## Space between images placed side by side.
const GAP := 40.0

static var _textures : Dictionary = {} # absolute path -> ImageTexture
static var _images : Dictionary = {} # absolute path -> Image (for picking colors)

## Adds an image file (copied into the project), centered on the board point [param at], or
## right of the other images without one. Returns its index, or -1 if it can't be read.
static func add_file(project : Project, path : String, at := Vector2.INF) -> int:
	var image := MTStorage.load_image(path)
	if image == null or image.is_empty():
		return -1
	return add_image(project, image, MTStorage.image_file_name(path).get_basename(), at)

## Adds an image (e.g. pasted), like add_file. Returns its index.
static func add_image(project : Project, image : Image, base_name := "pasted", at := Vector2.INF) -> int:
	var file := _unused_file_name(project, base_name, "png")
	_save(project, image, file)
	ensure_layout(project)
	var image_size := Vector2(image.get_size())
	var scale := minf(1.0, PLACE_SIZE / maxf(image_size.x, image_size.y))
	var position : Vector2
	if at.is_finite():
		position = at - image_size * scale * 0.5
	elif project.reference_images.is_empty():
		position = Vector2.ZERO
	else:
		var all := bounds(project)
		position = Vector2(all.end.x + GAP, all.position.y)
	var entries : Array = project.reference_images.duplicate(true)
	entries.append({"file": file, "position": position, "scale": scale, "size": image_size})
	_commit(project, entries, "Add Reference Image")
	return entries.size() - 1

static func _save(project : Project, image : Image, file : String) -> void:
	var path := project.data_file_path(Project.REFERENCES_FOLDER, file)
	MTStorage.make_dir(path.get_base_dir())
	image.save_png(path)

## Where an image is on the board.
static func rect(project : Project, index : int) -> Rect2:
	var entry : Dictionary = project.reference_images[index]
	if !entry.has("position"):
		ensure_layout(project)
	return Rect2(entry.position, entry.size * float(entry.scale))

## All the images' area on the board (empty without images).
static func bounds(project : Project) -> Rect2:
	var all := Rect2()
	for i in project.reference_images.size():
		all = rect(project, i) if i == 0 else all.merge(rect(project, i))
	return all

## Images from before the board (one shown at a time) get places: side by side, in order.
## Not an undo step: it's how they always looked on the board.
static func ensure_layout(project : Project) -> void:
	var x := 0.0
	for i in project.reference_images.size():
		var entry : Dictionary = project.reference_images[i]
		if entry.has("position"):
			x = maxf(x, entry.position.x + entry.size.x * float(entry.scale) + GAP)
			continue
		var source := image(project, i)
		var image_size := Vector2(source.get_size()) if source else Vector2(256, 256)
		entry.erase("zoom")
		entry.erase("center")
		entry.size = image_size
		entry.scale = minf(1.0, PLACE_SIZE / maxf(image_size.x, image_size.y))
		entry.position = Vector2(x, 0)
		x += image_size.x * entry.scale + GAP

## Moves and scales an image: one undo step. [param old] is how it was before (the panel changes
## the entry live while dragging).
static func place(project : Project, index : int, position : Vector2, scale : float, old := {}) -> bool:
	if index < 0 or index >= project.reference_images.size() or scale <= 0.0:
		return false
	var before : Array = project.reference_images.duplicate(true)
	if !old.is_empty():
		before[index] = old.duplicate()
	var entries : Array = project.reference_images.duplicate(true)
	entries[index].position = position
	entries[index].scale = scale
	_commit(project, entries, "Move Reference Image", before)
	return true

## Removes an image from the panel (one undo step; its file stays for undo).
static func remove(project : Project, index : int) -> bool:
	if index < 0 or index >= project.reference_images.size():
		return false
	var entries : Array = project.reference_images.duplicate(true)
	entries.remove_at(index)
	_commit(project, entries, "Remove Reference Image")
	return true

static func _commit(project : Project, entries : Array, action : String, before := []) -> void:
	project.history.create_action(action)
	project.history.add_do_property(project, "reference_images", entries)
	project.history.add_undo_property(project, "reference_images", before if !before.is_empty() else project.reference_images.duplicate(true))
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
