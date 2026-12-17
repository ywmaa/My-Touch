class_name MTStorage
## File helpers that work for both regular paths and Android SAF content URIs.
##
## On Android the app only touches its own app-specific storage directly.
## Anything outside of it goes through the system picker (Storage Access Framework),
## which returns "content://" URIs. Godot's FileAccess can read/write those, and for a
## folder (tree) URI it resolves "content://<tree>#sub/dir/file.png" to a file inside
## that folder, creating sub folders on write. DirAccess does not support them.

const CONTENT_PREFIX := "content://"
const GRANTED_FOLDERS_SECTION := "android_storage"
const GRANTED_FOLDERS_KEY := "granted_folders"


static func is_android() -> bool:
	return OS.get_name() == "Android"

static func is_web() -> bool:
	return OS.get_name() == "Web"

static func is_saf(path: String) -> bool:
	return path.begins_with(CONTENT_PREFIX)

## Drafts: unsaved projects with enough work in them, kept automatically in the app's folder
## (works the same on every platform: desktop, Android, web) until saved somewhere or deleted.
const DRAFTS_DIR := "user://drafts"

static func is_draft_path(path: String) -> bool:
	return path.begins_with(DRAFTS_DIR + "/")

static func drafts_dir() -> String:
	DirAccess.make_dir_recursive_absolute(DRAFTS_DIR)
	return DRAFTS_DIR

## A new, unused draft path: "Draft 2026-12-04 14.32 k7q2.mt.tres".
static func new_draft_path() -> String:
	var now := Time.get_datetime_dict_from_system()
	var letters := "abcdefghijkmnpqrstuvwxyz23456789"
	while true:
		var suffix := ""
		for i in 4:
			suffix += letters[randi() % letters.length()]
		var path := "%s/Draft %04d-%02d-%02d %02d.%02d %s%s" % [drafts_dir(), now.year, now.month, now.day, now.hour, now.minute, suffix, PROJECT_EXTENSION]
		if !FileAccess.file_exists(path) and !DirAccess.dir_exists_absolute(path + " Project Data"):
			return path
	return ""

## Every draft project file, newest first.
static func list_drafts() -> PackedStringArray:
	var drafts : Array = []
	for file in DirAccess.get_files_at(drafts_dir()):
		if file.ends_with(PROJECT_EXTENSION):
			drafts.append(drafts_dir() + "/" + file)
	drafts.sort_custom(func(a, b): return FileAccess.get_modified_time(a) > FileAccess.get_modified_time(b))
	return PackedStringArray(drafts)

## Deletes a draft: its file, its data folder and its thumbnail.
static func delete_draft(path: String) -> bool:
	if !is_draft_path(path):
		return false
	BackgroundSaver.flush()
	remove_dir_recursive(path + DATA_FOLDER_SUFFIX)
	DirAccess.remove_absolute(draft_thumbnail_path(path))
	var error := DirAccess.remove_absolute(path)
	if error == OK:
		ProjectLayouts.delete_for(path)
	sync_web_storage()
	return error == OK

## Whether delete_project can delete the saved project at [param path]: not drafts (delete_draft)
## and not files reached through Android's file picker (the app can't delete those).
static func can_delete_project(path: String) -> bool:
	return !is_draft_path(path) and !is_saf(path) and FileAccess.file_exists(path)

## Whether deleted projects go to the system trash (desktop) rather than being gone for good.
static func deletes_to_trash() -> bool:
	return OS.has_feature("pc")

## Deletes a saved project: its file, its data folder (pictures, history) and its thumbnail. On
## desktop the file and folder go to the system trash.
static func delete_project(path: String) -> bool:
	if !can_delete_project(path):
		return false
	BackgroundSaver.flush()
	var data := path + DATA_FOLDER_SUFFIX
	var error : Error
	if deletes_to_trash():
		error = OS.move_to_trash(ProjectSettings.globalize_path(path))
		if error == OK and DirAccess.dir_exists_absolute(data):
			OS.move_to_trash(ProjectSettings.globalize_path(data))
	else:
		remove_dir_recursive(data)
		error = DirAccess.remove_absolute(path)
	if error == OK:
		DirAccess.remove_absolute(thumbnail_path(path))
		ProjectLayouts.delete_for(path)
	sync_web_storage()
	return error == OK

static func draft_thumbnail_path(path: String) -> String:
	return path.trim_suffix(PROJECT_EXTENSION) + ".thumbnail.png"

## Where the thumbnail of the project at [param path] is kept. Drafts keep it next to them (it
## goes with them when deleted); saved projects in the app data, named by the path, so no extra
## file appears in the user's own folders.
static func thumbnail_path(path: String) -> String:
	if is_draft_path(path):
		return draft_thumbnail_path(path)
	return _app_data_dir("thumbnails").path_join(path.md5_text() + ".png")

## The thumbnail saved for the project at [param path], or null.
static func load_thumbnail(path: String) -> Texture2D:
	var file := thumbnail_path(path)
	if !FileAccess.file_exists(file):
		return null
	var image := Image.load_from_file(file)
	return ImageTexture.create_from_image(image) if image and !image.is_empty() else null

## Unsaved projects live in user:// and are deleted when closed.
## Saved projects never use a user:// path (on the web they use the absolute browser storage path).
static func is_temp_path(path: String) -> bool:
	return path.begins_with("user://")

## Absolute path in the app data folder. On the web that is the browser's persistent storage (IndexedDB behind user://).
static func _app_data_dir(sub_dir: String) -> String:
	return OS.get_user_data_dir().path_join(sub_dir)

## Root folder of the in-app file browser on platforms that can't browse the real filesystem.
static func app_root_dir() -> String:
	if is_web():
		return projects_dir()
	return OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS, false).get_base_dir()

## Default folder for saving projects.
static func projects_dir() -> String:
	var dir : String
	if is_web():
		dir = _app_data_dir("projects")
	elif is_android():
		dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS, false)
	else:
		dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if dir == "": # Some systems have no Documents folder configured
		dir = _app_data_dir("projects")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir

## Default folder for exported images.
static func pictures_dir() -> String:
	var dir : String
	if is_web():
		dir = _app_data_dir("exports")
	elif is_android():
		dir = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES, false)
	else:
		dir = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if dir == "":
		dir = _app_data_dir("exports")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir

## Path of [param file_name] inside [param folder] (a local dir or a SAF tree URI).
static func join(folder: String, file_name: String) -> String:
	if is_saf(folder):
		if folder.contains("#"):
			return folder + "/" + file_name
		return folder + "#" + file_name
	return folder.path_join(file_name)

## Parent folder of [param path]. For SAF paths, returns "" when the parent is the tree root
## that can't be expressed as a path.
static func parent_dir(path: String) -> String:
	if is_saf(path):
		var hash_pos := path.find("#")
		if hash_pos == -1:
			return ""
		var slash_pos := path.rfind("/")
		if slash_pos > hash_pos:
			return path.substr(0, slash_pos)
		return path.substr(0, hash_pos)
	return path.get_base_dir()

## Human readable file name, used for titles and when copying files into a project.
static func display_name(path: String) -> String:
	if !is_saf(path):
		return path.get_file()
	var hash_pos := path.find("#")
	if hash_pos != -1:
		return path.substr(hash_pos + 1).get_file()
	# Document URIs look like content://<authority>/document/primary%3APictures%2Fcat.png
	var last := path.get_file().uri_decode()
	last = last.get_file()
	var colon := last.rfind(":")
	if colon != -1:
		last = last.substr(colon + 1)
	return last

## Path to show to the user, SAF URIs are not readable so only their file name is shown.
## Drafts show as "Draft ..." (their folder is the app's, not the user's).
static func display_path(path: String) -> String:
	if is_draft_path(path):
		return path.get_file().trim_suffix(PROJECT_EXTENSION)
	return display_name(path) if is_saf(path) else path

## Removes characters that are not safe in a file name / URI fragment.
static func sanitize_file_name(file_name: String) -> String:
	var result := file_name.validate_filename()
	for c in ["#", "%", "?"]:
		result = result.replace(c, "_")
	return result

static func file_exists(path: String) -> bool:
	return FileAccess.file_exists(path)

static func dir_exists(path: String) -> bool:
	if is_saf(path):
		return false # Can't be listed, callers fall back to known file names.
	return DirAccess.dir_exists_absolute(path)

static func make_dir(path: String) -> void:
	if is_saf(path):
		return # Created automatically when a file is written inside it.
	DirAccess.make_dir_recursive_absolute(path)

## Every file in a folder and its subfolders, as paths relative to it ("history/history 1.png").
## Not for folders shared through the system picker (they can't be listed).
static func list_files_recursive(folder: String, prefix := "") -> PackedStringArray:
	var result := PackedStringArray()
	if !DirAccess.dir_exists_absolute(folder):
		return result
	for file in DirAccess.get_files_at(folder):
		result.append(prefix + file)
	for sub in DirAccess.get_directories_at(folder):
		result.append_array(list_files_recursive(folder.path_join(sub), prefix + sub + "/"))
	return result

## Deletes what's in a folder, subfolders too, keeping the folder itself.
static func clear_dir(folder: String) -> void:
	if !DirAccess.dir_exists_absolute(folder):
		return
	for sub in DirAccess.get_directories_at(folder):
		remove_dir_recursive(folder.path_join(sub))
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))

## Deletes a folder with everything in it.
static func remove_dir_recursive(folder: String) -> void:
	if !DirAccess.dir_exists_absolute(folder):
		return
	clear_dir(folder)
	DirAccess.remove_absolute(folder)

## Copies a file, making the folders it goes in (a data folder's "history/"...).
static func copy_file_making_dirs(from: String, to: String) -> bool:
	make_dir(to.get_base_dir())
	return copy_file(from, to)

## Copies a file using FileAccess, so it works with SAF URIs on both ends.
static func copy_file(from: String, to: String) -> bool:
	if from == to:
		return true
	var data := FileAccess.get_file_as_bytes(from)
	if data.is_empty() and FileAccess.get_open_error() != OK:
		push_error("Could not read " + from)
		return false
	var output := FileAccess.open(to, FileAccess.WRITE)
	if output == null:
		push_error("Could not write " + to)
		return false
	output.store_buffer(data)
	output.close()
	return true

## Returns a file name with a proper image extension for [param path].
## Picked photos often come as URIs without an extension (content://.../image%3A1234),
## so the format is detected from the file header.
static func image_file_name(path: String) -> String:
	var file_name := sanitize_file_name(display_name(path))
	if file_name.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "svg", "tga", "bmp"]:
		return file_name
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return file_name
	var header := file.get_buffer(12)
	file.close()
	var ext := "png"
	if header.size() >= 3 and header[0] == 0xFF and header[1] == 0xD8 and header[2] == 0xFF:
		ext = "jpg"
	elif header.size() >= 12 and header.slice(0, 4).get_string_from_ascii() == "RIFF" and header.slice(8, 12).get_string_from_ascii() == "WEBP":
		ext = "webp"
	elif header.size() >= 2 and header[0] == 0x42 and header[1] == 0x4D:
		ext = "bmp"
	return file_name + "." + ext

## Loads an image from any path, including SAF URIs without an extension.
static func load_image(path: String) -> Image:
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		return null
	var image := Image.new()
	var error : Error
	match image_file_name(path).get_extension().to_lower():
		"jpg", "jpeg": error = image.load_jpg_from_buffer(data)
		"webp": error = image.load_webp_from_buffer(data)
		"svg": error = image.load_svg_from_buffer(data)
		"tga": error = image.load_tga_from_buffer(data)
		"bmp": error = image.load_bmp_from_buffer(data)
		_: error = image.load_png_from_buffer(data)
	return image if error == OK else null

static func _saf_cache_path(path: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://saf_cache")
	return "user://saf_cache/%d.%s" % [path.hash(), path.get_extension()]

## Saves a resource, going through a local temp file for SAF paths.
static func save_resource(resource: Resource, path: String) -> Error:
	if !is_saf(path):
		return ResourceSaver.save(resource, path)
	var temp := _saf_cache_path(path)
	var error := ResourceSaver.save(resource, temp)
	if error != OK:
		return error
	var copied := copy_file(temp, path)
	DirAccess.remove_absolute(temp)
	return OK if copied else ERR_FILE_CANT_WRITE

static func resource_exists(path: String) -> bool:
	if is_saf(path):
		return FileAccess.file_exists(path)
	return ResourceLoader.exists(path)

## Loads a resource, going through a local temp file for SAF paths.
static func load_resource(path: String, cache_mode: ResourceLoader.CacheMode = ResourceLoader.CACHE_MODE_REUSE) -> Resource:
	if !is_saf(path):
		return ResourceLoader.load(path, "", cache_mode)
	var temp := _saf_cache_path(path)
	if !copy_file(path, temp):
		return null
	var resource := ResourceLoader.load(temp, "", ResourceLoader.CACHE_MODE_IGNORE)
	DirAccess.remove_absolute(temp)
	return resource


# -----------------------------------------------------------------------
#                    Android system picker (SAF)
# -----------------------------------------------------------------------

class _PickerWaiter extends RefCounted:
	signal done(paths: PackedStringArray)
	func on_result(status: bool, paths: PackedStringArray, _filter_index: int = 0) -> void:
		done.emit(paths if status else PackedStringArray())

static func _show_picker(title: String, mode: DisplayServer.FileDialogMode, filters: PackedStringArray, current_dir: String = "") -> PackedStringArray:
	var waiter := _PickerWaiter.new()
	var error := DisplayServer.file_dialog_show(title, current_dir, "", false, mode, filters, waiter.on_result)
	if error != OK:
		return PackedStringArray()
	return await waiter.done

## Lets the user pick files anywhere through the system picker.
## Only the picked files are shared with the app.
static func pick_files(filters: PackedStringArray, multiple: bool = true) -> PackedStringArray:
	if is_web():
		return await web_pick_files(filters, multiple)
	var mode := DisplayServer.FILE_DIALOG_MODE_OPEN_FILES if multiple else DisplayServer.FILE_DIALOG_MODE_OPEN_FILE
	return await _show_picker("Open", mode, filters)

## Asks the user for access to one folder. Returns its tree URI, or "" if canceled.
## The access is persisted, so the folder stays usable after restarting the app.
static func pick_folder(current_dir: String = "") -> String:
	var paths := await _show_picker("Select Folder", DisplayServer.FILE_DIALOG_MODE_OPEN_DIR, PackedStringArray(), current_dir)
	if paths.is_empty():
		return ""
	var tree := paths[0]
	persist_folder_access(tree)
	return tree

static func persist_folder_access(tree: String) -> void:
	if Engine.has_singleton("AndroidRuntime"):
		Engine.get_singleton("AndroidRuntime").updatePersistableUriPermission(tree, true)
	var folders : Array = get_granted_folders()
	if !folders.has(tree):
		folders.append(tree)
		_config().set_value(GRANTED_FOLDERS_SECTION, GRANTED_FOLDERS_KEY, folders)

static func get_granted_folders() -> Array:
	return _config().get_value(GRANTED_FOLDERS_SECTION, GRANTED_FOLDERS_KEY, [])

## Splits "content://<authority>/tree/<id>" or ".../document/<id>" into [authority, id].
static func _uri_authority_and_id(uri: String, kind: String) -> PackedStringArray:
	var rest := uri.trim_prefix(CONTENT_PREFIX).get_slice("#", 0)
	var authority := rest.get_slice("/", 0)
	var marker := "/" + kind + "/"
	var pos := rest.rfind(marker)
	if pos == -1:
		return PackedStringArray()
	return PackedStringArray([authority, rest.substr(pos + marker.length()).uri_decode()])

## Maps a single picked document to a path inside a granted folder, so files next to it
## (like a project's data folder) are reachable too. Returns "" if no granted folder contains it.
static func document_to_tree_path(document: String) -> String:
	var doc := _uri_authority_and_id(document, "document")
	if doc.is_empty():
		return ""
	for tree in get_granted_folders():
		var tree_parts := _uri_authority_and_id(tree, "tree")
		if tree_parts.is_empty() or tree_parts[0] != doc[0]:
			continue
		if doc[1].begins_with(tree_parts[1] + "/"):
			return tree + "#" + doc[1].substr(tree_parts[1].length() + 1)
	return ""

## Local path hint for the folder containing [param document], used as the picker's start folder.
static func document_parent_hint(document: String) -> String:
	var doc := _uri_authority_and_id(document, "document")
	if doc.is_empty() or !doc[1].begins_with("primary:"):
		return ""
	return "/storage/emulated/0/" + doc[1].trim_prefix("primary:").get_base_dir()

## Opens a project picked with the system picker. Projects need their data folder, so if the
## project is not inside a granted folder the user is asked for access to its folder.
static func pick_project_files(multiple: bool = true) -> PackedStringArray:
	var result := PackedStringArray()
	var documents := await pick_files(PackedStringArray(), multiple)
	for document in documents:
		var path := document_to_tree_path(document)
		if path == "":
			await _show_message("Grant Folder Access", "Select the folder that contains \"%s\" so its project data can be loaded." % display_name(document))
			await pick_folder(document_parent_hint(document))
			path = document_to_tree_path(document)
		if path == "":
			await _show_message("Load failed!", "The selected folder does not contain \"%s\"." % display_name(document))
			continue
		result.append(path)
	return result

static func _show_message(title: String, text: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = title
	dialog.dialog_text = text
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(400, 150)
	_globals().main_window.add_child(dialog)
	dialog.popup_centered()
	await dialog.visibility_changed
	dialog.queue_free()

# Autoloads aren't known at compile time of global classes in every context, look it up instead.
static func _globals() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("/root/mt_globals")

static func _config() -> ConfigFile:
	return _globals().config


# -----------------------------------------------------------------------
#          Project packages (.zip with the project and its data)
# -----------------------------------------------------------------------

const PROJECT_EXTENSION := ".mt.tres"
const DATA_FOLDER_SUFFIX := " Project Data"

## Packs a saved project and its data folder into a zip, for downloading or sharing.
## [param known_files]: the data files to take when the folder can't be listed (a folder shared
## through the system picker); its undo history pictures are found by trying their names.
static func pack_project(project_path: String, known_files := PackedStringArray()) -> PackedByteArray:
	var project_name := display_name(project_path)
	var data_folder := project_path + DATA_FOLDER_SUFFIX
	var temp := "user://_project_package.zip"
	var packer := ZIPPacker.new()
	if packer.open(temp) != OK:
		return PackedByteArray()
	packer.start_file(project_name)
	packer.write_file(FileAccess.get_file_as_bytes(project_path))
	packer.close_file()
	var files := list_files_recursive(data_folder) if dir_exists(data_folder) else known_data_files(data_folder, known_files)
	for file in files:
		packer.start_file(project_name + DATA_FOLDER_SUFFIX + "/" + file)
		packer.write_file(FileAccess.get_file_as_bytes(data_folder.path_join(file)))
		packer.close_file()
	packer.close()
	var bytes := FileAccess.get_file_as_bytes(temp)
	DirAccess.remove_absolute(temp)
	return bytes

## The files of [param data_folder] (relative paths) among [param known_files] and the undo
## history pictures ("history/history N.png", or at the top for projects saved before the history
## had its folder; tried until 20 names in a row are missing). For folders that can't be listed.
## The timelapse frames too (see Timelapse).
static func known_data_files(data_folder: String, known_files: PackedStringArray) -> PackedStringArray:
	var files := PackedStringArray()
	for file in known_files:
		if FileAccess.file_exists(data_folder.path_join(file)) and !files.has(file):
			files.append(file)
	for folder in [Project.HISTORY_FOLDER + "/", ""]:
		var missing := 0
		var index := 1
		while missing < 20:
			var file := "%s%s%d.png" % [folder, ProjectHistory.IMAGE_PREFIX, index]
			if FileAccess.file_exists(data_folder.path_join(file)):
				files.append(file)
				missing = 0
			else:
				missing += 1
			index += 1
	files.append_array(Timelapse.frame_files(Timelapse.count_frames(data_folder)))
	return files

## Extracts a project package into [param dest_dir], renaming it if a project with that name exists.
## Returns the extracted project path, or "" if the zip has no project.
static func unpack_project(zip_path: String, dest_dir: String) -> String:
	if dest_dir == "":
		push_error("No folder to unpack the project to")
		return ""
	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		return ""
	var entries := reader.get_files()
	var project_file := ""
	for entry in entries:
		if entry.ends_with(PROJECT_EXTENSION) and !entry.contains("/"):
			project_file = entry
			break
	if project_file == "":
		reader.close()
		return ""
	# Pick a name that doesn't overwrite an existing project
	var base_name := project_file.trim_suffix(PROJECT_EXTENSION)
	var new_name := project_file
	var count := 1
	while FileAccess.file_exists(dest_dir.path_join(new_name)) or DirAccess.dir_exists_absolute(dest_dir.path_join(new_name + DATA_FOLDER_SUFFIX)):
		new_name = "%s (%d)%s" % [base_name, count, PROJECT_EXTENSION]
		count += 1
	DirAccess.make_dir_recursive_absolute(dest_dir.path_join(new_name + DATA_FOLDER_SUFFIX))
	for entry in entries:
		var target : String
		if entry == project_file:
			target = new_name
		elif entry.begins_with(project_file + DATA_FOLDER_SUFFIX + "/"):
			if entry.ends_with("/"):
				continue # Folder entry
			# Its place in the data folder ("history/history 1.png"), each part made a safe name
			var parts := Array(entry.trim_prefix(project_file + DATA_FOLDER_SUFFIX + "/").split("/", false))
			parts = parts.filter(func(p): return p != ".." and p != ".").map(func(p): return sanitize_file_name(p))
			if parts.is_empty():
				continue
			target = new_name + DATA_FOLDER_SUFFIX + "/" + "/".join(parts)
			DirAccess.make_dir_recursive_absolute(dest_dir.path_join(target).get_base_dir())
		else:
			continue
		var output := FileAccess.open(dest_dir.path_join(target), FileAccess.WRITE)
		if output:
			output.store_buffer(reader.read_file(entry))
			output.close()
	reader.close()
	sync_web_storage()
	return dest_dir.path_join(new_name)

## Where project packages get unpacked when opened.
static func package_dest_dir(zip_path: String) -> String:
	if is_web() or is_android() or is_saf(zip_path) or zip_path.begins_with("/tmp"):
		return projects_dir()
	return zip_path.get_base_dir() # Desktop: next to the zip


# -----------------------------------------------------------------------
#                    Web (browser file picker / downloads)
# -----------------------------------------------------------------------

## Browser storage is written to IndexedDB asynchronously, flush it after saving.
static func sync_web_storage() -> void:
	if is_web():
		JavaScriptBridge.force_fs_sync()

const _WEB_PICKER_JS := """
window.mtPickFiles = function(accept, multiple, onFile, onDone) {
	var input = document.createElement('input');
	input.type = 'file';
	input.accept = accept;
	input.multiple = multiple;
	input.style.display = 'none';
	var finished = false;
	var finish = function() {
		if (finished) return;
		finished = true;
		input.remove();
		onDone();
	};
	input.addEventListener('change', async function() {
		for (var i = 0; i < input.files.length; i++) {
			var file = input.files[i];
			onFile(file.name, await file.arrayBuffer());
		}
		finish();
	});
	input.addEventListener('cancel', finish);
	document.body.appendChild(input);
	input.click();
};
"""

class _WebPickerWaiter extends RefCounted:
	signal done(paths: PackedStringArray)
	var paths := PackedStringArray()
	var folder : String
	# Keep the JS callbacks alive while the picker is open
	var on_file_callback : JavaScriptObject
	var on_done_callback : JavaScriptObject
	func on_file(args: Array) -> void:
		var file_path := folder.path_join(MTStorage.sanitize_file_name(str(args[0])))
		var output := FileAccess.open(file_path, FileAccess.WRITE)
		if output:
			output.store_buffer(JavaScriptBridge.js_buffer_to_packed_byte_array(args[1]))
			output.close()
			paths.append(file_path)
	func on_done(_args: Array) -> void:
		done.emit(paths)

## "*.png,*.jpg;PNG Image" filters to the browser's ".png,.jpg" accept list.
static func _filters_to_accept(filters: PackedStringArray) -> String:
	var extensions : PackedStringArray = []
	for f in filters:
		for pattern in f.get_slice(";", 0).split(","):
			extensions.append(pattern.strip_edges().trim_prefix("*"))
	return ",".join(extensions)

## Opens the browser's file picker. Picked files are copied to the in-memory /tmp folder
## (not the persistent storage) and their paths returned.
static func web_pick_files(filters: PackedStringArray, multiple: bool) -> PackedStringArray:
	if JavaScriptBridge.eval("typeof window.mtPickFiles") != "function":
		JavaScriptBridge.eval(_WEB_PICKER_JS, true)
	var waiter := _WebPickerWaiter.new()
	waiter.folder = "/tmp/mt_uploads/%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(waiter.folder)
	waiter.on_file_callback = JavaScriptBridge.create_callback(waiter.on_file)
	waiter.on_done_callback = JavaScriptBridge.create_callback(waiter.on_done)
	var window = JavaScriptBridge.get_interface("window") # Untyped, mtPickFiles is a JS function
	window.mtPickFiles(_filters_to_accept(filters), multiple, waiter.on_file_callback, waiter.on_done_callback)
	return await waiter.done

## Uploads project packages and unpacks them into the browser storage.
static func web_pick_projects(multiple: bool) -> PackedStringArray:
	var result := PackedStringArray()
	for zip in await web_pick_files(PackedStringArray(["*.zip;My Touch project package"]), multiple):
		var project := unpack_project(zip, projects_dir())
		if project == "":
			await _show_message("Load failed!", "\"%s\" is not a My Touch project package." % zip.get_file())
			continue
		result.append(project)
	return result

static func _mime_type(file_name: String) -> String:
	match file_name.get_extension().to_lower():
		"png": return "image/png"
		"jpg", "jpeg": return "image/jpeg"
		"webp": return "image/webp"
		"zip": return "application/zip"
	return "application/octet-stream"

## Sends data to the browser as a file download.
static func web_download(data: PackedByteArray, file_name: String) -> void:
	JavaScriptBridge.download_buffer(data, file_name, _mime_type(file_name))

static var _pending_downloads : PackedStringArray = []

## The file dialog asks for [param path] to be downloaded once the caller has saved it.
static func request_download(path: String) -> void:
	if !_pending_downloads.has(path):
		_pending_downloads.append(path)

## Called after saving [param path]; downloads it if the user chose "Download…".
## Projects are downloaded as a package with their data folder.
static func finish_save(path: String) -> void:
	sync_web_storage()
	if !is_web() or !_pending_downloads.has(path):
		return
	_pending_downloads.erase(path)
	if path.ends_with(PROJECT_EXTENSION):
		web_download(pack_project(path), display_name(path).trim_suffix(PROJECT_EXTENSION) + ".zip")
	else:
		web_download(FileAccess.get_file_as_bytes(path), display_name(path))
