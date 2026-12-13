extends Resource
class_name Stroke

enum TYPE {CIRCLE, LINE, TEXTURE, GRADIANT, FILL, SHAPE} # Only append, saved projects store the index
## SHAPE: a polygon from the selection tool's shapes, kept as its corners so they can be moved
## later (Stroke Edit's points): points are the corners, color[0] the fill and color[1] the border
## (transparent: none), size the border's width (inside the shape). Erase mode erases the polygon.
enum MODE {DRAW, ERASE}
enum GRADIENT_SHAPE {LINEAR, RADIAL, REFLECTED, CONIC, BOX} # Only append
## Gradients cover the whole layer, the canvas viewport clips them to the canvas size.
const GRADIENT_EXTENT := 32768.0
@export var type : TYPE = TYPE.CIRCLE:
	set(v):
		type = v
		# Gradients are drawn by a polygon with a shader, fills by a sprite, the rest by a line
		var new_node := _create_stroke_node()
		if new_node.get_class() != stroke_node.get_class():
			_replace_stroke_node(new_node)
		else:
			new_node.free()
@export var mode : MODE = MODE.DRAW
## Only used by gradients, points[0] is the start and points[1] the end.
@export var gradient_shape : GRADIENT_SHAPE = GRADIENT_SHAPE.LINEAR
@export var points : PackedVector2Array = []
@export var size : float
@export var size_pressure : PackedFloat32Array = []
@export var color : PackedColorArray = []# = Color.BLACK
@export var custom_texture : brush_texture_resource
@export var aliasing : bool
## Only used by fills: the mask as an L8 PNG (white where filled), placed at points[0].
@export var fill_mask_png : PackedByteArray = []:
	set(v):
		fill_mask_png = v
		_fill_texture = null
@export var fill_size : Vector2i
## Pixels the fill grows by, so it reaches under the soft edges of the lines.
@export var fill_grow : int = 1
## Fills with a gradient instead of their color (the gradient tool limited to a color area): its ramp
## as text (GradientText), its ends at points[1] and points[2] (the stroke's space), its shape
## gradient_shape. Empty: the color.
@export var fill_ramp : String = "":
	set(v):
		fill_ramp = v
		_fill_ramp_texture = null
## Strokes drawn inside a pixel selection: that selection as an L8 PNG (white = selected), placed
## at clip_position in the stroke's space. The stroke only shows inside it, wherever the selection
## goes afterwards. Empty: not clipped.
@export var clip_mask_png : PackedByteArray = []:
	set(v):
		clip_mask_png = v
		_clip_texture = null
		_line_material_kind = "" # Clipped strokes use other materials
@export var clip_position : Vector2
var _fill_texture : ImageTexture
var _clip_texture : ImageTexture
var _fill_ramp_texture : GradientTexture1D
var stroke_node: Node2D = Line2D.new()
var size_curve: Curve = Curve.new()
var color_gradiant: Gradient = Gradient.new()
var need_redraw: bool = true
var _update_queued : bool = false
## Which material the line has, so it is only replaced when that changes
var _line_material_kind : String = ""
var erase_material : Material = preload("res://src/layers/shaders/erase_material.tres")
var texture_material : Material = preload("res://src/layers/shaders/texture_material.tres")
var texture_erase_material : Material = preload("res://src/layers/shaders/texture_erase_material.tres")
const gradient_fill_shader : Shader = preload("res://src/layers/shaders/gradient_fill.gdshader")
const gradient_erase_shader : Shader = preload("res://src/layers/shaders/gradient_erase.gdshader")
const bucket_fill_shader : Shader = preload("res://src/layers/shaders/bucket_fill.gdshader")
const bucket_erase_shader : Shader = preload("res://src/layers/shaders/bucket_erase.gdshader")
const clip_draw_shader : Shader = preload("res://src/layers/shaders/stroke_clip_draw.gdshader")
const clip_erase_shader : Shader = preload("res://src/layers/shaders/stroke_clip_erase.gdshader")

func _create_stroke_node() -> Node2D:
	if type == TYPE.FILL:
		var sprite := Sprite2D.new()
		sprite.centered = false
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var material := ShaderMaterial.new()
		material.shader = bucket_fill_shader
		sprite.material = material
		return sprite
	if type == TYPE.SHAPE:
		var shape := Polygon2D.new()
		shape.antialiased = true
		var border := Line2D.new()
		border.closed = true
		border.joint_mode = Line2D.LINE_JOINT_SHARP
		border.sharp_limit = 1000.0 # Mitered all the way: the border follows the corners
		border.antialiased = true
		border.use_parent_material = true # Erasing and clipping apply to it too
		shape.add_child(border)
		return shape
	if type == TYPE.GRADIANT:
		var polygon := Polygon2D.new()
		polygon.polygon = PackedVector2Array([
			Vector2(-GRADIENT_EXTENT, -GRADIENT_EXTENT), Vector2(GRADIENT_EXTENT, -GRADIENT_EXTENT),
			Vector2(GRADIENT_EXTENT, GRADIENT_EXTENT), Vector2(-GRADIENT_EXTENT, GRADIENT_EXTENT),
		])
		polygon.material = ShaderMaterial.new()
		return polygon
	return Line2D.new()

## Swaps the node, keeping its place in the layer if it was already added.
func _replace_stroke_node(new_node: Node2D) -> void:
	var old_node := stroke_node
	stroke_node = new_node
	_line_material_kind = ""
	if old_node == null:
		return
	var parent := old_node.get_parent()
	if parent:
		var index := old_node.get_index()
		parent.remove_child(old_node)
		parent.add_child(new_node)
		parent.move_child(new_node, index)
	old_node.queue_free()

func set_gradient(p_start: Vector2, p_end: Vector2, p_start_color: Color, p_end_color: Color):
	points = PackedVector2Array([p_start, p_end])
	color = PackedColorArray([p_start_color, p_end_color])
	update()

func add_point(p_point:Vector2, p_color:Color, p_brush_size:float, size_relative: float):
	if points.has(p_point):
		return
	match type:
		TYPE.CIRCLE:
			points.append(p_point)
			size = p_brush_size*2
			size_pressure.append(size_relative)
			color.append(p_color)
		TYPE.LINE:
			size = p_brush_size*2
			points.append(p_point)
			size_pressure.append(size_relative)
			color.append(p_color)
		TYPE.TEXTURE:
			size = p_brush_size*2
			points.append(p_point)
			size_pressure.append(size_relative)
			color.append(p_color)

	queue_update()
func remove_point(index:int):
	match type:
		TYPE.CIRCLE:
			points.remove_at(index)
			size_pressure.remove_at(index)
			color.remove_at(index)
		TYPE.LINE:
			points.remove_at(index)
			size_pressure.remove_at(index)
			color.remove_at(index)
			if index-1 == -1:
				return
		TYPE.TEXTURE:
			points.remove_at(index)
			size_pressure.remove_at(index)
			color.remove_at(index)
	queue_update()

## Rebuilds the stroke once at the end of the frame, however many points were added during it
## (rebuilding after each point made long strokes slower and slower).
func queue_update():
	need_redraw = true
	if _update_queued:
		return
	_update_queued = true
	_run_queued_update.call_deferred()

func _run_queued_update():
	_update_queued = false
	if need_redraw:
		update_line2D()
		need_redraw = false

func update():
	update_line2D()

func update_gradient():
	if points.size() < 2 or color.size() < 2:
		stroke_node.visible = false
		return
	stroke_node.visible = true
	var material := stroke_node.material as ShaderMaterial
	material.shader = gradient_erase_shader if mode == MODE.ERASE else gradient_fill_shader
	material.set_shader_parameter("start_point", points[0])
	material.set_shader_parameter("end_point", points[1])
	material.set_shader_parameter("start_color", color[0])
	material.set_shader_parameter("end_color", color[1])
	material.set_shader_parameter("shape", gradient_shape)

## p_mask is an L8 image, white where filled, placed at p_position in the layer.
func set_fill(p_mask: Image, p_position: Vector2, p_color: Color, p_grow: int):
	points = PackedVector2Array([p_position])
	color = PackedColorArray([p_color])
	fill_grow = p_grow
	fill_size = p_mask.get_size()
	fill_mask_png = p_mask.save_png_to_buffer()
	_fill_texture = ImageTexture.create_from_image(p_mask)
	update()

## Makes a fill a gradient: [param ramp] as text (GradientText), its ends in the stroke's space.
func set_fill_gradient(ramp : String, start : Vector2, end : Vector2, shape : GRADIENT_SHAPE) -> void:
	if points.is_empty():
		return
	points = PackedVector2Array([points[0], start, end])
	gradient_shape = shape
	fill_ramp = ramp
	update()

func has_fill_gradient() -> bool:
	return fill_ramp != "" and points.size() >= 3

## The texture a ramp text is drawn with (sharp enough for Constant steps).
static func ramp_texture(ramp : String) -> GradientTexture1D:
	var texture := GradientTexture1D.new()
	texture.width = 1024
	var gradient = GradientText.from_text(ramp)[0]
	texture.gradient = gradient if gradient is Gradient else GradientText.two_colors(Color.BLACK, Color.WHITE)
	return texture

## Clips the stroke by a mask (L8, white = shown) placed at p_position in the stroke's space.
func set_clip(p_mask: Image, p_position: Vector2):
	clip_position = p_position
	clip_mask_png = p_mask.save_png_to_buffer()
	_clip_texture = ImageTexture.create_from_image(p_mask)
	queue_update()

func is_clipped() -> bool:
	return !clip_mask_png.is_empty()

func _get_clip_texture() -> ImageTexture:
	if _clip_texture == null and is_clipped():
		var image := Image.new()
		if image.load_png_from_buffer(clip_mask_png) == OK:
			_clip_texture = ImageTexture.create_from_image(image)
	return _clip_texture

## Makes this a shape: [param corners] in the stroke's space, filled with [param fill] and bordered
## [param border_width] wide inside it with [param border] (transparent colors: no fill / border).
func set_shape(corners : PackedVector2Array, fill : Color, border : Color, border_width : float) -> void:
	type = TYPE.SHAPE
	points = corners
	color = PackedColorArray([fill, border])
	size = border_width
	queue_update()

func update_shape():
	var shape := stroke_node as Polygon2D
	var border := shape.get_child(0) as Line2D
	var erase := mode == MODE.ERASE
	var fill : Color = color[0] if color.size() > 0 else Color.BLACK
	var border_color : Color = color[1] if color.size() > 1 else Color(0, 0, 0, 0)
	shape.visible = points.size() >= 3
	shape.polygon = points
	shape.color = Color.WHITE if erase else fill
	border.visible = false
	if !erase and size > 0.0 and border_color.a > 0.0 and points.size() >= 3:
		# A line along the shape shrunk by half the width: its outer edge is the shape's
		var inner := Geometry2D.offset_polygon(points, -size * 0.5, Geometry2D.JOIN_MITER)
		if inner.size() == 1:
			border.points = inner[0]
			border.width = size
			border.default_color = border_color
			border.visible = true
		else: # Too thin (or split) for the width: all border
			shape.color = border_color
	var material_kind := ("erase" if erase else "draw") + ("_clip" if is_clipped() and _get_clip_texture() else "")
	if material_kind != _line_material_kind:
		_line_material_kind = material_kind
		match material_kind:
			"draw": shape.material = null
			"erase": shape.material = erase_material
			_:
				var clip_material := ShaderMaterial.new()
				clip_material.shader = clip_erase_shader if erase else clip_draw_shader
				clip_material.set_shader_parameter("clip_mask", _clip_texture)
				clip_material.set_shader_parameter("clip_position", clip_position)
				clip_material.set_shader_parameter("clip_size", Vector2(_clip_texture.get_size()))
				shape.material = clip_material
	elif shape.material is ShaderMaterial:
		shape.material.set_shader_parameter("clip_position", clip_position)

func update_fill():
	var sprite := stroke_node as Sprite2D
	if _fill_texture == null and !fill_mask_png.is_empty():
		var image := Image.new()
		if image.load_png_from_buffer(fill_mask_png) == OK:
			_fill_texture = ImageTexture.create_from_image(image)
	sprite.texture = _fill_texture
	sprite.visible = _fill_texture != null and !points.is_empty()
	if !sprite.visible:
		return
	sprite.position = points[0]
	var material := sprite.material as ShaderMaterial
	material.shader = bucket_erase_shader if mode == MODE.ERASE else bucket_fill_shader
	material.set_shader_parameter("fill_color", color[0] if !color.is_empty() else Color.BLACK)
	material.set_shader_parameter("grow", fill_grow)
	var gradient := {}
	if has_fill_gradient():
		if _fill_ramp_texture == null:
			_fill_ramp_texture = ramp_texture(fill_ramp)
		gradient = {ramp = _fill_ramp_texture, origin = points[0], start = points[1], end = points[2], shape = gradient_shape}
	LayerPixels.set_fill_gradient(material, gradient)

func update_line2D():
	if type == TYPE.GRADIANT:
		update_gradient()
		return
	if type == TYPE.SHAPE:
		update_shape()
		return
	if type == TYPE.FILL:
		update_fill()
		return
	var line := stroke_node as Line2D
	size_curve.clear_points()
	size_curve.max_value = 1.0
	size_curve.max_domain = 1.0
	var max_size_length : int = max(size_pressure.size()-1, 1)
	# offsets is returned by value, so build it and assign it once.
	var offsets : PackedFloat32Array = []
	for i in size_pressure.size():
		size_curve.add_point( Vector2( ( float(i) / float(max_size_length) ), size_pressure[i]) )
		offsets.append( float(i) / float(max_size_length) )
	color_gradiant.colors = color
	color_gradiant.offsets = offsets

	line.width = size
	line.width_curve =  size_curve
	line.gradient = color_gradiant
	# Textured strokes get their own material copy (it holds their color), made once
	var material_kind := ("erase" if mode == MODE.ERASE else "draw") + ("_texture" if type == TYPE.TEXTURE else "")
	if is_clipped() and _get_clip_texture():
		material_kind += "_clip"
	if material_kind != _line_material_kind or (line.material == null) != (material_kind == "draw"):
		_line_material_kind = material_kind
		match material_kind:
			"draw": line.material = null
			"draw_texture": line.material = texture_material.duplicate()
			"erase": line.material = erase_material
			"erase_texture": line.material = texture_erase_material.duplicate()
			"draw_clip", "draw_texture_clip", "erase_clip", "erase_texture_clip":
				var clip_material := ShaderMaterial.new()
				clip_material.shader = clip_erase_shader if mode == MODE.ERASE else clip_draw_shader
				clip_material.set_shader_parameter("tint", type == TYPE.TEXTURE)
				clip_material.set_shader_parameter("clip_mask", _clip_texture)
				clip_material.set_shader_parameter("clip_position", clip_position)
				clip_material.set_shader_parameter("clip_size", Vector2(_clip_texture.get_size()))
				line.material = clip_material
	match type:
		TYPE.CIRCLE:
			line.points = points
			line.joint_mode = Line2D.LINE_JOINT_ROUND
			line.end_cap_mode = Line2D.LINE_CAP_ROUND
			line.begin_cap_mode = Line2D.LINE_CAP_ROUND
			line.round_precision = 32
		TYPE.LINE:
			line.points = points
			line.joint_mode = Line2D.LINE_JOINT_SHARP
			line.end_cap_mode = Line2D.LINE_CAP_BOX
			line.begin_cap_mode = Line2D.LINE_CAP_BOX
		TYPE.TEXTURE:
			line.points = points
			line.texture = custom_texture.texture
			line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			line.texture_mode = Line2D.LINE_TEXTURE_TILE
			if !color.is_empty() and mode != MODE.ERASE:
				line.material.set_shader_parameter("texture_color", color[0])
			#line.round_precision = 32

## The stroke's shape and look, for editing it (Stroke Edit) and undoing that.
func get_edit_state() -> Dictionary:
	return {"points": points.duplicate(), "size": size, "size_pressure": size_pressure.duplicate(),
		"color": color.duplicate(), "clip_position": clip_position}

## Sets the shape and look from get_edit_state() (undo steps call it).
func set_edit_state(state : Dictionary) -> void:
	points = (state.points as PackedVector2Array).duplicate()
	size = state.size
	size_pressure = (state.size_pressure as PackedFloat32Array).duplicate()
	color = (state.color as PackedColorArray).duplicate()
	clip_position = state.get("clip_position", clip_position)
	queue_update()

func draw(draw_node: CanvasItem, starting_index:int=0):
	pass
