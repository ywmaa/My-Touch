extends base_layer
class_name raster_layer

## A paint layer made of pixels on the GPU (unlike paint_layer, which keeps every stroke as a
## vector line). The pixels live in a SubViewport that is never cleared: painting, erasing,
## fills and undo draw into it once and the result stays.
##
## Pixels are premultiplied (color already multiplied by alpha): that's what normal blending
## into a transparent viewport produces, and it makes erasing exact (a multiply).
##
## A stroke is painted into a shared stroke buffer first, shown on top of the layer while
## painting, and merged when it ends. So the stroke opacity doesn't build up where dabs overlap
## (flow does, per dab), and undo only needs the area the stroke changed.

const DISPLAY_SHADER : Shader = preload("res://src/layers/shaders/raster_display.gdshader")
const DAB_SHADER : Shader = preload("res://src/layers/shaders/raster_dab.gdshader")
const COMMIT_PAINT_SHADER : Shader = preload("res://src/layers/shaders/raster_commit_paint.gdshader")
const COMMIT_ERASE_SHADER : Shader = preload("res://src/layers/shaders/raster_commit_erase.gdshader")
const COMMIT_PIGMENT_SHADER : Shader = preload("res://src/layers/shaders/raster_commit_pigment.gdshader")
const COPY_SHADER : Shader = preload("res://src/layers/shaders/raster_copy.gdshader")
const SMUDGE_MUL_SHADER : Shader = preload("res://src/layers/shaders/raster_smudge_mul.gdshader")
const SMUDGE_ADD_SHADER : Shader = preload("res://src/layers/shaders/raster_smudge_add.gdshader")
const SMUDGE_ADD_PIGMENT_SHADER : Shader = preload("res://src/layers/shaders/raster_smudge_add_pigment.gdshader")
const FILL_SHADER : Shader = preload("res://src/layers/shaders/bucket_fill.gdshader")

## The layer's pixels, saved as a PNG (premultiplied) in the project data folder.
@export var image_path : String
## Where the pixels are in the layer's own space. Empty: the canvas (0, 0, canvas size), following
## its size. Painting past the edge (e.g. of a moved or rotated layer) grows it, and from then on
## it only grows (with the canvas too).
@export var pixel_rect : Rect2i

## Painting this close to the edge grows the pixels by this much more (fewer, bigger growths).
const GROW_MARGIN := 256
## Past this size (per side) the pixels stop growing: GPUs can't hold bigger textures.
const MAX_PIXELS_SIZE := 16384
## The area the pixels are growing to (see _request_growth), empty when not asked.
var _grow_target := Rect2i()
## Growing: waiting for the pixels to be free, then moving them (_resizing).
var _growing := false
## The pixels are being moved into the bigger area: nothing may draw into or read them.
var _resizing := false
## end_stroke is waiting for a growth before merging the stroke.
var _ending := false

var holder : _Holder = _Holder.new()
var pixels : SubViewport
var display : Sprite2D
var _loaded : bool = false
var _dirty : bool = false # Changed since the last save
var _adding_pixels : bool = false

# Stroke being painted
var _stroke_active : bool = false
var _stroke_erase : bool = false
var _stroke_opacity : float = 1.0
## Pigment mixing: the stroke mixes with the paint under it as paints do (spectral_mix). Can change
## while painting (set_stroke_pigment): the preview follows, the merge uses it as it is then.
var _stroke_pigment : bool = false
## Shading brush: the stroke's mask (canvas-sized, L8), and whether it's still being worked out.
var _stroke_mask : Texture2D
var _stroke_mask_pending := false
var _stroke_token := 0
var _stroke_rect := Rect2i()
var _pending_dabs : Array = [] # [Rect2, Color, angle] waiting for the next stroke buffer render
var _dab_material : ShaderMaterial
var _dab_texture : Texture2D
## Fills waiting for their animation to end before they're merged (see apply_fill)
var _pending_fills : Array[Callable] = []

## Emitted when a finished stroke has been merged into the pixels (and its undo step added).
signal stroke_merged
## Emitted when the pixels changed (painting, fills, undo, loading, growing), once drawn.
signal pixels_changed

## Shared by all raster layers (one stroke at a time), created on first use.
static var _stroke_buffer : SubViewport
static var _white : ImageTexture
## While a finished stroke is being merged, the next stroke's dabs wait (they share the buffer).
static var _merging : bool = false
static var _buffer_needs_clear : bool = false
## The layer whose stroke started during a merge (shown once the buffer is cleared).
static var _waiting_layer : WeakRef

# Moved, rotated and scaled like other layers (through the holder node). Tools give canvas
# positions, the layer turns them into its own pixels.
func set_size(_v): pass
func get_size(): return Vector2(get_canvas_size())

## From canvas pixels to the layer's own pixels.
func canvas_to_local(canvas_position : Vector2) -> Vector2:
	return _canvas_to_local() * canvas_position

func _canvas_to_local() -> Transform2D:
	return _canvas_to_holder().translated(-Vector2(_origin()))

## From canvas pixels to the layer's own space (its node's), where pixel_rect is.
func _canvas_to_holder() -> Transform2D:
	return (holder.get_global_transform() if holder.is_inside_tree() else holder.transform).affine_inverse()

## The pixels' area in the layer's own space.
func get_pixel_area() -> Rect2i:
	return pixel_rect if pixel_rect.has_area() else Rect2i(Vector2i.ZERO, get_canvas_size())

## Where pixel (0, 0) is in the layer's own space.
func _origin() -> Vector2i:
	return pixel_rect.position if pixel_rect.has_area() else Vector2i.ZERO

## How many layer pixels one canvas pixel is (for brush sizes).
static func _scale_of(transform : Transform2D) -> float:
	var scale_xy := transform.get_scale().abs()
	return (scale_xy.x + scale_xy.y) * 0.5

func _init():
	type = LAYER_TYPE.RASTER
	holder.layer_ref = weakref(self)
	pixels = SubViewport.new()
	pixels.transparent_bg = true
	pixels.disable_3d = true
	# Cleared on the first render (new viewports hold garbage), never after that
	pixels.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	pixels.render_target_update_mode = SubViewport.UPDATE_ONCE
	pixels.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	display = Sprite2D.new()
	display.centered = false
	display.texture = pixels.get_texture()
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var display_material := ShaderMaterial.new()
	display_material.shader = DISPLAY_SHADER
	display.material = display_material

func init(_name: String, project: Project, parent_layer: base_layer = null):
	name = _name
	parent_project = project
	ensure_template()
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func get_canvas_node() -> Node:
	ensure_template() # (A project from before)
	return holder

## Also called after the canvas re-adds the layers (it strips their children), so put the
## display back, and load the pixels the first time. The pixels viewport lives outside the
## canvas (under the editor), so re-adding layers never touches it.
func refresh():
	if pixels.get_parent() == null and mt_globals.main_window and !_adding_pixels:
		_adding_pixels = true
		_viewports_parent().add_child.call_deferred(pixels) # The editor may still be setting up
		_warm_up_shaders.call_deferred()
	update_shadow() # Re-added too (the canvas strips the holder's children)
	_apply_normal_map.call_deferred() # The other layer may load after this one
	if display.get_parent() != holder:
		if display.get_parent():
			display.get_parent().remove_child(display)
		holder.add_child(display)
	if parent_project and !_growing and pixels.size != get_pixel_area().size:
		pixels.size = get_pixel_area().size
	display.position = Vector2(_origin())
	if !_loaded and parent_project:
		_loaded = true
		if image_path != "":
			var image := Image.load_from_file(parent_project.project_folder_abs_path + "/" + image_path)
			if image:
				_load_pixels(image)

func get_canvas_size() -> Vector2i:
	return Vector2i(parent_project.canvas_size) if parent_project else pixels.size

func get_local_bounds() -> Rect2:
	return Rect2(get_pixel_area())

## The layer's area on the canvas (used to pick layers by clicking).
func get_rect() -> Rect2:
	return _canvas_to_holder().affine_inverse() * get_local_bounds()

## The current pixels (premultiplied). Reads them back from the GPU, so not every frame.
func get_image() -> Image:
	return pixels.get_texture().get_image()

func get_copy(_name: String = "copy"):
	var layer := raster_layer.new()
	layer.pixel_rect = pixel_rect # Before init sizes the pixels
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys():
		layer.set(k, get(k))
	layer._loaded = true
	layer._draw_once([layer._copy_node(get_image(), Vector2i.ZERO)])
	layer._dirty = true
	return layer

## Writes the pixels next to the project file, called before the project is saved.
func save_data(background := false):
	if !_dirty and image_path != "":
		return
	if !parent_project:
		return
	if image_path == "":
		image_path = "%s_%d.png" % [name.validate_filename(), Time.get_ticks_usec()]
	var folder := parent_project.project_folder_abs_path
	if !MTStorage.dir_exists(folder):
		MTStorage.make_dir(folder)
	var path := folder + "/" + image_path
	var image := get_image()
	if background:
		_dirty = false # A change while it's being written marks it again
		BackgroundSaver.save_png(image, path, func(error : int):
			_dirty = true
			if parent_project:
				parent_project.need_save = true
			push_error("Could not save the paint layer \"%s\" to %s (error %d)" % [name, path, error]))
		return
	BackgroundSaver.wait_for(path)
	var error := image.save_png(path)
	if error == OK:
		_dirty = false
	else:
		push_error("Could not save the paint layer \"%s\" to %s (error %d)" % [name, folder + "/" + image_path, error])

# -----------------------------------------------------------------------
#                              Drawing once
# -----------------------------------------------------------------------

## Renders the nodes into the pixels once, then frees them. Returns when it's done.
## Draws not on the pixels yet (they show after the frame is drawn).
var _pending_draws := 0

func _draw_once(nodes : Array) -> void:
	while _resizing:
		await RenderingServer.frame_post_draw
	_pending_draws += 1
	await _draw_once_into(pixels, nodes)
	_pending_draws -= 1
	_dirty = true
	pixels_changed.emit()

static func _draw_once_into(viewport : SubViewport, nodes : Array) -> void:
	if !viewport.is_inside_tree(): # Only renders in the tree (e.g. a layer loading)
		await viewport.tree_entered
	# Drawn in this order: each z_index one higher. Siblings with the same z_index aren't kept in tree
	# order once there are more than 16 (smudge dabs blending in the wrong order wiped the paint)
	var z := 0
	for node in nodes:
		if node is CanvasItem:
			node.z_index = mini(z, RenderingServer.CANVAS_ITEM_Z_MAX)
			z += 1
		viewport.add_child(node)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	for node in nodes:
		node.queue_free()

func _sprite_node(texture : Texture2D, at : Vector2, shader : Shader) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture = texture
	sprite.position = at
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material := ShaderMaterial.new()
	material.shader = shader
	sprite.material = material
	return sprite

func _copy_node(image : Image, at : Vector2i) -> Sprite2D:
	return _sprite_node(ImageTexture.create_from_image(image), at, COPY_SHADER)

## Reads only rect of the pixels (premultiplied): a viewport that size copies it with the next
## frame, so big canvases aren't read back whole (tens of milliseconds at 4000x3000). The pixels
## must not change in that frame.
func read_region(rect : Rect2i) -> Image:
	var reading := _start_region_read(rect)
	await RenderingServer.frame_post_draw
	return await _finish_region_read(reading)

func _start_region_read(rect : Rect2i) -> SubViewport:
	return _start_copy(pixels.get_texture(), rect)

## A viewport copying rect of a texture with the next frame.
func _start_copy(texture : Texture2D, rect : Rect2i) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = rect.size
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var sprite := _sprite_node(texture, Vector2.ZERO, COPY_SHADER)
	sprite.region_enabled = true
	sprite.region_rect = Rect2(rect)
	viewport.add_child(sprite)
	_viewports_parent().add_child(viewport)
	return viewport

## The copy made by _start_region_read / _start_copy, once rendered. On renderers with a
## RenderingDevice it arrives a frame or two later instead of the CPU waiting for the GPU (a
## blocking read held up the end of every stroke: 150-290 ms for a big brush on a phone). The copy
## isn't drawn again, so it can be read late. Compatibility (Web) reads it at once.
static func _finish_region_read(viewport : SubViewport) -> Image:
	var texture := viewport.get_texture()
	var rd := RenderingServer.get_rendering_device()
	var rd_texture := RenderingServer.texture_get_rd_texture(texture.get_rid()) if rd else RID()
	var size := viewport.size
	if rd_texture.is_valid():
		var format := rd.texture_get_format(rd_texture)
		if format.format in [RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM, RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB] \
				and format.width == size.x and format.height == size.y:
			var result := {}
			var error := rd.texture_get_data_async(rd_texture, 0, func(data : PackedByteArray): result.data = data)
			if error == OK:
				while !result.has("data"):
					await RenderingServer.frame_post_draw
				var data : PackedByteArray = result.data
				if data.size() == size.x * size.y * 4:
					viewport.queue_free()
					return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, data)
	var image := texture.get_image()
	viewport.queue_free()
	return image

## Puts back pixels saved by undo/redo. at: in the layer's own space (not the pixels', which
## move when they grow), so steps recorded before a growth still land in the right place.
func write_region(image : Image, at : Vector2i):
	# Pixels put back where the layer was trimmed (see trim_to_content): it grows again first
	var needed := Rect2i(at, image.get_size())
	if !get_pixel_area().encloses(needed):
		_request_growth(needed)
	while _growing:
		await RenderingServer.frame_post_draw
	await _draw_once([_copy_node(image, at - _origin())])
	if cast_shadow or receive_shadows:
		shadow_content_changed()

## Undoable changes of this layer, one at a time: each one's "before" must include the last.
var _undo_busy := false

## Changes the pixels with the nodes (drawn once) as one undoable action. Only the changed area
## is read back (before and after), not the whole canvas. before_copy: that area already copied
## (_start_region_read, rendered), freed here.
## prepare(before, rect) runs just before the nodes draw, with the area as it is then, as a texture
## (a merge that needs the pixels under it, like Pigment mixing, gets them from there). The copies
## stay on the GPU until the merge is drawn, then are read back (without waiting, see
## _finish_region_read): sending the area back up as an image held up the end of big strokes.
func _apply_with_undo(action_name : String, nodes : Array, rect : Rect2i, before_copy : SubViewport = null,
		prepare := Callable()) -> void:
	var origin := _origin()
	while _resizing:
		await RenderingServer.frame_post_draw
	if origin != _origin(): # The pixels grew meanwhile: the nodes and area move with them
		var shift := origin - _origin()
		rect.position += shift
		for node in nodes:
			node.position += Vector2(shift)
		before_copy = _drop_copy(before_copy)
	rect = rect.intersection(Rect2i(Vector2i.ZERO, pixels.size))
	if rect.size.x <= 0 or rect.size.y <= 0:
		for node in nodes:
			node.free()
		_drop_copy(before_copy)
		return
	if _undo_busy:
		before_copy = _drop_copy(before_copy) # Made before another change landed: copied again after
	while _undo_busy:
		await RenderingServer.frame_post_draw
	_undo_busy = true
	if before_copy == null:
		before_copy = _start_region_read(rect)
		await RenderingServer.frame_post_draw
	if prepare.is_valid():
		prepare.call(before_copy.get_texture(), rect)
	await _draw_once(nodes)
	var after_copy := _start_region_read(rect)
	await RenderingServer.frame_post_draw
	var before := await _finish_region_read(before_copy) # (Drawn once, so it still holds the area as it was)
	var after := await _finish_region_read(after_copy)
	_undo_busy = false
	_record_pixels_change(action_name, before, after, rect)

static func _drop_copy(copy : SubViewport) -> SubViewport:
	if copy:
		copy.queue_free()
	return null

## One undo step putting back [param before] / [param after] (the area rect of the pixels).
func _record_pixels_change(action_name : String, before : Image, after : Image, rect : Rect2i) -> void:
	if cast_shadow or receive_shadows:
		shadow_content_changed() # The shape may have grown or shrunk
	if !parent_project or !parent_project.undo_redo:
		return
	var history : ProjectHistory = parent_project.history
	history.create_action(action_name)
	history.add_do_method(write_region.bind(after, rect.position + _origin()))
	history.add_undo_method(write_region.bind(before, rect.position + _origin()))
	history.commit_action(false) # Already drawn
	ProjectsManager.send_changed_signal()

# -----------------------------------------------------------------------
#                                 Strokes
# -----------------------------------------------------------------------

static var _shaders_warmed := false

## Draws each painting shader once, out of sight, when the first Paint layer is made: the GPU
## compiles a shader the first time it draws with it, which held up the first stroke of each brush
## type (tens of milliseconds on a desktop, more on phones).
static func _warm_up_shaders() -> void:
	if _shaders_warmed or !is_instance_valid(mt_globals.main_window):
		return
	_shaders_warmed = true
	var viewport := SubViewport.new()
	viewport.size = Vector2i(8, 8)
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var texture := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	var nodes : Array = []
	for shader in [DAB_SHADER, COMMIT_PAINT_SHADER, COMMIT_ERASE_SHADER, COMMIT_PIGMENT_SHADER,
			SMUDGE_MUL_SHADER, SMUDGE_ADD_SHADER, SMUDGE_ADD_PIGMENT_SHADER]:
		if shader == SMUDGE_ADD_PIGMENT_SHADER: # (Drawn after a copy, as when painting)
			var copy := BackBufferCopy.new()
			copy.copy_mode = BackBufferCopy.COPY_MODE_RECT
			copy.rect = Rect2(0, 0, 8, 8)
			nodes.append(copy)
		var batch := _DabBatch.new()
		batch.dabs = [[Rect2(0, 0, 4, 4), Color.WHITE, 0.0]]
		batch.texture = texture
		var material := ShaderMaterial.new()
		material.shader = shader
		batch.material = material
		nodes.append(batch)
	_viewports_parent().add_child(viewport)
	await _draw_once_into(viewport, nodes)
	viewport.queue_free()

static func _get_stroke_buffer(canvas_size : Vector2i) -> SubViewport:
	if !is_instance_valid(_stroke_buffer):
		_stroke_buffer = SubViewport.new()
		_stroke_buffer.transparent_bg = true
		_stroke_buffer.disable_3d = true
		_stroke_buffer.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewports_parent().add_child(_stroke_buffer)
		var white_image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		white_image.fill(Color.WHITE)
		_white = ImageTexture.create_from_image(white_image)
	if _stroke_buffer.size != canvas_size:
		_stroke_buffer.size = canvas_size
	return _stroke_buffer

## Starts a stroke. tip: a texture whose alpha is the tip shape, or null for a round tip.
## clone_source: a canvas-sized snapshot (premultiplied) to copy from, clone_offset canvas pixels
## from the painted spot to the copied one.
func begin_stroke(erase : bool, stroke_opacity : float, hardness : float, tip : Texture2D = null, pixel_hard : bool = false,
		clone_source : Texture2D = null, clone_offset := Vector2.ZERO, options := {}):
	_finish_pending_fills()
	if options.get("smudge", false):
		_begin_smudge(hardness, tip, pixel_hard, options)
		return
	var buffer := _get_stroke_buffer(pixels.size)
	var show_now := !_merging
	if _merging: # The buffer still holds the stroke being merged: show this one once it's cleared
		_buffer_needs_clear = true
		_waiting_layer = weakref(self)
	else:
		_clear_stroke_buffer() # Cleared before the canvas draws (child viewport), no old stroke shows
	_stroke_active = true
	_stroke_erase = erase
	_stroke_opacity = stroke_opacity
	_stroke_pigment = options.get("pigment", false) and !erase
	_stroke_token += 1
	_stroke_mask = null
	_stroke_mask_pending = options.get("shading", false)
	_stroke_rect = Rect2i()
	_pending_dabs.clear()
	_dab_material = ShaderMaterial.new()
	_dab_material.shader = DAB_SHADER
	_dab_material.set_shader_parameter("use_tip", tip != null)
	_dab_material.set_shader_parameter("hardness", hardness)
	_dab_material.set_shader_parameter("pixel_hard", pixel_hard)
	_dab_texture = tip if tip else _white
	# Normal map brush, dome mode: each dab is a round bump (normal per pixel)
	_dab_material.set_shader_parameter("normal_dome", options.get("normal_dome", false))
	_dab_material.set_shader_parameter("normal_tilt", options.get("normal_tilt", PI * 0.25))
	_dab_material.set_shader_parameter("normal_flip_green", options.get("normal_flip_green", false))
	_dab_material.set_shader_parameter("clone", clone_source != null)
	if clone_source:
		_dab_material.set_shader_parameter("clone_source", clone_source)
		_dab_material.set_shader_parameter("clone_offset", clone_offset)
	_apply_stroke_placement()
	var display_material := display.material as ShaderMaterial
	display_material.set_shader_parameter("stroke_buffer", buffer.get_texture())
	display_material.set_shader_parameter("stroke_erase", erase)
	display_material.set_shader_parameter("stroke_opacity", stroke_opacity)
	display_material.set_shader_parameter("stroke_pigment", _stroke_pigment)
	display_material.set_shader_parameter("stroke_active", show_now)

## Shading brush: the stroke being painted only paints inside [param mask] (L8, white where
## allowed), placed at [param at] on the canvas. [param token]: stroke_token() when the stroke
## started (a mask arriving after another stroke started is dropped).
func set_stroke_mask(mask : Image, at : Vector2i, token : int) -> void:
	if token != _stroke_token:
		return
	var canvas_size := get_canvas_size()
	var full := Image.create(canvas_size.x, canvas_size.y, false, Image.FORMAT_L8)
	if !mask.is_empty():
		if mask.get_format() != Image.FORMAT_L8:
			mask.convert(Image.FORMAT_L8)
		full.blit_rect(mask, Rect2i(Vector2i.ZERO, mask.get_size()), at)
	_stroke_mask = ImageTexture.create_from_image(full)
	_stroke_mask_pending = false
	_apply_selection(display.material, _stroke_mask)

## Counts strokes (see set_stroke_mask).
func stroke_token() -> int:
	return _stroke_token

## The mask the stroke being painted shows through: nothing while it's worked out.
func _current_stroke_mask() -> Texture2D:
	return _nothing_mask() if _stroke_mask_pending else _stroke_mask

static func _nothing_mask() -> Texture2D:
	if _nothing == null:
		_nothing = ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_L8))
	return _nothing
static var _nothing : ImageTexture

## Switches Pigment mixing for the stroke being painted (the preview shows it right away).
func set_stroke_pigment(on : bool) -> void:
	if !_stroke_active or _stroke_erase or on == _stroke_pigment:
		return
	_stroke_pigment = on
	(display.material as ShaderMaterial).set_shader_parameter("stroke_pigment", on)

## Where the stroke's pixels are on the canvas, for the shaders (the selection, cloning). Again
## when the pixels grow mid-stroke.
func _apply_stroke_placement():
	if _dab_material:
		var to_canvas := _canvas_to_local().affine_inverse()
		_dab_material.set_shader_parameter("canvas_size", Vector2(get_canvas_size()))
		_dab_material.set_shader_parameter("to_canvas_x", to_canvas.x)
		_dab_material.set_shader_parameter("to_canvas_y", to_canvas.y)
		_dab_material.set_shader_parameter("to_canvas_origin", to_canvas.origin)
	_apply_selection(display.material, _current_stroke_mask())

## One stamp of the brush, centered at a canvas position, size in canvas pixels. color.a is the flow.
## angle: the tip turned this much (radians, clockwise on the canvas).
func add_dab(at : Vector2, dab_size : float, color : Color, angle := 0.0):
	if !_stroke_active:
		return
	# In the layer's own space (not the pixels'): they may grow before the dab is drawn
	var to_holder := _canvas_to_holder()
	at = to_holder * at
	dab_size *= _scale_of(to_holder)
	if angle != 0.0: # On the canvas: the layer may be turned or flipped itself
		angle = to_holder.basis_xform(Vector2.from_angle(angle)).angle()
	var rect := Rect2(at - Vector2.ONE * dab_size * 0.5, Vector2.ONE * dab_size)
	_pending_dabs.append([rect, color, angle])
	# A turned square reaches out to its diagonal
	var reach := rect.grow(dab_size * 0.21) if angle != 0.0 else rect
	var covered := Rect2i(reach.position.floor(), reach.size.ceil() + Vector2.ONE * 2.0)
	_stroke_rect = covered if _stroke_rect.size == Vector2i.ZERO else _stroke_rect.merge(covered)
	if _smudging: # (No growing: it only moves paint there is)
		_pending_dabs[-1].append(at)
		return
	if !get_pixel_area().encloses(covered):
		_request_growth(covered)

## Called every frame by the holder: renders the dabs added since the last frame.
func _flush_dabs():
	if _smudging:
		_flush_smudge()
		return
	if _pending_dabs.is_empty() or _merging or _resizing:
		return
	_draw_dabs(_pending_dabs, _dab_texture, _dab_material)
	_pending_dabs = []

## Draws dabs (placed in the layer's own space) into the stroke buffer.
func _draw_dabs(dabs : Array, texture : Texture2D, material : Material):
	var batch := _DabBatch.new()
	var origin := Vector2(_origin())
	batch.dabs = dabs.map(func(dab): return [Rect2(dab[0].position - origin, dab[0].size), dab[1], dab[2] if dab.size() > 2 else 0.0])
	batch.texture = texture
	batch.material = material
	_draw_once_into(_stroke_buffer, [batch])

## Merges the stroke into the layer (one undo step).
func end_stroke():
	if !_stroke_active:
		return
	if _smudging:
		_end_smudge()
		return
	_stroke_active = false
	# The stroke as it is now: a next stroke may start while this one waits
	var erase := _stroke_erase
	var stroke_opacity := _stroke_opacity
	var pigment := _stroke_pigment
	var dabs := _pending_dabs
	var dab_texture := _dab_texture
	var dab_material := _dab_material
	var stroke_rect := _stroke_rect
	_pending_dabs = []
	# Shading: the stroke paints only where its mask allows, which may still be worked out
	var token := _stroke_token
	var shading := _stroke_mask_pending or _stroke_mask != null
	while shading and _stroke_mask_pending and token == _stroke_token:
		await RenderingServer.frame_post_draw
	var stroke_mask : Texture2D = null
	if shading:
		stroke_mask = _stroke_mask if token == _stroke_token and _stroke_mask else _nothing_mask()
	# A stroke that started and ended while the one before was still merging (quick taps): its dabs
	# wait for the shared buffer, else they'd go in with the old stroke and be cleared with it
	while _merging:
		await RenderingServer.frame_post_draw
	_merging = true # The buffer is this stroke's until merged
	if _growing: # Painted past the edge: the pixels (and the stroke so far) move first
		_ending = true
		while _growing:
			await RenderingServer.frame_post_draw
		_ending = false
	if !dabs.is_empty():
		_draw_dabs(dabs, dab_texture, dab_material)
	var rect := Rect2i(stroke_rect.position - _origin(), stroke_rect.size)
	var commit := _sprite_node(_stroke_buffer.get_texture(), Vector2.ZERO,
		COMMIT_ERASE_SHADER if erase else (COMMIT_PIGMENT_SHADER if pigment else COMMIT_PAINT_SHADER))
	(commit.material as ShaderMaterial).set_shader_parameter("opacity", stroke_opacity)
	_apply_selection(commit.material, stroke_mask)
	# Wait for the last dabs to be in the buffer before merging it. The pixels don't change in
	# that frame: read the area's "before" for undo meanwhile
	rect = rect.intersection(Rect2i(Vector2i.ZERO, pixels.size))
	var reading := _start_region_read(rect) if rect.size.x > 0 and rect.size.y > 0 and !_undo_busy else null
	await RenderingServer.frame_post_draw
	# The merge and hiding the preview land in the same frame (the pixels render before the canvas)
	if !_stroke_active: # Not already painting the next stroke
		(display.material as ShaderMaterial).set_shader_parameter("stroke_active", false)
	await _apply_with_undo("Erase" if erase else "Paint Stroke", [commit], rect, reading,
		_give_pixels_under.bind(commit.material) if pigment else Callable())
	_merging = false
	stroke_merged.emit()
	if _buffer_needs_clear: # A stroke started meanwhile, its dabs were waiting
		_buffer_needs_clear = false
		_clear_stroke_buffer()
		var waiting : raster_layer = _waiting_layer.get_ref() if _waiting_layer else null
		_waiting_layer = null
		if waiting and waiting._stroke_active: # Shown from the frame the buffer is cleared
			(waiting.display.material as ShaderMaterial).set_shader_parameter("stroke_active", true)

## Pigment mixing: the merge mixes with the pixels under the stroke, read just before it draws.
static func _give_pixels_under(before : Texture2D, rect : Rect2i, material : ShaderMaterial) -> void:
	material.set_shader_parameter("pixels_under", before)
	material.set_shader_parameter("under_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))

# -----------------------------------------------------------------------
#     Smudging: dabs that carry the paint along, drawn straight into the pixels
# -----------------------------------------------------------------------

var _smudging := false
## The copies below are made and the dabs may draw.
var _smudge_ready := false
## Counts smudge strokes: a setup still waiting when its stroke was cancelled stops.
var _smudge_id := 0
## The pixels when the stroke started (for undo, and to cancel).
var _smudge_before : SubViewport
## The pixels copied every frame: where the dabs pick up paint.
var _smudge_snapshot : SubViewport
var _smudge_strength := 0.5
var _paint_load := 0.0
## The wet brush: each dab's own color is the paint loaded in (else load_color).
var _wet := false
## How much of the paint under it the brush takes up per dab (-1: all of it, smudging).
var _pickup := -1.0
## Transparency mixes as a color does (else only paint mixes: smudging keeps the coverage, wet
## paint stays solid).
var _smear_alpha := true
var _load_color := Color(0, 0, 0, 0) # Premultiplied
var _smudge_shape := {}
## The last dab drawn, [place in the layer's own space, amount] ([] for none yet): its result is in
## the copy, so the next frame's dabs carry the paint on from it.
var _last_smudge : Array = []
const SMUDGE_MAX_CHAIN := 16 # (As in raster_smudge.gdshaderinc)

## Starts a smudge stroke (begin_stroke with options.smudge). options: smudge_strength (how much
## of the picked-up paint each dab lays down), paint_load and load_color (the brush's own paint
## mixed into what it carries), wet (the wet brush: each dab's color is the paint loaded in), pickup
## (how much of the paint under it the brush takes up per dab), smear_alpha (transparency mixes as a
## color does), pigment (mix as paints).
func _begin_smudge(hardness : float, tip : Texture2D, pixel_hard : bool, options : Dictionary) -> void:
	_get_stroke_buffer(pixels.size) # (Makes the white texture for round tips)
	_smudge_id += 1
	_smudging = true
	_smudge_ready = false
	_stroke_active = true
	_stroke_erase = false
	_stroke_pigment = options.get("pigment", false)
	_stroke_rect = Rect2i()
	_pending_dabs.clear()
	_last_smudge = []
	_smudge_strength = clampf(options.get("smudge_strength", 0.5), 0.0, 1.0)
	_paint_load = clampf(options.get("paint_load", 0.0), 0.0, 1.0)
	_wet = options.get("wet", false)
	_pickup = options.get("pickup", -1.0)
	_smear_alpha = options.get("smear_alpha", true)
	var load : Color = options.get("load_color", Color(0, 0, 0, 0))
	_load_color = Color(load.r * load.a, load.g * load.a, load.b * load.a, load.a)
	_dab_texture = tip if tip else _white
	_smudge_shape = {"use_tip": tip != null, "hardness": hardness, "pixel_hard": pixel_hard}
	_smudge_setup(_smudge_id)

## The copies of the pixels, once no other change is landing (a stroke still merging).
func _smudge_setup(id : int) -> void:
	while _merging or _undo_busy or _resizing:
		await RenderingServer.frame_post_draw
	if id != _smudge_id or !_smudging:
		return
	_undo_busy = true # Other changes wait for this stroke's undo step
	(display.material as ShaderMaterial).set_shader_parameter("stroke_active", false)
	var whole := Rect2i(Vector2i.ZERO, pixels.size)
	_smudge_before = _whole_copy()
	_smudge_snapshot = _whole_copy()
	# Then only where dabs drew, in the frames they draw (see _flush_smudge)
	_smudge_snapshot.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	await RenderingServer.frame_post_draw
	if id == _smudge_id and _smudging:
		_smudge_ready = true

## Whole-canvas copies kept from the last smudge stroke, for the next one: making and freeing two
## render targets that size per stroke held up the end of each stroke on a phone (~200 ms on a
## Mali GPU for a 2048x2048 canvas).
var _spare_copies : Array[SubViewport] = []

## A copy of all the pixels, made with the next frame (see _start_copy).
func _whole_copy() -> SubViewport:
	var whole := Rect2i(Vector2i.ZERO, pixels.size)
	while !_spare_copies.is_empty():
		var copy : SubViewport = _spare_copies.pop_back()
		if !is_instance_valid(copy):
			continue
		if copy.size != whole.size: # The pixels grew since
			copy.queue_free()
			continue
		var sprite := copy.get_child(0) as Sprite2D
		sprite.texture = pixels.get_texture()
		sprite.region_rect = Rect2(whole)
		sprite.position = Vector2.ZERO
		copy.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		copy.render_target_update_mode = SubViewport.UPDATE_ONCE
		return copy
	return _start_copy(pixels.get_texture(), whole)

## Keeps a whole-canvas copy for the next stroke (see _spare_copies).
func _keep_copy(copy : SubViewport) -> void:
	copy.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _spare_copies.size() < 2 and copy.size == pixels.size:
		_spare_copies.append(copy)
	else:
		copy.queue_free()

## Draws the dabs added since the last frame into the pixels.
func _flush_smudge() -> void:
	if !_smudge_ready or _pending_dabs.is_empty() or _resizing:
		return
	var origin := Vector2(_origin())
	var nodes : Array = []
	var shaders : Array = [SMUDGE_MUL_SHADER, SMUDGE_ADD_PIGMENT_SHADER if _stroke_pigment else SMUDGE_ADD_SHADER]
	# Pigment mixing reads the pixels under each dab as this frame's earlier dabs left them: a copy
	# of that spot before each dab (the screen texture its shader reads)
	var screen_alpha := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var chain : Array = [_last_smudge] if !_last_smudge.is_empty() else [] # [place, amount], oldest first
	var drawn := Rect2()
	for dab in _pending_dabs:
		var rect := Rect2(dab[0].position - origin, dab[0].size)
		var reach := Rect2(rect.get_center() - rect.size * 0.75, rect.size * 1.5) # (Turned dabs reach past rect)
		drawn = reach if !drawn.has_area() else drawn.merge(reach)
		var amount := clampf(_smudge_strength * dab[1].a, 0.0, 1.0)
		var offsets := PackedVector2Array()
		var amounts := PackedFloat32Array()
		for i in range(chain.size() - 1, maxi(chain.size() - SMUDGE_MAX_CHAIN, 0) - 1, -1): # Latest first
			offsets.append(chain[i][0] - dab[3])
			amounts.append(chain[i][1])
		chain.append([dab[3], amount])
		if _stroke_pigment:
			var copy := BackBufferCopy.new()
			copy.copy_mode = BackBufferCopy.COPY_MODE_RECT
			copy.rect = reach
			nodes.append(copy)
		for shader in shaders: # (Each draw blends with the last: one node each, in order)
			var batch := _DabBatch.new()
			batch.dabs = [[rect, Color.WHITE, dab[2]]]
			batch.texture = _dab_texture
			var material := ShaderMaterial.new()
			material.shader = shader
			material.set_shader_parameter("snapshot", _smudge_snapshot.get_texture())
			material.set_shader_parameter("pixels_size", Vector2(pixels.size))
			material.set_shader_parameter("chain_count", offsets.size())
			material.set_shader_parameter("chain_offsets", offsets)
			material.set_shader_parameter("chain_amounts", amounts)
			material.set_shader_parameter("amount", amount)
			material.set_shader_parameter("load_color", Color(dab[1].r, dab[1].g, dab[1].b, 1.0) if _wet else _load_color)
			material.set_shader_parameter("paint_load", _paint_load)
			material.set_shader_parameter("pickup", _pickup)
			material.set_shader_parameter("smear_alpha", _smear_alpha)
			material.set_shader_parameter("pigment", _stroke_pigment)
			material.set_shader_parameter("screen_alpha", screen_alpha)
			for key in _smudge_shape:
				material.set_shader_parameter(key, _smudge_shape[key])
			_apply_selection(material)
			batch.material = material
			nodes.append(batch)
	_last_smudge = chain[-1]
	_pending_dabs = []
	_draw_once(nodes)
	# The copy the next frame's dabs read: these dabs' area, copied once they're drawn (the copy uses
	# the pixels' texture, so it renders after them)
	var area := Rect2i(Vector2i(drawn.position.floor()), Vector2i(drawn.size.ceil()) + Vector2i.ONE).intersection(Rect2i(Vector2i.ZERO, pixels.size))
	if area.has_area():
		var sprite : Sprite2D = _smudge_snapshot.get_child(0)
		sprite.region_rect = Rect2(area)
		sprite.position = Vector2(area.position)
		_smudge_snapshot.render_target_update_mode = SubViewport.UPDATE_ONCE

## The smudge stroke is done: one undo step for the area it touched. Its copies are taken over
## here, so a next stroke can start meanwhile (its copies wait until this one is read back).
func _end_smudge() -> void:
	_stroke_active = false
	var id := _smudge_id
	var wet := _wet # (A next stroke may start before this one is recorded)
	while !_smudge_ready and _smudging and id == _smudge_id:
		await RenderingServer.frame_post_draw
	if id != _smudge_id or !_smudging:
		return # Cancelled
	_flush_smudge()
	var rect := Rect2i(_stroke_rect.position - _origin(), _stroke_rect.size).intersection(Rect2i(Vector2i.ZERO, pixels.size))
	var before_copy := _smudge_before
	var snapshot := _smudge_snapshot
	_smudging = false
	_smudge_ready = false
	_smudge_before = null
	_smudge_snapshot = null
	while _pending_draws > 0:
		await RenderingServer.frame_post_draw
	snapshot.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if rect.size.x > 0 and rect.size.y > 0:
		var before_read := _start_copy(before_copy.get_texture(), rect)
		var after_read := _start_region_read(rect)
		await RenderingServer.frame_post_draw
		var before := await _finish_region_read(before_read)
		var after := await _finish_region_read(after_read)
		_record_pixels_change("Paint Stroke" if wet else "Smudge", before, after, rect)
	_keep_copy(before_copy)
	_keep_copy(snapshot)
	_undo_busy = false
	stroke_merged.emit()

## Drops the smudge stroke: the pixels as they were.
func _cancel_smudge() -> void:
	_smudge_id += 1 # A setup still waiting stops
	var before_copy := _smudge_before
	var snapshot := _smudge_snapshot
	var drew := _smudge_ready # (Before that, no dab was drawn)
	_smudging = false
	_smudge_ready = false
	_smudge_before = null
	_smudge_snapshot = null
	if before_copy == null:
		return # Not set up yet
	snapshot.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if drew:
		await _draw_once([_sprite_node(before_copy.get_texture(), Vector2.ZERO, COPY_SHADER)])
	_keep_copy(before_copy)
	_keep_copy(snapshot)
	_undo_busy = false

# -----------------------------------------------------------------------
#                 Growing: painting past the edge of the pixels
# -----------------------------------------------------------------------

## Grows the pixels to hold area (in the layer's own space), with a margin, soon. Strokes keep
## going meanwhile: their dabs wait, and end_stroke waits for it.
func _request_growth(area : Rect2i) -> void:
	var current := get_pixel_area()
	for margin in [GROW_MARGIN, 0]:
		var wanted := current.merge(area.grow(margin))
		if wanted.size.x <= MAX_PIXELS_SIZE and wanted.size.y <= MAX_PIXELS_SIZE:
			_resize_to(wanted)
			return
	# Too big: what's past the edge isn't painted

## Shrinks the pixels to what's painted, but never smaller than the canvas (back to following it
## when nothing is painted outside). Nothing visible changes. Returns the new area in the layer's
## own space.
func trim_to_content() -> Rect2i:
	while _growing or _pending_draws > 0 or _undo_busy or _stroke_active:
		await RenderingServer.frame_post_draw
	var canvas_area := Rect2i(Vector2i.ZERO, get_canvas_size())
	if !pixel_rect.has_area():
		return canvas_area # Already the canvas
	var used := get_image().get_used_rect()
	var wanted := canvas_area
	if used.has_area():
		wanted = wanted.merge(Rect2i(used.position + _origin(), used.size))
	if wanted != get_pixel_area():
		_resize_to(wanted)
		while _growing:
			await RenderingServer.frame_post_draw
	if pixel_rect == canvas_area:
		pixel_rect = Rect2i() # Follows the canvas again
	return get_pixel_area()

## Makes the pixels cover exactly this area (in the layer's own space), keeping them where they are.
func _resize_to(area : Rect2i) -> void:
	if area == get_pixel_area() and !_grow_target.has_area():
		return
	_grow_target = area if !_grow_target.has_area() else _grow_target.merge(area)
	if !_growing:
		_grow()

func _grow() -> void:
	_growing = true
	while _grow_target.has_area():
		# Not while pixels are being drawn or read, or another layer's stroke is merging (the
		# stroke buffer is shared)
		while (_merging and !_ending) or _pending_draws > 0 or _undo_busy or !pixels.is_inside_tree():
			await RenderingServer.frame_post_draw
		var target := _grow_target
		_grow_target = Rect2i()
		if target != get_pixel_area():
			await _move_pixels(get_pixel_area(), target)
	_growing = false

## Moves the pixels (and this layer's stroke being painted) into a new area: a resized viewport
## loses what it holds, so they're copied aside first, then back at their new place.
func _move_pixels(from : Rect2i, to : Rect2i) -> void:
	_resizing = true
	var own_stroke := (_stroke_active or _ending) and is_instance_valid(_stroke_buffer)
	var pixels_copy := _start_copy(pixels.get_texture(), Rect2i(Vector2i.ZERO, pixels.size))
	var stroke_copy := _start_copy(_stroke_buffer.get_texture(), Rect2i(Vector2i.ZERO, _stroke_buffer.size)) if own_stroke else null
	await RenderingServer.frame_post_draw
	var shift := Vector2(from.position - to.position)
	pixels.size = to.size
	pixels.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_draw_once_into(pixels, [_sprite_node(pixels_copy.get_texture(), shift, COPY_SHADER)])
	if own_stroke:
		_get_stroke_buffer(to.size)
		_stroke_buffer.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
		_draw_once_into(_stroke_buffer, [_sprite_node(stroke_copy.get_texture(), shift, COPY_SHADER)])
	# Shown at the new place in the frame the moved pixels are drawn
	pixel_rect = to
	display.position = Vector2(to.position)
	await RenderingServer.frame_post_draw
	pixels_copy.queue_free()
	if stroke_copy:
		stroke_copy.queue_free()
	if _stroke_active:
		_apply_stroke_placement()
	_resizing = false
	_dirty = true
	pixels_changed.emit()
	if cast_shadow or receive_shadows:
		shadow_content_changed()

static func _clear_stroke_buffer():
	_stroke_buffer.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_stroke_buffer.render_target_update_mode = SubViewport.UPDATE_ONCE

## Throws away the dabs painted so far and keeps the stroke going (e.g. to repaint it along a
## corrected path).
func restart_stroke():
	if !_stroke_active:
		return
	if _smudging:
		_pending_dabs.clear()
		_last_smudge = []
		if _smudge_ready:
			_draw_once([_sprite_node(_smudge_before.get_texture(), Vector2.ZERO, COPY_SHADER)])
		return
	_pending_dabs.clear()
	_stroke_rect = Rect2i()
	if _merging:
		_buffer_needs_clear = true
	else:
		_clear_stroke_buffer()

## Drops the stroke without changing the layer.
func cancel_stroke():
	_stroke_active = false
	_pending_dabs.clear()
	if _smudging:
		_cancel_smudge()
		return
	(display.material as ShaderMaterial).set_shader_parameter("stroke_active", false)

# -----------------------------------------------------------------------
#                                  Fills
# -----------------------------------------------------------------------

## Fills the mask (L8, white where filled) placed at a canvas position with the color, undoable.
## With animate, the fill spreads on top first and is merged when the animation ends (or
## right away if a stroke starts meanwhile).
func apply_fill(mask : Image, at : Vector2i, color : Color, grow : int, animation_center := Vector2.INF):
	# A moved or rotated layer may not have pixels everywhere on the canvas yet (the mask itself:
	# its few grow pixels past the canvas edge aren't worth growing for)
	var holder_area := (_canvas_to_holder() * Transform2D(0.0, Vector2(at)) * Rect2(Vector2.ZERO, mask.get_size())).grow(-0.5)
	var needed := Rect2i(holder_area.position.floor(), holder_area.size.ceil())
	if !get_pixel_area().encloses(needed):
		_request_growth(needed)
		while _growing:
			await RenderingServer.frame_post_draw
	var texture := ImageTexture.create_from_image(mask)
	# The mask is in canvas pixels: place it in the layer's own pixels
	var placement := _canvas_to_local() * Transform2D(0.0, Vector2(at))
	var local_area := placement * Rect2(Vector2.ZERO, mask.get_size()).grow(grow)
	var rect := Rect2i(local_area.position.floor(), local_area.size.ceil() + Vector2.ONE)
	if animation_center == Vector2.INF:
		await _apply_with_undo("Bucket Fill", [_fill_node(texture, placement, color, grow)], rect)
		return
	# The animation plays on a copy over the layer, the pixels change when it's done
	var overlay := _fill_node(texture, placement, color, grow)
	overlay.transform = Transform2D(0.0, Vector2(_origin())) * placement # In the layer's node, not its pixels
	holder.add_child(overlay)
	var material := overlay.material as ShaderMaterial
	var max_radius := 1.0
	for corner in [Vector2.ZERO, Vector2(mask.get_width(), 0), Vector2(0, mask.get_height()), Vector2(mask.get_size())]:
		max_radius = maxf(max_radius, animation_center.distance_to(corner))
	material.set_shader_parameter("center", animation_center)
	material.set_shader_parameter("max_radius", max_radius)
	material.set_shader_parameter("progress", 0.0)
	# Done: the overlay goes in the same frame the pixels change (they render before the canvas),
	# so the fill never blinks. The area's "before" (for undo) is read first, while it still shows.
	# Cut short (another change starts): merged at once, so the changes keep their order
	var finish := func(at_once := false):
		var area := rect.intersection(Rect2i(Vector2i.ZERO, pixels.size))
		var reading := _start_region_read(area) if !at_once and area.has_area() and !_undo_busy and !_resizing else null
		if reading:
			await RenderingServer.frame_post_draw
		if is_instance_valid(overlay):
			overlay.visible = false
			overlay.queue_free()
		await _apply_with_undo("Bucket Fill", [_fill_node(texture, placement, color, grow)], rect, reading)
	_pending_fills.append(finish)
	var tween := holder.create_tween()
	tween.tween_method(func(value: float): material.set_shader_parameter("progress", value), 0.0, 1.0,
			clampf(max_radius / 1500.0, 0.3, 0.8)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.finished.connect(func():
		if _pending_fills.has(finish):
			_pending_fills.erase(finish)
			finish.call())

func _fill_node(texture : Texture2D, placement : Transform2D, color : Color, grow : int) -> Sprite2D:
	var fill := _sprite_node(texture, Vector2.ZERO, FILL_SHADER)
	fill.transform = placement
	var material := fill.material as ShaderMaterial
	material.set_shader_parameter("fill_color", color)
	material.set_shader_parameter("grow", grow)
	return fill

func _finish_pending_fills():
	var fills := _pending_fills.duplicate()
	_pending_fills.clear()
	for finish in fills:
		finish.call(true)

# -----------------------------------------------------------------------
#                               Helper nodes
# -----------------------------------------------------------------------

## The layer's node in the canvas. Renders new dabs every frame and keeps the pixels the size
## of the canvas.
class _Holder extends Node2D:
	## Weak, so the layer can be freed (it frees the holder then)
	var layer_ref : WeakRef

	func _process(_delta):
		var layer : raster_layer = layer_ref.get_ref() if layer_ref else null
		if layer == null:
			return
		layer._follow_template()
		# Sharp pixels when only moved by whole pixels, smooth when rotated or scaled
		var exact := transform.x == Vector2.RIGHT and transform.y == Vector2.DOWN and transform.origin == transform.origin.round()
		layer.display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if exact else CanvasItem.TEXTURE_FILTER_LINEAR
		layer._flush_dabs()
		var canvas_size := layer.get_canvas_size()
		if layer.pixel_rect.has_area(): # Grown pixels: they grow with the canvas, never shrink
			var wanted := layer.pixel_rect.merge(Rect2i(Vector2i.ZERO, canvas_size))
			if wanted != layer.pixel_rect and !layer._growing:
				layer._resize_to(wanted)
		# Not while pixels are still to be drawn: reading them back now would lose those (e.g.
		# redoing a stroke and a canvas size change at once)
		elif layer.pixels.size != canvas_size and !layer._stroke_active and layer._pending_draws == 0 and !layer._growing:
			layer._resize_pixels(canvas_size)

## Draws a batch of dabs in one go.
class _DabBatch extends Node2D:
	var dabs : Array
	var texture : Texture2D

	const UVS := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]

	func _draw():
		for dab in dabs:
			if dab[2] == 0.0:
				draw_texture_rect(texture, dab[0], false, dab[1])
				continue
			# Turned: the corners placed by hand (the shaders read the dab's place from its vertices)
			var rect : Rect2 = dab[0]
			var center := rect.get_center()
			var half := rect.size * 0.5
			var corners := PackedVector2Array()
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				corners.append(center + (corner * half).rotated(dab[2]))
			draw_primitive(corners, PackedColorArray([dab[1], dab[1], dab[1], dab[1]]), PackedVector2Array(UVS), texture)

## restore_all_pixels once the frame's other changes are done (e.g. after the canvas size is back).
func restore_all_pixels_later(image : Image):
	restore_all_pixels.call_deferred(image)

## Puts back every pixel saved before a canvas size change, once that change is undone (a
## smaller canvas cut some off).
func restore_all_pixels(image : Image):
	if image == null or image.is_empty():
		return
	if !pixel_rect.has_area() and pixels.size != get_canvas_size():
		_resize_pixels(get_canvas_size())
	write_region(image, _origin()) # The whole pixels, as they were

## Keeps the pixels when the canvas is resized (a resized viewport loses its content).
func _resize_pixels(canvas_size : Vector2i):
	var image := get_image()
	pixels.size = canvas_size
	pixels.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	if image and !image.is_empty():
		_draw_once([_copy_node(image, Vector2i.ZERO)])

# -----------------------------------------------------------------------
#                       Converting other layers to pixels
# -----------------------------------------------------------------------

## Replaces a layer (e.g. a vector brush layer) with a raster layer holding what it shows, in the
## same place, with the same name, opacity and children. One undo step. Returns the new layer.
static func convert_from(source : base_layer) -> raster_layer:
	var project := source.parent_project
	var container := project.layers_container
	# Render the source alone: hide everything else (and its children), at full opacity
	var hidden_before := {}
	for layer in project._all_layers(container.layers):
		hidden_before[layer] = layer.hidden
		if layer != source and !container.is_ancestor_of(layer, source):
			layer.hidden = true
	source.hidden = false
	var opacity_before : float = source.opacity
	source.opacity = 1.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image : Image = mt_globals.main_window.app_render.get_texture().get_image()
	for layer in hidden_before:
		layer.hidden = hidden_before[layer]
	source.opacity = opacity_before

	var converted := raster_layer.new()
	converted.name = source.name
	converted.parent_project = project
	converted.opacity = opacity_before
	converted.hidden = hidden_before[source]
	converted._loaded = true
	converted.refresh()
	await converted._draw_once([converted._copy_node(image, Vector2i.ZERO)])

	var parent := source.parent
	var index : int = container.find_parent_array(source).find(source)
	var children : Array = source.children.duplicate()
	var history : ProjectHistory = project.history
	history.create_action("Convert to Raster Layer")
	history.add_do_method(container._place_layer.bind(converted, parent, index))
	for i in children.size():
		history.add_do_method(container._place_layer.bind(children[i], converted, i))
	history.add_do_method(container.remove_layer.bind(source))
	history.add_undo_method(container._place_layer.bind(source, parent, index))
	for i in children.size():
		history.add_undo_method(container._place_layer.bind(children[i], source, i))
	history.add_undo_method(container.remove_layer.bind(converted))
	history.add_do_reference(converted)
	history.add_undo_reference(source)
	history.commit_action()
	container.selected_layers.erase(converted)
	container.selected_layers.insert(0, converted)
	container._on_layers_changed()
	return converted

## Nodes aren't freed with the resource: free the pixels and display when the layer goes away
## (deleted and out of the undo history, or its project closed).
func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		for node in [pixels, display, holder] + _spare_copies:
			if is_instance_valid(node):
				node.queue_free()

# -----------------------------------------------------------------------
#                    Pixel selection: paint only inside it
# -----------------------------------------------------------------------

## Gives a shader using raster_selection.gdshaderinc the project's selection, seen from this
## layer's pixels (the layer may be moved, rotated or scaled). stroke_mask: a stroke's own mask
## instead (the Shading brush; it already holds the selection).
func _apply_selection(material : ShaderMaterial, stroke_mask : Texture2D = null):
	var selection : PixelSelection = parent_project.selection if parent_project else null
	var active : bool = stroke_mask != null or (selection != null and selection.has_selection())
	material.set_shader_parameter("use_selection", active)
	if !active:
		return
	var to_canvas := _canvas_to_local().affine_inverse()
	material.set_shader_parameter("selection", stroke_mask if stroke_mask else selection.texture)
	material.set_shader_parameter("selection_red", stroke_mask != null)
	material.set_shader_parameter("canvas_size", Vector2(get_canvas_size()))
	material.set_shader_parameter("layer_size", Vector2(pixels.size))
	material.set_shader_parameter("to_canvas_x", to_canvas.x)
	material.set_shader_parameter("to_canvas_y", to_canvas.y)
	material.set_shader_parameter("to_canvas_origin", to_canvas.origin)

static var _CLEAR_SELECTED_SHADER := PixelSelection._shader("blend_mul", "vec4(1.0 - texture(TEXTURE, UV).a)")
static var _FILL_SELECTED_SHADER : Shader = (func():
	var shader := Shader.new()
	shader.code = "shader_type canvas_item;\nuniform vec4 fill_color : source_color;\nvoid fragment() { COLOR = vec4(fill_color.rgb, fill_color.a * texture(TEXTURE, UV).a); }\n"
	return shader).call()

## Erases the selected pixels (undoable). Returns false without a selection.
func clear_selected() -> bool:
	return await _apply_to_selection("Clear Selection", _CLEAR_SELECTED_SHADER, Color.WHITE)

## Fills the selection with a color (undoable). Returns false without a selection.
func fill_selected(color : Color) -> bool:
	return await _apply_to_selection("Fill Selection", _FILL_SELECTED_SHADER, color)

func _apply_to_selection(action_name : String, shader : Shader, color : Color) -> bool:
	var selection : PixelSelection = parent_project.selection if parent_project else null
	if selection == null or !selection.has_selection():
		return false
	_finish_pending_fills()
	var node := _sprite_node(selection.texture, Vector2.ZERO, shader)
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	node.transform = _canvas_to_local() # The selection is in canvas pixels
	(node.material as ShaderMaterial).set_shader_parameter("fill_color", color)
	var bounds := node.transform * Rect2(selection.get_bounds())
	await _apply_with_undo(action_name, [node], Rect2i(bounds.position.floor(), bounds.size.ceil() + Vector2.ONE))
	return true

## Where the pixel and stroke viewports live: inside the canvas render viewport (next to the
## canvas, which strips its own children on rerender). Godot renders child viewports before their
## parent, so the canvas always shows this frame's pixels and stroke: no one-frame flicker of an
## old stroke, or of a stroke shown twice when it merges.
static func _viewports_parent() -> Node:
	return mt_globals.main_window.app_render

# -----------------------------------------------------------------------
#   A template (see base_layer's Templates): Layer Input -> Paint -> Layer Output
# -----------------------------------------------------------------------
# The Paint node is the layer's pixels. While it's wired as the template made it, the display
# draws them (with the stroke being painted, normal maps and lights), also through effects; else
# the display only marks the area and the graph draws the pixels (without the live stroke).

func template_type() -> String:
	return "paint"

## Under: the children and received shadows land on the pixels, as before.
func template_node_values() -> Dictionary:
	return {draw = 1}

func _template_mode_changed(drawing : bool) -> void:
	(display.material as ShaderMaterial).set_shader_parameter("area_only", !drawing)

## The pixels cast the fake shadow (see base_layer.update_shadow).
func get_shadow_source() -> Array:
	return [pixels.get_texture(), display, holder]

func _load_pixels(image : Image):
	await _draw_once([_copy_node(image, Vector2i.ZERO)])
	if cast_shadow or receive_shadows:
		shadow_content_changed() # Its shape is known now

# -----------------------------------------------------------------------
#    Normal map: another layer's pixels shade this one (see base_layer)
# -----------------------------------------------------------------------

func supports_normal_map() -> bool:
	return true

func uv_to_canvas() -> Transform2D:
	return _canvas_to_local().affine_inverse() * Transform2D(0.0, Vector2(pixels.size), 0.0, Vector2.ZERO)

func get_normal_source_texture() -> Texture2D:
	return pixels.get_texture()

func normal_source_premultiplied() -> bool:
	return true

func _apply_normal_map():
	if !is_instance_valid(display): # (A queued update can come after the app freed its nodes, on quit)
		return
	_set_normal_uniforms(display.material, _normal_map_source())

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	_normal_inspector_properties(view)
	return view

func get_property_descriptions() -> Dictionary:
	return {"normal_map": NORMAL_MAP_DESCRIPTION, "normal_map_kind": NORMAL_MAP_KIND_DESCRIPTION, "height_strength": HEIGHT_STRENGTH_DESCRIPTION}

## The pixels themselves (a live texture: the layers list follows painting). None without its
## Paint node: the pixels don't show then (a plain layer).
func get_thumbnail() -> Texture2D:
	return pixels.get_texture() if pixels and has_template_node() else null
