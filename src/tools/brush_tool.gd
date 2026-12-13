extends ToolBase

enum E_BRUSH_TYPE {
  BRUSH_DRAW,
  BRUSH_ERASE,
  BRUSH_CLONE,
  BRUSH_NORMALMAP,
  BRUSH_SHADING,
  BRUSH_SMUDGE, # Only append: presets store the index
}

enum E_BRUSH_SHAPE {
  BRUSH_CIRCLE,
  BRUSH_TEXTURE,
  BRUSH_LINE
}

var brush_type : E_BRUSH_TYPE = E_BRUSH_TYPE.BRUSH_DRAW:
	set(v):
		brush_type = v if fixed_brush_type < 0 else fixed_brush_type
		update_tool_ui.call_deferred()
## Set by tools made from this one that only draw or only erase (painting mode's Draw and Erase):
## brush_type stays this, whatever a preset says, and isn't offered in the settings.
var fixed_brush_type : int = -1

## Whether the B key (hold to brush) uses this tool. Draw takes it over in painting mode.
func answers_brush_key() -> bool:
	return !ToolsManager.painting_mode

var brush_shape : E_BRUSH_SHAPE = E_BRUSH_SHAPE.BRUSH_CIRCLE:
	set(v):
		brush_shape = v
		update_tool_ui.call_deferred()

# must have an initial type so the inspector knows the value type
var current_brush_texture_resource : brush_texture_resource:
	set(v):
		current_brush_texture_resource = v
		update_tool_ui.call_deferred()

@export var crosshair_color := Color(1.0, 1.0, 1.0, 1.0)
@export var crosshair_size := 3
@export var crosshair_size_ruler := 32

var brushsize := 100.0:
	set(x):
		brushsize = x
		brush_offset = Vector2(0.5, 0.5) * float(int(x) % 2)

var brush_offset := Vector2(0.5, 0.5)
var hardness := 1.0
var opacity : float = 1.0
enum pen_flag{size,opacity,tint}
var pen_pressure_usage : pen_flag = pen_flag.size

#var drawing := false
var drawing_color1 := Color()
var drawing_color2 := Color()
## Pigment mixing (paint layers): the paint mixes with the paint under it as real paints do (blue
## over yellow makes green). Can be switched while painting (P), the stroke follows.
## Texture tips on paint layers: how the tip turns. Fixed: always tip_angle. Follow stroke: along
## the stroke's direction (+ tip_angle). Pen tilt: the way the pen leans (+ tip_angle; tablets that
## report tilt, else like Fixed). Angles are on the canvas, whichever way the view is turned.
enum E_TIP_ROTATION { FIXED, FOLLOW_STROKE, PEN_TILT } # Only append (presets store the index)
var tip_rotation : E_TIP_ROTATION = E_TIP_ROTATION.FIXED
## Degrees, clockwise.
var tip_angle : float = 0.0
## The stroke's direction (radians) over the part being dabbed, for Follow stroke.
var _stroke_direction : float = 0.0

var pigment_mixing := false:
	set(v):
		pigment_mixing = v
		if _has_pixels(edited_object) and brush_type in [E_BRUSH_TYPE.BRUSH_DRAW, E_BRUSH_TYPE.BRUSH_SHADING, E_BRUSH_TYPE.BRUSH_SMUDGE]:
			edited_object.set_stroke_pigment(v)
## Smudge: how much of the paint it carries each dab lays down (1: drags the paint all the way,
## low: a light blend). Pen pressure on opacity changes it too.
var smudge_strength := 0.6
## Draw on Paint layers: how wet the paint is. Above 0 the brush picks up the paint it passes over
## and mixes it into its own (on the canvas and in the brush), like wet paint; 1 is very wet. Pigment
## mixing mixes them as paints.
var wetness := 0.0
## Smudge and wet paint (Draw with Wetness): whether transparency mixes as a color does (Krita's
## Smear alpha). On, smudging drags empty canvas into paint and paint into empty space, and wet paint
## thins over empty canvas. Off, only paint mixes: smudge keeps each pixel's coverage (it moves the
## colors), wet paint stays solid. Smudge and wet paint each keep their own (see the two below).
var smear_transparency : bool:
	get:
		return smudge_smear_transparency if brush_type == E_BRUSH_TYPE.BRUSH_SMUDGE else wet_smear_transparency
	set(value):
		if brush_type == E_BRUSH_TYPE.BRUSH_SMUDGE:
			smudge_smear_transparency = value
		else:
			wet_smear_transparency = value
## Smear transparency for Smudge.
var smudge_smear_transparency := true
## Smear transparency for wet paint.
var wet_smear_transparency := false
enum E_SHADING_AREA { CONTIGUOUS, GLOBAL } # Only append (presets store the index)
## Shading: the stroke paints only on the color it starts on, as the canvas shows it: the connected
## area of that color (Contiguous) or that color everywhere (Global).
var shading_area : E_SHADING_AREA = E_SHADING_AREA.CONTIGUOUS
## Shading: how different a color can be and still count as the one the stroke started on.
var shading_tolerance := 0.1
var switch_color_function : Callable = switch_color

var ruler_mode := false
var jaggies_removal := true

var edited_object

## Whether [param layer] is a layer whose pixels the brush paints (it has a Paint node), not a
## vector brush layer.
static func _has_pixels(layer) -> bool:
	return layer is base_layer and layer.has_pixels()

## Blender-like radial adjust: F changes the size, Shift+F the strength (opacity).
## Moving the mouse sets the value, click or the key again confirms, right click or Esc cancels.
enum E_ADJUST_MODE { NONE, SIZE, STRENGTH }
var adjust_mode : E_ADJUST_MODE = E_ADJUST_MODE.NONE
var adjust_center : Vector2
var adjust_start_value : float
## Full strength is at the brush edge, but never closer than this many screen pixels.
const STRENGTH_ADJUST_MIN_RANGE := 100.0
## Canvas pixels per screen pixel, refreshed while drawing the preview.
var canvas_pixels_per_screen_pixel : float = 1.0

func _init():
	tool_name = "Brush Tool"
	tool_button_shortcut = "Shift+B"
	tool_desc = "Paints or erases on the active paint layer: round, texture or pencil tip, size, hardness, opacity, flow, spacing, pen pressure (F: size, Shift+F: strength)"
	tool_icon = get_icon_from_project_folder("brush")

func get_inspector_properties():
	if !current_brush_texture_resource and ToolsManager.current_project: # Also asked with no project (api.describe)
		for resource in BrushLibrary.available(ToolsManager.current_project):
			if resource is brush_texture_resource: 
				current_brush_texture_resource = resource
				break
	var PropertiesView : Array = []
	var PropertiesGroups : Array[String] = []
	PropertiesGroups.append("Settings")
	if brush_type in [E_BRUSH_TYPE.BRUSH_DRAW, E_BRUSH_TYPE.BRUSH_ERASE, E_BRUSH_TYPE.BRUSH_SHADING]:
		PropertiesGroups.append("Color")
	if brush_shape == E_BRUSH_SHAPE.BRUSH_LINE:
		PropertiesGroups.append("Pencil")
	if brush_shape == E_BRUSH_SHAPE.BRUSH_TEXTURE:
		PropertiesGroups.append("Texture")
	var PropertiesToShow : Dictionary = {}
	if fixed_brush_type < 0:
		PropertiesToShow["brush_type,Draw,Erase,Clone,Normal map,Shading,Smudge"] = "Settings"
	PropertiesToShow["brush_shape,Circle,Texture,Line"] = "Settings"
	if brush_type == E_BRUSH_TYPE.BRUSH_CLONE:
		PropertiesGroups.insert(1, "Clone")
		PropertiesToShow["clone_from,Canvas,Active layer"] = "Clone"
		PropertiesToShow["clone_aligned"] = "Clone"
	if brush_type == E_BRUSH_TYPE.BRUSH_SHADING:
		PropertiesGroups.insert(1, "Shading")
		PropertiesToShow["shading_area,Contiguous,Global"] = "Shading"
		PropertiesToShow["shading_tolerance:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Shading"
	if brush_type == E_BRUSH_TYPE.BRUSH_SMUDGE:
		PropertiesGroups.insert(1, "Smudge")
		PropertiesToShow["smudge_strength:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Smudge"
		PropertiesToShow["smear_transparency"] = "Smudge"
		PropertiesToShow["pigment_mixing"] = "Smudge"
	if brush_type == E_BRUSH_TYPE.BRUSH_NORMALMAP:
		PropertiesGroups.insert(1, "Normal map")
		PropertiesToShow["normal_mode,Direction,Fixed angle,Dome,Flat,Pen tilt"] = "Normal map"
		if normal_mode == E_NORMAL_MODE.FIXED:
			PropertiesToShow["normal_angle:minvalue:-180:maxvalue:180:step:1"] = "Normal map"
		if normal_mode != E_NORMAL_MODE.FLAT:
			PropertiesToShow["normal_tilt:minvalue:-90:maxvalue:90:step:1"] = "Normal map"
		PropertiesToShow["normal_flip_green"] = "Normal map"
	PropertiesToShow["brushsize:minvalue:1.0:maxvalue:1024.0:step:1.0"] = "Settings"
	PropertiesToShow["hardness:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
	PropertiesToShow["opacity:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
	PropertiesToShow["flow:minvalue:0.01:maxvalue:1.0:step:0.01"] = "Settings"
	PropertiesToShow["spacing:minvalue:0.01:maxvalue:1.0:step:0.01"] = "Settings"
	PropertiesToShow["pen_pressure_usage,size,opacity,tint"] = "Settings"
	PropertiesToShow["line_angle_step:minvalue:1:maxvalue:90:step:1"] = "Settings"
	PropertiesToShow["correct_geometry,Off,Auto,Straighten,Smooth"] = "Settings"
	if correct_geometry != StrokeGeometry.MODE.OFF:
		PropertiesToShow["geometry_tolerance:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Settings"
		PropertiesToShow["hold_to_snap"] = "Settings"
	if brush_type in [E_BRUSH_TYPE.BRUSH_DRAW, E_BRUSH_TYPE.BRUSH_ERASE, E_BRUSH_TYPE.BRUSH_SHADING]:
		PropertiesToShow["drawing_color1"] = "Color"
		PropertiesToShow["drawing_color2"] = "Color"
		PropertiesToShow["switch_color_function"] = "Color"
	if brush_type in [E_BRUSH_TYPE.BRUSH_DRAW, E_BRUSH_TYPE.BRUSH_SHADING]:
		PropertiesToShow["pigment_mixing"] = "Color"
	if brush_type == E_BRUSH_TYPE.BRUSH_DRAW:
		PropertiesToShow["wetness:minvalue:0.0:maxvalue:1.0:step:0.01"] = "Color"
		PropertiesToShow["smear_transparency"] = "Color"
	if brush_shape == E_BRUSH_SHAPE.BRUSH_LINE:
		PropertiesToShow["ruler_mode"] = "Pencil"
		PropertiesToShow["jaggies_removal"] = "Pencil"
	if brush_shape == E_BRUSH_SHAPE.BRUSH_TEXTURE:
		PropertiesToShow["current_brush_texture_resource"] = "Texture"
		PropertiesToShow["tip_rotation,Fixed,Follow stroke,Pen tilt"] = "Texture"
		PropertiesToShow["tip_angle:minvalue:-180:maxvalue:180:step:1"] = "Texture"
	PropertiesGroups.append("Presets")
	PropertiesToShow[_preset_property_key()] = "Presets"
	PropertiesToShow["save_preset_dialog_function"] = "Presets"
	if _current_preset != "" and _load_presets().has_section(_current_preset): # (Built-in presets stay)
		PropertiesToShow["delete_preset_dialog_function"] = "Presets"
	PropertiesView.append(PropertiesGroups)
	PropertiesView.append(PropertiesToShow)
	return PropertiesView
	
func update_tool_ui():
	changed.emit()
func switch_color():
	var color1 : Color = drawing_color1
	drawing_color1 = drawing_color2
	drawing_color2 = color1
	changed.emit()

func shortcut_pressed():
	_check_hold()
	if Input.is_action_just_pressed("pigment_mixing") and ToolsManager.current_tool == self and brush_type in [E_BRUSH_TYPE.BRUSH_DRAW, E_BRUSH_TYPE.BRUSH_SHADING, E_BRUSH_TYPE.BRUSH_SMUDGE] \
			and !Input.is_key_pressed(KEY_CTRL) and !Input.is_key_pressed(KEY_ALT) and !Input.is_key_pressed(KEY_SHIFT):
		pigment_mixing = !pigment_mixing # Also mid-stroke
		changed.emit() # The checkbox in the tool settings follows
	if adjust_mode != E_ADJUST_MODE.NONE:
		update_adjust()
		if ToolsManager.canvas_press_started() or Input.is_action_just_pressed("brush_adjust"):
			confirm_adjust()
		elif Input.is_action_just_pressed("cancel"):
			cancel_adjust()
		return
	if Input.is_action_just_pressed("brush_adjust") and ToolsManager.current_tool == self and !tool_active \
	and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
		start_adjust(E_ADJUST_MODE.STRENGTH if Input.is_key_pressed(KEY_SHIFT) else E_ADJUST_MODE.SIZE)
		return
	if Input.is_action_just_pressed("brush") and answers_brush_key() and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
		ToolsManager.shortcut_tool = self
		if !tool_active:
			enable_tool()
			return
		if tool_active:
			confirm_tool()
			return
	if _aiming_line or _painting_line:
		_follow_line()
		return
	if ToolsManager.canvas_press_started() and Input.is_key_pressed(KEY_SHIFT) and !Input.is_key_pressed(KEY_ALT) \
			and ToolsManager.current_tool == self and !tool_active:
		_aiming_line = true # Shift+press: a straight line, painted on release (see Straight lines)
		_line_press = MTGraph.snap_to_guides(ToolsManager.press_position())
		return
	if ToolsManager.canvas_press_started() and brush_type == E_BRUSH_TYPE.BRUSH_CLONE \
			and Input.is_key_pressed(KEY_CTRL) and ToolsManager.current_tool == self and !tool_active:
		set_clone_source(ToolsManager.current_mouse_position) # Ctrl+click: where to copy from
		return
	if ToolsManager.canvas_press_started():
		if !tool_active and ToolsManager.current_tool == self:
			enable_tool()
			return
		if tool_active:
			confirm_tool()
			return
	if Input.is_action_just_pressed("cancel"):
		cancel_tool()

## Right clicks cancel a size / strength adjustment too.
func uses_right_click() -> bool:
	return tool_active or adjust_mode != E_ADJUST_MODE.NONE

func mouse_pressed(
	event : InputEventMouseButton,
	_image : base_layer,
):
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and adjust_mode != E_ADJUST_MODE.NONE:
		cancel_adjust()
		return
	if event.button_index == MOUSE_BUTTON_RIGHT and tool_active:
		cancel_tool()
	if event.button_index == MOUSE_BUTTON_LEFT and tool_active and !event.pressed:
		confirm_tool()


func start_adjust(mode : E_ADJUST_MODE):
	adjust_mode = mode
	var mouse : Vector2 = ToolsManager.current_mouse_position
	# Place the center so the current mouse distance matches the current value, like Blender
	if mode == E_ADJUST_MODE.SIZE:
		adjust_start_value = brushsize
		adjust_center = mouse - Vector2(brushsize * 0.5, 0.0)
	else:
		adjust_start_value = opacity
		adjust_center = mouse - Vector2(opacity * get_strength_range(), 0.0)

func update_adjust():
	var distance : float = ToolsManager.current_mouse_position.distance_to(adjust_center)
	match adjust_mode:
		E_ADJUST_MODE.SIZE:
			brushsize = clampf(round(distance * 2.0), 1.0, 1024.0)
		E_ADJUST_MODE.STRENGTH:
			opacity = snappedf(clampf(distance / get_strength_range(), 0.0, 1.0), 0.01)

func confirm_adjust():
	update_adjust()
	adjust_mode = E_ADJUST_MODE.NONE
	update_tool_ui()

func cancel_adjust():
	if adjust_mode == E_ADJUST_MODE.SIZE:
		brushsize = adjust_start_value
	elif adjust_mode == E_ADJUST_MODE.STRENGTH:
		opacity = adjust_start_value
	adjust_mode = E_ADJUST_MODE.NONE
	update_tool_ui()

## Mouse distance (in canvas pixels) for full strength: the brush edge, so the strength ring
## matches the cursor, unless the brush is too small on screen to adjust comfortably.
func get_strength_range() -> float:
	return maxf(brushsize * 0.5, STRENGTH_ADJUST_MIN_RANGE * canvas_pixels_per_screen_pixel)



func enable_tool(): # Save History and Enable Tool
	edited_object = ToolsManager.get_paint_layer()
	if brush_type in [E_BRUSH_TYPE.BRUSH_CLONE, E_BRUSH_TYPE.BRUSH_SMUDGE] and !_has_pixels(edited_object):
		return # Cloning and smudging move pixels: paint layers only
	# Strokes start on a guide near the pen, and where a finger landed (its press counts a moment later)
	start_drawing(MTGraph.snap_to_guides(ToolsManager.press_position()))
	super.enable_tool()
func cancel_tool(): # Redo Actions
	if tool_active and _has_pixels(edited_object):
		edited_object.cancel_stroke()
	super.cancel_tool()
func confirm_tool(): # Confirm Actions
	if tool_active and !_snapped: # (A shape snapped by holding still is already corrected)
		_correct_geometry()
	if tool_active and edited_object:
		_remember_line_end()
	if tool_active and _has_pixels(edited_object):
		if _needs_first_dab: # A click without moving: one dot
			_needs_first_dab = false
			_dab(last_stroke_pos, 1.0)
		edited_object.end_stroke() # Merges the stroke, the layer adds the undo step
	super.confirm_tool()

# -----------------------------------------------------------------------
#                    Raster layers: stamping dabs along the path
# -----------------------------------------------------------------------

## Distance between dabs, as a part of the brush size.
var spacing : float = 0.1
## How much paint each dab lays down. Overlapping dabs build up to the opacity.
var flow : float = 1.0
var _last_pressure : float = 1.0
var _distance_to_next_dab : float = 0.0
## The first dab waits for the first movement, to know the pen pressure (a click alone still
## leaves a dot when the stroke ends).
var _needs_first_dab : bool = false

func _start_raster_stroke(start_pos : Vector2):
	var tip : Texture2D = null
	if brush_shape == E_BRUSH_SHAPE.BRUSH_TEXTURE and current_brush_texture_resource:
		tip = current_brush_texture_resource.texture
	var clone_source : Texture2D = null
	var clone_offset := Vector2.ZERO
	if brush_type == E_BRUSH_TYPE.BRUSH_CLONE:
		clone_source = _clone_snapshot()
		if clone_source_point != Vector2.INF:
			clone_offset = _clone_stroke_offset(start_pos)
	_last_dab_position = Vector2.INF
	var normal_dome : bool = brush_type == E_BRUSH_TYPE.BRUSH_NORMALMAP and normal_mode == E_NORMAL_MODE.DOME
	# Wet paint: the smudge path, with the brush's own color loaded in
	var wet := brush_type == E_BRUSH_TYPE.BRUSH_DRAW and wetness > 0.0
	# On a curve: low and middle wetness keep most of the brush's own color (new colors layer over
	# others), near 1 it blends what it passes over
	var wet_mix := wetness * wetness
	edited_object.begin_stroke(brush_type == E_BRUSH_TYPE.BRUSH_ERASE, opacity, hardness, tip,
			brush_shape == E_BRUSH_SHAPE.BRUSH_LINE, clone_source, clone_offset,
			{"pigment": pigment_mixing and brush_type in [E_BRUSH_TYPE.BRUSH_DRAW, E_BRUSH_TYPE.BRUSH_SHADING, E_BRUSH_TYPE.BRUSH_SMUDGE],
			"shading": brush_type == E_BRUSH_TYPE.BRUSH_SHADING,
			"smudge": brush_type == E_BRUSH_TYPE.BRUSH_SMUDGE or wet,
			"smudge_strength": smudge_strength if !wet else opacity, "wet": wet, "paint_load": 0.01 + 0.425 * (1.0 - wet_mix) if wet else 0.0, "pickup": 0.8 * wet_mix + 0.2 * pow(wet_mix, 4.0) if wet else -1.0,
			"smear_alpha": smear_transparency,
			"normal_dome": normal_dome, "normal_tilt": deg_to_rad(normal_tilt), "normal_flip_green": normal_flip_green})
	_last_pressure = 1.0
	_distance_to_next_dab = 0.0
	_needs_first_dab = true

func _dab(at : Vector2, pressure : float):
	var dab_size := brushsize
	var color := drawing_color1
	color.a = flow
	match pen_pressure_usage:
		pen_flag.size: dab_size *= pressure
		pen_flag.opacity: color.a *= pressure
		pen_flag.tint:
			color = drawing_color2.lerp(drawing_color1, pressure)
			color.a = flow
	if brush_type == E_BRUSH_TYPE.BRUSH_NORMALMAP:
		var alpha := color.a if pen_pressure_usage != pen_flag.tint else flow
		color = _normal_dab_color(at)
		color.a = alpha
		_last_dab_position = at
	if brush_shape == E_BRUSH_SHAPE.BRUSH_LINE:
		at = at.floor() + Vector2(0.5, 0.5) # Pencil: whole pixels
	edited_object.add_dab(at, maxf(dab_size, 1.0), color, _tip_angle_now())

## The texture tip's angle for the next dab (radians, on the canvas).
func _tip_angle_now() -> float:
	if brush_shape != E_BRUSH_SHAPE.BRUSH_TEXTURE:
		return 0.0
	var angle := deg_to_rad(tip_angle)
	match tip_rotation:
		E_TIP_ROTATION.FOLLOW_STROKE:
			angle += _stroke_direction
		E_TIP_ROTATION.PEN_TILT:
			if _pen_tilt.length() > 0.05: # An upright pen (or a mouse) has no lean: the fixed angle
				# The tilt is on the screen: turned like the view to be on the canvas
				angle += _pen_tilt.angle() + (ToolsManager.camera.rotation if ToolsManager.camera else 0.0)
	return angle

## Dabs every spacing along the way, pressure going smoothly from the last point's.
func _raster_line_to(to : Vector2, pressure : float):
	var from := last_stroke_pos
	var length := from.distance_to(to)
	if length > 0.01:
		_stroke_direction = (to - from).angle()
	var step := maxf(brushsize * spacing, 1.0)
	if _needs_first_dab:
		_needs_first_dab = false
		_last_pressure = pressure
		_dab(from, pressure)
		_distance_to_next_dab = step
	var travelled := _distance_to_next_dab
	while travelled <= length:
		var t := travelled / length if length > 0.0 else 1.0
		_dab(from.lerp(to, t), lerpf(_last_pressure, pressure, t))
		travelled += step
	_distance_to_next_dab = travelled - length
	last_stroke_pos = to
	_last_pressure = pressure


func start_drawing(_start_pos):
	last_stroke_pos = _start_pos
	_path = PackedVector2Array([_start_pos])
	_path_pressures = PackedFloat32Array([1.0])
	_snapped = false
	_hold_anchor = _start_pos
	_hold_since = Time.get_ticks_msec()
	if _has_pixels(edited_object):
		_start_raster_stroke(_start_pos)
		if brush_type == E_BRUSH_TYPE.BRUSH_SHADING:
			_start_shading_area(_start_pos, edited_object, edited_object.stroke_token(), null)
		return

	current_stroke = Stroke.new()
	#last_drawn_index = 0
	var history : ProjectHistory = ToolsManager.current_project.history
	history.create_action("Brush Stroke")
	
	history.add_undo_property(edited_object, "strokes", edited_object.strokes.duplicate())
	edited_object.strokes.append(current_stroke)
	# Setting the list puts the strokes' nodes on the layer (or takes them off)
	history.add_do_property(edited_object, "strokes", edited_object.strokes.duplicate())
	history.commit_action(false)
	current_stroke.need_redraw = true
	edited_object.refresh_strokes()

	if brush_type == E_BRUSH_TYPE.BRUSH_ERASE:
		current_stroke.mode = Stroke.MODE.ERASE
	else:
		current_stroke.mode = Stroke.MODE.DRAW

	if brush_shape == E_BRUSH_SHAPE.BRUSH_LINE:
		current_stroke.type = Stroke.TYPE.LINE
	elif brush_shape == E_BRUSH_SHAPE.BRUSH_CIRCLE:
		current_stroke.type = Stroke.TYPE.CIRCLE
	elif brush_shape == E_BRUSH_SHAPE.BRUSH_TEXTURE:
		current_stroke.type = Stroke.TYPE.TEXTURE
		current_stroke.custom_texture = current_brush_texture_resource
	_clip_to_selection(current_stroke)
	if brush_type == E_BRUSH_TYPE.BRUSH_SHADING:
		_start_shading_area(_start_pos, edited_object, -1, current_stroke)

## A stroke drawn while pixels are selected only shows inside them (as on paint layers).
func _clip_to_selection(stroke : Stroke) -> void:
	var selection : PixelSelection = ToolsManager.current_project.selection
	if selection == null or !selection.has_selection():
		return
	var bounds := selection.get_bounds()
	var mask : Image
	if bounds.has_area():
		mask = selection.image.get_region(bounds)
		mask.convert(Image.FORMAT_L8) # Premultiplied white: the brightness is how selected
	else: # An empty selection: nothing shows
		mask = Image.create(1, 1, false, Image.FORMAT_L8)
	# Stroke points are canvas positions, so the canvas-space mask goes where it is on the canvas
	stroke.set_clip(mask, Vector2(bounds.position))

#var cached_to_draw_mouse_moves : PackedVector2Array
func mouse_moved(event : InputEventMouseMotion):
	if !tool_active:
		return
	_pen_tilt = event.tilt
	if _snapped: # Held still: moving turns and resizes the snapped shape instead of drawing on
		_reshape_snapped(ToolsManager.current_mouse_position)
		return
	if _hold_anchor.distance_to(ToolsManager.current_mouse_position) > HOLD_STILL_SCREEN_PIXELS * canvas_pixels_per_screen_pixel:
		_hold_anchor = ToolsManager.current_mouse_position
		_hold_since = Time.get_ticks_msec()
	if edited_object:
		_record_path(ToolsManager.current_mouse_position, event.pressure if event.pressure > 0.0 else 1.0)
	if !edited_object:
		return
	if _has_pixels(edited_object):
		var target : Vector2 = MTGraph.snap_to_guides(ToolsManager.current_mouse_position) # Along a guide: a straight line
		if ToolsManager.effect_scaling_factor == 0.25 and !_painting_line: # Shift: smoothed, trailing behind the pen (not a Shift line)
			target = last_stroke_pos.lerp(target, 0.05)
		# Mice (and some platforms) report no pressure at all, which would make an invisible stroke.
		_raster_line_to(target, event.pressure if event.pressure > 0.0 else 1.0)
		return
	#if ToolsManager.mouse_position_delta.length() > 0.0:
	var pt_count = max(abs(event.relative.x), abs(event.relative.y))
	var lerp_step = 0.01 / pt_count
	var size_step_theshhold : float = 0.5 if brush_shape != E_BRUSH_SHAPE.BRUSH_TEXTURE else 0.25
	for i in pt_count:
		var point : Vector2 = MTGraph.snap_to_guides(ToolsManager.current_mouse_position - event.relative * lerp_step * i)
		var draw_pos = last_stroke_pos.lerp(point,0.05) if ToolsManager.effect_scaling_factor == 0.25 and !_painting_line else point
		if draw_pos.distance_to(last_stroke_pos) < (brushsize * size_step_theshhold): # So we don't draw on the same place
			return
		# Mice (and some platforms) report no pressure at all, which would make an invisible stroke.
		stroke(draw_pos, event.pressure if event.pressure > 0.0 else 1.0)
		last_stroke_pos = draw_pos

var current_stroke : Stroke
var last_stroke_pos : Vector2
var cached_pixels : PackedVector2Array = []
var solid_color_rect : Rect2i
var points_to_remove: PackedInt32Array = []
func stroke(point:Vector2, pressure:float):
	#var unsolid_radius : float = (brushsize * 0.5) * (1.0 - hardness)
	var radius : float = (brushsize * 0.5)
	#var solid_radius : float = radius - unsolid_radius
	var color : Color
	#if brush_type == BRUSH_ERASE:
		#color = Color(1,0,0,0.05)

		#color = 
	#else:
	color = drawing_color1
	color.a *= opacity
	if pen_pressure_usage == pen_flag.opacity:
		color.a *= pressure
	elif pen_pressure_usage == pen_flag.tint:
		color = lerp(drawing_color2, drawing_color1, pressure)
	#point = point.floor() #+ Vector2(0.5, 0.5)
	var pressure_value : float = (pressure if pen_pressure_usage == pen_flag.size else 1.0)
	match current_stroke.type:
		Stroke.TYPE.CIRCLE:
			current_stroke.add_point(point, color, radius, pressure_value)
		Stroke.TYPE.LINE:
			current_stroke.add_point(point, color, radius, pressure_value)
			current_stroke.aliasing = jaggies_removal
		Stroke.TYPE.TEXTURE:
			current_stroke.add_point(point, color, radius, pressure_value)


func draw_preview(image_view : CanvasItem, mouse_position : Vector2i):
	var screen_scale : float = image_view.get_global_transform_with_canvas().get_scale().x
	canvas_pixels_per_screen_pixel = 1.0 / screen_scale if screen_scale > 0.0 else 1.0
	if adjust_mode != E_ADJUST_MODE.NONE:
		draw_adjust_preview(image_view)
		return
	if ToolsManager.current_tool == self and !tool_active and (_aiming_line or Input.is_key_pressed(KEY_SHIFT)):
		_draw_line_preview(image_view)
	if brush_type == E_BRUSH_TYPE.BRUSH_CLONE and clone_source_point != Vector2.INF:
		# Where it copies from: the source point, or the same offset as the painting
		var source : Vector2 = clone_source_point
		if _clone_offset != Vector2.INF and (clone_aligned or tool_active):
			source = Vector2(mouse_position) + _clone_offset
		image_view.draw_arc(source, brushsize * 0.5, 0.0, TAU, 32, Color(0, 0, 0, 0.6), 2.0 * canvas_pixels_per_screen_pixel)
		image_view.draw_arc(source, brushsize * 0.5, 0.0, TAU, 32, Color.WHITE, canvas_pixels_per_screen_pixel)
		draw_crosshair(image_view, Vector2i(source), 4, Color.WHITE)

	if brush_shape == E_BRUSH_SHAPE.BRUSH_LINE:
		if !ruler_mode:
			draw_crosshair(image_view, mouse_position, crosshair_size, crosshair_color)
		else:
			draw_crosshair(image_view, mouse_position, crosshair_size_ruler, crosshair_color)
			var diag_distance := 8
			var posf := Vector2(mouse_position) + Vector2(0.5, 0.5)
			image_view.draw_line(posf + Vector2(-1, +1) * diag_distance, posf + Vector2(-1, +1) * (diag_distance + crosshair_size_ruler), crosshair_color, 1)
			image_view.draw_line(posf + Vector2(+1, -1) * diag_distance, posf + Vector2(+1, -1) * (diag_distance + crosshair_size_ruler), crosshair_color, 1)
			image_view.draw_line(posf + Vector2(+1, +1) * diag_distance, posf + Vector2(+1, +1) * (diag_distance + crosshair_size_ruler), crosshair_color, 1)
			image_view.draw_line(posf + Vector2(-1, -1) * diag_distance, posf + Vector2(-1, -1) * (diag_distance + crosshair_size_ruler), crosshair_color, 1)
	else:
		var circle_center = Vector2(mouse_position + Vector2i.ONE) - brush_offset
		image_view.draw_arc(circle_center, brushsize * 0.5 + 0.5, PI * 0.1, PI * 0.9, 32, crosshair_color, 1.0)
		image_view.draw_arc(circle_center, brushsize * 0.5 + 0.5, PI * 1.1, PI * 1.9, 32, crosshair_color, 1.0)
		# Inner circle: the strength, as a share of the size (full strength reaches the outer one)
		var strength_radius : float = (brushsize * 0.5 + 0.5) * opacity
		if strength_radius > canvas_pixels_per_screen_pixel:
			image_view.draw_arc(circle_center, strength_radius, 0.0, TAU, 48, Color(crosshair_color, 0.6), canvas_pixels_per_screen_pixel)
		if tool_active and ToolsManager.effect_scaling_factor == 0.25: # Smoothing: the pen pulls the stroke
			image_view.draw_line(last_stroke_pos, mouse_position, Color.RED)
	# With region set to (0, 0, 0, 0), hides the image.
	# image_view.region_enabled = drawing

func draw_adjust_preview(image_view : CanvasItem):
	var px : float = canvas_pixels_per_screen_pixel # One screen pixel, in canvas pixels
	var radius : float = brushsize * 0.5
	var fill := drawing_color1
	if adjust_mode == E_ADJUST_MODE.STRENGTH:
		# The size circle stays as is, the strength ring follows the mouse (and fills the color in)
		fill.a = opacity
		image_view.draw_circle(adjust_center, radius, fill)
		var strength_range : float = get_strength_range()
		if strength_range > radius: # Small brush: show where full strength is
			image_view.draw_arc(adjust_center, strength_range, 0.0, TAU, 64, Color(crosshair_color, 0.35), px)
		image_view.draw_arc(adjust_center, opacity * strength_range, 0.0, TAU, 64, crosshair_color, 2.0 * px)
	else:
		fill.a = 0.25
		image_view.draw_circle(adjust_center, radius, fill)
	image_view.draw_arc(adjust_center, radius, 0.0, TAU, 64, Color(0, 0, 0, 0.6), 3.0 * px)
	image_view.draw_arc(adjust_center, radius, 0.0, TAU, 64, crosshair_color, px)
	var label := "Size: %d" % int(brushsize) if adjust_mode == E_ADJUST_MODE.SIZE else "Strength: %d%%" % int(round(opacity * 100.0))
	var font := ThemeDB.fallback_font
	var font_size := 16
	var text_size : Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	# Draw the text at screen size, whatever the zoom
	image_view.draw_set_transform(adjust_center, 0.0, Vector2.ONE * px)
	var text_pos := Vector2(-text_size.x * 0.5, font.get_ascent(font_size) * 0.5)
	image_view.draw_string_outline(font, text_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color.BLACK)
	image_view.draw_string(font, text_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
	image_view.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Paints a whole stroke along the points (brush.stroke command, scripts). Returns when the
## stroke is in the layer.
## Paints a stroke along [param points] (canvas pixels) as the pen would. [param seconds] above 0
## spreads it over that long, a part each frame, like a stroke painted by hand (for profiling: the
## frame times are in [member last_stroke_frame_ms]); 0 paints it at once.
func paint_stroke(points : PackedVector2Array, pressures : PackedFloat32Array = PackedFloat32Array(), tilts : PackedVector2Array = PackedVector2Array(), seconds := 0.0):
	if points.is_empty():
		return
	ToolsManager.current_mouse_position = points[0]
	enable_tool()
	# Vector layers add a point only after the pen moved a bit (they expect many small mouse
	# moves), so long segments are walked in small steps. Raster layers space their dabs themselves.
	var step : float = INF if _has_pixels(edited_object) else maxf(brushsize * 0.25, 1.0)
	var lengths := PackedFloat32Array([0.0]) # Along the path to each point
	for i in range(1, points.size()):
		lengths.append(lengths[i - 1] + points[i - 1].distance_to(points[i]))
	var walked := [0.0, 0] # Distance along the path, the segment it's in
	last_stroke_frame_ms = {}
	if seconds <= 0.0:
		_walk_stroke(points, pressures, tilts, lengths, walked, lengths[-1], step)
	else:
		var start := Time.get_ticks_usec()
		var last := start
		var times := PackedFloat32Array()
		while true:
			var part := clampf((Time.get_ticks_usec() - start) / (seconds * 1000000.0), 0.0, 1.0)
			_walk_stroke(points, pressures, tilts, lengths, walked, lengths[-1] * part, step)
			if part >= 1.0:
				break
			await Engine.get_main_loop().process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		if !times.is_empty():
			var total := 0.0
			for time in times:
				total += time
			last_stroke_frame_ms = {"average": total / times.size(), "worst": Array(times).max(), "frames": times.size()}
	var layer = edited_object
	confirm_tool()
	if _has_pixels(layer):
		await layer.stroke_merged

## Frame times while the last stroke of paint_stroke with seconds was painted: {average, worst, frames}.
var last_stroke_frame_ms := {}

## Moves the pen along the path up to [param to] (distance along it), stopping at each point and
## at least every [param step].
func _walk_stroke(points : PackedVector2Array, pressures : PackedFloat32Array, tilts : PackedVector2Array,
		lengths : PackedFloat32Array, walked : Array, to : float, step : float) -> void:
	while walked[0] < to - 0.0001 and walked[1] < points.size() - 1:
		var i : int = walked[1]
		var next := minf(minf(to, lengths[i + 1]), walked[0] + step)
		var length := lengths[i + 1] - lengths[i]
		var t := (next - lengths[i]) / length if length > 0.0 else 1.0
		var at := points[i].lerp(points[i + 1], t)
		var motion := InputEventMouseMotion.new()
		motion.relative = at - ToolsManager.current_mouse_position
		motion.pressure = lerpf(pressures[i] if i < pressures.size() else 1.0, pressures[i + 1] if i + 1 < pressures.size() else 1.0, t)
		var tilt_from : Vector2 = tilts[i] if i < tilts.size() else Vector2.ZERO
		motion.tilt = tilt_from.lerp(tilts[i + 1] if i + 1 < tilts.size() else Vector2.ZERO, t)
		ToolsManager.current_mouse_position = at
		mouse_moved(motion)
		walked[0] = next
		if next >= lengths[i + 1] - 0.0001:
			walked[1] = i + 1

## For the API (api.describe): what each setting does.
func get_property_descriptions() -> Dictionary:
	return {
		"brush_type": "Draw paints, Erase removes paint, Clone copies from elsewhere, Normal map paints surface directions, Shading paints only on the color the stroke starts on, Smudge drags the paint already on a paint layer along the stroke",
		"shading_area": "shading: the color area the stroke stays in, from where it starts: Contiguous (the connected area of that color) or Global (that color everywhere)",
		"shading_tolerance": "shading: how different a color can be and still be in the area (0 exact, 1 everything)",
		"wetness": "draw on paint layers: how wet the paint is (0 dry; higher picks up the paint it passes over and mixes it into the brush's own, like wet paint)",
		"smear_transparency": "smudge and wet paint: transparency mixes as a color does (smudging drags empty canvas into paint and paint into empty space, wet paint thins over empty canvas); off, only paint mixes (smudge keeps each pixel's coverage, wet paint stays solid). Smudge and wet paint each keep their own, on for smudge and off for wet paint at first",
		"smudge_strength": "smudge: how much of the paint it picks up each dab lays down (1 drags it all the way, low blends lightly)",
		"brush_shape": "Circle: round tip (see hardness); Texture: the brush texture as the tip; Line: hard pixels (pencil)",
		"brushsize": "tip diameter in canvas pixels",
		"hardness": "edge of the round tip: 0 soft, 1 sharp",
		"opacity": "the most a stroke covers (overlapping dabs don't go past it)",
		"flow": "paint per dab: low flow builds up gradually",
		"spacing": "distance between dabs, as a part of the size",
		"pen_pressure_usage": "what pen pressure changes",
		"drawing_color1": "paint color",
		"drawing_color2": "second color (pressure tint, swap)",
		"pigment_mixing": "paint layers: the paint mixes with the paint under it as real paints do (blue over yellow makes green, not grey); thin strokes glaze. Smudge mixes what it drags the same way. Can be switched while painting (P key)",
		"tip_rotation": "texture tip on paint layers: Fixed keeps it at tip_angle, Follow stroke turns it along the stroke, Pen tilt turns it the way the pen leans (plus tip_angle); vector layers already lay the texture along the stroke",
		"tip_angle": "texture tip: how far it's turned, degrees clockwise (on the canvas, whichever way the view is turned)",
		"ruler_mode": "pencil: show a ruler crosshair",
		"jaggies_removal": "pencil: smooth the jagged steps of lines (vector layers)",
		"line_angle_step": "straight lines (Shift+click, Shift+drag): the angle steps Ctrl snaps them to, in degrees",
		"correct_geometry": "when the stroke ends: Auto snaps to a straight line, an arc or a circle when close to one, else smooths it; Straighten: always a line; Smooth: always a smooth curve",
		"geometry_tolerance": "how far from a perfect line or circle the drawing may be and still snap to it",
		"hold_to_snap": "with correct geometry on: hold the pen still for half a second while drawing to snap the stroke right away, then move to turn and resize the shape before letting go",
		"normal_mode": "normal map brush: Direction tilts the surface across the stroke (ridges), Fixed angle tilts it one way, Dome paints round bumps, Flat resets to a flat surface, Pen tilt leans it the way the pen leans (tablets that report tilt; brush.stroke tilts=)",
		"normal_angle": "normal map brush, fixed angle: which way the surface faces, degrees (0 right, 90 down)",
		"normal_tilt": "normal map brush: how far the surface leans, degrees (negative: the other way)",
		"normal_flip_green": "normal map brush: green for DirectX-style normal maps (off: OpenGL style, used by Godot)",
		"clone_from": "clone: copy what the canvas shows, or only the active paint layer",
		"clone_aligned": "clone: keep the same offset for every stroke (off: each stroke starts from the source point)",
		"preset": "load a saved brush preset by name (see brush.preset_list)",
	}

# -----------------------------------------------------------------------
#                Brush presets (saved for the user, not per project)
# -----------------------------------------------------------------------

const PRESETS_PATH := "user://brush_presets.cfg"
## Settings a preset keeps.
const PRESET_PROPERTIES := ["brush_type", "brush_shape", "brushsize", "hardness", "opacity", "flow",
	"spacing", "pen_pressure_usage", "drawing_color1", "drawing_color2", "ruler_mode", "jaggies_removal",
	"correct_geometry", "geometry_tolerance", "hold_to_snap", "pigment_mixing", "tip_rotation", "tip_angle", "smudge_strength", "shading_area", "shading_tolerance", "wetness", "smudge_smear_transparency", "wet_smear_transparency"]

## Presets that come with the app: only the settings they name change (the rest stay as they are).
## They can't be deleted; a saved preset with the same name takes their place.
const BUILTIN_PRESETS := {
	"Default": {}, # Every preset setting as a new brush tool has it (see _builtin_preset)
	"Wet Paint": {brush_type = E_BRUSH_TYPE.BRUSH_DRAW, pigment_mixing = true, wetness = 0.8},
	"Pencil": {brush_type = E_BRUSH_TYPE.BRUSH_DRAW, brush_shape = E_BRUSH_SHAPE.BRUSH_CIRCLE, brushsize = 4.0, hardness = 1.0,
		opacity = 1.0, flow = 1.0, pigment_mixing = false, wetness = 0.0},
}

## A built-in preset's settings. "Default": all of them, as a new tool of this kind starts.
func _builtin_preset(preset_name : String) -> Dictionary:
	if preset_name != "Default":
		return BUILTIN_PRESETS[preset_name]
	var fresh = get_script().new()
	var values := {}
	for property in PRESET_PROPERTIES:
		if !property.begins_with("drawing_color"): # The colors stay (built-in presets aren't about colors)
			values[property] = fresh.get(property)
	if fresh is RefCounted:
		fresh = null
	elif fresh is Object:
		fresh.free()
	return values

## The built-in presets this tool can use (drawing ones aren't for a tool that only erases).
func get_builtin_preset_names() -> PackedStringArray:
	var names := PackedStringArray()
	for preset_name in BUILTIN_PRESETS:
		var wanted_type : int = BUILTIN_PRESETS[preset_name].get("brush_type", -1)
		if fixed_brush_type < 0 or wanted_type < 0 or wanted_type == fixed_brush_type:
			names.append(preset_name)
	return names

var preset : int = 0:
	set(v):
		var names := get_preset_names()
		if v > 0 and v <= names.size():
			load_preset(names[v - 1])
		preset = 0
var _current_preset : String = ""
var save_preset_dialog_function : Callable = _save_preset_dialog
var delete_preset_dialog_function : Callable = func(): delete_preset(_current_preset)

func _preset_property_key() -> String:
	var names := get_preset_names()
	var label := "(%s)" % (_current_preset if _current_preset != "" else ("choose a preset" if !names.is_empty() else "no presets yet"))
	return "preset," + ",".join([label] + Array(names))

static func _load_presets() -> ConfigFile:
	var config := ConfigFile.new()
	config.load(PRESETS_PATH)
	return config

## Shift+B again: the next preset (Default, Wet Paint, Pencil, then the saved ones).
func shortcut_repeated() -> void:
	if tool_active:
		return
	var names := get_preset_names()
	if names.is_empty():
		return
	var next := names[next_option(names.find(_current_preset), names.size())]
	load_preset(next)
	announce("Brush: " + next)

func get_preset_names() -> PackedStringArray:
	var names := _load_presets().get_sections()
	names.sort()
	var builtins := get_builtin_preset_names()
	builtins.reverse()
	for builtin in builtins: # The built-in ones first, in their order
		if !names.has(builtin):
			names.insert(0, builtin)
	return names

## Saves the current settings under a name (replaces a preset with that name).
func save_preset(preset_name : String) -> String:
	preset_name = preset_name.strip_edges().replace(",", " ") # Commas would split the picker list
	if preset_name == "":
		return ""
	var config := _load_presets()
	if config.has_section(preset_name):
		config.erase_section(preset_name)
	for property in PRESET_PROPERTIES:
		config.set_value(preset_name, property, get(property))
	config.save(PRESETS_PATH)
	_current_preset = preset_name
	changed.emit()
	return preset_name

func load_preset(preset_name : String) -> bool:
	var config := _load_presets()
	if !config.has_section(preset_name):
		if !get_builtin_preset_names().has(preset_name):
			return false
		var builtin := _builtin_preset(preset_name)
		for property in builtin:
			set(property, builtin[property])
		_current_preset = preset_name
		changed.emit()
		return true
	for property in config.get_section_keys(preset_name):
		if property in PRESET_PROPERTIES:
			set(property, config.get_value(preset_name, property))
	_current_preset = preset_name
	changed.emit()
	return true

func delete_preset(preset_name : String) -> bool:
	var config := _load_presets()
	if !config.has_section(preset_name):
		return false
	config.erase_section(preset_name)
	config.save(PRESETS_PATH)
	if _current_preset == preset_name:
		_current_preset = ""
	changed.emit()
	return true

func _save_preset_dialog():
	var dialog = load("res://UI/windows/line_dialog/line_dialog.tscn").instantiate()
	mt_globals.main_window.add_child(dialog)
	var result : Dictionary = await dialog.enter_text("Save Brush Preset", "Preset name:", _current_preset)
	if result.get("ok", false):
		save_preset(result.text)

# -----------------------------------------------------------------------
#        Clone: Ctrl+click sets the source, strokes copy from there
# -----------------------------------------------------------------------

enum E_CLONE_FROM { CANVAS, ACTIVE_LAYER }
## Copy what the canvas shows, or only the active paint layer.
var clone_from : E_CLONE_FROM = E_CLONE_FROM.CANVAS
## Keep the same offset for every stroke (on), or start each stroke from the source point (off).
var clone_aligned : bool = true
var clone_source_point := Vector2.INF
var _clone_offset := Vector2.INF # Canvas pixels from the painted spot to the copied one

## Sets where cloning copies from (Ctrl+click, or the brush.clone_source command).
func set_clone_source(canvas_position : Vector2):
	clone_source_point = canvas_position
	_clone_offset = Vector2.INF # The next stroke measures it

func _clone_stroke_offset(stroke_start : Vector2) -> Vector2:
	if _clone_offset == Vector2.INF or !clone_aligned:
		_clone_offset = clone_source_point - stroke_start
	return _clone_offset

## What strokes copy from, taken once when the stroke starts (so it can't copy itself).
func _clone_snapshot() -> Texture2D:
	var image : Image
	var layer := ToolsManager.current_project.layers_container.get_active_layer()
	if clone_from == E_CLONE_FROM.ACTIVE_LAYER and _has_pixels(layer):
		image = layer.get_image() # Layer pixels: same as canvas pixels when the layer isn't moved
		var canvas_area := Rect2i(-layer.get_pixel_area().position, ToolsManager.current_project.canvas_size)
		if canvas_area != Rect2i(Vector2i.ZERO, image.get_size()): # Grown pixels: the canvas part
			image = image.get_region(canvas_area)
	else:
		image = mt_globals.main_window.app_render.get_texture().get_image()
	return ImageTexture.create_from_image(image)

# -----------------------------------------------------------------------
#      Correct geometry: straighten or smooth the stroke when it ends
# -----------------------------------------------------------------------

## Off; Auto: a straight line, an arc or a circle when close to one, else a smooth curve;
## Straighten: always a line; Smooth: always a smooth curve.
var correct_geometry : StrokeGeometry.MODE = StrokeGeometry.MODE.OFF
## How far from a perfect line or circle the drawing may be and still snap to it.
var geometry_tolerance : float = 0.5
var _path : PackedVector2Array = []
var _path_pressures : PackedFloat32Array = []

func _record_path(at : Vector2, pressure : float):
	if _path.size() == 1:
		_path_pressures[0] = pressure # The press itself has no pressure, the first move does
	if !_path.is_empty() and _path[-1].distance_to(at) < 0.5:
		return
	_path.append(at)
	_path_pressures.append(pressure)

## Replaces the stroke drawn so far with the corrected path.
func _correct_geometry():
	if correct_geometry == StrokeGeometry.MODE.OFF or _path.size() < 3:
		return
	var corrected := StrokeGeometry.correct(_path, _path_pressures, correct_geometry, geometry_tolerance)
	if corrected.shape == "none":
		return
	_replace_stroke(corrected.points, corrected.pressures)

## With correct geometry on, holding the pen still this long while drawing snaps the stroke right
## away; moving on then turns and resizes the snapped shape (like "quick shape" in other apps).
var hold_to_snap : bool = true
const HOLD_SECONDS := 0.5
## Moving less than this (screen pixels) still counts as holding still (a hand shakes).
const HOLD_STILL_SCREEN_PIXELS := 4.0
var _snapped := false
var _hold_anchor := Vector2.INF
var _hold_since := 0
var _snapped_points := PackedVector2Array()
var _snapped_pressures := PackedFloat32Array()
## The snapped shape turns and scales around this (its start, or a circle's center) so that the
## point held (_snap_handle) follows the pen.
var _snap_pivot := Vector2.ZERO
var _snap_handle := Vector2.ZERO

## Called every frame: snaps the stroke once the pen has been held still long enough.
func _check_hold():
	if !tool_active or _snapped or !hold_to_snap or correct_geometry == StrokeGeometry.MODE.OFF or edited_object == null:
		return
	if Time.get_ticks_msec() - _hold_since < HOLD_SECONDS * 1000.0 or _path.size() < 3:
		return
	if StrokeGeometry.path_length(_path) < 12.0 * canvas_pixels_per_screen_pixel: # A dot, not a shape
		return
	var corrected := StrokeGeometry.correct(_path, _path_pressures, correct_geometry, geometry_tolerance)
	if corrected.shape == "none":
		return
	_snapped = true
	_snapped_points = corrected.points
	_snapped_pressures = corrected.pressures
	_snap_handle = _path[-1] # Where the pen is held
	_snap_pivot = _snapped_points[0]
	if corrected.shape == "arc" and _snapped_points[0].distance_to(_snapped_points[-1]) < 2.0: # A full circle
		var circle := StrokeGeometry.fit_circle(_snapped_points)
		if circle.has("center"):
			_snap_pivot = circle.center
	_replace_stroke(_snapped_points, _snapped_pressures)

## The snapped shape turned and scaled around its pivot so the held point is at the pen.
func _reshape_snapped(at : Vector2):
	var from := _snap_handle - _snap_pivot
	var to := at - _snap_pivot
	if from.length() < 0.5 or to.length() < 0.5:
		return
	var scale_by := to.length() / from.length()
	var placement := Transform2D(from.angle_to(to), Vector2(scale_by, scale_by), 0.0, _snap_pivot) * Transform2D(0.0, -_snap_pivot)
	_replace_stroke(placement * _snapped_points, _snapped_pressures)

## Repaints the stroke so far along other points (raster: its dabs again; vector: its line).
func _replace_stroke(points : PackedVector2Array, pressures : PackedFloat32Array):
	if _has_pixels(edited_object):
		edited_object.restart_stroke()
		last_stroke_pos = points[0]
		_needs_first_dab = true
		_distance_to_next_dab = 0.0
		for i in range(1, points.size()):
			_raster_line_to(points[i], pressures[i])
	elif current_stroke:
		var color : Color = current_stroke.color[0] if !current_stroke.color.is_empty() else drawing_color1
		current_stroke.points = points
		var sizes := PackedFloat32Array()
		var colors := PackedColorArray()
		for pressure in pressures:
			sizes.append(pressure if pen_pressure_usage == pen_flag.size else 1.0)
			colors.append(color)
		current_stroke.size_pressure = sizes
		current_stroke.color = colors
		current_stroke.queue_update()

# -----------------------------------------------------------------------
#    Straight lines: Shift+click from the last stroke's end, Shift+drag
# -----------------------------------------------------------------------

## Straight lines: holding Ctrl snaps their angle to steps this big (degrees).
var line_angle_step : float = 15.0
var _aiming_line := false
var _painting_line := false
var _line_press := Vector2.ZERO
## Where the last stroke ended (canvas pixels), and on which layer: Shift+click continues from it.
var _line_from := Vector2.INF
var _line_layer : WeakRef = null

func _remember_line_end() -> void:
	if _has_pixels(edited_object):
		_line_from = last_stroke_pos
	elif current_stroke and !current_stroke.points.is_empty():
		_line_from = current_stroke.points[-1]
	else:
		return
	_line_layer = weakref(edited_object)

## The last stroke's end, if it was on the layer that would be painted now.
func _continued_from() -> Vector2:
	if _line_from == Vector2.INF or _line_layer == null or !ToolsManager.current_project:
		return Vector2.INF
	var layer = _line_layer.get_ref()
	if layer == null or layer != ToolsManager.current_project.layers_container.get_active_layer():
		return Vector2.INF
	return _line_from

## The line's start: where the press was if the pointer moved away from it (Shift+drag), else
## where the last stroke ended (Shift+click), else nowhere (before a press: no line to show).
func _line_start() -> Vector2:
	var continued := _continued_from()
	if _aiming_line:
		var dragged : bool = _line_press.distance_to(ToolsManager.current_mouse_position) > HOLD_STILL_SCREEN_PIXELS * canvas_pixels_per_screen_pixel
		return _line_press if dragged or continued == Vector2.INF else continued
	return continued

## The line's end: the pointer (on a guide near it), its angle snapped with Ctrl.
func _line_end(start : Vector2) -> Vector2:
	var end : Vector2 = MTGraph.snap_to_guides(ToolsManager.current_mouse_position)
	if Input.is_key_pressed(KEY_CTRL) and start != Vector2.INF and line_angle_step > 0.0:
		var offset := end - start
		end = start + Vector2.from_angle(snappedf(offset.angle(), deg_to_rad(line_angle_step))) * offset.length()
	return end

## Every frame while aiming: the release paints the line (Escape drops it).
func _follow_line() -> void:
	if _painting_line:
		return
	if Input.is_action_just_pressed("cancel"):
		_aiming_line = false
		return
	if Input.is_action_pressed("mouse_left"):
		return
	var start := _line_start()
	var end := _line_end(start)
	_aiming_line = false
	if start == Vector2.INF:
		start = _line_press
	_painting_line = true
	await paint_line(start, end)
	_painting_line = false

## Paints a straight stroke from start to end (canvas pixels) with the brush as it's set, as one
## stroke (one undo step). Returns when it's in the layer.
func paint_line(start : Vector2, end : Vector2) -> void:
	await paint_stroke(PackedVector2Array([start, end]) if start.distance_to(end) >= 0.5 else PackedVector2Array([end]))

func _draw_line_preview(image_view : CanvasItem) -> void:
	var start := _line_start()
	if start == Vector2.INF:
		return
	var end := _line_end(start)
	var px := canvas_pixels_per_screen_pixel
	var color := Color(drawing_color1, 0.4) if brush_type != E_BRUSH_TYPE.BRUSH_ERASE else Color(1, 1, 1, 0.4)
	image_view.draw_line(start, end, color, maxf(brushsize, px))
	image_view.draw_circle(start, brushsize * 0.5, color) # Round ends, as the brush paints them
	image_view.draw_circle(end, brushsize * 0.5, color)
	image_view.draw_line(start, end, Color(0, 0, 0, 0.6), 2.0 * px)
	image_view.draw_line(start, end, Color.WHITE, px)

# -----------------------------------------------------------------------
#      Normal map brush: paints surface directions encoded as colors
# -----------------------------------------------------------------------

enum E_NORMAL_MODE { DIRECTION, FIXED, DOME, FLAT, PEN_TILT } # Only append
var normal_mode : E_NORMAL_MODE = E_NORMAL_MODE.DIRECTION
var normal_angle : float = 0.0
var normal_tilt : float = 45.0
var normal_flip_green : bool = false
var _last_dab_position := Vector2.INF
var _normal_direction := Vector2.RIGHT
## The pen's tilt from the last motion (-1 to 1 per axis: right, toward the user), for PEN_TILT.
var _pen_tilt := Vector2.ZERO

## The color of a surface normal: xyz from -1..1 to rgb 0..1. Godot (OpenGL style) has green up,
## the canvas has y down, so y is flipped unless flip_green (DirectX style).
func encode_normal(normal : Vector3) -> Color:
	normal = normal.normalized()
	var green := normal.y if normal_flip_green else -normal.y
	return Color(normal.x * 0.5 + 0.5, green * 0.5 + 0.5, normal.z * 0.5 + 0.5)

## The normal map color for a dab at a canvas position (DOME is computed per pixel by the shader).
func _normal_dab_color(at : Vector2) -> Color:
	var tilt := deg_to_rad(normal_tilt)
	match normal_mode:
		E_NORMAL_MODE.FLAT:
			return encode_normal(Vector3(0, 0, 1))
		E_NORMAL_MODE.FIXED:
			var direction := Vector2.from_angle(deg_to_rad(normal_angle))
			return encode_normal(Vector3(direction.x * sin(tilt), direction.y * sin(tilt), cos(tilt)))
		E_NORMAL_MODE.PEN_TILT: # The surface leans the way the pen leans, up to the tilt setting
			var lean := _pen_tilt.limit_length(1.0)
			if lean.length() < 0.01: # Upright pen, or a mouse (no tilt): flat
				return encode_normal(Vector3(0, 0, 1))
			var angle := tilt * lean.length()
			var toward := lean.normalized()
			return encode_normal(Vector3(toward.x * sin(angle), toward.y * sin(angle), cos(angle)))
		_: # Across the stroke, to its left
			if _last_dab_position != Vector2.INF and _last_dab_position.distance_to(at) > 0.01:
				_normal_direction = (at - _last_dab_position).normalized()
			var across := _normal_direction.orthogonal()
			return encode_normal(Vector3(across.x * sin(tilt), across.y * sin(tilt), cos(tilt)))

# -----------------------------------------------------------------------
#        Shading: painting only on the color the stroke starts on
# -----------------------------------------------------------------------

## Works out the color area under [param at] (as the canvas shows it, inside the pixel selection)
## on the GPU (a few frames), then limits the stroke to it: on a paint layer through its stroke
## mask ([param token]: the layer's stroke_token), on a vector layer as the stroke's clip.
func _start_shading_area(at : Vector2, layer, token : int, stroke : Stroke) -> void:
	var canvas : Texture2D = mt_globals.main_window.app_render.get_texture()
	var contiguous := shading_area == E_SHADING_AREA.CONTIGUOUS
	var result : Dictionary = await GpuFill.fill_mask(canvas, Vector2i(at.floor()), shading_tolerance, contiguous,
		ToolsManager.current_project.selection.texture)
	_shading_area_ready(result, layer, token, stroke)

func _shading_area_ready(result : Dictionary, layer, token : int, stroke : Stroke) -> void:
	var mask : Image = result.mask
	var at : Vector2i = result.rect.position
	if _has_pixels(layer):
		layer.set_stroke_mask(mask, at, token)
	elif stroke:
		if mask.is_empty(): # Started outside the canvas or the selection: nothing shows
			mask = Image.create(1, 1, false, Image.FORMAT_L8)
		stroke.set_clip(mask, Vector2(at))
