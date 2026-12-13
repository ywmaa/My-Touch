extends RefCounted
class_name ImageTransforms

## Flipping and turning the canvas or one layer, changing the canvas size from any side or
## cropping it to the selection, and scaling the whole image. Each is one undo step.
##
## Layers aren't redrawn: they're placed differently (their position, rotation and scale), so
## flips and quarter turns lose nothing and every kind of layer follows. The exceptions:
## - vector brush layers don't move (their strokes are in canvas pixels): their strokes are turned
##   (fills and selection clips with their masks).
## - layers drawing only a gradient fill the canvas from their own space: their gradient's ends
##   are turned instead, so they still cover the canvas when its size changes.
## - post-process layers cover the canvas whatever happens.
## Guides and the pixel selection follow the canvas.
## Scaling is the exception: paint pixels are resampled to the new size (see scale_image), not
## placed bigger, so painting on them stays pixel to pixel.

enum ANCHOR {TOP_LEFT, TOP, TOP_RIGHT, LEFT, CENTER, RIGHT, BOTTOM_LEFT, BOTTOM, BOTTOM_RIGHT}
const ANCHOR_NAMES := ["top_left", "top", "top_right", "left", "center", "right", "bottom_left", "bottom", "bottom_right"]

## The resampling choices of Scale Image (names, and their Image.Interpolation).
const INTERPOLATION_NAMES := ["nearest", "bilinear", "cubic", "lanczos"]
const INTERPOLATIONS := [Image.INTERPOLATE_NEAREST, Image.INTERPOLATE_BILINEAR, Image.INTERPOLATE_CUBIC, Image.INTERPOLATE_LANCZOS]

## Which way a flip mirrors, so a layer's scale shows it on the axis it was flipped along.
enum FLIP {NONE, X, Y}

# -----------------------------------------------------------------------
#                            The transforms
# -----------------------------------------------------------------------

## Mirrors the canvas area onto itself, left to right (or top to bottom).
static func flip_transform(vertical : bool, size : Vector2) -> Transform2D:
	if vertical:
		return Transform2D(Vector2(1, 0), Vector2(0, -1), Vector2(0, size.y))
	return Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2(size.x, 0))

## Turns the canvas area a quarter turn into the canvas of swapped size (top left stays a corner).
static func quarter_turn_transform(clockwise : bool, size : Vector2) -> Transform2D:
	if clockwise: # (x, y) -> (height - y, x)
		return Transform2D(Vector2(0, 1), Vector2(-1, 0), Vector2(size.y, 0))
	return Transform2D(Vector2(0, -1), Vector2(1, 0), Vector2(0, size.x)) # (x, y) -> (y, width - x)

## A turn by [param degrees] around the canvas's middle (the canvas keeps its size).
static func turn_around_middle(degrees : float, size : Vector2) -> Transform2D:
	var middle := size * 0.5
	return Transform2D(0.0, middle) * Transform2D(deg_to_rad(degrees), Vector2.ZERO) * Transform2D(0.0, -middle)

## Where the old canvas's top left lands when it is resized to [param new_size] from [param anchor]
## (TOP_LEFT: it stays; CENTER: the canvas grows or shrinks evenly on every side).
static func anchor_offset(old_size : Vector2, new_size : Vector2, anchor : int) -> Vector2:
	var column := anchor % 3
	@warning_ignore("integer_division")
	var row := anchor / 3
	return ((new_size - old_size) * Vector2(column, row) * 0.5).round()

# -----------------------------------------------------------------------
#                              Operations
# -----------------------------------------------------------------------

## Flips the whole canvas: every layer, the guides and the selection.
static func flip_canvas(project : Project, vertical : bool) -> void:
	var transform := flip_transform(vertical, project.canvas_size)
	project.history.create_action("Flip Canvas Vertically" if vertical else "Flip Canvas Horizontally")
	for layer in project.layers_container.layers:
		add_layer_change(project, layer, transform, FLIP.Y if vertical else FLIP.X)
	_add_guides_change(project, transform, project.canvas_size)
	_add_selection_change(project, transform, project.canvas_size)
	project.history.commit_action()
	project.need_save = true

## Turns the whole canvas by 90° (clockwise or not) or 180°: its width and height swap for 90°.
static func rotate_canvas(project : Project, degrees : int) -> void:
	var old_size := project.canvas_size
	var new_size := old_size
	var transform : Transform2D
	if degrees == 180:
		transform = turn_around_middle(180, old_size)
	else:
		transform = quarter_turn_transform(degrees == 90, old_size)
		new_size = Vector2(old_size.y, old_size.x)
	project.history.create_action("Rotate Canvas")
	if new_size != old_size:
		_add_canvas_size_change(project, new_size)
	for layer in project.layers_container.layers:
		add_layer_change(project, layer, transform)
	_add_guides_change(project, transform, new_size)
	_add_selection_change(project, transform, new_size)
	project.history.commit_action()
	project.need_save = true

## Changes the canvas size; [param offset] moves everything on it (e.g. growing from the middle:
## half the growth). Quick changes in a row (dragging a size field) merge into one undo step.
static func resize_canvas(project : Project, new_size : Vector2, offset := Vector2.ZERO, action_name := "Canvas Size",
		merge := UndoRedo.MERGE_ENDS) -> void:
	new_size = new_size.round().max(Vector2.ONE)
	offset = offset.round()
	if new_size == project.canvas_size and offset == Vector2.ZERO:
		return
	var transform := Transform2D(0.0, offset)
	project.history.create_action(action_name, merge)
	_add_canvas_size_change(project, new_size)
	if offset != Vector2.ZERO:
		for layer in project.layers_container.layers:
			add_layer_change(project, layer, transform)
		_add_guides_change(project, transform, new_size)
	if project.selection.has_selection() and (offset != Vector2.ZERO or new_size != project.canvas_size):
		_add_selection_change(project, transform, new_size)
	project.history.commit_action()
	project.need_save = true

## Crops the canvas to [param rect] (canvas pixels; it may reach past the canvas to grow it).
static func crop_canvas(project : Project, rect : Rect2i) -> void:
	resize_canvas(project, Vector2(rect.size), -Vector2(rect.position), "Crop Canvas", UndoRedo.MERGE_DISABLE)

## Flips one layer across the canvas (its children with it).
static func flip_layer(project : Project, layer : base_layer, vertical : bool) -> void:
	project.history.create_action("Flip Layer")
	add_layer_change(project, layer, flip_transform(vertical, project.canvas_size), FLIP.Y if vertical else FLIP.X)
	project.history.commit_action()
	project.need_save = true

## Turns one layer around the canvas's middle (its children with it).
static func rotate_layer(project : Project, layer : base_layer, degrees : float) -> void:
	project.history.create_action("Rotate Layer")
	add_layer_change(project, layer, turn_around_middle(degrees, project.canvas_size))
	project.history.commit_action()
	project.need_save = true

## Scales the whole image to [param new_size]: paint pixels are resampled with
## [param interpolation] (an Image.Interpolation), so they stay as sharp as the new size allows and
## painting on them stays pixel to pixel; vector strokes scale their points, widths and masks;
## other layers are placed bigger or smaller; guides and the selection follow. One undo step.
## Waits for paint layers to finish drawing first (it reads their pixels).
static func scale_image(project : Project, new_size : Vector2, interpolation := Image.INTERPOLATE_BILINEAR) -> void:
	new_size = new_size.round().max(Vector2.ONE)
	var old_size := project.canvas_size
	if new_size == old_size:
		return
	var factor := new_size / old_size
	var scaling := Transform2D(Vector2(factor.x, 0.0), Vector2(0.0, factor.y), Vector2.ZERO)
	var images := {} # Layer -> its pixels now
	for layer in project._all_layers(project.layers_container.layers):
		if layer.has_pixels():
			var image : Image = await layer.read_pixels_when_ready()
			if image:
				images[layer] = image
	project.history.create_action("Scale Image")
	project.history.add_do_property(project, "canvas_size", new_size)
	project.history.add_undo_property(project, "canvas_size", old_size)
	for layer in project.layers_container.layers:
		_add_layer_scale(project, layer, scaling, images, interpolation, Vector2i(new_size))
	_add_guides_change(project, scaling, new_size)
	_add_selection_change(project, scaling, new_size, interpolation)
	project.history.commit_action()
	project.need_save = true

# -----------------------------------------------------------------------
#                    Undo steps (into an open action)
# -----------------------------------------------------------------------

## Moves [param layer] by [param transform] (canvas pixels), into the open action. [param flip]:
## the axis a mirroring transform flips, so the scale shows it on that axis.
static func add_layer_change(project : Project, layer : base_layer, transform : Transform2D, flip := FLIP.NONE) -> void:
	if layer is post_process_layer:
		return # Covers the canvas whatever happens
	_add_change_in(project, layer, _to_parent_space(layer, transform), flip)

## add_layer_change with the transform already in the space the layer is placed in.
static func _add_change_in(project : Project, layer : base_layer, local : Transform2D, flip := FLIP.NONE) -> void:
	var history := project.history
	if layer.type == base_layer.LAYER_TYPE.BRUSH: # Its strokes are in canvas pixels: it doesn't move, they do
		var turned : Array[Stroke] = []
		for stroke in layer.strokes:
			turned.append(transformed_stroke(stroke, local))
		history.add_do_property(layer, "strokes", turned)
		history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
		# Its node doesn't turn, so its fake shadow is told to
		var frame := Transform2D(local.x, local.y, Vector2.ZERO) * layer.shadow_frame
		frame = Transform2D(frame.x.normalized(), frame.y.normalized(), Vector2.ZERO) # (Turns and flips, not sizes)
		if !frame.is_equal_approx(layer.shadow_frame):
			history.add_do_property(layer, "shadow_frame", frame)
			history.add_undo_property(layer, "shadow_frame", layer.shadow_frame)
		return
	if layer is light_3d_layer and layer.light_kind == light_3d_layer.E_KIND.DIRECTIONAL:
		# A setting, not its node's turn: where the light comes from turns with the picture
		var toward := local.basis_xform(Vector2.from_angle(deg_to_rad(layer.light_angle)))
		var angle := snappedf(fposmod(rad_to_deg(toward.angle()), 360.0), 0.0001)
		if !is_equal_approx(angle, layer.light_angle):
			history.add_do_property(layer, "light_angle", angle)
			history.add_undo_property(layer, "light_angle", layer.light_angle)
	var own := Transform2D(deg_to_rad(layer.rotation), layer.scale, 0.0, layer.position)
	if _only_gradient(layer):
		# Its gradient fills the canvas from its own space: the gradient's ends turn instead
		var inside := own.affine_inverse() * local * own
		for point in ["start_point", "end_point"]:
			var before : Vector2 = layer.node_setting("gradient", point)
			history.add_do_method(layer.set_node_setting.bind("gradient", point, inside * before))
			history.add_undo_method(layer.set_node_setting.bind("gradient", point, before))
		return
	var placed := local * own
	var sign_x := signf(layer.scale.x) if layer.scale.x != 0.0 else 1.0
	var sign_y := signf(layer.scale.y) if layer.scale.y != 0.0 else 1.0
	match flip:
		FLIP.X: sign_x = -sign_x
		FLIP.Y: sign_y = -sign_y
	if signf(placed.determinant()) != sign_x * sign_y: # A flip not along the layer's axes
		sign_y = -sign_y
	var new_scale := Vector2(sign_x * placed.x.length(), sign_y * placed.y.length())
	var new_rotation := rad_to_deg(atan2(placed.x.y * sign_x, placed.x.x * sign_x))
	new_rotation = snappedf(wrapf(new_rotation, -180.0, 180.0), 0.0001)
	if is_equal_approx(new_rotation, -180.0):
		new_rotation = 180.0
	history.add_do_property(layer, "position", placed.origin)
	history.add_undo_property(layer, "position", layer.position)
	if !is_equal_approx(new_rotation, layer.rotation):
		history.add_do_property(layer, "rotation", new_rotation)
		history.add_undo_property(layer, "rotation", layer.rotation)
	if !new_scale.is_equal_approx(layer.scale):
		history.add_do_property(layer, "scale", new_scale)
		history.add_undo_property(layer, "scale", layer.scale)

## Scales [param layer] by [param scaling] (a scale without a move, in the space the layer is placed
## in), into the open action. Layers with pixels, strokes or child layers keep their own scale:
## their place scales, their pixels are resampled, their strokes scale, and their children are
## scaled the same way inside them (exact for the same factor on both axes, close otherwise). Other
## layers are simply placed bigger or smaller.
static func _add_layer_scale(project : Project, layer : base_layer, scaling : Transform2D, images : Dictionary,
		interpolation : int, new_canvas : Vector2i) -> void:
	if layer is post_process_layer:
		return # Covers the canvas whatever happens
	var history := project.history
	if !images.has(layer) and layer.strokes.is_empty() and layer.children.is_empty():
		_add_change_in(project, layer, scaling)
		return
	# The scaling seen from inside the layer (its own turn and scale)
	var own := Transform2D(deg_to_rad(layer.rotation), layer.scale, 0.0, Vector2.ZERO)
	var inside := own.affine_inverse() * scaling * own
	inside.origin = Vector2.ZERO
	if layer.type == base_layer.LAYER_TYPE.BRUSH:
		inside = scaling # Its strokes are in canvas pixels, it doesn't move
	elif !layer.position.is_zero_approx():
		history.add_do_property(layer, "position", scaling * layer.position)
		history.add_undo_property(layer, "position", layer.position)
	if !layer.strokes.is_empty():
		var scaled : Array[Stroke] = []
		for stroke in layer.strokes:
			scaled.append(transformed_stroke(stroke, inside, interpolation))
		history.add_do_property(layer, "strokes", scaled)
		history.add_undo_property(layer, "strokes", layer.strokes.duplicate())
	if images.has(layer):
		var image : Image = images[layer]
		var factor := Vector2(inside.x.length(), inside.y.length())
		var area := layer.pixel_rect # Empty: following the canvas (and its new size)
		var new_area := Rect2i()
		if area.has_area():
			new_area = Rect2i(Vector2i((Vector2(area.position) * factor).round()), Vector2i((Vector2(area.size) * factor).round()).max(Vector2i.ONE))
		var new_size := new_area.size if area.has_area() else new_canvas
		var scaled := image.duplicate() as Image
		scaled.resize(new_size.x, new_size.y, interpolation)
		history.add_do_method(layer.replace_pixels.bind(scaled, new_area))
		history.add_undo_method(layer.replace_pixels.bind(image, area))
	for child in layer.children:
		_add_layer_scale(project, child, inside, images, interpolation, new_canvas)

## The canvas size, into the open action. Paint layers whose pixels follow the canvas keep them
## where they are first, so nothing is cut off or shifted when it shrinks or everything moves; undo
## lets them follow again. Pinned at every step (steps merged while dragging keep the last one's
## changes and the first one's undo).
static func _add_canvas_size_change(project : Project, new_size : Vector2) -> void:
	var history := project.history
	for layer in project._all_layers(project.layers_container.layers):
		if layer.layer_pixels == null and layer.pixels_file == "": # No pixels
			continue
		history.add_do_method(layer.pin_pixels)
		if !layer.pixel_rect.has_area(): # Following the canvas now
			history.add_undo_method(layer.follow_canvas_if.bind(layer.pinned_pixel_area()))
	history.add_do_property(project, "canvas_size", new_size)
	history.add_undo_property(project, "canvas_size", project.canvas_size)

static func _add_guides_change(project : Project, transform : Transform2D, new_size : Vector2) -> void:
	if project.guides.is_empty():
		return
	var turned : Array = []
	for guide in project.guides:
		var vertical : bool = guide.vertical
		var point := Vector2(guide.position, 0.0) if vertical else Vector2(0.0, guide.position)
		var along := transform.basis_xform(Vector2.DOWN if vertical else Vector2.RIGHT)
		var now_vertical := absf(along.y) > absf(along.x)
		var at := transform * point
		var position := at.x if now_vertical else at.y
		if position < 0.0 or position > (new_size.x if now_vertical else new_size.y):
			continue # Off the canvas now
		turned.append({"vertical": now_vertical, "position": position})
	project.history.add_do_property(project, "guides", turned)
	project.history.add_undo_property(project, "guides", project.guides.duplicate(true))

static func _add_selection_change(project : Project, transform : Transform2D, new_size : Vector2, interpolation := Image.INTERPOLATE_NEAREST) -> void:
	var selection := project.selection
	if !selection.has_selection():
		return
	var image := transformed_image(selection.image, transform, interpolation)
	var placed := (transform * Rect2(Vector2.ZERO, Vector2(selection.image.get_size()))).abs()
	var canvas := Image.create(int(new_size.x), int(new_size.y), false, selection.image.get_format())
	canvas.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i(placed.position.round()))
	var kept : Image = canvas if canvas.get_used_rect().has_area() else null # Cropped out: no selection
	project.history.add_do_method(project.set_selection_image.bind(kept))
	project.history.add_undo_method(project.set_selection_image.bind(selection.image))

# -----------------------------------------------------------------------
#                                Helpers
# -----------------------------------------------------------------------

## [param transform] (canvas pixels) seen from the space the layer's node is placed in (its
## parent layer's, or the canvas).
static func _to_parent_space(layer : base_layer, transform : Transform2D) -> Transform2D:
	var node := layer.main_object as Node
	var parent := node.get_parent() as CanvasItem if node else null
	if parent == null or !parent.is_inside_tree():
		return transform
	var parent_transform := parent.get_global_transform() # Layers' nodes sit in canvas space
	return parent_transform.affine_inverse() * transform * parent_transform

## The layer draws nothing but a gradient (gradient layers, or Layer Objects made so).
static func _only_gradient(layer : base_layer) -> bool:
	if EffectGraph.find_type(layer.effect_graph, "gradient") < 0:
		return false
	for type in EffectGraph.DRAWING_NODES:
		if type != "gradient" and EffectGraph.find_type(layer.effect_graph, type) >= 0:
			return false
	return true

## A copy of [param stroke] moved by [param transform]: lines and gradients through their points
## (widths scale with it), fills and selection clips with their masks turned. Exact for flips and
## quarter turns; other turns move the masks without turning them.
static func transformed_stroke(stroke : Stroke, transform : Transform2D, interpolation := Image.INTERPOLATE_NEAREST) -> Stroke:
	var copy : Stroke = stroke.duplicate()
	if stroke.type == Stroke.TYPE.FILL:
		if !stroke.points.is_empty():
			var mask := Image.new()
			if mask.load_png_from_buffer(stroke.fill_mask_png) == OK:
				var turned := transformed_image(mask, transform, interpolation)
				var placed := (transform * Rect2(stroke.points[0], Vector2(mask.get_size()))).abs()
				copy.points = PackedVector2Array([placed.position.round()])
				if stroke.has_fill_gradient(): # Its ends are in the stroke's space, like the lines' points
					copy.points.append_array(transform * stroke.points.slice(1, 3))
				copy.fill_size = turned.get_size()
				copy.fill_mask_png = turned.save_png_to_buffer()
	else:
		copy.points = transform * stroke.points
		copy.size = stroke.size * sqrt(absf(transform.determinant()))
	if stroke.is_clipped():
		var clip := Image.new()
		if clip.load_png_from_buffer(stroke.clip_mask_png) == OK:
			var placed := (transform * Rect2(stroke.clip_position, Vector2(clip.get_size()))).abs()
			copy.clip_position = placed.position.round()
			copy.clip_mask_png = transformed_image(clip, transform, interpolation).save_png_to_buffer()
	return copy

## [param image] mirrored, turned and scaled like [param transform] does (its axes only: flips,
## quarter turns and scaling along the canvas's axes; the move doesn't matter). A copy. Scaled with
## [param interpolation].
static func transformed_image(image : Image, transform : Transform2D, interpolation := Image.INTERPOLATE_NEAREST) -> Image:
	var result := image.duplicate() as Image
	var x_axis := transform.x.normalized()
	var y_axis := transform.y.normalized()
	if absf(x_axis.x) >= absf(x_axis.y): # No quarter turn: only mirroring
		if x_axis.x < 0.0:
			result.flip_x()
		if y_axis.y < 0.0:
			result.flip_y()
	else:
		# A clockwise quarter turn sends x to (0, 1) and y to (-1, 0); mirror what differs after it
		result.rotate_90(CLOCKWISE)
		if x_axis.y < 0.0:
			result.flip_y()
		if y_axis.x > 0.0:
			result.flip_x()
	# Scaled (only along the axes: other turns move masks without turning them)
	var along_axes := is_zero_approx(transform.x.x * transform.x.y) and is_zero_approx(transform.y.x * transform.y.y)
	if along_axes:
		var placed := (Transform2D(transform.x, transform.y, Vector2.ZERO) * Rect2(Vector2.ZERO, Vector2(image.get_size()))).abs()
		var wanted := Vector2i(placed.size.round()).max(Vector2i.ONE)
		if wanted != result.get_size():
			result.resize(wanted.x, wanted.y, interpolation)
	return result
