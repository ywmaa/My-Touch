extends Sprite2D
class_name ShapeSnapshot

## The shape of a layer drawn by nodes (vector strokes, text, a gradient) as a texture, for its
## shadows (fake and from lights), which work from a texture's alpha like paint and image layers.
## A copy of the layer's nodes is drawn into a viewport of its own whenever the layer's shape
## signature (get_shape_signature) or bounds change, checked a few times a second.
## This node is the texture's place: an invisible sprite in the layer's node at the shape's
## top left (base_layer.update_shadow reads its transform).

## Bigger shapes are drawn at this size at most (the texture's quality, not the shadow's size).
const MAX_SIZE := 4096
const CHECK_SECONDS := 0.25

var layer_ref : WeakRef
var viewport : SubViewport
var _signature = null
var _drawing := false
var _drawn := false
var _since_check := INF

func _init(layer : base_layer):
	layer_ref = weakref(layer)
	visible = false
	centered = false
	# Vector layers process their strokes on a thread, which children inherit: this changes the
	# scene tree, so it runs on the main thread
	process_thread_group = Node.PROCESS_THREAD_GROUP_MAIN_THREAD
	set_meta(base_layer.HELPER_META, true) # Never part of the copies
	viewport = SubViewport.new()
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _notification(what : int):
	if what == NOTIFICATION_PREDELETE and is_instance_valid(viewport):
		viewport.queue_free()

## [texture, this sprite, the layer's node] once drawn, [] before (see base_layer.get_shadow_source).
func source() -> Array:
	var layer : base_layer = layer_ref.get_ref()
	if layer == null or layer.main_object == null:
		return []
	if get_parent() != layer.main_object:
		if get_parent():
			get_parent().remove_child(self)
		layer.main_object.add_child(self)
	if !_drawn:
		return []
	return [viewport.get_texture(), self, layer.main_object]

func _process(delta : float):
	_since_check += delta
	if _since_check < CHECK_SECONDS or _drawing:
		return
	_since_check = 0.0
	var layer : base_layer = layer_ref.get_ref()
	if layer == null:
		return
	var signature = [layer.get_shape_signature(), layer.get_local_bounds()]
	if signature != _signature:
		_signature = signature
		_draw_shape(layer)

## Draws a copy of the layer's nodes (without the shadow's own nodes) at the bounds' top left.
func _draw_shape(layer : base_layer) -> void:
	var bounds := layer.get_local_bounds().grow(2.0)
	if bounds.size.x < 1.0 or bounds.size.y < 1.0 or mt_globals.main_window == null:
		_drawn = false
		layer.shadow_content_changed()
		return
	_drawing = true
	if viewport.get_parent() == null:
		mt_globals.main_window.app_render.add_child(viewport) # Renders before the canvas, as paint layers do
	var size := Vector2i(bounds.size.ceil()).clamp(Vector2i.ONE, Vector2i(MAX_SIZE, MAX_SIZE))
	var shrink := minf(1.0, minf(float(size.x) / bounds.size.x, float(size.y) / bounds.size.y))
	viewport.size = size
	position = bounds.position
	scale = Vector2.ONE / shrink # A shrunk texture still covers the shape
	var copy := layer.main_object.duplicate(0) as CanvasItem # No scripts or signals: only what it draws
	for node in copy.find_children("*", "", true, false):
		if is_instance_valid(node) and node.has_meta(base_layer.HELPER_META):
			node.free()
	copy.visible = true
	copy.modulate = Color.WHITE # The shape, whatever the layer's opacity
	if copy is Node2D:
		(copy as Node2D).transform = Transform2D(0.0, Vector2(shrink, shrink), 0.0, -bounds.position * shrink)
	elif copy is Control:
		var control := copy as Control
		control.rotation = 0.0
		control.scale = Vector2(shrink, shrink)
		control.position = -bounds.position * shrink
	viewport.add_child(copy)
	await get_tree().process_frame # Controls (text) lay themselves out first
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	copy.queue_free()
	_drawn = true
	_drawing = false
	layer = layer_ref.get_ref()
	if layer:
		layer.shadow_content_changed()
