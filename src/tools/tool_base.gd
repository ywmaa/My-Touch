extends Resource
class_name ToolBase

@export var tool_name := "Box Selection"
@export var tool_button_shortcut := "Shift+B"
@export_multiline var tool_desc := ""
var tool_active : bool = false
@export var tool_icon : Texture2D
var selection : BitMap
@export var preview_shader : ShaderMaterial
@export_enum("None", "When Drawing", "When Active") var image_hide_mode := 0
## Tool can't be used and won't be able to press
var tool_disabled : bool = false
## Clicking the canvas with this tool selects the layers under the mouse.
## Only selection tools do this, drawing/transform tools keep the current selection.
var selects_on_click : bool = false
## The tool settings appear only in some states (Stroke Edit: once strokes are selected): its
## .set / .get commands are made even when it shows no settings at startup.
var settings_appear_later : bool = false
## Set when a touch press started the tool: it then works as hold and drag (lifting the finger
## confirms) instead of the mouse's click to start, click to confirm.
var started_by_touch : bool = false
## Where the pointer was at the last pointer_step() (canvas coordinates).
var _pointer := Vector2.ZERO

## How far the pointer moved since the last call (or since the tool was enabled), for tools that
## follow it on every motion event. Measured per event: touch sends several motions a frame, so
## the per-frame ToolsManager.mouse_position_delta would be applied several times.
func pointer_step() -> Vector2:
	var step := ToolsManager.current_mouse_position - _pointer
	_pointer = ToolsManager.current_mouse_position
	return step

## Starts the tool from a left press, remembering whether it was a finger.
func enable_from_press():
	started_by_touch = ToolsManager.last_press_was_touch
	enable_tool()

## True once the finger that started the tool is lifted.
func touch_drag_released() -> bool:
	return tool_active and started_by_touch and !Input.is_action_pressed("mouse_left")

## A second finger (pinch/pan): drop a touch drag instead of applying it.
func multi_touch_started():
	if tool_active and started_by_touch:
		cancel_tool()

## True while this tool uses G / R / S and Delete itself (Stroke Edit with strokes selected): the
## layer Move / Rotate / Scale tools and the panels' Delete leave those keys to it.
func owns_edit_keys() -> bool:
	return false

## The tool's shortcut pressed while it's already the current tool (e.g. Stroke Edit: Points mode).
## Its shortcut pressed again while it's the current tool (tools sharing a shortcut cycle through
## their kinds here: selection shapes, brush presets...).
func shortcut_repeated() -> void:
	pass

## A short message over the canvas (e.g. which kind a repeated shortcut switched to).
func announce(text : String) -> void:
	var label := ToolsManager.get_node_or_null("/root/Editor/MessageLabel")
	if label:
		label.show_message(text)

## The next of [param count] options after [param current], wrapping around.
static func next_option(current : int, count : int) -> int:
	return (current + 1) % maxi(count, 1)

func is_tool_disabled() -> bool:
	return tool_disabled

func get_icon_from_project_folder(icon_name:String) -> Texture2D:
	return load("res://UI/graphics/tools/%s.png" % icon_name.to_lower())

func is_out_of_bounds(pos : Vector2i, rect_size : Vector2i):
	return (
		pos.x < 0 || pos.y < 0
		|| pos.x >= rect_size.x || pos.y >= rect_size.y
	)

func is_selection_empty():
	return selection.get_true_bit_count() == selection.get_size().x * selection.get_size().y


func set_image_pixel(image : Image, x : int, y : int, color : Color):
	if !is_out_of_bounds(Vector2i(x, y), image.get_size()):
#		if selection.get_bit(x, y):
			image.set_pixel(x, y, color)


func set_image_pixelv(image : Image, pos : Vector2i, color : Color):
	if !is_out_of_bounds(pos, image.get_size()):
#		if selection.get_bitv(pos):
			image.set_pixelv(pos, color)

func get_inspector_properties():
	printerr("Not implemented: get_inspector_properties! (" + get_script().resource_path.get_file() + ")")

## The tool's quick actions (QuickActionsMenu: a right click on the canvas while it isn't busy,
## Ctrl+A, or a right click on its toolbar button): [{label, run: Callable}] or, for a submenu,
## [{label, items: [{label, run}]}]. By default the buttons of its settings; tools can offer more.
func get_quick_actions() -> Array:
	var actions : Array = []
	var view = get_inspector_properties() if has_method("get_inspector_properties") else null
	if !(view is Array) or view.size() < 2 or !(view[1] is Dictionary):
		return actions
	for key in view[1]:
		var property : String = str(key).get_slice(":", 0).get_slice(",", 0)
		if property.ends_with("_function") and get(property) is Callable:
			var label := property.trim_suffix("_function").capitalize()
			if label.ends_with(" Dialog"): # It asks first
				label = label.trim_suffix(" Dialog") + "…"
			actions.append({label = label, run = get(property)})
	return actions

## Whether a right click on the canvas is the tool's own right now (cancelling what it's doing,
## its own use); else it opens the quick actions.
func uses_right_click() -> bool:
	return tool_active

func shortcut_pressed():
	printerr("Not implemented: shortcut_pressed! (" + get_script().resource_path.get_file() + ")")

func mouse_pressed(
	_event : InputEventMouseButton,
	_image : base_layer,
):
	printerr("Not implemented: mouse_pressed! (" + get_script().resource_path.get_file() + ")")


func get_affected_rect() -> Rect2i:
	printerr("Not implemented: get_affected_rect! (" + get_script().resource_path.get_file() + ")")
	return Rect2i()


func mouse_moved(_event : InputEventMouseMotion):
	printerr("Not implemented: mouse_moved! (" + get_script().resource_path.get_file() + ")")

func key_pressed(_event : InputEventKey):
	printerr("Not implemented: key_pressed! (" + get_script().resource_path.get_file() + ")")

func enable_tool(): # Save History and Enable Tool
	tool_active = true
	# From where the finger landed: its press counts a moment later, it may have moved already
	_pointer = ToolsManager.touch_press_position if started_by_touch and ToolsManager.touch_press_position != Vector2.INF \
			else ToolsManager.press_position()
func cancel_tool(): # Redo Actions
	tool_active = false
	started_by_touch = false
func confirm_tool(): # Confirm Actions
	ProjectsManager.send_changed_signal()
	ToolsManager.get_node("/root/Editor/MessageLabel").show_step(ToolsManager.current_project.undo_redo.get_history_count())
	tool_active = false
	started_by_touch = false

func draw_crosshair(image_view : CanvasItem, mouse_position : Vector2i, line_length : int, color : Color):
	image_view.draw_rect(Rect2i(mouse_position + Vector2i(0, 4), Vector2(1, +line_length)).abs(), color)
	image_view.draw_rect(Rect2i(mouse_position - Vector2i(0, 3), Vector2(1, -line_length)).abs(), color)
	image_view.draw_rect(Rect2i(mouse_position + Vector2i(4, 0), Vector2(+line_length, 1)).abs(), color)
	image_view.draw_rect(Rect2i(mouse_position - Vector2i(3, 0), Vector2(-line_length, 1)).abs(), color)


func draw_preview(_image_view : CanvasItem, _mouse_position : Vector2i):
	printerr("Not implemented: draw_preview! (" + get_script().resource_path.get_file() + ")")


func draw_shader_preview(_image_view : CanvasItem, _mouse_position : Vector2i):
	pass
