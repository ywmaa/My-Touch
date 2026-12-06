class_name ProjectHistory
extends RefCounted

## The project's undo history, recorded so it can be saved with the project. Every change goes
## through here instead of straight to project.undo_redo (same calls: create_action, add_do_method,
## add_undo_property, commit_action...). The changes still run through Godot's UndoRedo as before;
## alongside, each step is written down as plain data ("ops") when it can be:
##   ["call", resource, "method", [args]]   a method of a layer, the project, a stroke list...
##   ["set", resource, "property", value]
## A step can be saved when everything it touches is a Resource of the project (they're saved in
## the same file, so they stay the same objects) and its values are plain data, Resources or
## Images. Steps made of other things (lambdas, nodes) still undo, but the saved history stops at
## them. Images in steps are saved as "history N.png" files in the project's data folder.
## On load the saved steps become UndoRedo actions again, with the undo / redo position where it was.

## Saved as project.saved_history = {"version", "current", "steps": [{name, do, undo}]}.
const VERSION := 1
const IMAGE_KEY := "history_image"
## The project itself, in saved steps: a file can't refer to its own main resource (it would be
## saved as a copy).
const PROJECT_KEY := "history_project"
const IMAGE_PREFIX := "history "

## While true, the ops of loaded steps don't run (the history is being rebuilt).
static var _replaying_silently := false

var _project_ref : WeakRef
## One entry per UndoRedo action: {name, do: [ops], undo: [ops], savable: bool}.
var steps : Array = []
## The action being built (create_action ... commit_action), nested ones go into it.
var _open : Dictionary = {}
var _open_depth := 0
## Outer steps while a group (one undo step made of many) records on its own.
var _group_stack : Array = []

func _init(project : Project):
	_project_ref = weakref(project)

var project : Project:
	get: return _project_ref.get_ref()

var undo_redo : UndoRedo:
	get: return project.undo_redo if project else null

# ---------------------------------------------------------------------------------------------
# Recording, with UndoRedo's calls

func create_action(action_name : String, merge_mode := UndoRedo.MERGE_DISABLE) -> void:
	if _open_depth == 0: # (UndoRedo won't tell its position while an action is open)
		_open = {"name": action_name, "merge": merge_mode, "do": [], "undo": [], "savable": true,
			"before": undo_redo.get_current_action()}
	undo_redo.create_action(action_name, merge_mode)
	_open_depth += 1

func add_do_method(callable : Callable) -> void:
	undo_redo.add_do_method(callable)
	_add_op("do", _call_op(callable))

func add_undo_method(callable : Callable) -> void:
	undo_redo.add_undo_method(callable)
	_add_op("undo", _call_op(callable))

func add_do_property(object : Object, property : StringName, value) -> void:
	undo_redo.add_do_property(object, property, value)
	_add_op("do", _set_op(object, property, value))

func add_undo_property(object : Object, property : StringName, value) -> void:
	undo_redo.add_undo_property(object, property, value)
	_add_op("undo", _set_op(object, property, value))

func add_do_reference(object : Object) -> void:
	undo_redo.add_do_reference(object)

func add_undo_reference(object : Object) -> void:
	undo_redo.add_undo_reference(object)

func commit_action(execute := true) -> void:
	_open_depth -= 1
	if _open_depth > 0: # Nested: Godot folds it into the outer action
		undo_redo.commit_action(execute)
		return
	undo_redo.commit_action(execute)
	_record(_open, _open.before)
	_open = {}

## One action from ready-made callables and the ops that do the same (groups).
func commit_step(action_name : String, do_call : Callable, undo_call : Callable, reference : Object,
		do_ops : Array, undo_ops : Array, savable : bool) -> void:
	var before := undo_redo.get_current_action()
	undo_redo.create_action(action_name)
	undo_redo.add_do_method(do_call)
	undo_redo.add_undo_method(undo_call)
	if reference:
		undo_redo.add_do_reference(reference)
	undo_redo.commit_action(false) # Already done
	_record({"name": action_name, "merge": UndoRedo.MERGE_DISABLE, "do": do_ops, "undo": undo_ops, "savable": savable}, before)

func _add_op(list : String, op) -> void:
	if _open.is_empty():
		return
	if op == null:
		_open.savable = false
	else:
		_open[list].append(op)

func _record(step : Dictionary, before : int) -> void:
	var after := undo_redo.get_current_action()
	if after == before and after >= 0 and after < steps.size(): # Merged into the last action
		var last : Dictionary = steps[after]
		if step.merge == UndoRedo.MERGE_ALL:
			last.do.append_array(step.do)
			last.undo.append_array(step.undo)
		else: # MERGE_ENDS: the first undo, the last do
			last.do = step.do
		last.savable = last.savable and step.savable
		return
	# Anything after it was undone and is gone now (as in UndoRedo)
	while steps.size() < after:
		steps.append({"name": "", "do": [], "undo": [], "savable": false}) # Not recorded here
	steps.resize(maxi(after, 0))
	steps.append({"name": step.name, "do": step.do, "undo": step.undo, "savable": step.savable})

## ["call", target, method, args] or null when it can't be saved.
static func _call_op(callable : Callable):
	# Bound methods count as custom callables too: a lambda is told apart by its name, which
	# isn't a method of the object
	if !callable.is_valid() or callable.get_unbound_arguments_count() > 0:
		return null
	var target := callable.get_object()
	var args := callable.get_bound_arguments()
	if !(target is Resource) or !target.has_method(callable.get_method()) or !_savable(args):
		return null
	return ["call", target, String(callable.get_method()), args]

static func _set_op(object : Object, property : StringName, value):
	if !(object is Resource) or !_savable(value):
		return null
	return ["set", object, String(property), value]

static func _savable(value) -> bool:
	match typeof(value):
		TYPE_OBJECT:
			return value == null or value is Resource
		TYPE_ARRAY:
			return (value as Array).all(_savable)
		TYPE_DICTIONARY:
			return (value as Dictionary).keys().all(_savable) and (value as Dictionary).values().all(_savable)
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return false
	return true

## Forgets every step (UndoRedo's too).
func clear() -> void:
	if undo_redo:
		undo_redo.clear_history()
	steps.clear()

# ---------------------------------------------------------------------------------------------
# Groups: many changes recorded as one step (see CommandRegistry.UndoGroup)

## The steps from here on are kept apart, until end_group gives them back.
func begin_group() -> void:
	_group_stack.push_back(steps)
	steps = []

## The steps recorded since begin_group (the outer ones are back).
func end_group() -> Array:
	var recorded := steps
	steps = _group_stack.pop_back() if !_group_stack.is_empty() else []
	return recorded

## Ops doing / undoing the first `count` steps in one go.
static func combine(group_steps : Array, count : int) -> Dictionary:
	var result := {"do": [], "undo": [], "savable": true}
	for i in mini(count, group_steps.size()):
		result.do.append_array(group_steps[i].do)
		result.savable = result.savable and group_steps[i].savable
	for i in range(mini(count, group_steps.size()) - 1, -1, -1): # The last change is undone first
		result.undo.append_array(group_steps[i].undo)
	return result

# ---------------------------------------------------------------------------------------------
# Saving and loading

static func run_ops(ops : Array) -> void:
	if _replaying_silently:
		return
	for op in ops:
		var target : Object = op[1]
		if !is_instance_valid(target):
			continue
		match op[0]:
			"call":
				target.callv(op[2], op[3])
			"set":
				target.set(op[2], op[3])

## The steps to save: the ones around the current position, up to `max_steps`, and never past
## one that can't be saved (the history would have a gap). {} when there's nothing to keep.
func to_saved(max_steps : int, background := false) -> Dictionary:
	if max_steps <= 0 or undo_redo == null or !_group_stack.is_empty() or !_open.is_empty():
		return {}
	if steps.size() != undo_redo.get_history_count():
		push_warning("Undo history not saved: some changes didn't go through ProjectHistory")
		return {}
	var current := undo_redo.get_current_action() # The last step done (-1: none)
	var first := current + 1
	while first > 0 and steps[first - 1].savable and current - first + 1 < max_steps:
		first -= 1
	var last := current
	while last + 1 < steps.size() and steps[last + 1].savable and last - first + 1 < max_steps:
		last += 1
	if last < first:
		return {}
	var used_files := {}
	var saved_steps : Array = []
	for i in range(first, last + 1):
		saved_steps.append({"name": steps[i].name,
			"do": _externalize(steps[i].do, used_files, background),
			"undo": _externalize(steps[i].undo, used_files, background)})
	_remove_unused_images(used_files)
	return {"version": VERSION, "current": current - first, "steps": saved_steps}

## A copy of the ops with each Image replaced by {history_image: file} (written once) and the
## project by {history_project: true}.
func _externalize(value, used_files : Dictionary, background := false):
	if value is Project and value == project:
		return {PROJECT_KEY: true}
	if value is Image:
		var image : Image = value
		var file : String = image.get_meta("history_file", "")
		var folder := project.project_folder_abs_path.path_join(Project.HISTORY_FOLDER)
		if file == "" or !(FileAccess.file_exists(folder + "/" + file) or BackgroundSaver.is_pending(folder + "/" + file)):
			file = _unused_image_file(folder, used_files)
			MTStorage.make_dir(folder)
			if background:
				BackgroundSaver.save_png(image, folder + "/" + file) # Undo images never change
			else:
				image.save_png(folder + "/" + file)
			image.set_meta("history_file", file)
		used_files[file] = true
		return {IMAGE_KEY: file}
	if value is Array:
		var copy := []
		for item in value:
			copy.append(_externalize(item, used_files, background))
		return copy
	if value is Dictionary:
		var copy := {}
		for key in value:
			copy[key] = _externalize(value[key], used_files, background)
		return copy
	return value

func _unused_image_file(folder : String, used_files : Dictionary) -> String:
	var index := 1
	while true:
		var candidate := "%s%d.png" % [IMAGE_PREFIX, index]
		if !used_files.has(candidate) and !FileAccess.file_exists(folder + "/" + candidate) \
				and !BackgroundSaver.is_pending(folder + "/" + candidate):
			return candidate
		index += 1
	return ""

## Deletes history pictures no saved step uses, in the history folder and at the top of the data
## folder (where projects saved before the history folder kept them: they're written again in it).
func _remove_unused_images(used_files : Dictionary) -> void:
	var history_folder := project.project_folder_abs_path.path_join(Project.HISTORY_FOLDER)
	for folder in [history_folder, project.project_folder_abs_path]:
		if !DirAccess.dir_exists_absolute(folder):
			continue
		for file in DirAccess.get_files_at(folder):
			if _is_history_file(file) and (!used_files.has(file) or folder != history_folder):
				DirAccess.remove_absolute(folder + "/" + file)

## "history 12.png" exactly: not a paint layer's file whose layer is named "history...".
static func _is_history_file(file : String) -> bool:
	return file.begins_with(IMAGE_PREFIX) and file.ends_with(".png") \
		and file.trim_prefix(IMAGE_PREFIX).trim_suffix(".png").is_valid_int()

## Rebuilds the UndoRedo actions from a saved history, with the position where it was.
func restore(saved : Dictionary) -> bool:
	if saved.is_empty() or int(saved.get("version", 0)) > VERSION or undo_redo == null:
		return false
	var saved_steps : Array = saved.get("steps", [])
	var current := clampi(int(saved.get("current", -1)), -1, saved_steps.size() - 1)
	undo_redo.clear_history(false)
	steps.clear()
	_replaying_silently = true # The project is already in the saved state: only the actions are wanted
	for saved_step in saved_steps:
		var do_ops : Array = _internalize(saved_step.get("do", []))
		var undo_ops : Array = _internalize(saved_step.get("undo", []))
		undo_redo.create_action(str(saved_step.get("name", "")))
		undo_redo.add_do_method(ProjectHistory.run_ops.bind(do_ops))
		undo_redo.add_undo_method(ProjectHistory.run_ops.bind(undo_ops))
		undo_redo.commit_action(false)
		steps.append({"name": str(saved_step.get("name", "")), "do": do_ops, "undo": undo_ops, "savable": true})
	for i in saved_steps.size() - 1 - current: # The steps that were undone: undone again, silently
		undo_redo.undo()
	_replaying_silently = false
	return true

func _internalize(value):
	if value is Dictionary and value.size() == 1 and value.has(PROJECT_KEY):
		return project
	if value is Dictionary and value.size() == 1 and value.has(IMAGE_KEY):
		var file : String = value[IMAGE_KEY]
		var path := project.data_file_path(Project.HISTORY_FOLDER, file, true)
		var image := Image.load_from_file(path)
		if image and path.get_base_dir().get_file() == Project.HISTORY_FOLDER:
			image.set_meta("history_file", file) # (Else written in the history folder on the next save)
		return image
	if value is Array:
		var copy := []
		for item in value:
			copy.append(_internalize(item))
		return copy
	if value is Dictionary:
		var copy := {}
		for key in value:
			copy[key] = _internalize(value[key])
		return copy
	return value
