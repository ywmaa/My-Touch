extends ToolBase

## Fills the area under the click, as seen on the canvas (all visible layers), into the
## active paint layer. The fill is stored as a stroke, so it undoes and saves like the brush.

enum E_FILL_MODE { CONTIGUOUS, GLOBAL }
var fill_mode : E_FILL_MODE = E_FILL_MODE.CONTIGUOUS
var tolerance := 0.1
## Grows the fill under the soft edges of the lines, so no light halo is left between them.
var grow := 1
## Fills stop at the guides (shown ones), as if they were lines drawn on the canvas.
var guides_as_walls := false
var drawing_color1 := Color.BLACK
var drawing_color2 := Color.WHITE
var switch_color_function : Callable = switch_color

## Seconds the filling animation lasts, at most.
const ANIMATION_MAX_DURATION := 0.8
const ANIMATION_MIN_DURATION := 0.3

func _init():
	tool_name = "Bucket Tool"
	tool_button_shortcut = "K"
	tool_desc = "Click to fill an area with the color (hold Shift to fill every matching pixel)"
	tool_icon = get_icon_from_project_folder("bucket")

func get_inspector_properties():
	var PropertiesGroups : Array[String] = ["Settings", "Color"]
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["fill_mode,Contiguous,Global"] = "Settings"
	PropertiesToShow["tolerance:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
	PropertiesToShow["grow:minvalue:0:maxvalue:4:step:1"] = "Settings"
	PropertiesToShow["guides_as_walls"] = "Settings"
	PropertiesToShow["drawing_color1"] = "Color"
	PropertiesToShow["drawing_color2"] = "Color"
	PropertiesToShow["switch_color_function"] = "Color"
	return [PropertiesGroups, PropertiesToShow]

func switch_color():
	var color1 : Color = drawing_color1
	drawing_color1 = drawing_color2
	drawing_color2 = color1
	changed.emit()

func shortcut_pressed():
	if Input.is_action_just_pressed("bucket") and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
		fill(ToolsManager.current_mouse_position)
		return
	if ToolsManager.canvas_press_started() and ToolsManager.current_tool == self:
		fill(ToolsManager.current_mouse_position)

func mouse_pressed(_event : InputEventMouseButton, _image : base_layer):
	pass

func mouse_moved(_event : InputEventMouseMotion):
	pass

func key_pressed(_event : InputEventKey):
	pass

func fill(canvas_position : Vector2):
	fill_with_color(canvas_position, drawing_color1)

## Emitted when a fill started by fill_with_color is done (filled is false if nothing changed).
## With a raster layer and the animation, the pixels change when the animation ends.
signal fill_done(filled : bool)

## Fills at canvas_position with the tool's settings but the given color (e.g. a color dropped on
## the canvas). animate: null follows the preference. Returns false if no fill started.
func fill_with_color(canvas_position : Vector2, color : Color, animate = null) -> bool:
	if !ToolsManager.current_project:
		return false
	var canvas : Texture2D = mt_globals.main_window.app_render.get_texture()
	var size := Vector2i(canvas.get_size())
	var start := Vector2i(canvas_position.floor())
	if is_out_of_bounds(start, size):
		return false
	if filling:
		return false
	var p_animate : bool = mt_globals.get_config("animate_fill") if animate == null else animate
	# Shift flips the mode, like other paint apps
	var contiguous : bool = (fill_mode == E_FILL_MODE.CONTIGUOUS) != Input.is_key_pressed(KEY_SHIFT)
	var project := ToolsManager.current_project
	var allowed : Texture2D = project.selection.texture # Fills stay inside the pixel selection
	if guides_as_walls and !project.guides.is_empty() and mt_globals.get_config("show_guides"):
		allowed = GpuFill.texture_from_bytes(_with_guide_walls(project.selection.get_alpha_bytes(), size, project), size)
	filling = true
	BusyIndicator.begin(self, "Filling")
	_fill_on_gpu(canvas, start, tolerance, contiguous, allowed, project, color, grow, p_animate)
	return true

## Works out the area on the GPU (a few frames), then fills it.
func _fill_on_gpu(canvas : Texture2D, start : Vector2i, p_tolerance : float, contiguous : bool, allowed : Texture2D,
		project : Project, color : Color, p_grow : int, p_animate : bool) -> void:
	var result : Dictionary = await GpuFill.fill_mask(canvas, start, p_tolerance, contiguous, allowed)
	_finish_fill(result, project, start, color, p_grow, p_animate)

## The selection bytes (one per canvas pixel, 0 = never filled) with the guides' pixel rows and
## columns closed. Without a selection, everything else is open. The fill's grow then covers
## the closed line from both sides.
static func _with_guide_walls(selected : PackedByteArray, size : Vector2i, project : Project) -> PackedByteArray:
	if project.guides.is_empty() or !mt_globals.get_config("show_guides"):
		return selected
	var bytes := selected.duplicate()
	if bytes.size() != size.x * size.y:
		bytes = PackedByteArray()
		bytes.resize(size.x * size.y)
		bytes.fill(255)
	for guide in project.guides:
		var at := int(roundf(guide.position))
		if guide.vertical and at >= 0 and at < size.x:
			for y in size.y:
				bytes[y * size.x + at] = 0
		elif !guide.vertical and at >= 0 and at < size.y:
			_close_row(bytes, at, size.x)
	return bytes

static func _close_row(bytes : PackedByteArray, row : int, width : int) -> void:
	for x in width:
		bytes[row * width + x] = 0

## Set while a fill is being computed, further clicks are ignored until it's done.
var filling : bool = false

func _finish_fill(result : Dictionary, project : Project, start : Vector2i, color : Color, p_grow : int, p_animate : bool):
	filling = false
	var mask : Image = result.mask
	if mask.is_empty() or project != ToolsManager.current_project:
		BusyIndicator.end(self)
		fill_done.emit(false)
		return
	var rect : Rect2i = result.rect
	if guides_as_walls and p_grow > 0:
		# Room around the mask, so its grow covers the guide's own pixel line (closed while filling)
		var padded := Image.create(mask.get_width() + p_grow * 2, mask.get_height() + p_grow * 2, false, mask.get_format())
		padded.blit_rect(mask, Rect2i(Vector2i.ZERO, mask.get_size()), Vector2i(p_grow, p_grow))
		mask = padded
		rect = rect.grow(p_grow)

	var layer := ToolsManager.get_paint_layer()
	if layer.has_pixels(): # Pixels: the fill is drawn into the layer (it adds the undo step)
		var center := Vector2(start - rect.position) if p_animate else Vector2.INF
		await layer.apply_fill(mask, rect.position, color, p_grow, center)
		BusyIndicator.end(self)
		fill_done.emit(true)
		return
	var layer_node := layer.main_object as Node2D
	# The canvas render and the layer may not share the same origin
	var layer_position : Vector2 = layer_node.get_global_transform().affine_inverse() * Vector2(rect.position)

	var stroke := Stroke.new()
	stroke.type = Stroke.TYPE.FILL
	stroke.set_fill(mask, layer_position, color, p_grow)

	var history : ProjectHistory = project.history
	history.create_action("Bucket Fill")
	history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
	var new_strokes : Array[Stroke] = layer.strokes.duplicate()
	new_strokes.append(stroke)
	history.add_do_property(layer, "strokes", new_strokes) # Puts the stroke's node on the layer too
	history.commit_action()
	stroke.need_redraw = false

	if p_animate:
		animate(stroke, Vector2(start - rect.position), rect.size)
	ProjectsManager.send_changed_signal()
	ToolsManager.get_node("/root/Editor/MessageLabel").show_step(project.undo_redo.get_history_count())
	BusyIndicator.end(self)
	fill_done.emit(true)

## Only for show: the fill is already complete in the layer, the shader reveals it from the click.
func animate(stroke : Stroke, center : Vector2, fill_size : Vector2i):
	var material := stroke.stroke_node.material as ShaderMaterial
	var corners : Array[Vector2] = [Vector2.ZERO, Vector2(fill_size.x, 0), Vector2(0, fill_size.y), Vector2(fill_size)]
	var max_radius := 1.0
	for corner in corners:
		max_radius = maxf(max_radius, center.distance_to(corner))
	material.set_shader_parameter("center", center)
	material.set_shader_parameter("max_radius", max_radius)
	material.set_shader_parameter("progress", 0.0)
	var duration := clampf(max_radius / 1500.0, ANIMATION_MIN_DURATION, ANIMATION_MAX_DURATION)
	var tween := ToolsManager.create_tween()
	tween.tween_method(func(value: float): material.set_shader_parameter("progress", value), 0.0, 1.0, duration)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	if ToolsManager.current_tool != self:
		return
	draw_crosshair(image_view, mouse_position, 6, Color.WHITE)

## For the API (api.describe): what each setting does.
func get_property_descriptions() -> Dictionary:
	return {
		"fill_mode": "Contiguous: the connected area under the point; Global: every matching pixel",
		"tolerance": "how different a color can be and still be filled (0 exact, 1 everything)",
		"grow": "pixels the fill grows under line edges, so no light gap is left",
		"guides_as_walls": "fills stop at the guides (when guides are shown), as if they were lines on the canvas",
		"drawing_color1": "fill color",
		"drawing_color2": "second color (swap)",
	}
