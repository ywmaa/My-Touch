extends PanelContainer

## Reference Panel: images to look at while painting, kept with the project (ReferenceImages).
## Add them with the + button, by dropping image files on the panel or pasting (Ctrl+V while the
## pointer is over it). Wheel zooms at the pointer, middle or Shift drag pans, double-click fits;
## pinch and two-finger pan on touchpads. Click or drag on the image to pick a color for the current
## tool; picked colors line up under the image (click one to use it again, drag it onto the
## canvas or a color picker).

const VIEW_BACKGROUND := Color(0.1, 0.1, 0.1)

var _view : _ImageView
var _counter : Label
var _prev : Button
var _next : Button
var _remove : Button
var _swatches : HBoxContainer
var _hint : Label
var _index := 0
var _project : Project
var _shown_images : Array = []
var _shown_colors : Array = []

func _ready():
	custom_minimum_size = Vector2(160, 160)
	var box := VBoxContainer.new()
	add_child(box)

	var bar := HBoxContainer.new()
	box.add_child(bar)
	var add := _bar_button(bar, "+", "Add a reference image (or drop image files here, or paste one with Ctrl+V)")
	add.pressed.connect(_choose_files)
	_prev = _bar_button(bar, "<", "Previous image")
	_prev.pressed.connect(func(): _show(_index - 1))
	_counter = Label.new()
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_counter)
	_next = _bar_button(bar, ">", "Next image")
	_next.pressed.connect(func(): _show(_index + 1))
	_remove = _bar_button(bar, "✕", "Remove this image from the panel (undoable)")
	_remove.pressed.connect(func(): if _project: ReferenceImages.remove(_project, _index))

	_view = _ImageView.new()
	_view.panel = self
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.clip_contents = true
	box.add_child(_view)
	_hint = Label.new()
	_hint.text = "Drop or paste images here,\nor press +"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(_hint)

	_swatches = HBoxContainer.new()
	_swatches.custom_minimum_size.y = 28
	box.add_child(_swatches)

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
		_project = project
		_shown_images = images.duplicate(true)
		_show(images.size() - 1 if added else _index) # A new image is shown at once
	var colors : Array = project.reference_colors if project else []
	if colors != _shown_colors:
		_shown_colors = colors.duplicate()
		_update_swatches()

func _count() -> int:
	return _project.reference_images.size() if _project else 0

func _show(index : int) -> void:
	_index = clampi(index, 0, maxi(_count() - 1, 0))
	var has_image := _count() > 0
	_counter.text = "%d / %d" % [_index + 1, _count()] if has_image else ""
	_prev.disabled = _index <= 0
	_next.disabled = _index >= _count() - 1
	_remove.disabled = !has_image
	_hint.visible = !has_image
	_hint.text = "Drop or paste images here,\nor press +" if _project else "Open a project to keep reference images with it"
	_view.queue_redraw()

## The shown image's entry ({file, zoom, center}), or {} without one.
func current_entry() -> Dictionary:
	return _project.reference_images[_index] if _count() > 0 else {}

func current_texture() -> Texture2D:
	return ReferenceImages.texture(_project, _index) if _count() > 0 else null

func current_image() -> Image:
	return ReferenceImages.image(_project, _index) if _count() > 0 else null

## Zoom and position are kept per image (saved, not undo steps).
func set_view(zoom : float, center : Vector2) -> void:
	if _count() == 0:
		return
	var entry : Dictionary = _project.reference_images[_index]
	entry.zoom = zoom
	entry.center = center
	_shown_images = _project.reference_images.duplicate(true) # Not a change to react to
	_project.need_save = true
	_view.queue_redraw()

func add_files(files : PackedStringArray) -> void:
	if _project == null:
		return
	for file in files:
		ReferenceImages.add_file(_project, file)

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

## Picking a color from the image: it goes to the current tool's color.
func pick(color : Color, done : bool) -> void:
	var tool := _color_tool()
	if tool:
		tool.set("drawing_color1", color)
		if done:
			tool.changed.emit()
	if done and _project:
		ReferenceImages.add_color(_project, color)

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

## Pasting an image while the pointer is over the panel.
func _input(event : InputEvent):
	if event is InputEventKey and event.pressed and !event.echo and event.keycode == KEY_V \
			and event.is_command_or_control_pressed() and _project \
			and get_global_rect().has_point(get_global_mouse_position()) and is_visible_in_tree():
		if DisplayServer.clipboard_has_image():
			var image := DisplayServer.clipboard_get_image()
			if image and !image.is_empty():
				ReferenceImages.add_image(_project, image)
				get_viewport().set_input_as_handled()

## The image, fitted then zoomed, with picking, zooming and panning.
class _ImageView extends Control:
	var panel
	var _panning := false
	var _picking := false

	func _draw():
		draw_rect(Rect2(Vector2.ZERO, size), VIEW_BACKGROUND)
		var texture : Texture2D = panel.current_texture()
		if texture:
			draw_texture_rect(texture, image_rect(), false)

	## Where the image is drawn in the view.
	func image_rect() -> Rect2:
		var texture : Texture2D = panel.current_texture()
		if texture == null:
			return Rect2()
		var entry : Dictionary = panel.current_entry()
		var image_size := Vector2(texture.get_size())
		var fit := minf(size.x / image_size.x, size.y / image_size.y)
		var shown := image_size * fit * float(entry.get("zoom", 1.0))
		var center : Vector2 = entry.get("center", Vector2(0.5, 0.5))
		return Rect2(size * 0.5 - center * shown, shown)

	func _gui_input(event : InputEvent):
		if panel.current_texture() == null:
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
				MOUSE_BUTTON_LEFT:
					if event.pressed and event.double_click:
						panel.set_view(1.0, Vector2(0.5, 0.5)) # Fit
					elif event.pressed and event.shift_pressed:
						_panning = true
					elif event.pressed:
						_picking = true
						_pick_at(event.position, false)
					else:
						if _picking:
							_pick_at(event.position, true)
						_picking = false
						_panning = false
					accept_event()
		elif event is InputEventMouseMotion:
			if _panning:
				_pan(event.relative)
				accept_event()
			elif _picking:
				_pick_at(event.position, false)
				accept_event()
		elif event is InputEventMagnifyGesture:
			_zoom_at(event.position, event.factor)
			accept_event()
		elif event is InputEventPanGesture:
			_pan(-event.delta * 8.0)
			accept_event()

	func _zoom_at(at : Vector2, factor : float):
		var entry : Dictionary = panel.current_entry()
		var rect := image_rect()
		var zoom : float = clampf(float(entry.get("zoom", 1.0)) * factor, 0.2, 40.0)
		var image_point := (at - rect.position) / rect.size # Stays under the pointer
		var new_size := rect.size * zoom / float(entry.get("zoom", 1.0))
		var new_position := at - image_point * new_size
		panel.set_view(zoom, (size * 0.5 - new_position) / new_size)

	func _pan(by : Vector2):
		var entry : Dictionary = panel.current_entry()
		var rect := image_rect()
		var center : Vector2 = entry.get("center", Vector2(0.5, 0.5)) - by / rect.size
		panel.set_view(float(entry.get("zoom", 1.0)), center.clamp(Vector2.ZERO, Vector2.ONE))

	func _pick_at(at : Vector2, done : bool):
		var image : Image = panel.current_image()
		var rect := image_rect()
		if image == null or !rect.has_point(at):
			return
		var pixel := Vector2i((at - rect.position) / rect.size * Vector2(image.get_size()))
		pixel = pixel.clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
		panel.pick(image.get_pixelv(pixel), done)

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
