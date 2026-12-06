class_name Tutorials
extends RefCounted

## The built-in tutorials (Help > Tutorials): hands-on steps that TutorialOverlay walks through.
## Each step highlights a part of the app and gives one small task; it's done when the task is.
## A step: {
##   target: what to highlight: "tool:<tool_name>" (a toolbar button), "colors" (the toolbar's
##     color circles), "canvas", "menu:<name>" (a top menu), "toolbar_hide" / "toolbar_show"
##     (the toolbar's hide arrow, the arrow that shows it again), "panel:<name>" (a docked panel,
##     e.g. "Properties"), "button:<text>" (a button showing that text, e.g. "Add Effect") or ""
##     (nothing)
##   show: a panel's name ("Properties", "Layers Panel") to bring to the front when the step starts
##   task: the line shown to the user (task_touch: instead, on phones and tablets)
##   done: func(start : Dictionary) -> bool, start being the app's state when the step began
##     (see state())
##   gesture, gesture_touch: the hint animated at the target (see TutorialPointer), point: which
##     color circle it's at ("primary", "secondary", "swap")
##   only: "keyboard" or "touch" to show the step only on computers or only on touch devices
## }
## Keep them in step with the tools, shortcuts and gestures they teach.

static func list() -> Array:
	return [
		{ id = "painting", title = "Painting", description = "Try the painting tools, their colors and shortcuts.", steps = painting_steps() },
		{ id = "phone", title = "Phone and tablet gestures", description = "Try the finger gestures and touch shortcuts.", steps = phone_steps() },
		{ id = "effects", title = "Quick effects", description = "Add effects (blur, colors...) to one layer, or to everything below a post-process layer.", steps = effects_steps() },
	]

## The tutorial with this id, or an empty dictionary.
static func find(id : String) -> Dictionary:
	for tutorial in list():
		if tutorial.id == id:
			return tutorial
	return {}

static func painting_steps() -> Array:
	return [
		{ target = "tool:Brush Tool", task = "Pick the Brush (B)", task_touch = "Pick the Brush",
			done = func(_s): return _tool_is("Brush Tool") },
		{ target = "canvas", task = "Paint a stroke on the canvas",
			done = func(s): return _did_something(s) },
		{ target = "canvas", only = "keyboard", gesture = "key:F", task = "Press F, move the mouse to resize the brush, click to keep it",
			done = func(s): return _brush_size() != s.brush_size },
		{ target = "colors", task = "Click the first color circle and pick a new color", task_touch = "Tap the first color circle and pick a new color",
			done = func(s): return _colors()[0] != s.colors[0] },
		{ target = "canvas", task = "Paint with your new color",
			done = func(s): return _did_something(s) },
		{ target = "colors", point = "swap", task = "Swap the two colors with the arrow between them",
			done = func(s): return _colors().size() == 2 and _colors()[0] == s.colors[1] and _colors()[1] == s.colors[0] and s.colors[0] != s.colors[1] },
		{ target = "colors", gesture = "hold_drag", task = "Hold a color circle, drag it onto the canvas and let go: it fills there",
			done = func(s): return _did_something(s) },
		{ target = "colors", point = "secondary", gesture = "double_tap", task = "Hold a circle to copy its color, then double click the other one to paste it", task_touch = "Hold a circle to copy its color, then double tap the other one to paste it",
			done = func(s): return _pasted_color(s) },
		{ target = "tool:Bucket Tool", task = "Pick the Bucket (K)", task_touch = "Pick the Bucket",
			done = func(_s): return _tool_is("Bucket Tool") },
		{ target = "canvas", gesture = "tap", task = "Click an area to fill it (Shift+click fills every matching pixel)", task_touch = "Tap an area to fill it",
			done = func(s): return _did_something(s) },
		{ target = "tool:Color Picker Tool", task = "Pick the Color Picker (I)", task_touch = "Pick the Color Picker",
			done = func(_s): return _tool_is("Color Picker Tool") },
		{ target = "canvas", gesture = "tap", task = "Click a color on the canvas to take it (Alt+click does it from any tool)", task_touch = "Tap a color on the canvas to take it",
			done = func(s): return _colors() != s.colors },
		{ target = "tool:Gradient Tool", task = "Pick the Gradient", done = func(_s): return _tool_is("Gradient Tool") },
		{ target = "canvas", task = "Drag across the canvas to make a gradient",
			done = func(s): return _did_something(s) },
		{ target = "menu:View", gesture = "key:Tab", gesture_touch = "tap", task = "Press Tab for painting mode (or View > Painting mode)", task_touch = "Open View > Painting mode",
			done = func(_s): return ToolsManager.painting_mode },
		{ target = "tool:Erase", task = "Pick the Eraser", done = func(_s): return _tool_is("Erase") },
		{ target = "canvas", task = "Erase part of your painting", done = func(s): return _did_something(s) },
		{ target = "tool:undo", task = "Undo your last change (Ctrl+Z)", task_touch = "Undo your last change",
			done = func(s): return _current_action() < s.action },
		{ target = "menu:View", gesture = "key:Tab", gesture_touch = "tap", task = "Press Tab again to leave painting mode", task_touch = "Leave painting mode: View > Painting mode",
			done = func(_s): return !ToolsManager.painting_mode },
	]

## Effects change how a layer looks, not its pixels: Add Effect on one layer, then a post-process
## layer whose effects change every layer below it. No nodes: Add Effect wires them by itself.
static func effects_steps() -> Array:
	return [
		{ target = "tool:Brush Tool", task = "Pick the Brush (B) and paint a few strokes: effects need something to change", task_touch = "Pick the Brush and paint a few strokes: effects need something to change",
			done = func(s): return _did_something(s) and _tool_is("Brush Tool") },
		{ target = "button:Add Effect", show = "Properties", task = "At the bottom of the Properties panel, press Add Effect and pick one (try Blur)",
			done = func(s): return _active_layer() == s.layer and _effect_nodes(_active_layer()) > s.effects },
		{ target = "panel:Properties", show = "Properties", task = "Change the effect's setting above the Add Effect button: only this layer changes",
			done = func(s): return _active_layer() == s.layer and _effect_values(_active_layer()) != s.effect_values },
		{ target = "menu:File", gesture = "key:Shift+A", gesture_touch = "tap", task = "Add a post-process layer: File > New Layer > Post-process Layer (or Shift+A over the canvas)", task_touch = "Add a post-process layer: File > New Layer > Post-process Layer",
			done = func(s): return _post_process_layers() > s.post_layers },
		{ target = "button:Add Effect", show = "Properties", task = "With the post-process layer selected, press Add Effect and pick one (try Saturation)",
			done = func(s): return _active_layer() is post_process_layer and _effect_nodes(_active_layer()) > (s.effects if _active_layer() == s.layer else 0) },
		{ target = "panel:Properties", show = "Properties", task = "Change its setting: every layer below the post-process layer changes",
			done = func(s): return _active_layer() is post_process_layer and _active_layer() == s.layer and _effect_values(_active_layer()) != s.effect_values },
		{ target = "panel:Properties", show = "Properties", task = "Lower the post-process layer's Opacity: its effects get weaker",
			done = func(s): return _active_layer() is post_process_layer and _active_layer() == s.layer and _active_layer().opacity < s.opacity },
		{ target = "panel:Layers Panel", show = "Layers Panel", task = "Hide the post-process layer with its eye, then show it again: before and after",
			done = func(s): return s.layer is post_process_layer and s.seen_hidden.call() and !s.layer.hidden },
	]

static func phone_steps() -> Array:
	return [
		{ target = "canvas", gesture = "two_drag", task = "Move the canvas with two fingers",
			done = func(s): return _view().offset.distance_to(s.view.offset) * _view().zoom.x > 60.0 },
		{ target = "canvas", gesture = "pinch", task = "Pinch with two fingers to zoom",
			done = func(s): return absf(log(_view().zoom.x / s.view.zoom.x)) > log(1.3) },
		{ target = "canvas", gesture = "rotate", task = "Turn two fingers to rotate the canvas",
			done = func(s): return absf(angle_difference(_view().rotation, s.view.rotation)) > deg_to_rad(15.0) },
		{ target = "canvas", gesture = "quick_pinch", task = "Pinch quickly and lift: the whole canvas fits and straightens",
			done = func(s): return s.fitted },
		{ target = "canvas", task = "Paint a stroke with one finger", done = func(s): return _did_something(s) },
		{ target = "canvas", gesture = "two_tap", task = "Tap with two fingers to undo", done = func(s): return _current_action() < s.action },
		{ target = "canvas", gesture = "three_tap", task = "Tap with three fingers to redo", done = func(s): return _current_action() > s.action },
		{ target = "canvas", gesture = "hold", task = "Hold one finger still on the canvas, slide, lift: you picked a color",
			done = func(s): return _colors() != s.colors },
		{ target = "colors", task = "Tap the first color circle and pick a new color",
			done = func(s): return _colors()[0] != s.colors[0] },
		{ target = "colors", gesture = "hold_drag", task = "Hold a color circle, drag it onto the canvas and lift: it fills there",
			done = func(s): return _did_something(s) },
		{ target = "colors", point = "secondary", gesture = "double_tap", task = "Hold a circle to copy its color, then double tap the other one to paste it",
			done = func(s): return _pasted_color(s) },
		{ target = "toolbar_hide", task = "Tap the small arrow to hide the toolbar",
			done = func(_s): return !_toolbar_shown() },
		{ target = "toolbar_show", task = "Tap the arrow to bring the toolbar back",
			done = func(_s): return _toolbar_shown() },
	]

# -----------------------------------------------------------------------
#                       The app's state, for the steps
# -----------------------------------------------------------------------

## What a step's done() compares with: taken when the step starts. "fitted" turns true when the
## view is fitted during the step (TutorialOverlay sets it).
static func state() -> Dictionary:
	var layer := _active_layer()
	var hidden_once := [false] # The last step: the layer was hidden at some point
	return {
		changes = _changes(), action = _current_action(), colors = _colors(), brush_size = _brush_size(),
		view = _view(), fitted = false,
		layer = layer, effects = _effect_nodes(layer), effect_values = _effect_values(layer),
		opacity = layer.opacity if layer else 1.0, post_layers = _post_process_layers(),
		seen_hidden = func():
			if is_instance_valid(layer) and layer.hidden:
				hidden_once[0] = true
			return hidden_once[0],
	}

static func _active_layer() -> base_layer:
	var project : Project = ProjectsManager.current_project
	return project.layers_container.get_active_layer() if project else null

## How many nodes the layer's effects have (Add Effect adds one).
static func _effect_nodes(layer : base_layer) -> int:
	return EffectGraph.nodes(layer.effect_graph).size() if layer else 0

## The values of the layer's effect settings shown in Properties.
static func _effect_values(layer : base_layer) -> Array:
	return EffectGraph.inputs(layer.effect_graph).map(func(input): return input.get("value")) if layer else []

static func _post_process_layers() -> int:
	var project : Project = ProjectsManager.current_project
	if project == null:
		return 0
	return project.layers_container.layers.filter(func(l): return l is post_process_layer).size()

static func _changes() -> int:
	var project : Project = ProjectsManager.current_project
	return project.get_change_count() if project else 0

static func _current_action() -> int:
	var project : Project = ProjectsManager.current_project
	return project.undo_redo.get_current_action() if project and project.undo_redo else -1

## Something new was done (a stroke, a fill...): a new undo step.
static func _did_something(start : Dictionary) -> bool:
	return _changes() > start.changes or _current_action() > start.action

static func _tool_is(tool_name : String) -> bool:
	return ToolsManager.current_tool != null and ToolsManager.current_tool.tool_name == tool_name

## The colors the toolbar's circles show.
static func _colors() -> Array:
	var tool : ToolBase = ToolsManager.current_tool
	if tool == null or !(ToolColors.PRIMARY_PROPERTY in tool):
		tool = ToolsManager.last_color_tool
	if tool == null:
		return [null]
	var colors := [tool.get(ToolColors.PRIMARY_PROPERTY)]
	if ToolColors.SECONDARY_PROPERTY in tool:
		colors.append(tool.get(ToolColors.SECONDARY_PROPERTY))
	return colors

## A circle got the copied color by pasting.
static func _pasted_color(start : Dictionary) -> bool:
	var copied = ColorDrag.color_from_text(DisplayServer.clipboard_get())
	if copied == null:
		return false
	var colors := _colors()
	for i in colors.size():
		if colors[i] != start.colors[i] and colors[i] is Color and (colors[i] as Color).is_equal_approx(copied):
			return true
	return false

static func _brush_size() -> float:
	var brush := ToolsManager.get_tool("Brush Tool")
	return brush.get("brushsize") if brush else 0.0

## The canvas view's camera (the focused view, else the first): {offset, zoom, rotation}.
static func _view() -> Dictionary:
	var camera : Camera2D = ToolsManager.camera if is_instance_valid(ToolsManager.camera) else null
	for view in ToolsManager.canvas_views:
		if camera == null and is_instance_valid(view):
			camera = view.camera
	if camera == null:
		return {offset = Vector2.ZERO, zoom = Vector2.ONE, rotation = 0.0}
	return {offset = camera.offset, zoom = camera.zoom, rotation = camera.rotation}

static func _toolbar_shown() -> bool:
	for view in ToolsManager.canvas_views:
		if is_instance_valid(view) and view.is_visible_in_tree():
			return view.tool_bar.visible
	return true
