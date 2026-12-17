class_name Timelapse
extends Node

## Records every project's timelapse by itself: nothing to start or stop.
## A frame is taken after the picture changes (the project's undo version moves: a change, an
## undo or a redo), never on a clock, so time away from the canvas adds nothing. Changes in a quick
## row (strokes) give at most one frame per MIN_INTERVAL; the last one always gets its frame.
## A frame is the flattened picture as exported (no UI, zoom, guides, selection or reference
## layers), drawn small (MAX_SIDE) in a viewport of its own and read back; the WebP encoding and
## writing run on a worker thread (BackgroundSaver). Frames are numbered files "1.webp", "2.webp"...
## without gaps in the data folder's FOLDER, so folders that can't be listed (Android's system
## picker) can still be counted and copied. Undo shows as it happened: frames record the picture,
## not the history, so the undo step limit doesn't limit the timelapse.
## Only the current project is on the canvas, so only it records.
## One instance lives in the editor (MainWindow): app_render is there.

const FOLDER := "timelapse"
const EXTENSION := ".webp"
## The frames' longest side in pixels (smaller canvases stay at their size).
const MAX_SIDE := 1280
## WebP quality of the frames (lossy).
const QUALITY := 0.85
## The shortest time between two frames, in seconds.
const MIN_INTERVAL := 0.5

## Per project: {undo_redo: instance id, version, restoring}, to tell changes from loading.
var _seen : Dictionary = {}
## Projects changed since their last frame.
var _changed : Dictionary = {}
var _busy := false
var _last_capture_msec := -1000000

static func folder_of(project : Project) -> String:
	return project.project_folder_abs_path.path_join(FOLDER)

static func frame_path(project : Project, index : int) -> String:
	return folder_of(project).path_join(str(index) + EXTENSION)

## Frame file names in the data folder, as data folder paths ("timelapse/1.webp"), up to count.
static func frame_files(count : int) -> PackedStringArray:
	var files := PackedStringArray()
	for index in range(1, count + 1):
		files.append(FOLDER + "/" + str(index) + EXTENSION)
	return files

## How many frames a project has (found once by trying names: they have no gaps, then kept).
static func frame_count(project : Project) -> int:
	if project.timelapse_frames < 0:
		project.timelapse_frames = count_frames(project.project_folder_abs_path)
	return project.timelapse_frames

## The frames in a data folder: the highest N with "timelapse/N.webp" there (doubling, then halving).
static func count_frames(data_folder : String) -> int:
	var exists := func(index : int) -> bool:
		var path := data_folder.path_join(FOLDER).path_join(str(index) + EXTENSION)
		return FileAccess.file_exists(path) or BackgroundSaver.is_pending(path)
	if !exists.call(1):
		return 0
	var low := 1 # Exists
	var high := 2
	while exists.call(high):
		low = high
		high *= 2
	while high - low > 1: # low exists, high doesn't
		@warning_ignore("integer_division")
		var middle := (low + high) / 2
		if exists.call(middle):
			low = middle
		else:
			high = middle
	return low

## Deletes a project's frames (it goes on recording from 1 if it records).
static func delete_frames(project : Project) -> void:
	BackgroundSaver.flush()
	var count := frame_count(project)
	for index in range(count, 0, -1): # Last first: a stop half way leaves no gap
		DirAccess.remove_absolute(frame_path(project, index))
	if !MTStorage.is_saf(project.save_path):
		DirAccess.remove_absolute(folder_of(project)) # When empty
	project.timelapse_frames = 0
	MTStorage.sync_web_storage()

## The bytes the frames take on disk (0 where the folder can't be read).
static func size_on_disk(project : Project) -> int:
	var total := 0
	for index in range(1, frame_count(project) + 1):
		var file := FileAccess.open(frame_path(project, index), FileAccess.READ)
		if file:
			total += file.get_length()
	return total

## Frame [param index] (from 1), or null.
static func load_frame(project : Project, index : int) -> Image:
	var path := frame_path(project, index)
	BackgroundSaver.wait_for(path)
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var image := Image.new()
	if image.load_webp_from_buffer(bytes) != OK:
		return null
	return image

## The size frames of a canvas are recorded at.
static func frame_size(canvas_size : Vector2) -> Vector2i:
	var factor := minf(1.0, MAX_SIDE / maxf(1.0, maxf(canvas_size.x, canvas_size.y)))
	return Vector2i((canvas_size * factor).round()).max(Vector2i.ONE)

func _process(_delta : float) -> void:
	for project in _seen.keys():
		if !is_instance_valid(project) or !ProjectsManager.projects.has(project):
			_seen.erase(project)
			_changed.erase(project)
	var project : Project = ProjectsManager.current_project
	if project == null or project.undo_redo == null:
		return
	_watch(project)
	if !project.record_timelapse:
		_changed.erase(project) # Changes made while it doesn't record never get a frame
		return
	if _busy or !_changed.has(project):
		return
	if project.history.is_open(): # A tool still drawing: the frame comes once it's done
		return
	if Time.get_ticks_msec() - _last_capture_msec < MIN_INTERVAL * 1000.0:
		return
	capture(project)

## Notes a change of [param project] when its undo version moved. A script swaps in a temporary
## UndoRedo, and loading rebuilds the saved history: neither is a change by itself.
func _watch(project : Project) -> void:
	var undo_redo : UndoRedo = project.undo_redo
	var state : Dictionary = _seen.get(project, {})
	var version := undo_redo.get_version()
	var restoring := project._history_to_restore
	if !state.is_empty() and state.undo_redo == undo_redo.get_instance_id() \
			and state.version != version and !state.restoring and !restoring:
		_changed[project] = true
	_seen[project] = {"undo_redo": undo_redo.get_instance_id(), "version": version, "restoring": restoring}

## Takes a frame of [param project] (the current one) now and writes it. Returns its number, or 0
## when it couldn't (not the current project any more, no editor).
func capture(project : Project) -> int:
	_busy = true
	_changed.erase(project)
	_last_capture_msec = Time.get_ticks_msec()
	var image := await _render_frame(project)
	_busy = false
	if image == null or project != ProjectsManager.current_project:
		return 0
	var index := frame_count(project) + 1
	var path := frame_path(project, index)
	MTStorage.make_dir(path.get_base_dir())
	project.timelapse_frames = index
	BackgroundSaver.save_webp(image, path, QUALITY, func(error : int):
		push_error("Could not save timelapse frame %d to %s (error %d)" % [index, path, error]))
	return index

## The flattened picture at frame size, straight alpha (as exported), or null.
func _render_frame(project : Project) -> Image:
	var main_window = mt_globals.main_window
	if main_window == null or main_window.app_render == null:
		return null
	await RenderingServer.frame_post_draw # The latest change rendered
	if project != ProjectsManager.current_project:
		return null
	var app_render : SubViewport = main_window.app_render
	var size := frame_size(Vector2(app_render.size))
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := TextureRect.new()
	rect.texture = app_render.get_texture()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.size = Vector2(size)
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rect.material = _straight_alpha_material()
	viewport.add_child(rect)
	add_child(viewport)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image if image and !image.is_empty() else null

var _material : ShaderMaterial
func _straight_alpha_material() -> ShaderMaterial:
	if _material == null:
		var shader := Shader.new()
		shader.code = MainWindow._STRAIGHT_ALPHA_SHADER
		_material = ShaderMaterial.new()
		_material.shader = shader
	return _material
