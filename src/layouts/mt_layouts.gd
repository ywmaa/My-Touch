class_name MTLayouts

## Named panel layouts, app-wide (not per project): View > Layouts and the layout.* commands.
## Default, Tablet, Mobile, Photoshop-like, Clip Studio Paint-like and Blender-like are built in and can't be
## deleted or replaced; saved layouts are
## files in the app data (layouts/<name>.tres). The layout in use when the app closes still comes
## back at the next start, whichever it is, and each project keeps its own (ProjectLayouts).

const BUILTIN := ["Default", "Tablet", "Mobile", "Photoshop-like", "Clip Studio Paint-like", "Blender-like"]
## Built-in layouts that are plain layout files (the others adapt to the window in editor.gd).
const BUILTIN_FILES := {
	"photoshop-like": "res://photoshop_like_layout.tres",
	"clip studio paint-like": "res://clip_studio_like_layout.tres",
	"blender-like": "res://blender_like_layout.tres",
}
const FOLDER := "user://layouts"

## Every layout name: the built-in ones first, then the saved ones (sorted).
static func list() -> PackedStringArray:
	var names := PackedStringArray(BUILTIN)
	names.append_array(saved())
	return names

static func saved() -> PackedStringArray:
	var names : Array = []
	for file in DirAccess.get_files_at(FOLDER):
		if file.ends_with(".tres"):
			names.append(file.trim_suffix(".tres"))
	names.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return PackedStringArray(names)

static func _path(layout_name : String) -> String:
	return FOLDER.path_join(MTStorage.sanitize_file_name(layout_name) + ".tres")

static func is_builtin(layout_name : String) -> bool:
	return BUILTIN.any(func(b): return b.to_lower() == layout_name.strip_edges().to_lower())

## Switches to a layout (ends painting mode). False if there's no layout with that name.
static func apply(layout_name : String) -> bool:
	var editor = mt_globals.main_window
	match layout_name.strip_edges().to_lower():
		"default":
			editor.default_mode_switch()
		"tablet":
			editor.touch_mode_switch()
		"mobile":
			editor.graph_only_mode()
		var builtin when BUILTIN_FILES.has(builtin):
			editor.apply_layout_file(BUILTIN_FILES[builtin], builtin)
		_:
			var path := _path(layout_name)
			if !FileAccess.file_exists(path):
				return false
			var saved_layout := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as DockableLayout
			if saved_layout == null:
				return false
			editor.set_painting_mode(false)
			var clone : DockableLayout = saved_layout.clone()
			clone.resource_name = "" # A user layout: kept for the next start like any change
			editor.use_layout(clone)
			editor.view_center()
	return true

## Saves the current layout under a name (replaces a saved layout with that name). Returns the
## name it was saved under, or "" (no name, or a built-in name).
static func save(layout_name : String) -> String:
	layout_name = MTStorage.sanitize_file_name(layout_name.strip_edges())
	if layout_name == "" or is_builtin(layout_name):
		return ""
	var editor = mt_globals.main_window
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var layout_to_save : DockableLayout = editor.get_layout_to_save().clone()
	layout_to_save.resource_name = ""
	if ResourceSaver.save(layout_to_save, _path(layout_name)) != OK:
		return ""
	MTStorage.sync_web_storage()
	return layout_name

static func delete(layout_name : String) -> bool:
	if is_builtin(layout_name) or !FileAccess.file_exists(_path(layout_name)):
		return false
	var error := DirAccess.remove_absolute(_path(layout_name))
	MTStorage.sync_web_storage()
	return error == OK
