extends ToolBase

## Selects pixels: drag a shape (rectangle, ellipse, triangle, diamond, hexagon), draw around an
## area (lasso), or click a color area (magic wand). Shift adds, Alt subtracts, Shift+Alt
## intersects. A click without dragging selects nothing. Painting and fills then only change the
## selected pixels. The shapes can also be painted straight away (Shape becomes): filled, bordered
## or erased on the paint layer, inside the current selection. This is the app's shape tool.
## Dragging inside the selection moves what's in it on the active paint layer (Ctrl+drag copies),
## or only the selection (Drag inside the selection: Move outline).

enum E_SHAPE { RECTANGLE, ELLIPSE, TRIANGLE, DIAMOND, HEXAGON, LASSO, MAGIC_WAND }
var shape : E_SHAPE = E_SHAPE.RECTANGLE
## What a drawn shape becomes: a selection, or paint on the paint layer (see paint_shape).
enum E_BECOMES { SELECTION, FILL, BORDER, FILL_AND_BORDER, ERASE }
var shape_becomes : E_BECOMES = E_BECOMES.SELECTION
## Border and Fill and border: how wide the border is, inside the shape.
var border_width : float = 4.0
var mode : PixelSelection.MODE = PixelSelection.MODE.REPLACE
## What dragging inside the selection moves: the selected pixels of the active paint layer, or
## only the selection.
enum E_DRAG_INSIDE { PIXELS, OUTLINE }
var drag_inside : E_DRAG_INSIDE = E_DRAG_INSIDE.PIXELS
## What moved pixels leave behind: transparency, or color 2.
enum E_LEAVE { TRANSPARENCY, COLOR_2 }
var leave_behind : E_LEAVE = E_LEAVE.TRANSPARENCY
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
## Dragging the selection (or its pixels) rather than drawing a new one.
var _moving : bool = false
var _move_preview : Node2D # The pixels being moved, shown at the drag

func _init():
	tool_name = "Selection Tool"
	tool_button_shortcut = "M"
	tool_desc = "Selects pixels to paint in, or paints shapes: rectangle, ellipse, triangle, diamond, hexagon, lasso or magic wand (Shift adds, Alt subtracts, Shift+Alt intersects, Ctrl keeps the sides even, a click selects nothing)"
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
	PropertiesToShow["shape,Rectangle,Ellipse,Triangle,Diamond,Hexagon,Lasso,Magic wand"] = "Settings"
	if shape != E_SHAPE.MAGIC_WAND:
		PropertiesToShow["shape_becomes,Selection,Fill,Border,Fill and border,Erase"] = "Settings"
		if shape_becomes in [E_BECOMES.BORDER, E_BECOMES.FILL_AND_BORDER]:
			PropertiesToShow["border_width:minvalue:1:maxvalue:200:step:1"] = "Settings"
	if !_paints():
		PropertiesToShow["mode,Replace,Add,Subtract,Intersect,XOR"] = "Settings"
	if shape != E_SHAPE.MAGIC_WAND and !_paints():
		PropertiesToShow["drag_inside,Move pixels,Move outline"] = "Settings"
		if drag_inside == E_DRAG_INSIDE.PIXELS:
			PropertiesToShow["leave_behind,Transparency,Color 2"] = "Settings"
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
		"shape": "how to select: drag a shape (rectangle, ellipse, triangle, diamond, hexagon), draw around (lasso), or click a color area (magic wand)",
		"shape_becomes": "what a drawn shape becomes: a selection, or paint on the paint layer right away: filled with color 1, a border in color 1, filled with color 2 and bordered with color 1, or erased (inside the current selection, one undo step)",
		"border_width": "Border and Fill and border: the border's width in pixels, inside the shape",
		"mode": "how a new selection combines with the current one (Shift: add, Alt: subtract, Shift+Alt: intersect; XOR: the overlap becomes unselected)",
		"drag_inside": "what dragging inside the selection moves: the selected pixels of the active paint layer (Ctrl+drag copies them), or only the selection",
		"leave_behind": "what moved pixels leave behind: transparency, or color 2",
		"tolerance": "magic wand: how different a color can be and still be selected (0 exact, 1 everything)",
		"contiguous": "magic wand: only the connected area (off: every matching pixel)",
		"as_selection": "what Convert to Selection Layer makes: a copy of what the canvas shows inside the selection (it can't be painted on, it's non-destructive), only the boundary (for the Node Editor's Selection Mask node), or a layer that cuts a hole in the layers below",
		"as_paint": "what Convert to Paint Layer puts in the new paint layer: what the canvas shows inside the selection, the active layer's pixels there (cut: also erased from it), or the selection filled with the current color",
	}

func _selection() -> PixelSelection:
	return ToolsManager.current_project.selection

func _erase_selected() -> void:
	var layer = ToolsManager.current_project.layers_container.get_active_layer()
	if layer and layer.has_pixels():
		await layer.clear_selected()

## Whether drawn shapes are painted rather than selected.
func _paints() -> bool:
	return shape != E_SHAPE.MAGIC_WAND and shape_becomes != E_BECOMES.SELECTION

## Ctrl keeps the sides even (a square, a circle); Shift too while painting (it adds to a selection).
func _even_sides() -> bool:
	return Input.is_key_pressed(KEY_CTRL) or (_paints() and Input.is_key_pressed(KEY_SHIFT))

## The dragged box, made even (see shape_rect) when asked.
func _drag_rect() -> Rect2:
	return shape_rect(shape, _start, _end, _even_sides())

func _mode() -> PixelSelection.MODE:
	var shift := Input.is_key_pressed(KEY_SHIFT)
	var alt := Input.is_key_pressed(KEY_ALT)
	if shift and alt: return PixelSelection.MODE.INTERSECT
	if shift: return PixelSelection.MODE.ADD
	if alt: return PixelSelection.MODE.SUBTRACT
	return mode

## M again: the next shape (rectangle, ellipse... lasso, magic wand).
func shortcut_repeated() -> void:
	if tool_active:
		return
	shape = next_option(shape, E_SHAPE.size()) as E_SHAPE
	changed.emit()
	announce("Selection: " + E_SHAPE.keys()[shape].capitalize())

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
		_moving = !_paints() and _mode() == mode and _inside_selection(at)
		if _moving and drag_inside == E_DRAG_INSIDE.PIXELS and _move_layer():
			_move_preview = _move_layer().layer_pixels.selected_pixels_preview()
	elif tool_active:
		_end = at
		if _moving:
			if is_instance_valid(_move_preview):
				_move_preview.position = _move_offset()
			if !Input.is_action_pressed("mouse_left"):
				_finish_move()
			return
		if shape == E_SHAPE.LASSO and (_lasso.is_empty() or _lasso[-1].distance_to(at) >= 2.0):
			_lasso.append(at)
		if !Input.is_action_pressed("mouse_left"):
			_finish()

## Whether a canvas position is selected (half or more).
func _inside_selection(at : Vector2) -> bool:
	var selection := _selection()
	if !selection.has_selection():
		return false
	var pixel := Vector2i(at.floor())
	if pixel.x < 0 or pixel.y < 0 or pixel.x >= selection.image.get_width() or pixel.y >= selection.image.get_height():
		return false
	return selection.image.get_pixelv(pixel).a >= 0.5

## The layer whose pixels a drag inside the selection moves: the active one, when it has pixels.
func _move_layer() -> base_layer:
	var layer : base_layer = ToolsManager.current_project.layers_container.get_active_layer()
	return layer if layer and layer.has_pixels() and layer.get_layer_pixels() else null

## The drag so far, in whole canvas pixels.
func _move_offset() -> Vector2:
	return (_end - _start).round()

func _end_move_preview() -> void:
	if is_instance_valid(_move_preview):
		_move_preview.queue_free()
	_move_preview = null

func _finish_move() -> void:
	tool_active = false
	_moving = false
	var offset := _move_offset()
	if offset == Vector2.ZERO:
		_end_move_preview()
		if _start.distance_to(_end) < 2.0: # A click inside: selects nothing, like elsewhere
			_selection().select_none()
		return
	_busy = true
	var layer := _move_layer()
	if drag_inside == E_DRAG_INSIDE.PIXELS and layer:
		var leave := ToolsManager.current_color2 if leave_behind == E_LEAVE.COLOR_2 else Color(0, 0, 0, 0)
		await layer.move_selected(offset, Input.is_key_pressed(KEY_CTRL), leave)
	else:
		_selection().move(Vector2i(offset))
	_end_move_preview()
	_busy = false

func _finish():
	tool_active = false
	var selection := _selection()
	var selection_mode := _mode()
	if _start.distance_to(_end) < 2.0: # A click: select nothing (paints nothing)
		if selection_mode == PixelSelection.MODE.REPLACE and !_paints():
			selection.select_none()
		return
	var points := _lasso.duplicate() if shape == E_SHAPE.LASSO else shape_points(shape, _drag_rect())
	_busy = true
	if _paints():
		var project := ToolsManager.current_project
		await paint_shape(ToolsManager.get_paint_layer(), points, shape_becomes, ToolsManager.current_color1, ToolsManager.current_color2, border_width)
		if project == ToolsManager.current_project:
			ToolsManager.get_node("/root/Editor/MessageLabel").show_step(project.undo_redo.get_history_count())
	else:
		var action_name : String = ["Rectangle", "Ellipse", "Triangle", "Diamond", "Hexagon", "Lasso"][shape] + " Selection"
		await selection.select_polygon(points, selection_mode, action_name)
	_busy = false

# -----------------------------------------------------------------------
#                                 Shapes
# -----------------------------------------------------------------------

## The box of a shape dragged from start to end. even: equal sides (a square or circle), or the
## regular shape (an equilateral triangle, a regular hexagon), growing toward the drag.
static func shape_rect(kind : E_SHAPE, start : Vector2, end : Vector2, even : bool) -> Rect2:
	var size := end - start
	if even and kind != E_SHAPE.LASSO:
		var height_per_width := sqrt(3.0) / 2.0 if kind in [E_SHAPE.TRIANGLE, E_SHAPE.HEXAGON] else 1.0
		var width := maxf(absf(size.x), absf(size.y) / height_per_width)
		size = Vector2(width * (signf(size.x) if size.x != 0.0 else 1.0), width * height_per_width * (signf(size.y) if size.y != 0.0 else 1.0))
	return Rect2(start, size).abs()

## A shape's corners in a box (canvas pixels): the ellipse as many short sides. Not the lasso
## (its own points).
static func shape_points(kind : E_SHAPE, rect : Rect2) -> PackedVector2Array:
	var p := rect.position
	var s := rect.size
	match kind:
		E_SHAPE.ELLIPSE:
			var points := PackedVector2Array()
			var segments := clampi(int(s.length() / 4.0), 24, 256)
			for i in segments:
				points.append(rect.get_center() + Vector2.from_angle(TAU * i / segments) * s * 0.5)
			return points
		E_SHAPE.TRIANGLE:
			return PackedVector2Array([p + Vector2(s.x * 0.5, 0.0), p + s, p + Vector2(0.0, s.y)])
		E_SHAPE.DIAMOND:
			return PackedVector2Array([p + Vector2(s.x * 0.5, 0.0), p + Vector2(s.x, s.y * 0.5), p + Vector2(s.x * 0.5, s.y), p + Vector2(0.0, s.y * 0.5)])
		E_SHAPE.HEXAGON: # Flat top and bottom
			return PackedVector2Array([p + Vector2(s.x * 0.25, 0.0), p + Vector2(s.x * 0.75, 0.0), p + Vector2(s.x, s.y * 0.5),
				p + Vector2(s.x * 0.75, s.y), p + Vector2(s.x * 0.25, s.y), p + Vector2(0.0, s.y * 0.5)])
	return PackedVector2Array([p, p + Vector2(s.x, 0.0), p + s, p + Vector2(0.0, s.y)])

## Paints a shape (its corners in canvas pixels) on a layer as one undo step: filled with color1, a
## border in color1 (border_width wide, inside the shape), filled with color2 and bordered with
## color1, or erased. Only inside the current selection, with soft edges. A layer with pixels gets
## them painted; a vector brush layer gets fill strokes (erasing ones for Erase), as the bucket
## makes. Returns false if nothing was painted (outside the canvas or the selection).
static func paint_shape(layer : base_layer, points : PackedVector2Array, becomes : E_BECOMES, color1 : Color, color2 : Color, border_width : float) -> bool:
	var project := layer.parent_project if layer else null
	if project == null or points.size() < 3 or becomes == E_BECOMES.SELECTION or !(layer.has_pixels() or layer.has_strokes()):
		return false
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	var area := Rect2i(bounds.position.floor() - Vector2.ONE * 2.0, bounds.size.ceil() + Vector2.ONE * 4.0) # Room for the soft edge
	if !layer.has_pixels():
		return _add_vector_shape(layer, points, becomes, color1, color2, border_width)
	var masks : Array = [] # [{mask, at, color, erase}], painted in order
	if becomes in [E_BECOMES.FILL, E_BECOMES.FILL_AND_BORDER, E_BECOMES.ERASE]:
		var filled : Dictionary = await project.selection.render_mask([_shape_node(points)], area)
		filled.color = color2 if becomes == E_BECOMES.FILL_AND_BORDER else color1
		filled.erase = becomes == E_BECOMES.ERASE
		masks.append(filled)
	if becomes in [E_BECOMES.BORDER, E_BECOMES.FILL_AND_BORDER]:
		# The shape minus the shape shrunk by the width (nothing left inside: all border)
		var nodes : Array = [_shape_node(points)]
		for inner in Geometry2D.offset_polygon(points, -border_width, Geometry2D.JOIN_MITER):
			var hole := _shape_node(inner)
			var subtract := CanvasItemMaterial.new()
			subtract.blend_mode = CanvasItemMaterial.BLEND_MODE_SUB
			hole.material = subtract
			nodes.append(hole)
		var border : Dictionary = await project.selection.render_mask(nodes, area)
		border.color = color1
		border.erase = false
		masks.append(border)
	masks = masks.filter(func(entry): return !entry.mask.is_empty())
	if masks.is_empty() or !is_instance_valid(layer) or layer.parent_project != project:
		return false
	var action_name : String = ["", "Fill Shape", "Border Shape", "Fill and Border Shape", "Erase Shape"][becomes]
	await layer.apply_masks(masks, action_name)
	return true

## On a vector brush layer: a shape stroke keeping its corners (Stroke Edit moves them later),
## clipped to the current selection like brush strokes.
static func _add_vector_shape(layer : base_layer, points : PackedVector2Array, becomes : E_BECOMES, color1 : Color, color2 : Color, border_width : float) -> bool:
	var project := layer.parent_project
	var to_layer : Transform2D = (layer.main_object as Node2D).get_global_transform().affine_inverse()
	var none := Color(color1, 0.0)
	var stroke := Stroke.new()
	match becomes:
		E_BECOMES.FILL: stroke.set_shape(to_layer * points, color1, none, 0.0)
		E_BECOMES.BORDER: stroke.set_shape(to_layer * points, Color(color1, 0.0), color1, border_width)
		E_BECOMES.FILL_AND_BORDER: stroke.set_shape(to_layer * points, color2, color1, border_width)
		E_BECOMES.ERASE:
			stroke.mode = Stroke.MODE.ERASE
			stroke.set_shape(to_layer * points, Color.WHITE, none, 0.0)
	var selection : PixelSelection = project.selection
	if selection and selection.has_selection():
		var selected_area := selection.get_bounds()
		var mask : Image
		if selected_area.has_area():
			mask = selection.image.get_region(selected_area)
			mask.convert(Image.FORMAT_L8)
		else:
			mask = Image.create(1, 1, false, Image.FORMAT_L8)
		stroke.set_clip(mask, to_layer * Vector2(selected_area.position))
	var new_strokes : Array[Stroke] = layer.strokes.duplicate()
	new_strokes.append(stroke)
	var history : ProjectHistory = project.history
	history.create_action(["", "Fill Shape", "Border Shape", "Fill and Border Shape", "Erase Shape"][becomes])
	history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
	history.add_do_property(layer, "strokes", new_strokes) # Puts the stroke's node on the layer too
	history.commit_action()
	ProjectsManager.send_changed_signal()
	return true

static func _shape_node(points : PackedVector2Array) -> Polygon2D:
	var polygon := Polygon2D.new()
	polygon.polygon = points
	polygon.antialiased = true
	return polygon

## Selects the color area under a canvas position (as the canvas shows it).
func magic_wand(at : Vector2, selection_mode : PixelSelection.MODE) -> bool:
	var canvas : Texture2D = mt_globals.main_window.app_render.get_texture()
	var start := Vector2i(at.floor())
	if is_out_of_bounds(start, Vector2i(canvas.get_size())):
		return false
	_busy = true
	BusyIndicator.begin(self, "Selecting")
	var result : Dictionary = await GpuFill.fill_mask(canvas, start, tolerance, contiguous) # A few frames
	if !result.mask.is_empty():
		await _selection().select_mask(result.mask, result.rect.position, selection_mode)
	_busy = false
	BusyIndicator.end(self)
	return !result.mask.is_empty()

func cancel_tool():
	tool_active = false
	_moving = false
	_end_move_preview()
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
	if _moving:
		# The moved pixels show under the drag; the selection's box shows where it lands
		if is_instance_valid(_move_preview) and _move_preview.get_parent() == null:
			image_view.add_child.call_deferred(_move_preview)
		var box := Rect2(_selection().get_bounds())
		box.position += _move_offset()
		image_view.draw_rect(box, Color.BLACK, false, 2.0 * px)
		image_view.draw_rect(box, Color.WHITE, false, px)
		return
	var outline := PackedVector2Array()
	if shape == E_SHAPE.LASSO:
		outline = _lasso.duplicate()
		outline.append(_end)
	elif shape != E_SHAPE.MAGIC_WAND:
		outline = shape_points(shape, _drag_rect())
	# Painting: shows what the shape will paint, half see-through
	if _paints() and shape_becomes != E_BECOMES.ERASE and outline.size() >= 3 and Geometry2D.triangulate_polygon(outline).size() > 0:
		var preview_color : Color = ToolsManager.current_color2 if shape_becomes == E_BECOMES.FILL_AND_BORDER else ToolsManager.current_color1
		preview_color.a *= 0.5
		image_view.draw_colored_polygon(outline, preview_color)
	if outline.size() >= 2:
		outline.append(outline[0])
		image_view.draw_polyline(outline, Color.BLACK, 2.0 * px)
		image_view.draw_polyline(outline, Color.WHITE, px)
