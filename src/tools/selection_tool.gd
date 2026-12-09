extends ToolBase

## Selects pixels: drag a rectangle or an ellipse, draw around an area (lasso), or click a color
## area (magic wand). Shift adds, Alt subtracts, Shift+Alt intersects. A click without dragging
## selects nothing. Painting and fills then only change the selected pixels.

enum E_SHAPE { RECTANGLE, ELLIPSE, LASSO, MAGIC_WAND }
var shape : E_SHAPE = E_SHAPE.RECTANGLE
var mode : PixelSelection.MODE = PixelSelection.MODE.REPLACE
## Magic wand: how different a color can be and still be selected.
var tolerance : float = 0.1
## Magic wand: only the connected area, or every matching pixel.
var contiguous : bool = true
var all_function : Callable = func(): _selection().select_all()
var none_function : Callable = func(): _selection().select_none()
var invert_function : Callable = func(): _selection().invert()
## Erases the selected pixels of the active paint layer (a button: phones have no Delete key).
var erase_function : Callable = func(): await _erase_selected()
## What Convert to Selection Layer makes: a copy of the canvas inside the selection, only the
## boundary, or a layer cutting a hole (see selection_layer).
var as_selection : selection_layer.E_MODE = selection_layer.E_MODE.COPY
var convert_to_selection_layer_function : Callable = func():
	await selection_layer.from_selection(ToolsManager.current_project, as_selection)
## Where Convert to Paint Layer takes the pixels from.
var as_paint : selection_layer.E_PAINT_SOURCE = selection_layer.E_PAINT_SOURCE.MERGED
var convert_to_paint_layer_function : Callable = func():
	await selection_layer.paint_layer_from_selection(ToolsManager.current_project, as_paint, ToolsManager.current_color1)

var _start : Vector2
var _end : Vector2
var _lasso : PackedVector2Array = []
var _busy : bool = false

func _init():
	tool_name = "Selection Tool"
	tool_button_shortcut = "M"
	tool_desc = "Selects pixels to paint in: rectangle, ellipse, lasso or magic wand (Shift adds, Alt subtracts, Shift+Alt intersects, a click selects nothing)"
	tool_icon = get_icon_from_project_folder("polygonselect")

## The convert buttons as submenus, one entry per kind (no need to pick the kind first).
func get_quick_actions() -> Array:
	var actions : Array = super.get_quick_actions().filter(func(a): return !a.label.begins_with("Convert"))
	var as_layer : Array = []
	for mode in [[selection_layer.E_MODE.COPY, "Copy of the canvas"], [selection_layer.E_MODE.BOUNDARY, "Boundary only"], [selection_layer.E_MODE.HOLE, "Cut a hole"]]:
		as_layer.append({label = mode[1], run = func():
			as_selection = mode[0]
			convert_to_selection_layer_function.call()})
	var as_paint_layer : Array = []
	for source in [[selection_layer.E_PAINT_SOURCE.MERGED, "Copy merged canvas"], [selection_layer.E_PAINT_SOURCE.ACTIVE_COPY, "Copy active layer"], [selection_layer.E_PAINT_SOURCE.ACTIVE_CUT, "Cut from active layer"], [selection_layer.E_PAINT_SOURCE.FILL, "Fill with color"]]:
		as_paint_layer.append({label = source[1], run = func():
			as_paint = source[0]
			convert_to_paint_layer_function.call()})
	actions.append({label = "Convert to Selection Layer", items = as_layer})
	actions.append({label = "Convert to Paint Layer", items = as_paint_layer})
	return actions

func get_inspector_properties():
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["shape,Rectangle,Ellipse,Lasso,Magic wand"] = "Settings"
	PropertiesToShow["mode,Replace,Add,Subtract,Intersect"] = "Settings"
	if shape == E_SHAPE.MAGIC_WAND:
		PropertiesToShow["tolerance:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
		PropertiesToShow["contiguous"] = "Settings"
	PropertiesToShow["all_function"] = "Selection"
	PropertiesToShow["none_function"] = "Selection"
	PropertiesToShow["invert_function"] = "Selection"
	PropertiesToShow["erase_function"] = "Selection"
	PropertiesToShow["as_selection:dropdown,Copy of the canvas,Boundary only,Cut a hole"] = "Convert"
	PropertiesToShow["convert_to_selection_layer_function"] = "Convert"
	PropertiesToShow["as_paint:dropdown,Copy merged canvas,Copy active layer,Cut from active layer,Fill with color"] = "Convert"
	PropertiesToShow["convert_to_paint_layer_function"] = "Convert"
	return [["Settings", "Selection", "Convert"] as Array[String], PropertiesToShow]

func get_property_descriptions() -> Dictionary:
	return {
		"shape": "how to select: drag a rectangle or ellipse, draw around (lasso), or click a color area (magic wand)",
		"mode": "how a new selection combines with the current one (Shift: add, Alt: subtract, Shift+Alt: intersect)",
		"tolerance": "magic wand: how different a color can be and still be selected (0 exact, 1 everything)",
		"contiguous": "magic wand: only the connected area (off: every matching pixel)",
		"as_selection": "what Convert to Selection Layer makes: a copy of what the canvas shows inside the selection (it can't be painted on, it's non-destructive), only the boundary (for the Node Editor's Selection Mask node), or a layer that cuts a hole in the layers below",
		"as_paint": "what Convert to Paint Layer puts in the new paint layer: what the canvas shows inside the selection, the active layer's pixels there (cut: also erased from it), or the selection filled with the current color",
	}

func _selection() -> PixelSelection:
	return ToolsManager.current_project.selection

func _erase_selected() -> void:
	var layer = ToolsManager.current_project.layers_container.get_active_layer()
	if layer is raster_layer and layer.has_template_node():
		await layer.clear_selected()

func _mode() -> PixelSelection.MODE:
	var shift := Input.is_key_pressed(KEY_SHIFT)
	var alt := Input.is_key_pressed(KEY_ALT)
	if shift and alt: return PixelSelection.MODE.INTERSECT
	if shift: return PixelSelection.MODE.ADD
	if alt: return PixelSelection.MODE.SUBTRACT
	return mode

func shortcut_pressed():
	if Input.is_action_just_pressed("selection") and !Input.is_key_pressed(KEY_SHIFT) and !Input.is_key_pressed(KEY_CTRL) and !Input.is_key_pressed(KEY_ALT):
		ToolsManager.assign_tool(tool_name, ToolsManager.TOOLS.find(self))
		return
	if ToolsManager.current_tool != self:
		if tool_active:
			cancel_tool()
		return
	if !ToolsManager.current_project:
		return
	var at : Vector2 = MTGraph.snap_to_guides(ToolsManager.current_mouse_position) # "Snap to guides"
	if Input.is_action_just_pressed("cancel") and tool_active:
		cancel_tool()
		return
	if ToolsManager.canvas_press_started() and !tool_active and !_busy:
		if shape == E_SHAPE.MAGIC_WAND:
			magic_wand(at, _mode())
			return
		_start = at
		_end = at
		_lasso = PackedVector2Array([at])
		tool_active = true
	elif tool_active:
		_end = at
		if shape == E_SHAPE.LASSO and (_lasso.is_empty() or _lasso[-1].distance_to(at) >= 2.0):
			_lasso.append(at)
		if !Input.is_action_pressed("mouse_left"):
			_finish()

func _finish():
	tool_active = false
	var selection := _selection()
	var selection_mode := _mode()
	if _start.distance_to(_end) < 2.0: # A click: select nothing
		if selection_mode == PixelSelection.MODE.REPLACE:
			selection.select_none()
		return
	_busy = true
	match shape:
		E_SHAPE.RECTANGLE: await selection.select_rect(Rect2(_start, _end - _start), selection_mode)
		E_SHAPE.ELLIPSE: await selection.select_ellipse(Rect2(_start, _end - _start), selection_mode)
		E_SHAPE.LASSO: await selection.select_polygon(_lasso, selection_mode, "Lasso Selection")
	_busy = false

## Selects the color area under a canvas position (as the canvas shows it).
func magic_wand(at : Vector2, selection_mode : PixelSelection.MODE) -> bool:
	var canvas_image : Image = mt_globals.main_window.app_render.get_texture().get_image()
	var start := Vector2i(at.floor())
	if is_out_of_bounds(start, canvas_image.get_size()):
		return false
	_busy = true
	BusyIndicator.begin(self, "Selecting")
	# Big areas take a moment: off the main thread
	var done := _WandDone.new()
	var p_tolerance := tolerance
	var p_contiguous := contiguous
	var task := WorkerThreadPool.add_task(func():
		done.emit_result.call_deferred(ImageFillTools.fill_mask(canvas_image, start, p_tolerance, p_contiguous)))
	var result : Dictionary = await done.finished
	WorkerThreadPool.wait_for_task_completion(task)
	if !result.mask.is_empty():
		await _selection().select_mask(result.mask, result.rect.position, selection_mode)
	_busy = false
	BusyIndicator.end(self)
	return !result.mask.is_empty()

class _WandDone extends RefCounted:
	signal finished(result : Dictionary)
	func emit_result(result : Dictionary):
		finished.emit(result)

func cancel_tool():
	tool_active = false
	super.cancel_tool()

func mouse_pressed(_event : InputEventMouseButton, _image : base_layer):
	pass

func mouse_moved(_event : InputEventMouseMotion):
	pass

func key_pressed(_event : InputEventKey):
	pass

func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	if ToolsManager.current_tool != self:
		return
	var screen_scale : float = image_view.get_global_transform_with_canvas().get_scale().x
	var px : float = 1.0 / screen_scale if screen_scale > 0.0 else 1.0
	if !tool_active:
		draw_crosshair(image_view, mouse_position, 6, Color.WHITE)
		return
	var outline := PackedVector2Array()
	match shape:
		E_SHAPE.RECTANGLE:
			var rect := Rect2(_start, _end - _start).abs()
			outline = PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y), rect.position])
		E_SHAPE.ELLIPSE:
			var rect := Rect2(_start, _end - _start).abs()
			for i in 65:
				outline.append(rect.get_center() + Vector2.from_angle(TAU * i / 64.0) * rect.size * 0.5)
		E_SHAPE.LASSO:
			outline = _lasso.duplicate()
			outline.append(_end)
			outline.append(_lasso[0])
	if outline.size() >= 2:
		image_view.draw_polyline(outline, Color.BLACK, 2.0 * px)
		image_view.draw_polyline(outline, Color.WHITE, px)
