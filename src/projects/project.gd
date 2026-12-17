extends Resource
class_name Project

@export var animations : Array[Animation]
@export var layers_container : layers_manager
@export var resources_container : resources_manager
## Old projects only: the one Shading Reference background before reference layers existed;
## turned into a reference_layer on load (ShadingBackground.migrate). Kept so they still load.
@export var reference_background : Dictionary = {}
## Guides over the canvas: [{"vertical": bool, "position": canvas pixels}]. Never exported.
@export var guides : Array = []
## The Reference Panel's images: [{file (in the data folder), position, scale, size}] on its board (see ReferenceImages).
@export var reference_images : Array = []
## The Reference Panel board's view: {offset, zoom} (see ReferenceImages). Saved, not undone.
@export var reference_view : Dictionary = {}
## Colors picked from the reference images, newest first.
@export var reference_colors : Array = []
## The project's own palette (MTPalette, the Palette panel).
@export var palette : PackedColorArray = PackedColorArray()
## The color ramp last sampled from a reference image (Reference Panel's gradient strip).
@export var reference_gradient : Gradient
@export var canvas_size : Vector2:
	set(value):
		emit_signal("canvas_size_changed", canvas_size, value)
		canvas_size = value
var undo_redo : UndoRedo
## Records the changes so the undo history can be saved: changes go through it, not undo_redo.
var history : ProjectHistory:
	get:
		if _history == null:
			_history = ProjectHistory.new(self)
		return _history
var _history : ProjectHistory
## The undo history as saved (see ProjectHistory.to_saved). Filled only while saving; a loaded one
## is turned back into undo steps when the project is first shown (restore_history), then emptied.
@export var saved_history : Dictionary = {}
var _history_to_restore := false
## Records a timelapse while it's worked on (see Timelapse). New projects take the preference
## "timelapse_new_projects".
@export var record_timelapse : bool = true
## How many timelapse frames the data folder holds (-1: not counted yet, see Timelapse.frame_count).
var timelapse_frames : int = -1
## Changes folded into single undo steps (scripts): they still count as work, e.g. for drafts.
var grouped_changes : int = 0

## Changes the canvas size as an undo step, growing or shrinking from [param anchor]
## (ImageTransforms.ANCHOR: the top left stays by default). Quick changes in a row (dragging a size
## field) merge into one. Paint layers keep the pixels outside a smaller canvas.
func set_canvas_size_with_undo(new_size : Vector2, anchor := 0) -> void:
	new_size = new_size.round().max(Vector2.ONE)
	ImageTransforms.resize_canvas(self, new_size, ImageTransforms.anchor_offset(canvas_size, new_size, anchor))

## How many changes the history holds, counting each step of a grouped script.
## While an action is open (a tool dragging) UndoRedo won't count: the last count stands.
func get_change_count() -> int:
	if undo_redo and !(history and history.is_open()):
		_last_history_count = undo_redo.get_history_count()
	return (_last_history_count if undo_redo else 0) + grouped_changes
var _last_history_count := 0

var folder_extension: String = " Project Data"
## Subfolders of the data folder: the undo history pictures and the Reference Panel's images
## (paint layers and images stay at the top). Projects saved before them keep their files at the
## top: readers look there too.
const HISTORY_FOLDER := "history"
const REFERENCES_FOLDER := "references"

## Where a file of a data subfolder ([constant HISTORY_FOLDER]...) is, or would be written.
## [param read]: for reading: an older project's file at the top of the folder if that's where it is.
func data_file_path(sub_folder : String, file : String, read := false) -> String:
	var path := project_folder_abs_path.path_join(sub_folder).path_join(file)
	if read and !FileAccess.file_exists(path) and FileAccess.file_exists(project_folder_abs_path.path_join(file)):
		return project_folder_abs_path.path_join(file)
	return path
var project_folder_abs_path : String:
	set(_v):
		pass
	get:
		return save_path + folder_extension

@export var save_path : String = "": 
	set(path):
		if path != save_path:
			if move_data_on_path_change:
				_move_data_folder(save_path, path)
			save_path = path
			emit_signal("save_path_changed", self, path)
## When false, changing save_path doesn't touch the data folder (used after loading).
var move_data_on_path_change : bool = true
var need_save : bool = false: 
	set(new):
		if new != need_save:
			need_save = new
			emit_signal("need_save_changed")
var name_used : bool = false

signal canvas_size_changed(prev_canvas_size,new_canvas_size)
signal save_path_changed
signal need_save_changed
signal project_saved

func _move_data_folder(old_path: String, new_path: String) -> void:
	BackgroundSaver.flush() # Files still being written land in the old folder first
	var old_data_folder = old_path + folder_extension
	var new_data_folder = new_path + folder_extension
	if MTStorage.is_saf(old_path) or MTStorage.is_saf(new_path):
		# Folders shared through the system picker can't be listed or renamed, copy file by file.
		var files : PackedStringArray
		if MTStorage.dir_exists(old_data_folder):
			files = MTStorage.list_files_recursive(old_data_folder)
		else:
			files = MTStorage.known_data_files(old_data_folder, get_data_files())
		MTStorage.make_dir(new_data_folder)
		for file in files:
			if MTStorage.file_exists(old_data_folder+"/"+file):
				MTStorage.copy_file_making_dirs(old_data_folder+"/"+file, new_data_folder+"/"+file)
		if MTStorage.is_temp_path(old_path):
			MTStorage.remove_dir_recursive(old_data_folder)
		return
	if DirAccess.dir_exists_absolute(old_data_folder):
		if MTStorage.is_temp_path(old_path):  # Can't delete a user folder without deleting the files first
			DirAccess.make_dir_absolute(new_data_folder)
			for file in MTStorage.list_files_recursive(old_data_folder):
				DirAccess.make_dir_recursive_absolute((new_data_folder+"/"+file).get_base_dir())
				DirAccess.copy_absolute(old_data_folder+"/"+file, new_data_folder+"/"+file)
			MTStorage.remove_dir_recursive(old_data_folder)
		else:
			DirAccess.rename_absolute(old_data_folder, new_data_folder) # Moves the folder
	else:
		# Loading a project file sets save_path too (from ""), so never delete files here: a new
		# project clears leftovers itself (clear_data_folder).
		DirAccess.make_dir_absolute(new_data_folder)

## The files this project uses from its data folder, as paths in it ("references/sky.png"); the
## undo history pictures aren't listed (MTStorage.known_data_files finds them).
func get_data_files() -> PackedStringArray:
	var files : PackedStringArray = []
	var items : Array = []
	if layers_container:
		items.append_array(_all_layers(layers_container.layers)) # Children too
	if resources_container:
		items.append_array(resources_container.resources)
	for item in items:
		if item.has_method("get_data_file_names"): # (Selection layers: a boundary and a picture)
			for file in item.get_data_file_names():
				if !files.has(file):
					files.append(file)
		if "effect_graph" in item: # Image nodes' files in the project's folder
			for id in EffectGraph.nodes(item.effect_graph):
				var file := str(EffectGraph.value_of(item.effect_graph, id, "image")) if item.effect_graph.nodes[id].type == "image" else ""
				if file != "" and !file.is_absolute_path() and !files.has(file):
					files.append(file)
		if "pixels_file" in item and item.pixels_file != "" and !files.has(item.pixels_file): # Layers' pixels
			files.append(item.pixels_file)
		if "image_path" in item and item.image_path != "":
			var file : String = String(item.image_path).get_file()
			if String(item.image_path).contains("://"):
				continue # A brush from the app's brush library, not in the project
			if !files.has(file):
				files.append(file)
	for entry in reference_images:
		var file : String = str(entry.get("file", ""))
		for path in [REFERENCES_FOLDER + "/" + file, file]: # (At the top in older projects)
			if file != "" and !files.has(path) and FileAccess.file_exists(project_folder_abs_path.path_join(path)):
				files.append(path)
	return files

## background: the image files are encoded and written on worker threads (automatic saves, see
## BackgroundSaver); otherwise everything is on disk when this returns.
func save_project(background := false) -> bool:
	background = background and BackgroundSaver.available()
	if !background:
		BackgroundSaver.flush() # Earlier automatic saves finish first
	# Layers keeping data in files (raster pixels) write them first
	for layer in _all_layers(layers_container.layers if layers_container else []):
		layer.save_pixels(background)
		if layer.has_method("save_data"):
			layer.save_data(background)
	if !_history_to_restore: # Not shown since it was loaded: the loaded history is still the one
		saved_history = history.to_saved(int(mt_globals.get_config("saved_undo_steps")), background) if undo_redo else {}
	var error = MTStorage.save_resource(self, save_path)
	if !_history_to_restore:
		saved_history = {} # Its steps hold on to removed layers and old images
	if error == OK:
		ProjectsManager.save_thumbnail(self, background)
		MTStorage.sync_web_storage()
		project_saved.emit()
		need_save = false
		return true
	return false


## Saves the project, then packs it with its data folder (paint layers, images, undo history
## pictures) into one zip at [param zip_path], to move or share it (File > Open takes it back).
func pack(zip_path : String) -> bool:
	var unsaved := need_save
	if !save_project():
		return false
	if MTStorage.is_temp_path(save_path):
		need_save = unsaved # Saved only in the app's folder: still not where the user wants it
	var bytes := MTStorage.pack_project(save_path, get_data_files()) # (With the reference images)
	if bytes.is_empty():
		return false
	var file := FileAccess.open(zip_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	MTStorage.sync_web_storage()
	return true

static func project_exists(path:String) -> bool:
	return MTStorage.resource_exists(path)

static func load_project(path:String) -> Project:
	if MTStorage.resource_exists(path):
		var project : Project = MTStorage.load_resource(path, ResourceLoader.CACHE_MODE_REUSE) as Project
		if project == null:
			return null
		# The file may have been moved or copied since it was saved, its data folder is next to it.
		project.move_data_on_path_change = false
		project.save_path = path
		project.move_data_on_path_change = true
		project.layers_container.relink_parents() # (Files don't keep the parent links)
		for layer in project.layers_container.layers:
			layer.parent_project = project
		if project.resources_container: # check for compatibilty
			for resource in project.resources_container.resources:
				resource.parent_project = project
		else:
			project.resources_container = resources_manager.new()
		ShadingBackground.migrate(project)
		project._history_to_restore = !project.saved_history.is_empty()
		return project 
	return null

## Undo steps change the selection through here (the project is saved, the selection isn't).
func set_selection_image(image : Image) -> void:
	selection.set_image(image)

## Turns the saved undo history back into undo steps (needs undo_redo).
func restore_history() -> void:
	if !_history_to_restore or undo_redo == null:
		return
	_history_to_restore = false
	history.restore(saved_history)
	saved_history = {}

## Every layer, children included.
func _all_layers(layers : Array) -> Array:
	var result : Array = []
	for layer in layers:
		result.append(layer)
		result.append_array(_all_layers(layer.children))
	return result

## Deletes the files left in the data folder, e.g. by an earlier unsaved project that used the
## same temporary name. Only for new projects.
func clear_data_folder():
	BackgroundSaver.flush()
	if MTStorage.is_temp_path(save_path):
		MTStorage.clear_dir(project_folder_abs_path)

## The selected pixels (see PixelSelection). Not saved with the project.
var selection : PixelSelection:
	get:
		if _selection == null:
			_selection = PixelSelection.new(self)
		return _selection
var _selection : PixelSelection
