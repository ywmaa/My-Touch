extends base_layer
class_name paint_layer

var canvas : CanvasGroup = CanvasGroup.new()
@export var strokes: Array[Stroke]:
	set(value):
		# Undo / redo set the whole list: strokes no longer in it leave the layer, the others are
		# put back in order (draw() makes the nodes of new ones)
		for stroke in strokes:
			if stroke.stroke_node and stroke.stroke_node.get_parent() == canvas and !value.has(stroke):
				canvas.remove_child(stroke.stroke_node)
		strokes = value
		var index := 0
		for stroke in strokes:
			if stroke.stroke_node:
				if stroke.stroke_node.get_parent() == null:
					canvas.add_child(stroke.stroke_node)
				if stroke.stroke_node.get_parent() == canvas:
					canvas.move_child(stroke.stroke_node, index)
					index += 1
		canvas.queue_redraw()
func set_position(_v):
	pass

func set_rotation(_v):
	pass

func set_size(_v):
	pass
func get_size():
	return Vector2.ZERO
func set_scale(_v):
	pass

func init(_name: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)


func _init():
	type = LAYER_TYPE.BRUSH
	affect_children_opacity = true
	main_object.draw.connect(draw)
	main_object.queue_redraw()
	main_object.process_thread_group = Node.PROCESS_THREAD_GROUP_SUB_THREAD
	main_object.process_thread_messages = Node.FLAG_PROCESS_THREAD_MESSAGES_ALL


func draw():
	for stroke in strokes:
		if stroke.stroke_node and !stroke.stroke_node.get_parent():
			# we need to get it back
			main_object.add_child(stroke.stroke_node)
		if !stroke.need_redraw:
			continue
		if !stroke.stroke_node:
			stroke.stroke_node = stroke._create_stroke_node()
			main_object.add_child(stroke.stroke_node)
		stroke.update_line2D()
		stroke.need_redraw = false


func get_canvas_node() -> Node:
	if canvas == null:
		return null
	return canvas

func refresh():
	main_object.queue_redraw()

func get_copy(_name: String = "copy"):
	var layer = paint_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties
		if !(get(k) is Callable): # Buttons belong to their own layer
			layer.set(k, get(k))
	layer.strokes = strokes.duplicate(true)
	return layer
func get_rect() -> Rect2:
	return Rect2()

func uses_shape_snapshot() -> bool:
	return true

func get_shape_signature():
	var points := 0
	for stroke in strokes:
		points = points * 31 + stroke.points.size() + int(stroke.size * 8.0) + stroke.mode
	return [strokes.size(), points]

## Area covered by the strokes (gradients cover the whole canvas).
func get_local_bounds() -> Rect2:
	var bounds := Rect2()
	var has_bounds := false
	for stroke in strokes:
		if stroke.type == Stroke.TYPE.GRADIANT:
			if parent_project:
				return Rect2(Vector2.ZERO, parent_project.canvas_size)
			continue
		if stroke.mode == Stroke.MODE.ERASE:
			continue
		if stroke.type == Stroke.TYPE.FILL:
			if stroke.points.is_empty():
				continue
			var fill_rect := Rect2(stroke.points[0], stroke.fill_size).grow(stroke.fill_grow)
			bounds = fill_rect if !has_bounds else bounds.merge(fill_rect)
			has_bounds = true
			continue
		var half := stroke.size * 0.5
		for point in stroke.points:
			var point_rect := Rect2(point - Vector2(half, half), Vector2(stroke.size, stroke.size))
			bounds = point_rect if !has_bounds else bounds.merge(point_rect)
			has_bounds = true
	return bounds
##	var graph : MTGraph = mt_globals.main_window.get_current_graph_edit()
#	var camera = graph.camera
#	var canvas_position : Vector2 = graph.size/2-camera.offset*(camera.zoom)
#	return Rect2(canvas_position+(main_object.position*camera.zoom)-(Vector2(10,10)*main_object.scale*camera.zoom/2),Vector2(10,10)*main_object.scale*camera.zoom)

## Properties panel button: turns this vector layer into a paint (raster) layer.
var convert_to_raster_function : Callable = func(): raster_layer.convert_from(self)

func get_inspector_properties() -> Array:
	var view := super.get_inspector_properties()
	view[0].append("Convert")
	view[1]["convert_to_raster_function"] = "Convert"
	return view
