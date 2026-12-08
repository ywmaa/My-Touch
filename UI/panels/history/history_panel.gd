class_name HistoryPanel
extends PanelContainer

## History panel: the current project's undo history. The current line of steps from the start;
## the last one done is selected, the ones after it (undone, can be redone) are dimmed. Click a
## step to go there (undo or redo up to it).
## Steps that were undone and then replaced by a new change aren't lost: they show as a branch
## under the step they came after (marked with ⑂, collapsed). Click a step of a branch to go back
## to it: the current steps after that point become a branch in turn (see ProjectHistory.jump_to).

const DIMMED := Color(1, 1, 1, 0.45)
const BRANCH_COLOR := Color(0.75, 0.85, 1.0)
const UNAVAILABLE := Color(1, 1, 1, 0.25)

var _tree : Tree
var _hint : Label
## What the tree shows, to redraw it only when the history changes.
var _shown_key : Array = []
## Branches the user opened (ids of their first step): kept open across redraws.
var _expanded : Dictionary = {}
var _building := false

func _ready():
	custom_minimum_size = Vector2(160, 120)
	var box := VBoxContainer.new()
	add_child(box)
	_tree = Tree.new()
	_tree.hide_root = true
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.select_mode = Tree.SELECT_ROW
	_tree.item_selected.connect(_on_item_selected)
	_tree.item_collapsed.connect(_on_item_collapsed)
	box.add_child(_tree)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 12)
	_hint.modulate = DIMMED
	box.add_child(_hint)

func _process(_delta):
	if !is_visible_in_tree():
		return
	var project : Project = ProjectsManager.current_project
	var history : ProjectHistory = project.history if project else null
	var undo_redo : UndoRedo = project.undo_redo if project else null
	if history and history.is_open():
		return # A tool is mid-change: UndoRedo won't tell its position until it commits
	var key : Array = [project, undo_redo, history.revision if history else -1,
		undo_redo.get_current_action() if undo_redo else -2, undo_redo.get_history_count() if undo_redo else -1]
	if key != _shown_key:
		_shown_key = key
		_rebuild(history if undo_redo else null)

func _rebuild(history : ProjectHistory) -> void:
	_building = true
	_tree.clear()
	var root := _tree.create_item()
	if history == null:
		_hint.text = "No project open."
		_building = false
		return
	var current_id := history.get_current_id()
	var done := {ProjectHistory.ROOT_ID: true}
	for step in history.path_to(current_id):
		done[step.id] = true
	var start := _add_item(root, history, history.get_step(ProjectHistory.ROOT_ID), done, current_id, false)
	start.set_text(0, "Start")
	# The current line, then under each of its steps the branches leaving from there
	var line : Array = [history.get_step(ProjectHistory.ROOT_ID)]
	line.append_array(history.steps)
	var line_items : Array = [start]
	for i in range(1, line.size()):
		line_items.append(_add_item(root, history, line[i], done, current_id, false))
	var branches := 0
	for i in line.size():
		var next_id : int = line[i + 1].id if i + 1 < line.size() else -1
		for child_id in line[i].children:
			if child_id != next_id:
				_add_branch(line_items[i], history, child_id, done, current_id)
				branches += 1
	_hint.text = "Click a step to go back to it." if branches == 0 else \
		"⑂ Steps undone, then replaced: click one to bring it back."
	if _tree.get_selected(): # The current step in view
		_tree.scroll_to_item(_tree.get_selected())
	_building = false

## A branch: its first step under [param parent], the steps after it under that one (following
## the one last done), and branches of the branch nested the same way.
func _add_branch(parent : TreeItem, history : ProjectHistory, first_id : int, done : Dictionary, current_id : int) -> void:
	var node := history.get_step(first_id)
	var head := _add_item(parent, history, node, done, current_id, true)
	head.set_text(0, "⑂ " + head.get_text(0))
	head.set_tooltip_text(0, "Undone, then replaced by a new change. Click to bring it back.")
	head.collapsed = !_expanded.has(first_id) and !_contains(history, first_id, current_id)
	var count := 1
	while true:
		var next_id : int = node.last
		for child_id in node.children:
			if child_id != next_id:
				_add_branch(head, history, child_id, done, current_id)
		if next_id == -1 or history.get_step(next_id).is_empty():
			break
		node = history.get_step(next_id)
		_add_item(head, history, node, done, current_id, true)
		count += 1
	if count > 1:
		head.set_suffix(0, "(%d steps)" % count)

## Whether the step [param id] is in the branch starting at [param first_id].
func _contains(history : ProjectHistory, first_id : int, id : int) -> bool:
	for step in history.path_to(id):
		if step.id == first_id:
			return true
	return false

func _add_item(parent : TreeItem, history : ProjectHistory, node : Dictionary, done : Dictionary,
		current_id : int, in_branch : bool) -> TreeItem:
	var item := _tree.create_item(parent)
	item.set_text(0, node.name if node.name != "" else "(unnamed step)")
	item.set_metadata(0, node.id)
	if node.id == current_id:
		item.select(0)
	if in_branch:
		item.set_custom_color(0, BRANCH_COLOR)
	elif !done.has(node.id):
		item.set_custom_color(0, DIMMED)
		item.set_tooltip_text(0, "Undone: click to redo up to here.")
	if node.id != ProjectHistory.ROOT_ID and history.can_jump_to(node.id) != "":
		item.set_custom_color(0, UNAVAILABLE)
		item.set_selectable(0, false)
		item.set_tooltip_text(0, history.can_jump_to(node.id))
	return item

func _on_item_selected() -> void:
	if _building:
		return
	var item := _tree.get_selected()
	var project : Project = ProjectsManager.current_project
	if item == null or project == null:
		return
	var problem := project.history.jump_to(item.get_metadata(0))
	if problem != "":
		_hint.text = problem
		_shown_key = [] # Selects the current step again

func _on_item_collapsed(item : TreeItem) -> void:
	if _building:
		return
	var id : int = item.get_metadata(0)
	if item.collapsed:
		_expanded.erase(id)
	else:
		_expanded[id] = true
