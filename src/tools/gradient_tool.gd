extends ToolBase

## Drag on the canvas to create a gradient layer from the press point to the release point.
## When the active layer is a gradient layer, its end handles can always be dragged to edit it,
## and the tool settings show (and change) that layer's gradient.
## Works the same with a mouse and with touch (touch is emulated as the left mouse button).

enum E_MODE { DRAW, ERASE }
enum E_SHAPE { LINEAR, RADIAL, REFLECTED, CONIC, BOX }
enum E_AREA { NEW_LAYER, COLOR_AREA, SAME_COLOR }

var mode : E_MODE = E_MODE.DRAW:
	set(v):
		mode = v
		_on_settings_changed()
var shape : E_SHAPE = E_SHAPE.LINEAR:
	set(v):
		shape = v
		_on_settings_changed()
## The colors along the gradient, any number of stops (like Blender's Color Ramp).
var color_ramp : Gradient = GradientText.two_colors(Color.BLACK, Color.WHITE):
	set(v):
		color_ramp = v if v else GradientText.two_colors(Color.BLACK, Color.WHITE)
		_on_settings_changed()
## The first and last stops: the toolbar's two colors.
var drawing_color1 : Color:
	get:
		return color_ramp.get_color(0)
	set(v):
		_set_stop_color(0, v)
var drawing_color2 : Color:
	get:
		return color_ramp.get_color(color_ramp.get_point_count() - 1)
	set(v):
		_set_stop_color(color_ramp.get_point_count() - 1, v)
var switch_color_function : Callable = switch_color
## Makes the last stop the first color, fully transparent (a fade out).
var fade_end_function : Callable = fade_end
var opacity : float = 1.0:
	set(v):
		opacity = v
		_on_settings_changed()
## Where the gradient goes: a new gradient layer (editable later), or painted into the active
## paint layer inside the color area under the press, like the bucket: the connected area of that
## color, or that color everywhere.
var area : E_AREA = E_AREA.NEW_LAYER:
	set(v):
		area = v
		changed.emit()
## How different a color can be and still be in the area (0 exact, 1 everything).
var area_tolerance := 0.1

## Handle size on screen, bigger on touch screens so fingers can grab them.
const HANDLE_RADIUS_MOUSE := 7.0
const HANDLE_RADIUS_TOUCH := 22.0
## Drags shorter than this (screen pixels) are treated as a tap and ignored.
const MIN_DRAG_DISTANCE := 4.0

## The layer whose gradient is being created or edited (any layer with a Gradient node).
var edited_layer : base_layer
## Which point is being dragged: -1 none, 0 start, 1 end (a new gradient drags its end).
var dragged_point : int = -1
var is_new_gradient : bool = false
# Points before dragging a handle, for undo.
var points_before_edit : PackedVector2Array
# Canvas pixels per screen pixel, taken from the preview when drawing.
var view_scale : float = 1.0
# Set while copying a layer's gradient into the settings, so it isn't written back.
var _syncing : bool = false
var _synced_layer : base_layer

func _init():
	tool_name = "Gradient Tool"
	tool_button_shortcut = "Shift+D"
	tool_desc = "Drag to create a gradient layer, drag its ends to edit it"
	tool_icon = get_icon_from_project_folder("gradient")

func get_inspector_properties():
	var PropertiesGroups : Array[String] = ["Settings", "Color"]
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["mode,Draw,Erase"] = "Settings"
	PropertiesToShow["shape,Linear,Radial,Reflected,Conic,Box"] = "Settings"
	if mode == E_MODE.DRAW:
		PropertiesToShow["area,New layer,Color area,Same color everywhere"] = "Settings"
		if area != E_AREA.NEW_LAYER:
			PropertiesToShow["area_tolerance:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
	PropertiesToShow["opacity:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
	if mode == E_MODE.DRAW:
		PropertiesToShow["color_ramp"] = "Color"
		PropertiesToShow["switch_color_function"] = "Color"
		PropertiesToShow["fade_end_function"] = "Color"
	return [PropertiesGroups, PropertiesToShow]

func _set_stop_color(index : int, color : Color) -> void:
	var ramp : Gradient = color_ramp.duplicate()
	ramp.set_color(index, color)
	color_ramp = ramp

## Flips the ramp (with two stops: swaps the colors).
func switch_color():
	var ramp : Gradient = color_ramp.duplicate()
	ramp.reverse()
	color_ramp = ramp
	changed.emit()

func fade_end():
	var faded := drawing_color1
	faded.a = 0.0
	drawing_color2 = faded
	changed.emit()

func _on_settings_changed():
	if _syncing:
		return
	changed.emit()
	# Settings apply to the active gradient layer, so it can be tweaked any time.
	var layer := get_editable_layer()
	if layer:
		_apply_settings_to(layer)
		_synced_state = _layer_state(layer) # Our own change, don't sync it back
		ProjectsManager.send_changed_signal()

## The ramp a layer gets: the tool's, with the opacity applied (erase: fully at the start, fading
## to no erasing at the end).
func get_layer_ramp() -> Gradient:
	if mode == E_MODE.ERASE:
		return GradientText.two_colors(Color(0, 0, 0, opacity), Color(0, 0, 0, 0))
	return GradientText.with_alpha_scaled(color_ramp, opacity)

func _apply_settings_to(layer: base_layer):
	if layer.type == base_layer.LAYER_TYPE.GRADIENT and layer is object_layer: # (Erasing is a gradient layer's)
		layer.mode = object_layer.MODE.ERASE if mode == E_MODE.ERASE else object_layer.MODE.DRAW
	_put(layer, "shape", shape)
	_put(layer, "ramp", get_layer_ramp())

## Show the layer's gradient in the tool settings (e.g. after it was edited in the inspector).
func _sync_settings_from(layer: base_layer):
	_syncing = true
	mode = E_MODE.ERASE if _erases(layer) else E_MODE.DRAW
	shape = int(_value(layer, "shape")) as E_SHAPE
	var layer_ramp : Gradient = _value(layer, "ramp")
	# Opacity is the most opaque stop's alpha; the ramp keeps the stops' alpha relative to it
	var most_opaque := 0.0
	for color in layer_ramp.colors:
		most_opaque = maxf(most_opaque, color.a)
	opacity = most_opaque if most_opaque > 0.0 else 1.0
	if mode == E_MODE.DRAW:
		color_ramp = GradientText.with_alpha_scaled(layer_ramp, 1.0 / opacity)
	_syncing = false
	changed.emit()

# Last known gradient of the synced layer, to notice edits made elsewhere (e.g. the inspector)
var _synced_state : Array = []

func _layer_state(layer: base_layer) -> Array:
	return [GradientText.to_text(_value(layer, "ramp")), _value(layer, "shape"), _erases(layer)]

## The active layer when it's visible and has a Gradient node (a gradient layer, or any layer one
## was added to): the one handles and settings edit.
func get_editable_layer() -> base_layer:
	if !ToolsManager.current_project:
		return null
	var layer := ToolsManager.current_project.layers_container.get_active_layer()
	if layer == null or layer.hidden or !ToolsManager.current_project.layers_container.find_parent_array(layer) \
			or EffectGraph.find_type(layer.effect_graph, "gradient") < 0 or !layer.can_draw("gradient"):
		return null
	return layer

## A setting of the layer's (first) Gradient node.
static func _value(layer : base_layer, setting : String):
	return layer.node_setting("gradient", setting)

static func _put(layer : base_layer, setting : String, value) -> void:
	layer.set_node_setting("gradient", setting, value)

## Whether the layer's gradient erases (gradient layers can).
static func _erases(layer : base_layer) -> bool:
	return layer is object_layer and layer.type == base_layer.LAYER_TYPE.GRADIENT and layer.mode == object_layer.MODE.ERASE


## Shift+D again: the next shape (linear, radial, reflected, conic, box).
func shortcut_repeated() -> void:
	if tool_active:
		return
	shape = next_option(shape, E_SHAPE.size()) as E_SHAPE
	announce("Gradient: " + E_SHAPE.keys()[shape].capitalize())

# Polled every frame, like the brush, so it works even when no layer is selected yet.
func shortcut_pressed():
	if ToolsManager.current_tool != self:
		if tool_active:
			cancel_tool()
		_synced_layer = null
		return
	if Input.is_action_just_pressed("cancel") and tool_active:
		cancel_tool()
		return
	if _area_dragging:
		_area_end = ToolsManager.current_mouse_position
		if !Input.is_action_pressed("mouse_left"):
			_finish_area_drag()
		return
	if ToolsManager.canvas_press_started() and !tool_active and _paints_in_area():
		_begin_area_drag(ToolsManager.current_mouse_position)
	elif ToolsManager.canvas_press_started() and !tool_active:
		_begin_drag(ToolsManager.current_mouse_position)
	elif tool_active:
		_drag_to(ToolsManager.current_mouse_position)
		if !Input.is_action_pressed("mouse_left"):
			confirm_tool()

## Called every frame while this is the current tool (even when the mouse is over other panels):
## keeps the settings showing the active gradient layer, e.g. after editing it in the inspector.
func update_every_frame():
	var layer := get_editable_layer()
	if layer and !tool_active and (layer != _synced_layer or _layer_state(layer) != _synced_state):
		_sync_settings_from(layer)
	_synced_layer = layer
	_synced_state = _layer_state(layer) if layer else []

func mouse_pressed(event : InputEventMouseButton, _image : base_layer):
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and tool_active:
		cancel_tool()

func mouse_moved(_event : InputEventMouseMotion):
	if tool_active and !_area_dragging:
		_drag_to(ToolsManager.current_mouse_position)

func key_pressed(_event : InputEventKey):
	pass

func multi_touch_started():
	# Pinching or panning with two fingers, the first finger was not meant to draw.
	if tool_active:
		cancel_tool()

func _handle_radius() -> float:
	var radius := HANDLE_RADIUS_TOUCH if DisplayServer.is_touchscreen_available() else HANDLE_RADIUS_MOUSE
	return radius * view_scale

func _begin_drag(pos: Vector2):
	# Grab a handle of the active gradient layer, the nearest one wins.
	var layer := get_editable_layer()
	if layer:
		var grab_distance := _handle_radius() * 1.5
		var to_start := pos.distance_to(layer.point_to_canvas(_value(layer, "start_point")))
		var to_end := pos.distance_to(layer.point_to_canvas(_value(layer, "end_point")))
		if min(to_start, to_end) <= grab_distance:
			edited_layer = layer
			dragged_point = 0 if to_start < to_end else 1
			is_new_gradient = false
			points_before_edit = PackedVector2Array([_value(layer, "start_point"), _value(layer, "end_point")])
			super.enable_tool()
			return
	# Otherwise create a new gradient layer, on top
	var project := ToolsManager.current_project
	edited_layer = object_layer.new(base_layer.LAYER_TYPE.GRADIENT)
	edited_layer.name = _unused_gradient_name()
	edited_layer.parent_project = project
	edited_layer.ensure_template()
	_apply_settings_to(edited_layer)
	edited_layer.get_canvas_node().visible = false # Until it is dragged
	project.layers_container.add_layer(edited_layer)
	var point := edited_layer.point_from_canvas(pos)
	_put(edited_layer, "start_point", point)
	_put(edited_layer, "end_point", point)
	dragged_point = 1
	is_new_gradient = true
	super.enable_tool()

func _unused_gradient_name() -> String:
	var names : Array = []
	for l in ToolsManager.current_project.layers_container.layers:
		names.append(l.name)
	var count := 1
	while names.has("Gradient %d" % count):
		count += 1
	return "Gradient %d" % count

func _drag_to(pos: Vector2):
	if edited_layer == null:
		return
	var point := edited_layer.point_from_canvas(pos)
	if dragged_point == 0:
		_put(edited_layer, "start_point", point)
	else:
		_put(edited_layer, "end_point", point)
	edited_layer.get_canvas_node().visible = !is_new_gradient or _dragged_far_enough()

func _dragged_far_enough() -> bool:
	return edited_layer.point_to_canvas(_value(edited_layer, "start_point")).distance_to(edited_layer.point_to_canvas(_value(edited_layer, "end_point"))) >= MIN_DRAG_DISTANCE * view_scale

func cancel_tool():
	if _area_dragging or _area_busy:
		_end_area_drag()
		super.cancel_tool()
		return
	if edited_layer:
		if is_new_gradient:
			_remove_new_layer()
		elif points_before_edit.size() == 2:
			_set_layer_points(edited_layer, points_before_edit)
	super.cancel_tool()
	_end_drag()

func confirm_tool():
	if _area_dragging:
		_finish_area_drag()
		return
	if edited_layer == null:
		tool_active = false
		return
	if is_new_gradient:
		if !_dragged_far_enough():
			_remove_new_layer() # A tap, not a gradient
			tool_active = false
			_end_drag()
			return
		_commit_new_layer()
	else:
		var points_after := PackedVector2Array([_value(edited_layer, "start_point"), _value(edited_layer, "end_point")])
		if points_after == points_before_edit:
			tool_active = false
			_end_drag()
			return
		var history : ProjectHistory = ToolsManager.current_project.history
		history.create_action("Edit Gradient")
		history.add_do_method(edited_layer.set_node_setting.bind("gradient", "start_point", points_after[0]))
		history.add_do_method(edited_layer.set_node_setting.bind("gradient", "end_point", points_after[1]))
		history.add_undo_method(edited_layer.set_node_setting.bind("gradient", "start_point", points_before_edit[0]))
		history.add_undo_method(edited_layer.set_node_setting.bind("gradient", "end_point", points_before_edit[1]))
		history.commit_action(false)
	_end_drag()
	super.confirm_tool()

func _end_drag():
	dragged_point = -1
	is_new_gradient = false
	edited_layer = null

func _set_layer_points(layer: base_layer, new_points: PackedVector2Array):
	_put(layer, "start_point", new_points[0])
	_put(layer, "end_point", new_points[1])

func _remove_new_layer():
	ToolsManager.current_project.layers_container.remove_layer(edited_layer)
	edited_layer = null
	is_new_gradient = false

func _commit_new_layer():
	var layers : layers_manager = ToolsManager.current_project.layers_container
	var previous_selection : Array[base_layer] = layers.selected_layers.duplicate()
	previous_selection.erase(edited_layer)
	var new_selection : Array[base_layer] = [edited_layer]
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action("Gradient Layer")
	history.add_do_method(layers.add_layer.bind(edited_layer))
	history.add_do_property(layers, "selected_layers", new_selection)
	history.add_do_reference(edited_layer)
	history.add_undo_method(layers.remove_layer.bind(edited_layer))
	history.add_undo_property(layers, "selected_layers", previous_selection)
	history.commit_action(false)
	edited_layer.get_canvas_node().visible = true
	# The new gradient becomes the active layer, so it can be edited right away
	layers.selected_layers = new_selection
	_synced_layer = edited_layer
	_synced_state = _layer_state(edited_layer)


func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	var screen_scale := image_view.get_global_transform_with_canvas().get_scale().x
	view_scale = 1.0 / screen_scale if screen_scale > 0.0 else 1.0
	_image_view = image_view
	if _area_dragging or _area_busy:
		_draw_area_handles(image_view)
		return
	var layer : base_layer = edited_layer if edited_layer else get_editable_layer()
	if layer == null or (is_new_gradient and !_dragged_far_enough()):
		if !DisplayServer.is_touchscreen_available():
			draw_crosshair(image_view, mouse_position, 3, Color.WHITE)
		return
	var line_width := 1.5 * view_scale
	var radius := _handle_radius()
	var start := layer.point_to_canvas(_value(layer, "start_point"))
	var end := layer.point_to_canvas(_value(layer, "end_point"))
	# Dark outline under a light line so it's visible on any image
	image_view.draw_line(start, end, Color(0, 0, 0, 0.6), line_width * 3.0)
	image_view.draw_line(start, end, Color.WHITE, line_width)
	_draw_shape_guide(image_view, start, end, int(_value(layer, "shape")), line_width)
	for i in 2:
		var point := start if i == 0 else end
		var ramp : Gradient = _value(layer, "ramp")
		var handle_color : Color = ramp.get_color(0) if i == 0 else ramp.get_color(ramp.get_point_count() - 1)
		if _erases(layer):
			handle_color = Color.WHITE if i == 0 else Color.GRAY
		handle_color.a = 1.0
		image_view.draw_circle(point, radius, Color(0, 0, 0, 0.6))
		image_view.draw_circle(point, radius - line_width, handle_color)
		image_view.draw_arc(point, radius - line_width, 0.0, TAU, 32, Color.WHITE if dragged_point != i else ToolsManager.selected_tool_color, line_width)

## A faint outline of where the gradient ends: the circle (radial) or the square (box).
static func _draw_shape_guide(image_view : CanvasItem, start : Vector2, end : Vector2, shape : int, line_width : float) -> void:
	if shape == E_SHAPE.RADIAL:
		image_view.draw_arc(start, start.distance_to(end), 0.0, TAU, 64, Color(1, 1, 1, 0.5), line_width)
	elif shape == E_SHAPE.BOX:
		var along := end - start
		var across := along.orthogonal()
		var corners := PackedVector2Array([start + along + across, start - along + across, start - along - across, start + along - across, start + along + across])
		image_view.draw_polyline(corners, Color(1, 1, 1, 0.5), line_width)

# -----------------------------------------------------------------------
#      Limited to a color area: painted into the paint layer, like the bucket
# -----------------------------------------------------------------------

## Emitted when an area gradient is done (painted is false if nothing changed).
signal area_done(painted : bool)
signal _area_found

var _area_dragging := false # The button is held
var _area_busy := false # From the press until it's painted
var _area_start : Vector2
var _area_end : Vector2
var _area_result : Dictionary = {} # The color area: {mask, rect}, once found
var _area_token := 0 # Tells an outdated area search from the current one
var _area_preview : Sprite2D
var _area_lines : Node2D # Over the preview (the view's own drawing would be under it)
var _image_view : CanvasItem

func _paints_in_area() -> bool:
	return mode == E_MODE.DRAW and area != E_AREA.NEW_LAYER

func _begin_area_drag(pos : Vector2) -> bool:
	var project := ToolsManager.current_project
	if project == null or _area_busy:
		return false
	var canvas : Texture2D = mt_globals.main_window.app_render.get_texture()
	var start := Vector2i(pos.floor())
	if start.x < 0 or start.y < 0 or start.x >= canvas.get_width() or start.y >= canvas.get_height():
		return false
	_area_start = pos
	_area_end = pos
	_area_result = {}
	_area_token += 1
	_area_dragging = true
	_area_busy = true
	super.enable_tool()
	_find_area(canvas, start, area == E_AREA.COLOR_AREA, project.selection.texture, _area_token)
	return true

## The color area under the press, on the GPU (a few frames), as the canvas shows it then.
func _find_area(canvas : Texture2D, start : Vector2i, contiguous : bool, allowed : Texture2D, token : int) -> void:
	var result : Dictionary = await GpuFill.fill_mask(canvas, start, area_tolerance, contiguous, allowed)
	if token != _area_token:
		return
	_area_result = result
	_area_found.emit()

## The gradient's ramp and shape for a fill: ends relative to the mask's top left.
func _area_gradient(rect : Rect2i) -> Dictionary:
	return {ramp = Stroke.ramp_texture(GradientText.to_text(get_layer_ramp())), origin = Vector2.ZERO,
		start = _area_start - Vector2(rect.position), end = _area_end - Vector2(rect.position), shape = shape}

func _finish_area_drag() -> void:
	_area_dragging = false
	var token := _area_token
	if _area_start.distance_to(_area_end) < MIN_DRAG_DISTANCE * view_scale:
		_end_area_drag() # A tap, not a gradient
		tool_active = false
		area_done.emit(false)
		return
	if _area_result.is_empty():
		BusyIndicator.begin(self, "Filling")
		await _area_found
		BusyIndicator.end(self)
	if token != _area_token:
		return
	var painted := await _paint_area()
	_end_area_drag()
	tool_active = false
	area_done.emit(painted)

func _paint_area() -> bool:
	var project := ToolsManager.current_project
	var mask : Image = _area_result.get("mask", Image.new())
	if project == null or mask.is_empty():
		return false
	var rect : Rect2i = _area_result.rect
	var layer := ToolsManager.get_paint_layer()
	var gradient := _area_gradient(rect)
	if layer.has_pixels():
		await layer.apply_fill(mask, rect.position, Color.WHITE, 1, Vector2.INF, gradient)
		return true
	# A vector layer: a fill stroke with the gradient, its ends in the layer's space
	var to_layer := (layer.main_object as Node2D).get_global_transform().affine_inverse()
	var stroke := Stroke.new()
	stroke.type = Stroke.TYPE.FILL
	stroke.set_fill(mask, to_layer * Vector2(rect.position), Color.WHITE, 1)
	stroke.set_fill_gradient(GradientText.to_text(get_layer_ramp()), to_layer * _area_start, to_layer * _area_end, shape as Stroke.GRADIENT_SHAPE)
	var history : ProjectHistory = project.history
	history.create_action("Gradient Fill")
	history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
	var new_strokes : Array[Stroke] = layer.strokes.duplicate()
	new_strokes.append(stroke)
	history.add_do_property(layer, "strokes", new_strokes)
	history.commit_action()
	stroke.need_redraw = false
	ProjectsManager.send_changed_signal()
	return true

func _end_area_drag() -> void:
	_area_token += 1
	_area_dragging = false
	_area_busy = false
	_area_result = {}
	for node in [_area_preview, _area_lines]:
		if is_instance_valid(node):
			node.queue_free()
	_area_preview = null
	_area_lines = null

## While dragging: the gradient shown inside the area (once found), and the line with its ends.
func _draw_area_handles(image_view : CanvasItem) -> void:
	var mask : Image = _area_result.get("mask", Image.new())
	if !mask.is_empty() and _area_preview == null:
		_area_preview = Sprite2D.new()
		_area_preview.centered = false
		_area_preview.texture = ImageTexture.create_from_image(mask)
		_area_preview.position = Vector2(_area_result.rect.position)
		var material := ShaderMaterial.new()
		material.shader = preload("res://src/layers/shaders/bucket_fill.gdshader")
		material.set_shader_parameter("grow", 1)
		_area_preview.material = material
		image_view.add_child.call_deferred(_area_preview)
	if is_instance_valid(_area_preview):
		LayerPixels.set_fill_gradient(_area_preview.material, _area_gradient(_area_result.rect))
	if _area_lines == null:
		_area_lines = Node2D.new()
		_area_lines.z_index = 1 # Over the preview
		_area_lines.draw.connect(_draw_area_lines)
		image_view.add_child.call_deferred(_area_lines)
	elif is_instance_valid(_area_lines):
		_area_lines.queue_redraw()

func _draw_area_lines() -> void:
	var image_view := _area_lines
	if _area_start.distance_to(_area_end) < MIN_DRAG_DISTANCE * view_scale:
		return
	var line_width := 1.5 * view_scale
	image_view.draw_line(_area_start, _area_end, Color(0, 0, 0, 0.6), line_width * 3.0)
	image_view.draw_line(_area_start, _area_end, Color.WHITE, line_width)
	_draw_shape_guide(image_view, _area_start, _area_end, shape, line_width)
	for point in [_area_start, _area_end]:
		image_view.draw_circle(point, _handle_radius() * 0.5, Color(0, 0, 0, 0.6))
		image_view.draw_circle(point, _handle_radius() * 0.5 - line_width, Color.WHITE)

## For scripts (gradient.draw): a gradient from one canvas point to another with the tool's
## settings. Returns the new gradient layer's name, or the paint layer's for an area gradient,
## or "" if nothing was made.
func draw_between(from : Vector2, to : Vector2) -> String:
	if _paints_in_area():
		if !_begin_area_drag(from):
			return ""
		_area_end = to
		view_scale = 0.0 # (A script's short drag still counts)
		_finish_area_drag()
		var painted : bool = await area_done
		return ToolsManager.get_paint_layer().name if painted else ""
	var project := ToolsManager.current_project
	edited_layer = object_layer.new(base_layer.LAYER_TYPE.GRADIENT)
	edited_layer.name = _unused_gradient_name()
	edited_layer.parent_project = project
	edited_layer.ensure_template()
	_apply_settings_to(edited_layer)
	project.layers_container.add_layer(edited_layer)
	_put(edited_layer, "start_point", edited_layer.point_from_canvas(from))
	_put(edited_layer, "end_point", edited_layer.point_from_canvas(to))
	is_new_gradient = true
	_commit_new_layer()
	var made := edited_layer.name
	_end_drag()
	return made

## For the API (api.describe): what each setting does.
func get_property_descriptions() -> Dictionary:
	return {
		"mode": "Draw: colors; Erase: makes the layers below see-through along it (a new gradient layer)",
		"shape": "Linear: along the line; Radial: circles around the start; Reflected: both ways from the start; Conic: once around the start, from the line's direction; Box: squares around the start, turned with the line",
		"opacity": "how opaque the gradient is at its most opaque stop",
		"area": "where it goes: New layer (a gradient layer, editable later by its ends), Color area (painted into the active paint layer inside the connected area of the color under the start, like the bucket) or Same color everywhere (inside every pixel of that color)",
		"area_tolerance": "Color area / Same color: how different a color can be and still be in the area (0 exact, 1 everything)",
		"color_ramp": "the colors along the gradient, as text: \"0:#000000 0.5:#ff0000 1:#ffffff\"",
	}
