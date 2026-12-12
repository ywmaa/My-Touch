extends RefCounted
class_name PixelSelection

## The selected pixels of a project: a canvas-sized mask (alpha = how much a pixel is selected).
## No mask means nothing is selected, and tools work everywhere.
##
## Shapes (rectangles, ellipses, lasso polygons, magic wand masks) are drawn on the GPU and merged
## into the mask with a blend per mode, then read back once, so the CPU (fills) and the shaders
## (paint layers, marching ants) share one mask. Every change is one undo step.

## XOR: selected where exactly one of the two is (the overlap becomes unselected).
enum MODE { REPLACE, ADD, SUBTRACT, INTERSECT, XOR } # Only append (tool settings save the index)
const MODE_NAMES := ["replace", "add", "subtract", "intersect", "xor"]

signal changed

## Weak, the project owns the selection
var _project_ref : WeakRef
var project : Project:
	get: return _project_ref.get_ref() if _project_ref else null
## Canvas-sized RGBA8, alpha (and rgb, premultiplied white) = selected. null = no selection.
var image : Image
var texture : ImageTexture
var _alpha_bytes : PackedByteArray # Cached L8 of the mask, for fills

static var _rasterizer : SubViewport

func _init(p_project : Project):
	_project_ref = weakref(p_project)

func has_selection() -> bool:
	return image != null

## One byte per canvas pixel (0 = not selected), or empty without a selection.
func get_alpha_bytes() -> PackedByteArray:
	if image == null:
		return PackedByteArray()
	if _alpha_bytes.is_empty():
		var l8 := image.duplicate() as Image
		l8.convert(Image.FORMAT_L8) # rgb is premultiplied white, so its brightness is the alpha
		_alpha_bytes = l8.get_data()
	return _alpha_bytes

## The area holding selected pixels (empty without a selection).
func get_bounds() -> Rect2i:
	return image.get_used_rect() if image else Rect2i()

## [param mask] moved by [param offset] pixels on a canvas the same size (what goes off it is lost),
## or null when nothing of it is left.
static func moved_image(mask : Image, offset : Vector2i) -> Image:
	if mask == null:
		return null
	var moved := Image.create(mask.get_width(), mask.get_height(), false, mask.get_format())
	var used := mask.get_used_rect()
	moved.blit_rect(mask, used, used.position + offset)
	return moved if moved.get_used_rect().has_area() else null

## Sets the mask as is (undo/redo, loading). null clears the selection.
func set_image(new_image : Image):
	image = new_image
	_alpha_bytes = PackedByteArray()
	if image == null:
		texture = null
	elif texture and Vector2i(texture.get_size()) == image.get_size():
		texture.update(image)
	else:
		texture = ImageTexture.create_from_image(image)
	changed.emit()

func _commit(new_image : Image, action_name : String):
	var old_image := image
	if project and project.undo_redo:
		project.history.create_action(action_name)
		project.history.add_do_method(project.set_selection_image.bind(new_image))
		project.history.add_undo_method(project.set_selection_image.bind(old_image))
		project.history.commit_action()
	else:
		set_image(new_image)

func _canvas_size() -> Vector2i:
	return Vector2i(project.canvas_size)

# -----------------------------------------------------------------------
#                               Operations
# -----------------------------------------------------------------------

func select_none():
	if image != null:
		_commit(null, "Select None")

func select_all():
	var full := Image.create(_canvas_size().x, _canvas_size().y, false, Image.FORMAT_RGBA8)
	full.fill(Color.WHITE)
	_commit(full, "Select All")

func invert():
	if image == null:
		select_all()
		return
	var inverted := await _render([_sprite(texture, Vector2.ZERO, INVERT_SHADER)])
	_commit(inverted, "Invert Selection")

## Moves the selection (not the pixels in it) by [param offset] canvas pixels.
func move(offset : Vector2i):
	if image != null and offset != Vector2i.ZERO:
		_commit(moved_image(image, offset), "Move Selection")

## A polygon in canvas pixels (rectangle, ellipse, lasso).
func select_polygon(points : PackedVector2Array, mode : MODE, action_name := "Select"):
	if points.size() < 3:
		return
	var polygon := Polygon2D.new()
	polygon.polygon = points
	polygon.antialiased = true
	await _merge([polygon], mode, action_name)

func select_rect(rect : Rect2, mode : MODE):
	rect = rect.abs()
	await select_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)]), mode, "Rectangle Selection")

func select_ellipse(rect : Rect2, mode : MODE):
	rect = rect.abs()
	var points := PackedVector2Array()
	var segments := clampi(int(rect.size.length() / 4.0), 24, 256)
	for i in segments:
		var angle := TAU * i / segments
		points.append(rect.get_center() + Vector2(cos(angle), sin(angle)) * rect.size * 0.5)
	await select_polygon(points, mode, "Ellipse Selection")

## A mask (L8, white = selected, e.g. from the magic wand) placed at a canvas position.
func select_mask(mask : Image, at : Vector2i, mode : MODE, action_name := "Magic Wand"):
	await _merge([_sprite(ImageTexture.create_from_image(mask), Vector2(at), MASK_SHADER)], mode, action_name)

## A boundary already placed: sprites of L8 masks (white = selected) with MASK_SHADER, e.g. a
## selection layer's (selection_layer.load_as_selection).
func select_mask_nodes(nodes : Array, mode : MODE, action_name : String):
	await _merge(nodes, mode, action_name)

## Draws the shape alone, then merges it into the current mask with the mode's blend.
func _merge(shape_nodes : Array, mode : MODE, action_name : String):
	var shape := await _render(shape_nodes)
	if mode == MODE.REPLACE or image == null:
		if mode == MODE.SUBTRACT or mode == MODE.INTERSECT: # Nothing selected to take from
			for node in shape_nodes:
				node.queue_free()
			return
		_commit(shape, action_name)
		return
	var shape_texture := ImageTexture.create_from_image(shape)
	if mode == MODE.XOR:
		var xor := _sprite(shape_texture, Vector2.ZERO, XOR_SHADER)
		(xor.material as ShaderMaterial).set_shader_parameter("current", texture)
		_commit(await _render([xor]), action_name)
		return
	var combine_shader : Shader = [null, ADD_SHADER, SUBTRACT_SHADER, INTERSECT_SHADER][mode]
	var merged := await _render([_sprite(texture, Vector2.ZERO, COPY_SHADER), _sprite(shape_texture, Vector2.ZERO, combine_shader)])
	_commit(merged, action_name)

## Renders shape nodes (drawn white, in canvas pixels) to a mask for painting: {mask: Image (L8,
## white = covered, soft edges kept), at: Vector2i}, cropped to [param area] and the canvas. Only
## inside the current selection, as painting stays there. The mask is empty if nothing is covered.
func render_mask(nodes : Array, area : Rect2i) -> Dictionary:
	var crop := area.intersection(Rect2i(Vector2i.ZERO, _canvas_size()))
	if has_selection():
		crop = crop.intersection(get_bounds())
	if crop.size.x <= 0 or crop.size.y <= 0:
		for node in nodes:
			node.queue_free()
		return {mask = Image.new(), at = Vector2i.ZERO}
	if has_selection():
		nodes = nodes + [_sprite(texture, Vector2.ZERO, INTERSECT_SHADER)]
	# Drawn white on transparent black, so each pixel's color is its coverage (an L8 mask)
	var mask := (await _render(nodes)).get_region(crop)
	mask.convert(Image.FORMAT_L8)
	return {mask = mask, at = crop.position}

## Renders nodes on a cleared transparent canvas-sized image and reads it back.
func _render(nodes : Array) -> Image:
	if !is_instance_valid(_rasterizer):
		_rasterizer = SubViewport.new()
		_rasterizer.transparent_bg = true
		_rasterizer.disable_3d = true
		_rasterizer.render_target_update_mode = SubViewport.UPDATE_DISABLED
		mt_globals.main_window.add_child(_rasterizer)
	_rasterizer.size = _canvas_size()
	for node in nodes:
		_rasterizer.add_child(node)
	_rasterizer.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_rasterizer.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var result := _rasterizer.get_texture().get_image()
	for node in nodes:
		node.queue_free()
	result.convert(Image.FORMAT_RGBA8)
	return result

static func _sprite(p_texture : Texture2D, at : Vector2, shader : Shader) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.position = at
	sprite.texture = p_texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material := ShaderMaterial.new()
	material.shader = shader
	sprite.material = material
	return sprite

# Blends that merge a shape (its alpha) into the current mask. The mask stays premultiplied white.
static var COPY_SHADER := _shader("blend_disabled", "texture(TEXTURE, UV)")
static var MASK_SHADER := _shader("blend_mix", "vec4(1.0, 1.0, 1.0, texture(TEXTURE, UV).r)")
static var ADD_SHADER := _shader("blend_mix", "vec4(1.0, 1.0, 1.0, texture(TEXTURE, UV).a)")
static var SUBTRACT_SHADER := _shader("blend_mul", "vec4(1.0 - texture(TEXTURE, UV).a)")
static var INTERSECT_SHADER := _shader("blend_mul", "vec4(texture(TEXTURE, UV).a)")
static var INVERT_SHADER := _shader("blend_disabled", "vec4(1.0 - texture(TEXTURE, UV).a)")
## The shape (TEXTURE) and the current mask, both canvas-sized: one or the other, not both.
static var XOR_SHADER : Shader = (func():
	var shader := Shader.new()
	shader.code = "shader_type canvas_item;\nrender_mode blend_disabled;\nuniform sampler2D current : filter_nearest;\nvoid fragment() { float s = texture(TEXTURE, UV).a; float c = texture(current, UV).a; float x = s + c - 2.0 * s * c; COLOR = vec4(vec3(x), x); }\n"
	return shader).call()

static func _shader(blend : String, color : String) -> Shader:
	var shader := Shader.new()
	shader.code = "shader_type canvas_item;\nrender_mode %s;\nvoid fragment() { COLOR = %s; }\n" % [blend, color]
	return shader
