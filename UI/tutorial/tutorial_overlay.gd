class_name TutorialOverlay
extends CanvasLayer

## Walks through a tutorial (see Tutorials) over the app: each step dims the screen around the
## part it's about (a tool button, the color circles, the canvas...), outlines it, and shows the
## task in a small bubble beside it. The app works as usual underneath: the step moves on by
## itself once the task is done. Skip goes to the next step, Exit ends the tutorial.

## The step that's running, so a new tutorial replaces it.
static var running : TutorialOverlay

## Seconds the outline shows "done" before the next step.
const DONE_SECONDS := 0.6
const DIM := Color(0, 0, 0, 0.45)
const OUTLINE := Color("ffa41b")
const OUTLINE_DONE := Color("5fd068")

var tutorial : Dictionary
var steps : Array = []
var step := -1
var _start : Dictionary
var _done_at := -1.0
var _time := 0.0
var _step_started := 0.0

var _shade : Control
var _bubble : PanelContainer
var _task : Label
var _count : Label
var _skip : Button

## Starts a tutorial by its Tutorials id over the editor. Returns null if there's no such tutorial.
static func start(id : String) -> TutorialOverlay:
	var found := Tutorials.find(id)
	if found.is_empty():
		return null
	if is_instance_valid(running):
		running.queue_free()
	var overlay := TutorialOverlay.new()
	overlay.tutorial = found
	running = overlay
	mt_globals.main_window.add_child(overlay)
	return overlay

func _ready() -> void:
	layer = 50 # Over the app, under popups (color pickers are part of the tasks)
	for s in tutorial.steps:
		var only : String = s.get("only", "")
		if only == "" or (only == "touch") == TouchUI.is_touch_device():
			steps.append(s)
	_shade = Control.new()
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE # Only shows: the app still takes every touch
	_shade.draw.connect(_draw_shade)
	add_child(_shade)
	_make_bubble()
	for view in ToolsManager.canvas_views:
		if is_instance_valid(view):
			view.view_fitted.connect(func(_unrotated): _start.fitted = true)
	if !ProjectsManager.current_project:
		ProjectsManager.new_project()
	if tutorial.id == "painting" and ToolsManager.painting_mode:
		mt_globals.main_window.set_painting_mode(false)
	for view in ToolsManager.canvas_views:
		if is_instance_valid(view):
			view.set_toolbar_shown(true)
	_next_step()

func _exit_tree() -> void:
	if running == self:
		running = null

func _make_bubble() -> void:
	_bubble = PanelContainer.new()
	var style := StyleBoxFlat.new() # Solid: it's over the app
	style.bg_color = Color("26292e")
	style.border_color = OUTLINE
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.shadow_size = 8
	style.shadow_color = Color(0, 0, 0, 0.4)
	_bubble.add_theme_stylebox_override("panel", style)
	_bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	_shade.add_child(_bubble)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	_bubble.add_child(margin)
	var box := VBoxContainer.new()
	margin.add_child(box)
	_task = Label.new()
	_task.add_theme_color_override("font_color", Color.WHITE)
	_task.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_task.custom_minimum_size.x = 240
	_task.add_theme_font_size_override("font_size", 16)
	box.add_child(_task)
	var row := HBoxContainer.new()
	box.add_child(row)
	_count = Label.new()
	_count.add_theme_color_override("font_color", Color.WHITE)
	_count.modulate.a = 0.6
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_count)
	_skip = Button.new()
	_skip.text = "Skip"
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.pressed.connect(_next_step)
	row.add_child(_skip)
	var exit := Button.new()
	exit.text = "Exit"
	exit.focus_mode = Control.FOCUS_NONE
	exit.pressed.connect(queue_free)
	row.add_child(exit)

func _next_step() -> void:
	step += 1
	_done_at = -1.0
	if step >= steps.size():
		_finish()
		return
	_start = Tutorials.state()
	_step_started = _time
	var shown : Dictionary = steps[step]
	if shown.has("show"):
		_bring_panel_forward(shown.show)
	_task.text = shown.task_touch if TouchUI.is_touch_device() and shown.has("task_touch") else shown.task
	_count.text = "%s  %d / %d" % [tutorial.title, step + 1, steps.size()]
	_skip.text = "Skip"
	_bubble.reset_size()

func _finish() -> void:
	step = steps.size()
	_task.text = "Well done! That's the %s tutorial." % tutorial.title.to_lower()
	_count.text = ""
	_skip.text = "Finish"
	_skip.pressed.disconnect(_next_step)
	_skip.pressed.connect(queue_free)
	_bubble.reset_size()

func _process(delta : float) -> void:
	_time += delta
	if step >= 0 and step < steps.size():
		if _done_at < 0.0 and steps[step].done.call(_start):
			_done_at = _time
		elif _done_at >= 0.0 and _time - _done_at >= DONE_SECONDS:
			_next_step()
	_place_bubble()
	_shade.queue_redraw()

## The highlighted part's rectangle (in the main window), or an empty one.
func _target_rect() -> Rect2:
	if step < 0 or step >= steps.size():
		return Rect2()
	var target : String = steps[step].target
	var control : Control = null
	var graph : Control = null
	for view in ToolsManager.canvas_views:
		if is_instance_valid(view) and view.is_visible_in_tree():
			graph = view
			break
	if target.begins_with("tool:") and graph:
		control = graph.tool_bar.tree.get_node_or_null(NodePath(target.trim_prefix("tool:")))
	elif target == "colors" and graph:
		control = graph.tool_bar._tool_colors
	elif target == "toolbar_hide" and graph:
		control = graph.tool_bar._hide_button
	elif target == "toolbar_show" and graph:
		control = graph._show_toolbar_button
	elif target == "canvas" and graph:
		control = graph
	elif target.begins_with("menu:"):
		control = mt_globals.main_window.get_node_or_null(NodePath("VBoxContainer/TopBar/Menu/" + target.trim_prefix("menu:")))
	elif target.begins_with("panel:"):
		control = _panel(target.trim_prefix("panel:"))
	elif target.begins_with("button:"):
		control = _button(mt_globals.main_window, target.trim_prefix("button:"))
	if control == null or !control.is_visible_in_tree() or control.get_window() != mt_globals.main_window.get_window():
		return Rect2() # (Floating panels are in their own windows: nothing to outline here)
	return control.get_global_rect()

## A docked panel by its name ("Properties", "Layers Panel"): its window_manager, or null.
func _panel(panel_name : String) -> Control:
	for node in mt_globals.main_window.find_children("*", "Panel", true, false):
		if node is window_manager and node.name == panel_name:
			return node
	return null

## Shows a panel that's a hidden tab of its dock, so the step's part of it can be seen.
func _bring_panel_forward(panel_name : String) -> void:
	var panel := _panel(panel_name)
	if panel and !panel.is_visible_in_tree() and panel.get_parent().has_method("set_control_as_current_tab"):
		panel.get_parent().set_control_as_current_tab(panel)

## The first shown button with this text under node, or null.
func _button(node : Node, text : String) -> Control:
	if node is Button and node.text == text and node.is_visible_in_tree():
		return node
	for child in node.get_children():
		var found := _button(child, text)
		if found:
			return found
	return null

func _draw_shade() -> void:
	var rect := _target_rect()
	var screen := _shade.get_rect()
	var done := _done_at >= 0.0
	if rect.has_area():
		var hole := rect.grow(6.0)
		if !_on_canvas(): # (The canvas is most of the screen: not darkened around)
			_shade.draw_rect(Rect2(0, 0, screen.size.x, hole.position.y), DIM)
			_shade.draw_rect(Rect2(0, hole.end.y, screen.size.x, screen.size.y - hole.end.y), DIM)
			_shade.draw_rect(Rect2(0, hole.position.y, hole.position.x, hole.size.y), DIM)
			_shade.draw_rect(Rect2(hole.end.x, hole.position.y, screen.size.x - hole.end.x, hole.size.y), DIM)
		var pulse := 0.5 + 0.5 * sin(_time * 5.0)
		var color := OUTLINE_DONE if done else OUTLINE
		color.a = 1.0 if done else lerpf(0.5, 1.0, pulse)
		_shade.draw_rect(hole.grow(0.0 if done else pulse * 3.0), color, false, 3.0)
		if !done:
			var points := _gesture_points(rect)
			TutorialPointer.draw(_shade, _gesture(), points[0], points[1], _time - _step_started)

## The gesture the step's hint acts out (see TutorialPointer): its own, else a drag on the canvas
## and a tap anywhere else.
func _gesture() -> String:
	var shown : Dictionary = steps[step]
	if TouchUI.is_touch_device() and shown.has("gesture_touch"):
		return shown.gesture_touch
	if shown.has("gesture"):
		return shown.gesture
	return "drag" if shown.target == "canvas" else "tap"

## Where the hint starts and (for drags) ends, in the window: the color circle the step names
## (its "point": primary, secondary or swap), else the middle of the highlighted part.
func _gesture_points(rect : Rect2) -> Array:
	var shown : Dictionary = steps[step]
	var at := rect.get_center()
	var graph : Control = null
	for view in ToolsManager.canvas_views:
		if is_instance_valid(view) and view.is_visible_in_tree():
			graph = view
			break
	if shown.target == "colors" and graph:
		var colors : ToolColors = graph.tool_bar._tool_colors
		var local : Vector2 = colors._primary_center()
		match shown.get("point", "primary"):
			"secondary": local = colors._secondary_center()
			"swap": local = colors._swap_center()
		at = colors.get_global_transform() * local
	var to := at
	match _gesture():
		"drag":
			at -= Vector2(70, 20)
			to = at + Vector2(140, 40)
		"hold_drag":
			to = graph.get_global_rect().get_center() if graph else at + Vector2(150, 0)
		"two_drag":
			to = at + Vector2(70, 35)
	return [at, to]

func _on_canvas() -> bool:
	return step >= 0 and step < steps.size() and steps[step].target == "canvas"

## The highlighted part is in a toolbar on the left or right of the canvas.
func _in_vertical_toolbar() -> bool:
	if step < 0 or step >= steps.size():
		return false
	var target : String = steps[step].target
	if !(target.begins_with("tool:") or target == "colors" or target.begins_with("toolbar_")):
		return false
	for view in ToolsManager.canvas_views:
		if is_instance_valid(view) and view.is_visible_in_tree():
			return !view.tool_bar.horizontal
	return false

## The bubble beside the highlighted part: below it, else above, else at its top inside it.
func _place_bubble() -> void:
	var screen := _shade.get_rect().size
	var bubble := _bubble.get_combined_minimum_size()
	_bubble.size = bubble
	var rect := _target_rect()
	var at : Vector2
	if !rect.has_area():
		at = Vector2((screen.x - bubble.x) * 0.5, screen.y * 0.15)
	elif _on_canvas(): # Inside it, at its top
		at = Vector2(rect.get_center().x - bubble.x * 0.5, rect.position.y + 16.0)
	elif _in_vertical_toolbar(): # Beside the toolbar, not over its other buttons
		var right := rect.end.x + 14.0 + bubble.x <= screen.x
		at = Vector2(rect.end.x + 14.0 if right else rect.position.x - 14.0 - bubble.x, rect.get_center().y - bubble.y * 0.5)
	elif rect.end.y + 14.0 + bubble.y <= screen.y:
		at = Vector2(rect.get_center().x - bubble.x * 0.5, rect.end.y + 14.0)
	elif rect.position.y - 14.0 - bubble.y >= 0.0:
		at = Vector2(rect.get_center().x - bubble.x * 0.5, rect.position.y - 14.0 - bubble.y)
	else: # A tall toolbar: beside it
		var right := rect.end.x + 14.0 + bubble.x <= screen.x
		at = Vector2(rect.end.x + 14.0 if right else rect.position.x - 14.0 - bubble.x, rect.get_center().y - bubble.y * 0.5)
	_bubble.position = at.clamp(Vector2.ZERO, (screen - bubble).max(Vector2.ZERO))
