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
##
## The steps are also kept as a tree. A change made after undoing doesn't throw the undone steps
## away (UndoRedo does): they stay a branch hanging from the step before them, and jump_to() goes
## to any step of the tree, back along the current line with undo, then down the other branch by
## running its ops again. Changes that can't be written down keep their callables as ops
## (["callable", c] and "set" on any object), so in this session every step can be replayed; only
## saving needs plain data.

## Saved as project.saved_history = {"version", "current", "steps": [{name, do, undo}],
## "branches": [{name, do, undo, parent}]}. A branch's parent is an index in steps, or
## steps.size() + an index in branches, or -1: before the first saved step. (Older versions of
## the app ignore "branches", so the version stays 1.)
const VERSION := 1
const IMAGE_KEY := "history_image"
## The project itself, in saved steps: a file can't refer to its own main resource (it would be
## saved as a copy).
const PROJECT_KEY := "history_project"
const IMAGE_PREFIX := "history "
## Steps kept off the current line (undone, then replaced). Past it the oldest go: they may hold
## big images (paint regions).
const MAX_BRANCH_STEPS := 300
## The tree's root: the project before the first step.
const ROOT_ID := 0

## While true, the ops of loaded steps don't run (the history is being rebuilt).
static var _replaying_silently := false

var _project_ref : WeakRef
## The current line, one entry per UndoRedo action (steps after the current one can be redone).
## Each is a node of the tree: {id, name, do: [ops], undo: [ops], savable, replayable, parent,
## children: [ids], last: the child last on the current line, time, owned: an Object to free with
## it}.
var steps : Array = []
## Every node of the tree by id, the root included (only steps recorded outside groups).
var _nodes : Dictionary = {}
var _next_id := 1
## Goes up with every change to the tree or the current line (the History panel redraws).
var revision := 0
## The action being built (create_action ... commit_action), nested ones go into it.
var _open : Dictionary = {}
var _open_depth := 0
## Outer steps while a group (one undo step made of many) records on its own.
var _group_stack : Array = []

func _init(project : Project):
	_project_ref = weakref(project)
	_reset_tree()

func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		# Inline: Godot 4.8 can't call this script's methods while it's being deleted
		for node in _nodes.values():
			var owned = node.get("owned")
			if is_instance_valid(owned) and !(owned is RefCounted):
				owned.free()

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
	_add_call("do", callable)

func add_undo_method(callable : Callable) -> void:
	undo_redo.add_undo_method(callable)
	_add_call("undo", callable)

func add_do_property(object : Object, property : StringName, value) -> void:
	undo_redo.add_do_property(object, property, value)
	_add_set("do", object, property, value)

func add_undo_property(object : Object, property : StringName, value) -> void:
	undo_redo.add_undo_property(object, property, value)
	_add_set("undo", object, property, value)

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
	# UndoRedo frees a reference that isn't RefCounted when the action is cut off, but the step
	# stays in the tree and may be replayed: then the tree frees it, when the step goes.
	if reference is RefCounted:
		undo_redo.add_do_reference(reference)
	undo_redo.commit_action(false) # Already done
	var step := {"name": action_name, "merge": UndoRedo.MERGE_DISABLE, "savable": savable,
		"owned": reference if reference and !(reference is RefCounted) else null}
	if savable:
		step.do = do_ops
		step.undo = undo_ops
	else: # The ops may be missing changes: replayed with the callables
		step.do = [["callable", do_call]]
		step.undo = [["callable", undo_call]]
	_record(step, before)

func _add_call(list : String, callable : Callable) -> void:
	var op = _call_op(callable)
	if op == null:
		_add_op(list, ["callable", callable], false)
	else:
		_add_op(list, op, true)

func _add_set(list : String, object : Object, property : StringName, value) -> void:
	var op = _set_op(object, property, value)
	if op == null:
		_add_op(list, ["set", object, String(property), value], false)
	else:
		_add_op(list, op, true)

func _add_op(list : String, op : Array, savable : bool) -> void:
	if _open.is_empty():
		return
	_open[list].append(op)
	if !savable:
		_open.savable = false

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
		if step.get("owned"):
			_free_object(step.owned)
		revision += 1
		return
	# Anything after it was undone is gone from UndoRedo now; in the tree it stays as a branch
	while steps.size() < after: # Not recorded here: can't be replayed
		_append_step({"name": "", "do": [], "undo": [], "savable": false, "replayable": false})
	steps.resize(maxi(after, 0))
	_append_step(step)
	_prune()
	revision += 1

## Makes [param step] a node of the tree (outside groups) after the last step of the line.
func _append_step(step : Dictionary) -> void:
	var node := {"id": -1, "name": step.name, "do": step.do, "undo": step.undo,
		"savable": step.savable, "replayable": step.get("replayable", true), "parent": -1,
		"children": [], "last": -1, "time": Time.get_unix_time_from_system(), "owned": step.get("owned")}
	if _group_stack.is_empty():
		var parent : Dictionary = steps.back() if !steps.is_empty() else _nodes[ROOT_ID]
		node.id = _next_id
		_next_id += 1
		node.parent = parent.id
		parent.children.append(node.id)
		parent.last = node.id
		_nodes[node.id] = node
	steps.append(node)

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
	_reset_tree()

func _reset_tree() -> void:
	for node in _nodes.values():
		_free_owned(node)
	steps.clear()
	_nodes = {ROOT_ID: {"id": ROOT_ID, "name": "", "children": [], "last": -1, "parent": -1,
		"replayable": true, "savable": true}}
	_next_id = ROOT_ID + 1
	revision += 1

func _free_owned(node : Dictionary) -> void:
	if node.get("owned"):
		_free_object(node.owned)
		node.owned = null

static func _free_object(object) -> void:
	if is_instance_valid(object) and !(object is RefCounted):
		object.free()

## Drops the oldest steps off the current line (leaves first) while there are too many.
func _prune() -> void:
	var on_line := {ROOT_ID: true}
	for step in steps:
		on_line[step.id] = true
	var off_line : Array = _nodes.values().filter(func(node): return !on_line.has(node.id))
	if off_line.size() <= MAX_BRANCH_STEPS:
		return
	off_line.sort_custom(func(a, b): return a.time < b.time)
	var to_remove := off_line.size() - MAX_BRANCH_STEPS
	while to_remove > 0:
		var removed_any := false
		for node in off_line:
			if to_remove == 0:
				break
			if _nodes.has(node.id) and node.children.is_empty():
				_remove_node(node)
				to_remove -= 1
				removed_any = true
		if !removed_any:
			break

func _remove_node(node : Dictionary) -> void:
	var parent : Dictionary = _nodes.get(node.parent, {})
	if !parent.is_empty():
		parent.children.erase(node.id)
		if parent.last == node.id:
			parent.last = parent.children.back() if !parent.children.is_empty() else -1
	_free_owned(node)
	_nodes.erase(node.id)

# ---------------------------------------------------------------------------------------------
# The tree: browsing it and going to any step

## The node with this id ({} when it's gone). ROOT_ID: the project before the first step.
func get_step(id : int) -> Dictionary:
	return _nodes.get(id, {})

## The id of the last step done (ROOT_ID: none).
func get_current_id() -> int:
	var current := undo_redo.get_current_action() if undo_redo else -1
	return steps[current].id if current >= 0 and current < steps.size() else ROOT_ID

## Where the step is on the current line (-1: not on it). The root is before the first step.
func line_index(id : int) -> int:
	for i in steps.size():
		if steps[i].id == id:
			return i
	return -1

## The steps from the first one to [param id] (empty for the root).
func path_to(id : int) -> Array:
	var path : Array = []
	var node : Dictionary = _nodes.get(id, {})
	while !node.is_empty() and node.id != ROOT_ID:
		path.push_front(node)
		node = _nodes.get(node.parent, {})
	return path

## True while an action is open (between create_action and its commit_action).
func is_open() -> bool:
	return _open_depth > 0

## Whether jump_to(id) can go there: the steps it would replay have their ops.
func can_jump_to(id : int) -> String:
	if !_nodes.has(id):
		return "No step %d" % id
	if undo_redo == null or _open_depth > 0 or !_group_stack.is_empty():
		return "The history is busy"
	var path := path_to(id)
	var common := _common_length(path)
	for i in range(common, path.size()):
		if !path[i].replayable:
			return "\"%s\" wasn't recorded, it can't be done again" % path[i].name
	return ""

## Goes to the step [param id] (after it's done), anywhere in the tree: undoes back to where its
## line leaves the current one, then does the steps of its line. The steps that were after that
## point stay as a branch. The new line goes on, redoable, to the step last done after this one.
func jump_to(id : int) -> String:
	var problem := can_jump_to(id)
	if problem != "":
		return problem
	var path := path_to(id)
	var common := _common_length(path)
	if common == path.size(): # On the current line
		_move_to(common - 1)
		revision += 1
		return ""
	_move_to(common - 1)
	steps.resize(common)
	for node in path.slice(common):
		_push_replay(node, true)
	# What came after it, as redoable steps: pushed without running, then undone silently
	var tail := 0
	var node : Dictionary = path.back()
	while node.last != -1 and _nodes.has(node.last) and _nodes[node.last].replayable:
		node = _nodes[node.last]
		_push_replay(node, false)
		tail += 1
	_replaying_silently = true
	for i in tail:
		undo_redo.undo()
	_replaying_silently = false
	revision += 1
	return ""

## How many first steps of [param path] are the current line's.
func _common_length(path : Array) -> int:
	var common := 0
	while common < path.size() and common < steps.size() and path[common].id == steps[common].id:
		common += 1
	return common

## Undoes or redoes along the current line until [param index] is the last step done.
func _move_to(index : int) -> void:
	while undo_redo.get_current_action() > index and undo_redo.has_undo():
		undo_redo.undo()
	while undo_redo.get_current_action() < index and undo_redo.has_redo():
		undo_redo.redo()

## A step of the tree back on the current line as an UndoRedo action running its ops.
func _push_replay(node : Dictionary, execute : bool) -> void:
	undo_redo.create_action(node.name)
	undo_redo.add_do_method(ProjectHistory.run_ops.bind(node.do))
	undo_redo.add_undo_method(ProjectHistory.run_ops.bind(node.undo))
	undo_redo.commit_action(execute)
	_nodes[node.parent].last = node.id
	steps.append(node)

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
		if op[0] == "callable":
			var callable : Callable = op[1]
			if callable.is_valid():
				callable.call()
			continue
		var target : Object = op[1]
		if !is_instance_valid(target):
			continue
		match op[0]:
			"call":
				target.callv(op[2], op[3])
			"set":
				target.set(op[2], _typed_like(target.get(op[2]), op[3]))

## [param value] typed like the property's [param current] value: saved lists come back untyped,
## and a typed list property (a layer's strokes) silently refuses an untyped one.
static func _typed_like(current, value):
	if value is Array and current is Array and current.is_typed() and !value.is_typed():
		return Array(value, current.get_typed_builtin(), current.get_typed_class_name(), current.get_typed_script())
	return value

## The steps to save: the ones around the current position, up to `max_steps`, and never past
## one that can't be saved (the history would have a gap). Then the branches hanging from them,
## up to `max_steps` more. {} when there's nothing to keep.
func to_saved(max_steps : int, background := false) -> Dictionary:
	if max_steps <= 0 or undo_redo == null or !_group_stack.is_empty():
		return {}
	# A save while an action is open (a tool mid-drag, a draft saving): the steps before it are
	# saved. Saving nothing then used to wipe the file's history (UndoRedo won't count while open).
	var open := !_open.is_empty()
	if !open and steps.size() != undo_redo.get_history_count():
		push_warning("Undo history not saved: some changes didn't go through ProjectHistory")
		return {}
	var current : int = _open.before if open else undo_redo.get_current_action() # The last step done (-1: none)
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
	# Branches: from each saved step (and the point before the first), the children off the line
	var saved_branches : Array = []
	var stack : Array = [] # [node, saved parent index]
	var before_first : Dictionary = steps[first - 1] if first > 0 else _nodes[ROOT_ID]
	for i in range(last, first - 2, -1):
		var node : Dictionary = before_first if i == first - 1 else steps[i]
		var next_id : int = steps[i + 1].id if i + 1 < steps.size() else -1
		for child_id in node.children:
			if child_id != next_id and _nodes.has(child_id):
				stack.push_back([_nodes[child_id], i - first])
	while !stack.is_empty() and saved_branches.size() < max_steps:
		var entry : Array = stack.pop_back()
		var node : Dictionary = entry[0]
		if !node.savable:
			continue # Nor anything after it
		saved_branches.append({"name": node.name, "parent": entry[1], "time": node.time,
			"do": _externalize(node.do, used_files, background),
			"undo": _externalize(node.undo, used_files, background)})
		var index := saved_steps.size() + saved_branches.size() - 1
		for child_id in node.children:
			if _nodes.has(child_id):
				stack.push_back([_nodes[child_id], index])
	_remove_unused_images(used_files)
	var saved := {"version": VERSION, "current": current - first, "steps": saved_steps}
	if !saved_branches.is_empty():
		saved.branches = saved_branches
	return saved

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
	_reset_tree()
	_replaying_silently = true # The project is already in the saved state: only the actions are wanted
	for saved_step in saved_steps:
		var do_ops : Array = _internalize(saved_step.get("do", []))
		var undo_ops : Array = _internalize(saved_step.get("undo", []))
		undo_redo.create_action(str(saved_step.get("name", "")))
		undo_redo.add_do_method(ProjectHistory.run_ops.bind(do_ops))
		undo_redo.add_undo_method(ProjectHistory.run_ops.bind(undo_ops))
		undo_redo.commit_action(false)
		_append_step({"name": str(saved_step.get("name", "")), "do": do_ops, "undo": undo_ops, "savable": true})
	for i in saved_steps.size() - 1 - current: # The steps that were undone: undone again, silently
		undo_redo.undo()
	_replaying_silently = false
	# The branches, each after its parent
	var by_index : Array = steps.duplicate()
	for saved_branch in saved.get("branches", []):
		var parent_index := int(saved_branch.get("parent", -1))
		var parent : Dictionary = _nodes[ROOT_ID] if parent_index < 0 else \
			(by_index[parent_index] if parent_index < by_index.size() else {})
		if parent.is_empty():
			by_index.append({})
			continue
		var node := {"id": _next_id, "name": str(saved_branch.get("name", "")),
			"do": _internalize(saved_branch.get("do", [])), "undo": _internalize(saved_branch.get("undo", [])),
			"savable": true, "replayable": true, "parent": parent.id, "children": [], "last": -1,
			"time": float(saved_branch.get("time", 0.0)), "owned": null}
		_next_id += 1
		_nodes[node.id] = node
		parent.children.push_front(node.id) # Before the line's own step: it was replaced by it
		if parent.last == -1:
			parent.last = node.id
		by_index.append(node)
	revision += 1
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
