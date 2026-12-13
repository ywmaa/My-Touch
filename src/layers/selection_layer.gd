extends base_layer
class_name selection_layer

## A saved selection: a boundary (which pixels are in it, how much) that stays with the project,
## non-destructive. What it shows depends on its mode:
## - Copy: a picture of what was behind it, copied once (Copy canvas behind). It can't be painted
##   on (Convert to Paint Layer for that); Clear drops the picture.
## - Boundary only: nothing, only the boundary, for other things to use (the Node Editor's
##   Selection Mask node: e.g. a post-process layer's effects only inside it).
## - Cut a hole: the layers below it turn transparent inside the boundary.
## The boundary and the picture move with the layer (position, rotation, scale). Load as selection
## makes the boundary the canvas's pixel selection again.
## Made from the pixel selection (Selection tool: Convert to Selection Layer, selection.to_layer),
## or from Add Layer (the current selection, else the whole canvas).
## A template (see base_layer's Templates): Layer Input -> Saved Selection -> Layer Output, the
## Saved Selection node showing the picture (and cutting the hole). Without that node the layer is
## plain: it shows nothing, its boundary still works.

## Only append: saved projects store the index.
enum E_MODE { COPY, BOUNDARY, HOLE }

const HOLE_SHADER : Shader = preload("res://src/layers/shaders/selection_hole.gdshader")
const COPY_SHADER : Shader = preload("res://src/layers/shaders/selection_copy.gdshader")

## What the layer shows (see the top).
@export var mode : E_MODE = E_MODE.BOUNDARY:
	set(v):
		mode = v
		_update_nodes()
		emit_changed()
## Where the boundary is in the layer's own space (canvas pixels when the layer isn't moved).
@export var mask_rect : Rect2i
## The boundary (L8, white = in) and the copied picture (premultiplied RGBA), saved as PNGs in the
## project data folder.
@export var mask_path : String
@export var content_path : String

## The boundary, as big as mask_rect: L8, 255 = fully in. Setting it (undo too) shows it.
var mask_image : Image:
	set(v):
		mask_image = v
		_mask_dirty = true
		_update_textures()
		emit_changed()
## The copied picture (premultiplied, as big as mask_rect), or null when cleared.
var content_image : Image:
	set(v):
		content_image = v
		_content_dirty = true
		_update_textures()
		emit_changed()

var holder := base_layer.LayerNode.new()
## Holds the picture's sprites (placed in the layer's node by its Saved Selection node).
var picture := Node2D.new()
var content_sprite := Sprite2D.new()
var hole_sprite := Sprite2D.new()
var mask_texture : ImageTexture
var content_texture : ImageTexture
var _loaded := false
var _mask_dirty := false
var _content_dirty := false

## Inspector buttons.
var copy_canvas_function : Callable = func(): await copy_canvas_behind()
var clear_function : Callable = func(): clear_content()
var load_selection_function : Callable = func(): load_as_selection()
var convert_to_paint_function : Callable = func(): await convert_to_paint_layer()

func _init():
	type = LAYER_TYPE.MASK
	affect_children_opacity = true # The opacity reaches the picture and the hole
	holder.layer_ref = weakref(self)
	picture.name = "Selection"
	for sprite in [content_sprite, hole_sprite]:
		sprite.centered = false
		picture.add_child(sprite)
	_premultiplied.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	content_sprite.material = _premultiplied
	var hole := ShaderMaterial.new()
	hole.shader = HOLE_SHADER
	hole_sprite.material = hole

## A new selection layer with this boundary (L8, see mask_image) at [param rect] of the canvas.
func init(_name : String, project : Project, parent_layer : base_layer = null, mask : Image = null, rect := Rect2i()):
	_setup(_name, project, mask, rect)
	parent_project.layers_container.add_layer(self, parent_layer)

## Everything init does but adding it to the project.
func _setup(_name : String, project : Project, mask : Image, rect : Rect2i) -> void:
	name = _name
	parent_project = project
	if mask == null or rect.size.x <= 0 or rect.size.y <= 0: # The whole canvas
		rect = Rect2i(Vector2i.ZERO, Vector2i(project.canvas_size))
		mask = Image.create(rect.size.x, rect.size.y, false, Image.FORMAT_L8)
		mask.fill(Color.WHITE)
	mask_rect = rect
	_loaded = true
	mask_image = mask
	refresh()

## The pixel selection's boundary cropped to where it has pixels: [L8 image, its canvas rect],
## or [] without a selection.
static func mask_from_selection(selection : PixelSelection) -> Array:
	if selection == null or !selection.has_selection():
		return []
	var bounds := selection.get_bounds()
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return []
	var mask := selection.image.get_region(bounds)
	mask.convert(Image.FORMAT_L8) # Its rgb is premultiplied white: the brightness is the selection
	return [mask, bounds]

func get_canvas_node() -> Node:
	ensure_template() # (A project from before)
	return holder

func template_type() -> String:
	return "selection"

## Under: shadows it receives land on the picture.
func template_node_values() -> Dictionary:
	return {draw = 1}

## The picture is premultiplied, as the canvas is.
var _premultiplied := CanvasItemMaterial.new()
## Whether the layer draws its Saved Selection node itself (see SelectionDrawing).
var _picture_own := true

## Called by the Saved Selection node's part every frame: drawn by the layer ([param own]), or only
## marking its area (and no hole).
func show_picture(own : bool) -> void:
	if own != _picture_own:
		_picture_own = own
		_update_nodes()

## Nodes aren't freed with the resource: free the layer's nodes when it goes away.
func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		for node in [holder, picture]:
			if is_instance_valid(node):
				node.queue_free()

func refresh():
	ensure_template()
	if !_loaded and parent_project:
		_loaded = true
		var folder := parent_project.project_folder_abs_path
		var mask : Image = Image.load_from_file(folder + "/" + mask_path) if mask_path != "" else null
		if mask:
			mask.convert(Image.FORMAT_L8)
		mask_image = mask if mask else _full_mask()
		_mask_dirty = mask == null
		if content_path != "":
			content_image = Image.load_from_file(folder + "/" + content_path)
		_content_dirty = false
	_update_nodes()
	_follow_template()

func _full_mask() -> Image:
	var size := Vector2i(maxi(mask_rect.size.x, 1), maxi(mask_rect.size.y, 1))
	var mask := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	mask.fill(Color.WHITE)
	return mask

func _update_textures() -> void:
	if mask_image and !mask_image.is_empty():
		if mask_texture and Vector2i(mask_texture.get_size()) == mask_image.get_size():
			mask_texture.update(mask_image)
		else:
			mask_texture = ImageTexture.create_from_image(mask_image)
	else:
		mask_texture = null
	if content_image and !content_image.is_empty():
		if content_texture and Vector2i(content_texture.get_size()) == content_image.get_size() \
				and content_texture.get_format() == content_image.get_format():
			content_texture.update(content_image)
		else:
			content_texture = ImageTexture.create_from_image(content_image)
	else:
		content_texture = null
	_update_nodes()

func _update_nodes() -> void:
	content_sprite.texture = content_texture
	content_sprite.position = Vector2(mask_rect.position)
	content_sprite.visible = mode == E_MODE.COPY and content_texture != null
	content_sprite.material = _premultiplied if _picture_own else LayerDrawing.area_material()
	hole_sprite.texture = mask_texture
	hole_sprite.position = Vector2(mask_rect.position)
	hole_sprite.visible = mode == E_MODE.HOLE and mask_texture != null and _picture_own

func get_local_bounds() -> Rect2:
	return Rect2(mask_rect)

func get_rect() -> Rect2:
	return holder.transform * get_local_bounds()

func get_size():
	return Vector2(mask_rect.size)

func accepts_children() -> bool:
	return false

func get_thumbnail() -> Texture2D:
	if mode == E_MODE.COPY and content_texture:
		return content_texture
	return mask_texture

## Its picture casts the fake shadow, in Copy mode (while it has its Saved Selection node).
func get_shadow_source() -> Array:
	return drawings_picture()

## From canvas pixels to the mask's UV (0 to 1): for shaders sampling the boundary (Selection Mask node).
func canvas_to_mask_uv() -> Transform2D:
	var size := Vector2(maxi(mask_rect.size.x, 1), maxi(mask_rect.size.y, 1))
	var mask_to_canvas := holder.transform * Transform2D(0.0, size, 0.0, Vector2(mask_rect.position))
	return mask_to_canvas.affine_inverse()

# -----------------------------------------------------------------------
#                                 Actions
# -----------------------------------------------------------------------

## Copies what the canvas shows behind it (the visible layers below it) inside the boundary, and
## shows it (Copy mode). One undo step.
func copy_canvas_behind() -> void:
	if parent_project == null:
		return
	var canvas := await read_canvas(parent_project, self)
	if canvas == null:
		return
	var picture := await _masked_picture(canvas)
	if picture == null:
		return
	var history : ProjectHistory = parent_project.history
	history.create_action("Copy Canvas into Selection Layer")
	history.add_do_property(self, "content_image", picture)
	history.add_undo_property(self, "content_image", content_image)
	history.add_do_property(self, "mode", E_MODE.COPY)
	history.add_undo_property(self, "mode", mode)
	history.commit_action()

## Drops the copied picture (the boundary stays). One undo step.
func clear_content() -> void:
	if parent_project == null or content_image == null:
		return
	var history : ProjectHistory = parent_project.history
	history.create_action("Clear Selection Layer")
	history.add_do_property(self, "content_image", null)
	history.add_undo_property(self, "content_image", content_image)
	history.commit_action()

## The boundary becomes the canvas's pixel selection (where the layer is now).
func load_as_selection() -> void:
	if parent_project == null or mask_texture == null:
		return
	var selection : PixelSelection = parent_project.selection
	var sprite := Sprite2D.new()
	sprite.texture = mask_texture
	sprite.centered = false
	sprite.transform = holder.transform * Transform2D(0.0, Vector2(mask_rect.position))
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if holder.rotation == 0.0 and holder.scale == Vector2.ONE else CanvasItem.TEXTURE_FILTER_LINEAR
	var material := ShaderMaterial.new()
	material.shader = PixelSelection.MASK_SHADER
	sprite.material = material
	await selection.select_mask_nodes([sprite], PixelSelection.MODE.REPLACE, "Load Selection Layer")

## A paint layer with the copied picture (or, without one, what the canvas shows behind it inside
## the boundary), put in this layer's place. One undo step.
func convert_to_paint_layer() -> object_layer:
	if parent_project == null:
		return null
	var picture := content_image
	if picture == null:
		var canvas := await read_canvas(parent_project, self)
		picture = await _masked_picture(canvas) if canvas else null
	if picture == null:
		return null
	var container := parent_project.layers_container
	var converted := object_layer.new(LAYER_TYPE.RASTER)
	converted.name = name
	converted.parent_project = parent_project
	converted.opacity = opacity
	converted.hidden = hidden
	converted.ensure_template()
	converted.refresh()
	converted.position = position
	converted.rotation = rotation
	converted.scale = scale
	var converted_pixels := converted.get_layer_pixels()
	await converted_pixels.start_with(picture, mask_rect.position - converted_pixels._origin())
	var parent_layer := parent
	var index : int = container.find_parent_array(self).find(self)
	var history : ProjectHistory = parent_project.history
	history.create_action("Convert to Paint Layer")
	history.add_do_method(container._place_layer.bind(converted, parent_layer, index))
	history.add_do_method(container.remove_layer.bind(self))
	history.add_undo_method(container._place_layer.bind(self, parent_layer, index))
	history.add_undo_method(container.remove_layer.bind(converted))
	history.add_do_reference(converted)
	history.add_undo_reference(self)
	history.commit_action()
	container.selected_layers.erase(converted)
	container.selected_layers.insert(0, converted)
	return converted

## The canvas as it shows (premultiplied, canvas-sized), without [param from] and the layers above
## it (null: everything visible). They're hidden for the frame it's read in.
static func read_canvas(project : Project, from : base_layer = null) -> Image:
	if mt_globals.main_window == null:
		return null
	var hidden_now : Array = []
	if from:
		var all : Array = project._all_layers(project.layers_container.layers) # Drawing order
		var start := all.find(from)
		for i in range(maxi(start, 0), all.size()):
			var layer : base_layer = all[i]
			if !layer.hidden and !project.layers_container.is_ancestor_of(layer, from):
				hidden_now.append(layer)
				layer.hidden = true
	if !hidden_now.is_empty():
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
	var image : Image = mt_globals.main_window.app_render.get_texture().get_image()
	for layer in hidden_now:
		layer.hidden = false
	return image

## The canvas picture inside the boundary, in the layer's own space (as big as mask_rect).
func _masked_picture(canvas : Image) -> Image:
	if canvas == null or mask_texture == null:
		return null
	var viewport := SubViewport.new()
	viewport.size = mask_rect.size
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var sprite := Sprite2D.new()
	sprite.texture = ImageTexture.create_from_image(canvas)
	sprite.centered = false
	# Canvas pixels into the layer's own space, then the mask's corner at the viewport's corner
	sprite.transform = Transform2D(0.0, -Vector2(mask_rect.position)) * holder.transform.affine_inverse()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if holder.rotation == 0.0 and holder.scale == Vector2.ONE else CanvasItem.TEXTURE_FILTER_LINEAR
	var material := ShaderMaterial.new()
	material.shader = COPY_SHADER
	material.set_shader_parameter("mask", mask_texture)
	sprite.material = material
	viewport.add_child(sprite)
	LayerPixels._viewports_parent().add_child(viewport)
	await RenderingServer.frame_post_draw
	var picture := viewport.get_texture().get_image()
	viewport.queue_free()
	return picture

# -----------------------------------------------------------------------
#                            Saving and copies
# -----------------------------------------------------------------------

## Writes the boundary and the picture next to the project file, before the project is saved.
func save_data(background := false):
	if parent_project == null:
		return
	var folder := parent_project.project_folder_abs_path
	if !MTStorage.dir_exists(folder):
		MTStorage.make_dir(folder)
	if mask_image and (_mask_dirty or mask_path == ""):
		if mask_path == "":
			mask_path = "%s_mask_%d.png" % [name.validate_filename(), Time.get_ticks_usec()]
		_mask_dirty = !_save_png(mask_image, folder + "/" + mask_path, background)
	if content_image == null:
		content_path = ""
	elif _content_dirty or content_path == "":
		# A new name each time it changes: an undo step may still need the old picture's file
		content_path = "%s_copy_%d.png" % [name.validate_filename(), Time.get_ticks_usec()]
		_content_dirty = !_save_png(content_image, folder + "/" + content_path, background)

func _save_png(image : Image, path : String, background : bool) -> bool:
	if background:
		BackgroundSaver.save_png(image, path, func(error : int):
			if parent_project:
				parent_project.need_save = true
			push_error("Could not save the selection layer \"%s\" to %s (error %d)" % [name, path, error]))
		return true
	BackgroundSaver.wait_for(path)
	var error := image.save_png(path)
	if error != OK:
		push_error("Could not save the selection layer \"%s\" to %s (error %d)" % [name, path, error])
	return error == OK

## The files it keeps in the project data folder (for packing projects whose folder can't be listed).
func get_data_file_names() -> PackedStringArray:
	var files := PackedStringArray()
	for path in [mask_path, content_path]:
		if path != "":
			files.append(path)
	return files

func get_copy(_name : String = "copy"):
	var layer := selection_layer.new()
	layer.init(_name, parent_project, parent, mask_image.duplicate() if mask_image else null, mask_rect)
	layer.content_image = content_image.duplicate() if content_image else null
	layer.mode = mode
	for k in ["position", "rotation", "scale", "opacity"]:
		layer.set(k, get(k))
	return layer

# -----------------------------------------------------------------------
#                                Inspector
# -----------------------------------------------------------------------

func get_inspector_properties() -> Array:
	var view : Array = super.get_inspector_properties()
	view[0].insert(0, "Selection")
	view[1]["mode,Copy of the canvas,Boundary only,Cut a hole"] = "Selection"
	view[1]["copy_canvas_function"] = "Selection"
	if content_image:
		view[1]["clear_function"] = "Selection"
	view[1]["load_selection_function"] = "Selection"
	view[1]["convert_to_paint_function"] = "Selection"
	return view

func get_property_descriptions() -> Dictionary:
	var descriptions := {
		"mode": "Copy: shows the picture copied from behind it (Copy canvas behind); Boundary only: shows nothing, the boundary is for other things (the Node Editor's Selection Mask node); Cut a hole: the layers below turn transparent inside the boundary",
		"mask_rect": "where the boundary is in the layer's own space",
	}
	descriptions.merge(_effect_descriptions())
	return descriptions

# -----------------------------------------------------------------------
#             From the pixel selection (Selection tool, commands)
# -----------------------------------------------------------------------

## Where Convert to Paint Layer takes the pixels from. Only append (tool settings save the index).
enum E_PAINT_SOURCE { MERGED, ACTIVE_COPY, ACTIVE_CUT, FILL }

const UNDO_GROUP := preload("res://src/commands/command_registry.gd").UndoGroup

## A selection layer from the project's pixel selection, above the active layer, in [param p_mode]
## (Copy: with what the canvas shows inside it). One undo step. null without a selection.
static func from_selection(project : Project, p_mode : E_MODE, layer_name := "") -> selection_layer:
	var cropped := mask_from_selection(project.selection)
	if cropped.is_empty():
		return null
	var layer := selection_layer.new()
	layer._setup(layer_name if layer_name != "" else project.layers_container.get_unused_layer_name(), project, cropped[0], cropped[1])
	if p_mode == E_MODE.COPY:
		var canvas := await read_canvas(project)
		layer.content_image = await layer._masked_picture(canvas)
	layer.mode = p_mode
	_add_above_active(project, layer, "Convert to Selection Layer")
	return layer

## A paint layer from the project's pixel selection, above the active layer: what the canvas shows
## inside it, the active layer's pixels inside it (cut: erased from that layer too, which must be a
## paint layer), or the selection filled with [param color]. One undo step. null without a
## selection (or nothing to cut from).
static func paint_layer_from_selection(project : Project, source : E_PAINT_SOURCE, color := Color.WHITE, layer_name := "") -> object_layer:
	var selection : PixelSelection = project.selection
	var cropped := mask_from_selection(selection)
	if cropped.is_empty():
		return null
	var active : base_layer = project.layers_container.get_active_layer()
	if source in [E_PAINT_SOURCE.ACTIVE_COPY, E_PAINT_SOURCE.ACTIVE_CUT] and active == null:
		return null
	if source == E_PAINT_SOURCE.ACTIVE_CUT and !active.has_pixels():
		return null
	var painted := object_layer.new(LAYER_TYPE.RASTER)
	painted.name = layer_name if layer_name != "" else project.layers_container.get_unused_layer_name()
	painted.parent_project = project
	painted.ensure_template()
	painted.refresh()
	var pixels := painted.get_layer_pixels()
	pixels._loaded = true
	var nodes : Array = []
	if source == E_PAINT_SOURCE.FILL:
		var fill := pixels._sprite_node(selection.texture, Vector2.ZERO, LayerPixels._FILL_SELECTED_SHADER)
		fill.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		fill.transform = pixels._canvas_to_local()
		(fill.material as ShaderMaterial).set_shader_parameter("fill_color", color)
		nodes.append(fill)
	else:
		var canvas : Image
		if source == E_PAINT_SOURCE.MERGED:
			canvas = await read_canvas(project)
		else:
			canvas = await read_layer_alone(project, active)
		var cut := selection_layer.new() # Only to cut the picture out with the boundary
		cut._setup("", project, cropped[0], cropped[1])
		var picture := await cut._masked_picture(canvas)
		cut.holder.free()
		if picture == null:
			return null
		nodes.append(pixels._copy_node(picture, cropped[1].position - pixels._origin()))
	await pixels._draw_once(nodes)
	if source != E_PAINT_SOURCE.ACTIVE_CUT:
		_add_above_active(project, painted, "Convert to Paint Layer")
		return painted
	var group = UNDO_GROUP.new() # The new layer and the erasing: one step
	group.watch_current()
	_add_above_active(project, painted, "Convert to Paint Layer")
	await active.clear_selected()
	group.finish("Cut to Paint Layer")
	_make_active(project, painted)
	return painted

## The canvas with only [param layer] drawn (at full opacity), as convert_to_paint reads it.
static func read_layer_alone(project : Project, layer : base_layer) -> Image:
	var container := project.layers_container
	var hidden_before := {}
	for other in project._all_layers(container.layers):
		hidden_before[other] = other.hidden
		if other != layer and !container.is_ancestor_of(other, layer):
			other.hidden = true
	layer.hidden = false
	var opacity_before : float = layer.opacity
	layer.opacity = 1.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image : Image = mt_globals.main_window.app_render.get_texture().get_image()
	for other in hidden_before:
		other.hidden = hidden_before[other]
	layer.opacity = opacity_before
	return image

## Puts a new layer just above the active one (else on top), as one undo step, and makes it active.
static func _add_above_active(project : Project, layer : base_layer, action_name : String) -> void:
	var container := project.layers_container
	var active : base_layer = container.get_active_layer()
	var parent_layer : base_layer = active.parent if active else null
	var siblings = container.find_parent_array(active) if active else null
	var index : int = siblings.find(active) + 1 if siblings != null else container.layers.size()
	container._place_layer(layer, parent_layer, index)
	container.record_added_layer(layer, action_name)
	_make_active(project, layer)

static func _make_active(project : Project, layer : base_layer) -> void:
	var container := project.layers_container
	container.selected_layers.clear()
	container.selected_layers.append(layer)
	container.layers_changed.emit()
