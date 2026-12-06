class_name ReferencePanel
extends PanelContainer

## Reference Panel: a board of images to look at while painting, kept with the project
## (ReferenceImages). Add them with the + button, by dropping image files on the panel or pasting
## (Ctrl+V while the pointer is over it): dropped and pasted ones land under the pointer.
## The board is endless: wheel zooms at the pointer; dragging empty space, middle drag or Shift drag
## pans; pinch and two-finger pan on touchpads; double-click an image to frame it, empty space (or
## C, or the Fit button) to frame them all.
## Click or drag on an image to pick a color for the current tool; picked colors line up under the
## board (click one to use it again, drag it onto the canvas or a color picker). With "Gradient" on,
## dragging across images samples a color ramp along the drag instead: it shows in the strip at the
## bottom (click it to use it with the Gradient tool and the active gradient layer, drag it onto any
## color ramp). With "Move" on (or holding Ctrl, or with the right button), dragging an image moves
## it and the corner handle of the selected one resizes it; Delete removes the selected image.

const VIEW_BACKGROUND := Color(0.1, 0.1, 0.1)
const GRID_COLOR := Color(1, 1, 1, 0.05)
const SELECTED_COLOR := Color(0.35, 0.6, 1.0)
const MIN_ZOOM := 0.02
const MAX_ZOOM := 40.0

## The panels shown, for commands that frame the board (reference_image.frame).
static var shown : Array[ReferencePanel] = []

var _board : _Board
var _move_toggle : Button
var _remove : Button
var _swatches : HBoxContainer
var _gradient_toggle : Button
var _gradient_strip : _GradientStrip
var _hint : Label
var _project : Project
var _shown_images : Array = []
var _shown_colors : Array = []
## The selected image's index (the one Move resizes and Delete removes), -1 for none.
var selected := -1

func _ready():
	custom_minimum_size = Vector2(160, 160)
	var box := VBoxContainer.new()
	add_child(box)

	var bar := HBoxContainer.new()
	box.add_child(bar)
	var add := _bar_button(bar, "+", "Add reference images (or drop image files on the board, or paste one with Ctrl+V)")
	add.pressed.connect(_choose_files)
	_move_toggle = _bar_button(bar, "Move", "On: drag images to move them, the corner handle of the selected one to resize it. Off: click or drag on an image to pick colors (Ctrl or right drag still moves).")
	_move_toggle.toggle_mode = true
	_move_toggle.toggled.connect(func(_on): _board.queue_redraw())
	var fit := _bar_button(bar, "Fit", "Show all the images (C, or double-click empty space)")
	fit.pressed.connect(func(): frame())
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	_remove = _bar_button(bar, "✕", "Remove the selected image from the board (Delete, undoable)")
	_remove.pressed.connect(remove_selected)

	_board = _Board.new()
	_board.panel = self
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.clip_contents = true
	_board.focus_mode = Control.FOCUS_CLICK
	box.add_child(_board)
	_hint = Label.new()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_child(_hint)

	_swatches = HBoxContainer.new()
	_swatches.custom_minimum_size.y = 28
	box.add_child(_swatches)
	# Gradient picking: the toggle, and the ramp sampled last next to it
	var gradient_row := HBoxContainer.new()
	box.add_child(gradient_row)
	_gradient_toggle = _bar_button(gradient_row, "Gradient", "On: drag across images to sample a color ramp along the drag. Off: click or drag to pick one color.")
	_gradient_toggle.toggle_mode = true
	_gradient_strip = _GradientStrip.new()
	_gradient_strip.panel = self
	_gradient_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gradient_row.add_child(_gradient_strip)
	_fingers.started.connect(_board.cancel_drag)
	_fingers.panned.connect(func(by): set_view(view_offset() - by / view_zoom(), view_zoom()))
	_fingers.zoomed.connect(func(factor, center): _board.zoom_at(_board.get_global_transform().affine_inverse() * center, factor))
	_update_state()

func _enter_tree():
	shown.append(self)

func _exit_tree():
	shown.erase(self)

func _bar_button(bar : Container, text : String, tooltip : String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.custom_minimum_size = Vector2(28, 28)
	bar.add_child(button)
	return button

func _process(_delta):
	var project := ProjectsManager.current_project
	var images : Array = project.reference_images if project else []
	if project != _project or images != _shown_images:
		var added : bool = project == _project and images.size() > _shown_images.size()
		var switched : bool = project != _project
		_project = project
		if _project:
			ReferenceImages.ensure_layout(_project) # Images from before the board
		_shown_images = images.duplicate(true)
		if added: # A new image is selected and shown
			selected = images.size() - 1
			if !_board.get_rect().has_area() or !_board.visible_board_rect().encloses(ReferenceImages.rect(_project, selected)):
				frame(selected)
		elif selected >= images.size() or switched:
			selected = -1
		if switched and _project and _project.reference_view.is_empty() and !images.is_empty():
			frame.call_deferred() # (Once the board has its size)
		_update_state()
	var colors : Array = project.reference_colors if project else []
	if colors != _shown_colors:
		_shown_colors = colors.duplicate()
		_update_swatches()

func _update_state() -> void:
	var count := image_count()
	_remove.disabled = selected < 0
	_hint.visible = count == 0
	_hint.text = "Drop or paste images here,\nor press +" if _project else "Open a project to keep reference images with it"
	_board.queue_redraw()

func image_count() -> int:
	return _project.reference_images.size() if _project else 0

func move_mode() -> bool:
	return _move_toggle.button_pressed

func project() -> Project:
	return _project

## The board's view: the board point in the middle of the panel, and the zoom (screen pixels per
## board unit). Saved with the project, not undo steps.
func view_offset() -> Vector2:
	return _project.reference_view.get("offset", Vector2.ZERO) if _project else Vector2.ZERO

func view_zoom() -> float:
	return float(_project.reference_view.get("zoom", 1.0)) if _project else 1.0

func set_view(offset : Vector2, zoom : float) -> void:
	if _project == null:
		return
	_project.reference_view = {"offset": offset, "zoom": clampf(zoom, MIN_ZOOM, MAX_ZOOM)}
	_project.need_save = true
	_board.queue_redraw()

## Fits an image ([param index]) or all of them (-1) in the view.
func frame(index := -1) -> void:
	if image_count() == 0:
		return
	var area := ReferenceImages.rect(_project, index) if index >= 0 else ReferenceImages.bounds(_project)
	var room := _board.size - Vector2(24, 24)
	if room.x <= 0 or room.y <= 0 or !area.has_area():
		set_view(area.get_center(), view_zoom())
		return
	set_view(area.get_center(), minf(room.x / area.size.x, room.y / area.size.y))

func select(index : int) -> void:
	selected = index
	_update_state()

func remove_selected() -> void:
	if _project and selected >= 0 and ReferenceImages.remove(_project, selected):
		selected = -1
		_update_state()

## Image files dropped at [param at] (a screen position; else they go right of the others).
func add_files(files : PackedStringArray, at := Vector2.INF) -> void:
	if _project == null:
		return
	var board_at := _board.to_board(_board.get_global_transform().affine_inverse() * at) if at.is_finite() else Vector2.INF
	for i in files.size():
		var place := board_at + Vector2(GAP_DROPPED, GAP_DROPPED) * i / view_zoom() if board_at.is_finite() else Vector2.INF
		ReferenceImages.add_file(_project, files[i], place)

## Several files dropped at once land a little apart, like a fanned stack.
const GAP_DROPPED := 32.0

func _choose_files():
	if _project == null:
		return
	var dialog = preload("res://UI/windows/file_dialog/file_dialog.tscn").instantiate()
	dialog.min_size = Vector2(500, 500)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.add_filter("*.png,*.jpg,*.jpeg,*.webp,*.svg,*.bmp,*.tga;Images")
	add_child(dialog)
	add_files(await dialog.select_files())

## Picking a color from an image: it goes to the current tool's color.
func pick(color : Color, done : bool) -> void:
	var tool := _color_tool()
	if tool:
		tool.set("drawing_color1", color)
		if done:
			tool.changed.emit()
	if done and _project:
		ReferenceImages.add_color(_project, color)

func gradient_mode() -> bool:
	return _gradient_toggle.button_pressed

func project_gradient() -> Gradient:
	return _project.reference_gradient if _project else null

## A ramp sampled along a drag: [[distance along the drag, color], ...]. Keeps up to 10 stops,
## evenly spread along the drag.
func sampled_gradient(samples : Array) -> void:
	if _project == null or samples.size() < 2:
		return
	var total : float = samples[-1][0]
	if total <= 0.0:
		return
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	var count := mini(samples.size(), 10)
	var next := 0
	for i in count:
		var wanted := total * i / float(count - 1)
		while next < samples.size() - 1 and samples[next][0] < wanted:
			next += 1
		offsets.append(samples[next][0] / total)
		colors.append(samples[next][1])
	_project.reference_gradient = GradientText.make(offsets, colors)
	_project.need_save = true
	_gradient_strip.queue_redraw()

## Clicking the strip: the Gradient tool takes the ramp (and passes it to the active gradient
## layer, like its other settings).
func use_gradient() -> void:
	var gradient := project_gradient()
	var tool = ToolsManager.get_tool("Gradient Tool")
	if gradient and tool:
		tool.color_ramp = gradient.duplicate()
		tool.changed.emit()

func _color_tool() -> ToolBase:
	var tool := ToolsManager.current_tool
	if tool != null and "drawing_color1" in tool:
		return tool
	return ToolsManager.last_color_tool

func _update_swatches():
	for child in _swatches.get_children():
		child.queue_free()
	for color in _shown_colors:
		var swatch := _Swatch.new()
		swatch.color = color
		swatch.panel = self
		_swatches.add_child(swatch)

func _hovered() -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(get_global_mouse_position())

## Two fingers pan and zoom the board on touch screens.
var _fingers := TwoFingerPanZoom.new(func(): return _board.get_global_rect())

## Pasting an image (at the pointer), Delete and C while the pointer is over the panel; two-finger
## pan and zoom.
func _input(event : InputEvent):
	if is_visible_in_tree() and _project and (_fingers.handle(event) or _fingers.swallow_mouse(event)):
		if _fingers.active():
			get_viewport().set_input_as_handled()
		return
	if !(event is InputEventKey and event.pressed and !event.echo) or _project == null or !_hovered():
		return
	if event.keycode == KEY_V and event.is_command_or_control_pressed():
		if DisplayServer.clipboard_has_image():
			var image := DisplayServer.clipboard_get_image()
			if image and !image.is_empty():
				var at := _board.to_board(_board.get_local_mouse_position()) if _board.get_global_rect().has_point(get_global_mouse_position()) else Vector2.INF
				ReferenceImages.add_image(_project, image, "pasted", at)
				get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_DELETE, KEY_BACKSPACE] and selected >= 0 and !event.is_command_or_control_pressed():
		remove_selected()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_C and !event.is_command_or_control_pressed() and !event.shift_pressed and !event.alt_pressed:
		frame()
		get_viewport().set_input_as_handled()

## The endless board: images drawn where they are, picking, moving, resizing, zooming, panning.
class _Board extends Control:
	const HANDLE := 14.0 # The resize handle's size on screen
	var panel : ReferencePanel
	var _panning := false
	var _picking := false
	var _moving := -1 # The image being moved or resized
	var _resizing := false
	var _grab := Vector2.ZERO # Moving: pointer minus the image's corner, in board units
	var _before := {} # The moved image's entry before the drag (for undo)
	var _samples : Array = [] # Gradient mode: [distance along the drag, color]
	var _last_at := Vector2.ZERO

	func to_board(at : Vector2) -> Vector2:
		return panel.view_offset() + (at - size * 0.5) / panel.view_zoom()

	func to_view(at : Vector2) -> Vector2:
		return (at - panel.view_offset()) * panel.view_zoom() + size * 0.5

	func view_rect(board_rect : Rect2) -> Rect2:
		return Rect2(to_view(board_rect.position), board_rect.size * panel.view_zoom())

	## The part of the board in view.
	func visible_board_rect() -> Rect2:
		return Rect2(to_board(Vector2.ZERO), size / panel.view_zoom())

	func _draw():
		draw_rect(Rect2(Vector2.ZERO, size), VIEW_BACKGROUND)
		_draw_grid()
		var project := panel.project()
		if project == null:
			return
		for i in project.reference_images.size():
			var texture := ReferenceImages.texture(project, i)
			var shown_rect := view_rect(ReferenceImages.rect(project, i))
			if texture:
				draw_texture_rect(texture, shown_rect, false)
			else: # Its file is gone
				draw_rect(shown_rect, Color(1, 0.3, 0.3, 0.3))
		if panel.selected >= 0 and panel.selected < project.reference_images.size():
			var chosen := view_rect(ReferenceImages.rect(project, panel.selected))
			draw_rect(chosen, SELECTED_COLOR, false, 2.0)
			if panel.move_mode():
				draw_rect(_handle_rect(chosen), SELECTED_COLOR)

	## Lines every 100 board units (every 1000 when zoomed far out), so panning shows movement.
	func _draw_grid():
		var step := 100.0 if panel.view_zoom() > 0.15 else 1000.0
		var seen := visible_board_rect()
		var x := floorf(seen.position.x / step) * step
		while x < seen.end.x:
			var at := to_view(Vector2(x, 0)).x
			draw_line(Vector2(at, 0), Vector2(at, size.y), GRID_COLOR)
			x += step
		var y := floorf(seen.position.y / step) * step
		while y < seen.end.y:
			var at := to_view(Vector2(0, y)).y
			draw_line(Vector2(0, at), Vector2(size.x, at), GRID_COLOR)
			y += step

	func _handle_rect(image_rect : Rect2) -> Rect2:
		return Rect2(image_rect.end - Vector2(HANDLE, HANDLE) * 0.5, Vector2(HANDLE, HANDLE))

	## The topmost image under a view point, -1 for none.
	func image_at(at : Vector2) -> int:
		var project := panel.project()
		if project == null:
			return -1
		var board_at := to_board(at)
		for i in range(project.reference_images.size() - 1, -1, -1):
			if ReferenceImages.rect(project, i).has_point(board_at):
				return i
		return -1

	func _gui_input(event : InputEvent):
		var project := panel.project()
		if project == null:
			return
		if event is InputEventMouseButton:
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
					if event.pressed:
						var factor := 1.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.1
						_zoom_at(event.position, factor)
					accept_event()
				MOUSE_BUTTON_MIDDLE:
					_panning = event.pressed
					accept_event()
				MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
					if event.pressed:
						_press(event)
					else:
						_release(event)
					accept_event()
		elif event is InputEventMouseMotion:
			if _panning:
				_pan(event.relative)
			elif _moving >= 0:
				_drag_image(event.position)
			elif _picking:
				_pick_at(event.position, false)
			else:
				return
			accept_event()
		elif event is InputEventMagnifyGesture:
			_zoom_at(event.position, event.factor)
			accept_event()
		elif event is InputEventPanGesture:
			_pan(-event.delta * 8.0)
			accept_event()

	func _press(event : InputEventMouseButton):
		var project := panel.project()
		var hit := image_at(event.position)
		if event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
			panel.frame(hit)
			return
		var moving : bool = panel.move_mode() or event.ctrl_pressed or event.meta_pressed or event.button_index == MOUSE_BUTTON_RIGHT
		if event.shift_pressed:
			_panning = true
		elif moving and panel.selected >= 0 and panel.selected < project.reference_images.size() \
				and _handle_rect(view_rect(ReferenceImages.rect(project, panel.selected))).grow(4).has_point(event.position):
			_start_move(panel.selected, event.position, true)
		elif moving and hit >= 0:
			panel.select(hit)
			_start_move(hit, event.position, false)
		elif hit >= 0 and event.button_index == MOUSE_BUTTON_LEFT:
			panel.select(hit)
			_picking = true
			_samples.clear()
			_last_at = event.position
			_pick_at(event.position, false)
		else:
			if hit < 0:
				panel.select(-1)
			_panning = true

	func _release(event : InputEventMouseButton):
		if _picking:
			_pick_at(event.position, true)
			if panel.gradient_mode():
				panel.sampled_gradient(_samples)
		if _moving >= 0:
			var entry : Dictionary = panel.project().reference_images[_moving]
			if entry.position != _before.position or entry.scale != _before.scale:
				ReferenceImages.place(panel.project(), _moving, entry.position, entry.scale, _before)
		_picking = false
		_panning = false
		_moving = -1

	func _start_move(index : int, at : Vector2, resize : bool):
		var entry : Dictionary = panel.project().reference_images[index]
		_moving = index
		_resizing = resize
		_before = entry.duplicate()
		_grab = to_board(at) - entry.position

	## Moving follows the pointer; resizing keeps the top-left corner and the image's shape.
	func _drag_image(at : Vector2):
		var project := panel.project()
		var entry : Dictionary = project.reference_images[_moving]
		if _resizing:
			var wanted : Vector2 = to_board(at) - entry.position
			var width := maxf(wanted.x, wanted.y * entry.size.x / entry.size.y)
			entry.scale = maxf(width / entry.size.x, 0.01)
		else:
			entry.position = to_board(at) - _grab
		panel._shown_images = project.reference_images.duplicate(true) # Not a change to react to
		queue_redraw()

	## A second finger landed: what the first one started stops (a move goes back, no pick).
	func cancel_drag():
		if _moving >= 0:
			var entry : Dictionary = panel.project().reference_images[_moving]
			entry.position = _before.position
			entry.scale = _before.scale
			panel._shown_images = panel.project().reference_images.duplicate(true)
		_moving = -1
		_picking = false
		_panning = false
		queue_redraw()

	func zoom_at(at : Vector2, factor : float):
		_zoom_at(at, factor)

	func _zoom_at(at : Vector2, factor : float):
		var zoom := clampf(panel.view_zoom() * factor, MIN_ZOOM, MAX_ZOOM)
		var board_at := to_board(at) # Stays under the pointer
		panel.set_view(board_at - (at - size * 0.5) / zoom, zoom)

	func _pan(by : Vector2):
		panel.set_view(panel.view_offset() - by / panel.view_zoom(), panel.view_zoom())

	func _pick_at(at : Vector2, done : bool):
		var project := panel.project()
		var index := image_at(at)
		var image := ReferenceImages.image(project, index) if index >= 0 else null
		if image == null:
			return
		var image_rect := ReferenceImages.rect(project, index)
		var pixel := Vector2i((to_board(at) - image_rect.position) / image_rect.size * Vector2(image.get_size()))
		pixel = pixel.clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
		var color := image.get_pixelv(pixel)
		if panel.gradient_mode():
			var distance : float = (_samples[-1][0] + at.distance_to(_last_at)) if !_samples.is_empty() else 0.0
			_last_at = at
			if done and !_samples.is_empty() and is_equal_approx(distance, _samples[-1][0]):
				return
			_samples.append([distance, color])
			return
		panel.pick(color, done)

## The ramp last sampled from an image: click to use it with the Gradient tool, drag it onto a
## color ramp.
class _GradientStrip extends Control:
	var panel

	func _ready():
		custom_minimum_size = Vector2(0, 22)
		tooltip_text = "The color ramp sampled from the image (turn on Gradient and drag across it). Click to use it with the Gradient tool and the active gradient layer, or drag it onto a color ramp."

	func _process(_delta):
		queue_redraw()

	func _draw():
		var gradient : Gradient = panel.project_gradient()
		var rect := Rect2(Vector2(2, 2), size - Vector2(4, 4))
		if gradient == null: # Nothing sampled yet: an empty slot
			draw_rect(rect, Color(1, 1, 1, 0.25), false, 1.0)
			return
		var steps := int(rect.size.x)
		for i in steps:
			draw_rect(Rect2(rect.position + Vector2(i, 0), Vector2(1.0, rect.size.y)), gradient.sample((i + 0.5) / steps))

	func _gui_input(event : InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and !event.pressed:
			panel.use_gradient()

	func _get_drag_data(_at_position : Vector2):
		var gradient : Gradient = panel.project_gradient()
		if gradient == null:
			return null
		var preview := ColorRect.new()
		preview.size = Vector2(80, 16)
		preview.color = gradient.sample(0.5)
		set_drag_preview(preview)
		return {"type": ColorRampEdit.DRAG_TYPE, "gradient": gradient.duplicate()}

## A picked color: click to use it, drag it onto the canvas or a color picker.
class _Swatch extends Control:
	var color : Color
	var panel

	func _ready():
		custom_minimum_size = Vector2(24, 24)
		tooltip_text = "#%s: click to use it, drag it onto the canvas or a color picker" % color.to_html(false)

	func _draw():
		draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), color)

	func _gui_input(event : InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and !event.pressed:
			panel.pick(color, true)

	func _get_drag_data(_at_position : Vector2):
		return ColorDrag.begin(self, color)
