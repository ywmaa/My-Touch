class_name ProjectLayouts

## Each project's last panel layout, kept in the app's data (not the project file), so it comes
## back with the project without the project being saved: user://project_layouts/<md5 of the
## project's path>.tres. Open projects also keep theirs in memory, for switching between tabs.
## New projects nobody saved yet (not drafts) are only kept in memory: their paths
## (user://unnamed.mt.tres) come back for other new projects.

const FOLDER := "user://project_layouts"

static var _in_memory : Dictionary = {} # Project -> DockableLayout

static func _has_own_path(project : Project) -> bool:
	return project.save_path != "" and (!MTStorage.is_temp_path(project.save_path) or MTStorage.is_draft_path(project.save_path))

static func _file(project : Project) -> String:
	return _file_for(project.save_path)

static func _file_for(path : String) -> String:
	return "%s/%s.tres" % [FOLDER, path.md5_text()]

## Stores a copy of the layout as the project's.
static func remember(project : Project, layout : DockableLayout) -> void:
	if project == null or layout == null:
		return
	var copy := layout.clone()
	_in_memory[project] = copy
	if !_has_own_path(project):
		return
	DirAccess.make_dir_recursive_absolute(FOLDER)
	ResourceSaver.save(copy, _file(project))

## A copy of the project's last layout, or null if it never had one.
static func recall(project : Project) -> DockableLayout:
	if project == null:
		return null
	var stored : DockableLayout = _in_memory.get(project)
	if stored == null and _has_own_path(project) and FileAccess.file_exists(_file(project)):
		stored = ResourceLoader.load(_file(project), "", ResourceLoader.CACHE_MODE_IGNORE) as DockableLayout
	return stored.clone() if stored else null

## A closed project no longer needs its in-memory copy (the file stays).
static func forget(project : Project) -> void:
	_in_memory.erase(project)

## The project at [param path] was deleted: its stored layout goes too (nothing else finds it).
static func delete_for(path : String) -> void:
	if FileAccess.file_exists(_file_for(path)):
		DirAccess.remove_absolute(_file_for(path))
