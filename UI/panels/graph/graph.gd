extends SubViewportContainer
class_name MTGraph


var tiles: Tiles
var has_focus

func on_canvas_size_changed(value):
	if !tiles:
		return
	if ProjectsManager.current_project.canvas_size.x != 0:
		tiles.x_basis = (tiles.x_basis * value.x / ProjectsManager.current_project.canvas_size.x).round()
	else:
		tiles.x_basis = Vector2(value.x, 0)
	if ProjectsManager.current_project.canvas_size.y != 0:
		tiles.y_basis = (tiles.y_basis * value.y / ProjectsManager.current_project.canvas_size.y).round()
	else:
		tiles.y_basis = Vector2(0, value.y)
	tiles.tile_size = value
	tiles.reset_mask()
	transparent_checker.update_rect()

@onready var transparent_checker = $Viewport/TransparentChecker
@onready var camera: Camera2D = get_node("Viewport/Camera2D")
@export var tool_bar : Node 
@export var resize_tool : Control
func _ready() -> void:
	self.connect("mouse_entered",_on_mouse_entered)
	self.connect("mouse_exited",_on_mouse_exited)
	mt_globals.main_window.connect("signal_view_center", center_view_animated.bind(false))
	mt_globals.main_window.connect("signal_view_reset_zoom",camera.zoom_100)
	OS.low_processor_usage_mode = true
	resize_tool.connect("value_changed",resize_canvas)
	_add_rulers()
	_painting_sliders = PaintingSliders.new()
	add_child(_painting_sliders)
	ToolsManager.canvas_views.append(self)
	touch_gestures = CanvasTouchGestures.new()
	touch_gestures.graph = self
	add_child(touch_gestures)
	_show_toolbar_button = ToolbarArrow.new()
	_show_toolbar_button.tooltip_text = "Show the toolbar"
	_show_toolbar_button.pressed.connect(set_toolbar_shown.bind(true))
	add_child(_show_toolbar_button)
	ToolsManager.canvas_overlays.append(_show_toolbar_button) # Pressing it doesn't paint
	tool_bar.hide_pressed.connect(set_toolbar_shown.bind(false))
	add_to_group("toolbar_layout")
	apply_toolbar_layout()

## Finger taps, hold to pick and quick pinch on this view.
var touch_gestures : CanvasTouchGestures

var _painting_sliders : PaintingSliders

# -----------------------------------------------------------------------
#     The toolbar: on any side of the view (Preferences), can be hidden
# -----------------------------------------------------------------------

## Preferences: toolbar_side (by index, only append).
enum ToolbarSide { LEFT, RIGHT, TOP, BOTTOM }
const TOOLBAR_EDGES := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
## Over the view's edge while the toolbar is hidden: shows it again.
var _show_toolbar_button : ToolbarArrow

## Puts the toolbar on its side of the view, sized and shown as the preferences say.
func apply_toolbar_layout() -> void:
	var side : int = clampi(int(mt_globals.get_config("toolbar_side")), 0, TOOLBAR_EDGES.size() - 1)
	var box := get_parent() as BoxContainer
	if box and tool_bar.get_parent() == box:
		box.vertical = side == ToolbarSide.TOP or side == ToolbarSide.BOTTOM
		box.move_child(tool_bar, 0 if side == ToolbarSide.LEFT or side == ToolbarSide.TOP else box.get_child_count() - 1)
	tool_bar.apply_layout(box.vertical if box else false, float(mt_globals.get_config("tool_button_size")), TOOLBAR_EDGES[side])
	var shown : bool = mt_globals.get_config("show_toolbar")
	tool_bar.visible = shown
	_show_toolbar_button.visible = !shown
	_show_toolbar_button.direction = -TOOLBAR_EDGES[side] # Out of the edge, where the bar comes from
	_place_show_toolbar_button()

func set_toolbar_shown(shown : bool) -> void:
	mt_globals.set_config("show_toolbar", shown)
	apply_toolbar_layout()

## The show button in the middle of the toolbar's edge, inside the rulers and the top bar (a press
## on a ruler drags a guide out).
func _place_show_toolbar_button() -> void:
	if !_show_toolbar_button.visible:
		return
	var side : int = clampi(int(mt_globals.get_config("toolbar_side")), 0, TOOLBAR_EDGES.size() - 1)
	var long_side := 56.0
	var short_side := 22.0
	var insets := get_view_insets() # Left ruler, top bar and top ruler
	var middle := insets + (size - insets) * 0.5
	match side:
		ToolbarSide.LEFT:
			_show_toolbar_button.position = Vector2(insets.x, middle.y - long_side * 0.5)
		ToolbarSide.RIGHT:
			_show_toolbar_button.position = Vector2(size.x - short_side, middle.y - long_side * 0.5)
		ToolbarSide.TOP:
			_show_toolbar_button.position = Vector2(middle.x - long_side * 0.5, insets.y)
		ToolbarSide.BOTTOM:
			_show_toolbar_button.position = Vector2(middle.x - long_side * 0.5, size.y - short_side)
	var vertical_edge := side == ToolbarSide.LEFT or side == ToolbarSide.RIGHT
	_show_toolbar_button.size = Vector2(short_side, long_side) if vertical_edge else Vector2(long_side, short_side)

func resize_canvas(delta, expand_direction):
	ProjectsManager.current_project.canvas_size += delta.round()
	if expand_direction < Vector2i.ZERO:
		mt_globals.main_window.get_node("AppRender/Canvas").position += delta.round()
var dragging : bool = false
var drag_start : Vector2 = Vector2.ZERO

func _draw():
	if dragging:
		draw_rect(Rect2(drag_start,get_local_mouse_position()-drag_start),Color(0.75,0.75,0.75),false)

var mouse_rect : Rect2

func pass_event_to_tool(event) -> bool:
	return ToolsManager.handle_image_input(event)

#func _input(event):
#	if !visible or has_focus == false:
#		return
#
##	pass_event_to_tool(event)
#	if event is InputEventMouseMotion and dragging:
#		queue_redraw()
#	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
#		if event.pressed:
#			pass
##					layers.selected_layers = []
#			dragging = true
#			drag_start = get_local_mouse_position()
#
#
#		elif dragging:
#			dragging = false
#			queue_redraw()
#			var drag_end = get_local_mouse_position()
#
#			for layer in ProjectsManager.current_project.layers_container.layers:
#
#				if drag_end.y - drag_start.y < 0.0:
#					mouse_rect = Rect2(drag_end,abs(drag_end-drag_start))
#				else:
#					mouse_rect = Rect2(drag_start,abs(drag_end-drag_start))
#				mouse_rect.position.x = drag_start.x if drag_start.x < drag_end.x else drag_end.x
				
#				if mouse_rect.intersects(layer.get_rect(),true):
#					ProjectsManager.current_project.layers_container.select_layer(layer)


	
func _process(_delta):
	_layout_rulers()
	_place_show_toolbar_button()
	_update_guides_view()
	_update_light_gizmos()
	if !ProjectsManager.current_project:
		visible = false
		return
	visible = true
	if !tiles:
		tiles = Tiles.new(Vector2.ONE)
	_update_view_for_project()
	if ProjectsManager.current_project.canvas_size != tiles.tile_size:
		on_canvas_size_changed(ProjectsManager.current_project.canvas_size)
	if $Viewport.msaa_2d != get_viewport().msaa_2d:
		$Viewport.msaa_2d = get_viewport().msaa_2d
	if has_focus == false or !ToolsManager.window_has_keys(get_window()): # (Keys typed in another window aren't for the canvas)
		return
	if Input.is_action_just_pressed("show_tool_bar"):
		set_toolbar_shown(!tool_bar.visible)
	ToolsManager.camera = camera
	if Input.is_action_just_pressed("focus"):
		if ProjectsManager.current_project.layers_container.selected_layers.is_empty():
			return
		var camera_position = Vector2.ZERO
		for layer in ProjectsManager.current_project.layers_container.selected_layers:
			camera_position += layer.main_object.global_position
		camera_position = camera_position/ProjectsManager.current_project.layers_container.selected_layers.size()
		
#		var margin = Vector2(100, 100)
		var r = Rect2(Vector2.ZERO, Vector2.ZERO)
		for i in ProjectsManager.current_project.layers_container.selected_layers.size():
			var layer = ProjectsManager.current_project.layers_container.selected_layers[i]
			if i == 0:
				r = Rect2(layer.main_object.global_position, layer.size*layer.scale)
				continue
			r = r.expand(layer.main_object.global_position)
#		r = r.grow_individual(margin.x, margin.y, margin.x, margin.y)

		camera.fit_to_frame(r.size)
		camera.offset = camera_position

# Center view

## The project the view shows, and the views of the others (instance id -> [zoom, offset,
## rotation]), so switching back to a project shows it as it was left. Not saved.
var _view_project : Project
var _project_views : Dictionary = {}
## The project's canvas still needs fitting: it's done once the view has its real size.
var _fit_pending := false
## The view as the last automatic fit left it, and the view's size then: [zoom, offset, rotation,
## size]. While the view is still like that (no one moved it), a new size fits it again (the
## layout settling after startup, the phone turned).
var _auto_fit : Array = []

func _update_view_for_project() -> void:
	var project := ProjectsManager.current_project
	if project != _view_project:
		if is_instance_valid(_view_project):
			_project_views[_view_project.get_instance_id()] = [camera.zoom, camera.offset, camera.rotation]
		_view_project = project
		var saved : Array = _project_views.get(project.get_instance_id(), [])
		_auto_fit = []
		_fit_pending = saved.is_empty()
		if !saved.is_empty():
			camera.zoom = saved[0]
			camera.offset = saved[1]
			camera.rotation = saved[2]
			camera.zoom_changed()
	# Before the layout is done (startup, the start window going away) the view may have no
	# real size yet: a fit then would zoom out far away
	if !is_visible_in_tree() or size.x < 32 or size.y < 32:
		return
	var untouched : bool = !_auto_fit.is_empty() and _auto_fit[0] == camera.zoom and _auto_fit[1] == camera.offset \
		and _auto_fit[2] == camera.rotation
	if _fit_pending or (untouched and _auto_fit[3] != size):
		center_view()
		_fit_pending = false
		_auto_fit = [camera.zoom, camera.offset, camera.rotation, size]

func center_view() -> void:
	if !ProjectsManager.current_project:
		return
	camera.fit_to_frame(ProjectsManager.current_project.canvas_size)

## How long center_view_animated takes.
const CENTER_VIEW_SECONDS := 0.3
var _view_tween : Tween

## The view was fitted to the canvas (View > Center view, a quick pinch). The tutorials watch it.
signal view_fitted(unrotated : bool)

## Fits the canvas in the view as center_view does, animated from where the view is (View >
## Center view, a quick pinch). unrotate: also turns the view straight.
func center_view_animated(unrotate : bool) -> void:
	if !ProjectsManager.current_project:
		return
	view_fitted.emit(unrotate)
	stop_view_animation()
	var from := [wrapf(camera.rotation, -PI, PI), camera.zoom, camera.offset]
	if unrotate:
		camera.rotation = 0.0
	center_view() # Where it ends
	var to := [wrapf(camera.rotation, -PI, PI), camera.zoom, camera.offset]
	_set_view(0.0, from, to)
	_view_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_view_tween.tween_method(_set_view.bind(from, to), 0.0, 1.0, CENTER_VIEW_SECONDS)

## Something else moves the view (fingers): the animation stops where it is.
func stop_view_animation() -> void:
	if _view_tween and _view_tween.is_valid():
		_view_tween.kill()

func _set_view(weight : float, from : Array, to : Array) -> void:
	camera.rotation = lerpf(from[0], to[0], weight)
	camera.zoom = from[1].lerp(to[1], weight)
	camera.offset = from[2].lerp(to[2], weight)
	camera.zoom_changed()


func _on_mouse_entered():
	has_focus = true
	ToolsManager.active_canvas[self] = has_focus


func _on_mouse_exited():
	has_focus = false
	ToolsManager.active_canvas[self] = has_focus

func _exit_tree():
	ToolsManager.active_canvas.erase(self)
	ToolsManager.canvas_views.erase(self)
	ToolsManager.canvas_overlays.erase(_show_toolbar_button)

# -----------------------------------------------------------------------
#                      Rulers along the top and the left
# -----------------------------------------------------------------------

var _rulers : Array = []

func _add_rulers():
	var overlay := Control.new() # Plain control: the rulers are placed by hand, mouse goes through
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	for vertical in [false, true]:
		var ruler := CanvasRuler.new()
		ruler.vertical = vertical
		ruler.graph = self
		overlay.add_child(ruler)
		_rulers.append(ruler)

## The rulers are hidden in painting mode, whatever View > Show rulers says.
func _rulers_shown() -> bool:
	return mt_globals.get_config("show_rulers") and !ToolsManager.painting_mode

func _layout_rulers():
	if _painting_sliders: # Left side, centered in the view
		_painting_sliders.size = _painting_sliders.get_combined_minimum_size()
		_painting_sliders.position = Vector2(10.0, maxf(0.0, (size.y - _painting_sliders.size.y) * 0.5))
	if _rulers.is_empty():
		return
	var shown : bool = _rulers_shown()
	var top : float = $TopBar.size.y if $TopBar.visible else 0.0
	var thickness := CanvasRuler.THICKNESS
	var horizontal : Control = _rulers[0]
	var vertical : Control = _rulers[1]
	horizontal.visible = shown
	vertical.visible = shown
	horizontal.position = Vector2(thickness, top)
	horizontal.size = Vector2(maxf(size.x - thickness, 0.0), thickness)
	vertical.position = Vector2(0.0, top + thickness)
	vertical.size = Vector2(thickness, maxf(size.y - top - thickness, 0.0))

## Room the top bar and the rulers take on the left and the top of the view (for fitting).
func get_view_insets() -> Vector2:
	var top : float = $TopBar.size.y if $TopBar.visible else 0.0
	if _rulers_shown():
		return Vector2(CanvasRuler.THICKNESS, top + CanvasRuler.THICKNESS)
	return Vector2(0.0, top)

# -----------------------------------------------------------------------
#   Guides: dragged out of the rulers, drawn over the view (not exported)
# -----------------------------------------------------------------------

## How far (screen pixels) from a guide a press still grabs it: more for fingers.
const GUIDE_GRAB_DISTANCE := 8.0
const GUIDE_GRAB_DISTANCE_TOUCH := 16.0
const GUIDE_COLOR := Color(0.2, 0.8, 1.0, 0.85)

var _guides_view : Control
var _dragged_guide : Dictionary = {} # {index, vertical, position, from_ruler, before}
var _unblock_next_frame : bool = false
## The guide under the pointer (highlighted, with a resize cursor), -1 if none.
var _hovered_guide := -1

func _ensure_guides_view():
	if _guides_view or _rulers.is_empty():
		return
	_guides_view = Control.new()
	_guides_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guides_view.draw.connect(_draw_guides)
	mouse_exited.connect(func(): _set_hovered_guide(-1)) # Don't leave the resize cursor behind
	var overlay : Control = _rulers[0].get_parent()
	overlay.add_child(_guides_view)
	overlay.move_child(_guides_view, 0) # Under the rulers

## Canvas pixels per screen pixel and the screen position of canvas (0, 0), in this view.
func _canvas_to_view() -> Transform2D:
	return transparent_checker.get_node("Preview").get_global_transform_with_canvas()

## Events reach handle_guides_input from inside the canvas SubViewport, so their positions are
## already in this view's own pixels (only scaled by stretch_shrink), not window positions.
func _view_position(event_position : Vector2) -> Vector2:
	return event_position * float(stretch_shrink)

func _guides() -> Array:
	return ProjectsManager.current_project.guides if ProjectsManager.current_project else []

## The nearest guide within grabbing distance of a view position, -1 if none.
func _guide_at(view_position : Vector2) -> int:
	var to_view := _canvas_to_view()
	var guides := _guides()
	var reach := GUIDE_GRAB_DISTANCE_TOUCH if DisplayServer.is_touchscreen_available() else GUIDE_GRAB_DISTANCE
	var nearest := -1
	for i in guides.size():
		var guide : Dictionary = guides[i]
		var on_screen : Vector2 = to_view * (Vector2(guide.position, 0) if guide.vertical else Vector2(0, guide.position))
		var distance : float = absf(view_position.x - on_screen.x) if guide.vertical else absf(view_position.y - on_screen.y)
		if distance <= reach:
			reach = distance
			nearest = i
	return nearest

func _guides_editable() -> bool:
	return mt_globals.get_config("show_guides") and !mt_globals.get_config("lock_guides")

## Highlights the guide under the pointer and shows a resize cursor over it.
func _set_hovered_guide(index : int):
	if index == _hovered_guide:
		return
	_hovered_guide = index
	var shape := Input.CURSOR_ARROW
	if index != -1:
		shape = Input.CURSOR_HSIZE if _guides()[index].vertical else Input.CURSOR_VSIZE
	Input.set_default_cursor_shape(shape)
	_guides_view.queue_redraw()

## Takes ruler presses and guide drags before the tools see them. True when it used the event.
func handle_guides_input(event : InputEvent) -> bool:
	if !visible or !ProjectsManager.current_project or _rulers.is_empty() or !(event is InputEventMouse):
		return false
	_ensure_guides_view()
	var at := _view_position(event.position)
	if !_dragged_guide.is_empty():
		if event is InputEventMouseMotion:
			var canvas_at : Vector2 = _canvas_to_view().affine_inverse() * at
			_dragged_guide.position = round(canvas_at.x if _dragged_guide.vertical else canvas_at.y)
			_guides_view.queue_redraw()
		elif event is InputEventMouseButton and !event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_finish_guide_drag(at)
		return true
	if event is InputEventMouseMotion and event.button_mask == 0:
		var inside := Rect2(Vector2.ZERO, size).has_point(at) and !_over_rulers(at)
		_set_hovered_guide(_guide_at(at) if inside and _guides_editable() else -1)
	if !(event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return _over_rulers(at) # The rulers aren't canvas: no painting under them
	if !Rect2(Vector2.ZERO, size).has_point(at):
		return false
	var on_ruler := _over_rulers(at)
	if on_ruler and !mt_globals.get_config("lock_guides"):
		# Pulling a guide out of a ruler shows the guides if they were hidden
		if !mt_globals.get_config("show_guides"):
			mt_globals.set_config("show_guides", true)
		var vertical : bool = _rulers[1].get_rect().has_point(at) # The left ruler makes vertical guides
		_dragged_guide = {"index": -1, "vertical": vertical, "position": 0.0, "before": _guides().duplicate(true)}
		ToolsManager.input_blocked = true
		return true
	if on_ruler: # Guides locked: the click still isn't for the tools
		ToolsManager.input_blocked = true
		_unblock_next_frame = true
		return true
	if _guides_editable():
		var index := _guide_at(at)
		if index != -1:
			var guide : Dictionary = _guides()[index]
			_dragged_guide = {"index": index, "vertical": guide.vertical, "position": guide.position, "before": _guides().duplicate(true)}
			ToolsManager.input_blocked = true
			return true
	return false

func _over_rulers(at : Vector2) -> bool:
	return _rulers_shown() and (_rulers[0].get_rect().has_point(at) or _rulers[1].get_rect().has_point(at))

## Dropped on a ruler (or outside the view): deleted. Else added or moved. One undo step.
func _finish_guide_drag(at : Vector2):
	var project := ProjectsManager.current_project
	var guides : Array = _dragged_guide.before.duplicate(true)
	var index : int = _dragged_guide.index
	var remove := _over_rulers(at) or !Rect2(Vector2.ZERO, size).has_point(at)
	if remove:
		if index != -1:
			guides.remove_at(index)
	elif index == -1:
		guides.append({"vertical": _dragged_guide.vertical, "position": _dragged_guide.position})
	else:
		guides[index] = {"vertical": _dragged_guide.vertical, "position": _dragged_guide.position}
	if guides != _dragged_guide.before:
		project.history.create_action("Remove Guide" if remove else ("Add Guide" if index == -1 else "Move Guide"))
		project.history.add_do_property(project, "guides", guides)
		project.history.add_undo_property(project, "guides", _dragged_guide.before)
		project.history.commit_action()
		project.need_save = true
	_dragged_guide = {}
	_set_hovered_guide(-1)
	_unblock_next_frame = true # The tools see the release this frame: unblock after it
	_guides_view.queue_redraw()

func _draw_guides():
	if !ProjectsManager.current_project or !mt_globals.get_config("show_guides"):
		return
	var to_view := _canvas_to_view()
	var overlay_offset : Vector2 = _guides_view.get_parent().position + _guides_view.position
	var guides : Array = _guides().duplicate()
	if !_dragged_guide.is_empty():
		if _dragged_guide.index != -1:
			guides.remove_at(_dragged_guide.index)
		guides.append(_dragged_guide)
	# The guide being dragged (last) or under the pointer is drawn thicker and opaque
	for i in guides.size():
		var guide : Dictionary = guides[i]
		var active : bool = i == guides.size() - 1 if !_dragged_guide.is_empty() else i == _hovered_guide
		var color := Color(GUIDE_COLOR, 1.0) if active else GUIDE_COLOR
		var width := 3.0 if active else 1.0
		var on_screen : Vector2 = to_view * (Vector2(guide.position, 0) if guide.vertical else Vector2(0, guide.position)) - overlay_offset
		on_screen = on_screen.floor() + Vector2(0.5, 0.5) # On a pixel center: a crisp line
		if guide.vertical:
			_guides_view.draw_line(Vector2(on_screen.x, 0), Vector2(on_screen.x, size.y), color, width)
		else:
			_guides_view.draw_line(Vector2(0, on_screen.y), Vector2(size.x, on_screen.y), color, width)

## The lights' symbols and handles over this view (above the guides, under the rulers).
var _light_gizmos : LightGizmos

func _update_light_gizmos():
	if _light_gizmos == null:
		if _rulers.is_empty():
			return
		_light_gizmos = LightGizmos.new()
		_light_gizmos.graph = self
		var overlay : Control = _rulers[0].get_parent()
		overlay.add_child(_light_gizmos)
		overlay.move_child(_light_gizmos, 1 if _guides_view and _guides_view.get_parent() == overlay else 0)
		mouse_exited.connect(_light_gizmos.clear_hover)
	_light_gizmos.size = size
	_light_gizmos.queue_redraw() # Lights move (commands, undo, the move tool) and the view pans

## Takes presses on the lights' gizmos and their drags before the tools. True when it used the event.
func handle_gizmo_input(event : InputEvent) -> bool:
	if !visible or _light_gizmos == null or !(event is InputEventMouse) or _over_rulers(_view_position(event.position)):
		return false
	return _light_gizmos.handle_input(event, _view_position(event.position))

func _update_guides_view():
	if _guides_view == null:
		return
	_guides_view.size = size
	_guides_view.queue_redraw()
	if _unblock_next_frame:
		_unblock_next_frame = false
		ToolsManager.set_deferred("input_blocked", false)

## Pulls a canvas position onto the nearest guides within a few screen pixels ("Snap to guides").
static func snap_to_guides(canvas_position : Vector2) -> Vector2:
	var project := ProjectsManager.current_project
	if !project or project.guides.is_empty() or !mt_globals.get_config("snap_to_guides") or !mt_globals.get_config("show_guides"):
		return canvas_position
	var distance := 8.0 / maxf(_current_zoom(), 0.0001) # 8 screen pixels, in canvas pixels
	var snapped := canvas_position
	for guide in project.guides:
		if guide.vertical and absf(canvas_position.x - guide.position) <= distance:
			snapped.x = guide.position
		elif !guide.vertical and absf(canvas_position.y - guide.position) <= distance:
			snapped.y = guide.position
	return snapped

## How far to move a rect so its nearest edge or center (per axis) lands on a guide within a few
## screen pixels ("Snap to guides"). Zero on an axis with no guide near.
static func snap_rect_to_guides(rect : Rect2) -> Vector2:
	var project := ProjectsManager.current_project
	if !project or project.guides.is_empty() or !mt_globals.get_config("snap_to_guides") or !mt_globals.get_config("show_guides"):
		return Vector2.ZERO
	var distance := 8.0 / maxf(_current_zoom(), 0.0001)
	var best := Vector2(INF, INF)
	for guide in project.guides:
		var edges : Array = [rect.position.x, rect.get_center().x, rect.end.x] if guide.vertical else [rect.position.y, rect.get_center().y, rect.end.y]
		for edge in edges:
			var shift : float = guide.position - edge
			if absf(shift) > distance:
				continue
			if guide.vertical and absf(shift) < absf(best.x):
				best.x = shift
			elif !guide.vertical and absf(shift) < absf(best.y):
				best.y = shift
	return Vector2(best.x if is_finite(best.x) else 0.0, best.y if is_finite(best.y) else 0.0)

static func _current_zoom() -> float:
	var camera_node = ToolsManager.camera
	return camera_node.zoom.x if camera_node else 1.0
