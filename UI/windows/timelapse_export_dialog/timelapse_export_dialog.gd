extends PopupPanel

## File > Export Timelapse Video...: the video's length, frame rate, size, background, the hold on
## the finished picture and the format (see TimelapseExport). ask() returns {ok} plus
## TimelapseExport's options (without path). A preview at the top plays what the video will be (the
## same frame plan, frame rate, holds and background), with play / pause and a scrubber.

signal answered(result : Dictionary)

## Length choices: seconds the drawing part lasts, 0: every recorded frame once.
const LENGTHS := [0.0, 10.0, 15.0, 30.0, 60.0]
const FPS_CHOICES := [24, 30, 60]
## Long sides offered (only those up to the recorded size, plus the recorded size itself).
const SIZES := [1080, 720, 480]

var _length : OptionButton
## Seconds for the "Custom" length, and its row's label (both shown only with Custom).
var _custom_length : SpinBox
var _custom_label : Label
var _fps : OptionButton
var _size : OptionButton
var _sizes : Array = [] # The long side of each size item (0: as recorded)
var _background : ColorPickerButton
var _hold_end : SpinBox
var _finished_first : CheckBox
var _format : OptionButton
var _formats : Array = []
var _info : Label
var _length_info : Label
var _frame_count := 0
var _answered := false
var _box : VBoxContainer
var _project : Project
## The preview: the background color, the frame shown in it, the controls.
var _preview_back : ColorRect
var _preview : TextureRect
var _play : Button
var _scrub : HSlider
var _time_label : Label
## The output frames as TimelapseExport.plan gives them, and where each item starts.
var _plan : Array = []
var _plan_starts := PackedInt32Array()
var _plan_total := 0
var _time := 0.0 # Seconds into the video
var _playing := true
var _shown_frame := -1 # The recorded frame in the preview
## Longest sides of the preview, in pixels.
const PREVIEW_MAX := Vector2(420, 240)

## The last choices, for the next time.
static var _last := {}

func _init() -> void:
	_box = VBoxContainer.new()
	add_child(_box)
	var heading := Label.new()
	heading.text = "Export Timelapse Video"
	heading.add_theme_font_size_override("font_size", 18)
	_box.add_child(heading)
	_info = Label.new()
	_box.add_child(_info)
	_build_preview()
	var grid := GridContainer.new()
	grid.columns = 2
	_box.add_child(grid)
	_length = _option_row(grid, "Length:")
	for seconds in LENGTHS:
		_length.add_item("Every frame" if seconds == 0.0 else "%d seconds" % seconds)
	_length.add_item("Custom")
	_add_label(grid, "Seconds:")
	_custom_label = grid.get_child(grid.get_child_count() - 1)
	_custom_length = SpinBox.new()
	_custom_length.min_value = 1
	_custom_length.max_value = 1800
	_custom_length.step = 0.5
	_custom_length.value = 20
	_custom_length.suffix = " s"
	_custom_length.select_all_on_focus = true
	grid.add_child(_custom_length)
	_fps = _option_row(grid, "Frame rate:")
	for fps in FPS_CHOICES:
		_fps.add_item("%d fps" % fps)
	_size = _option_row(grid, "Size:")
	_add_label(grid, "Background:")
	_background = ColorPickerButton.new()
	_background.color = Color.WHITE
	_background.edit_alpha = false
	_background.custom_minimum_size = Vector2(160, 28)
	_background.color_changed.connect(func(color : Color): _preview_back.color = color)
	grid.add_child(_background)
	_add_label(grid, "Hold the end:")
	_hold_end = SpinBox.new()
	_hold_end.min_value = 0
	_hold_end.max_value = 60
	_hold_end.step = 0.5
	_hold_end.value = 2
	_hold_end.suffix = " s"
	_hold_end.select_all_on_focus = true
	grid.add_child(_hold_end)
	grid.add_child(Control.new())
	_finished_first = CheckBox.new()
	_finished_first.text = "Show the finished picture first"
	grid.add_child(_finished_first)
	_format = _option_row(grid, "Format:")
	_length_info = Label.new()
	_length_info.modulate.a = 0.7
	_box.add_child(_length_info)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	_box.add_child(buttons)
	var ok := Button.new()
	ok.text = "Export..."
	buttons.add_child(ok)
	var cancel := Button.new()
	cancel.text = "Cancel"
	buttons.add_child(cancel)
	ok.pressed.connect(func(): _finish(true))
	cancel.pressed.connect(func(): _finish(false))
	for option in [_length, _fps, _finished_first]:
		option.connect("item_selected" if option is OptionButton else "toggled", func(_v): _options_changed())
	_hold_end.value_changed.connect(func(_v): _options_changed())
	_custom_length.value_changed.connect(func(_v): _options_changed())
	popup_hide.connect(func(): if !_answered: _finish(false)) # Clicked outside: cancel

func _build_preview() -> void:
	_preview_back = ColorRect.new()
	_preview_back.color = Color.WHITE
	_preview_back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(_preview_back)
	_preview = TextureRect.new()
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED # Earlier canvas shapes: bars
	_preview_back.add_child(_preview)
	var controls := HBoxContainer.new()
	_box.add_child(controls)
	_play = Button.new()
	_play.custom_minimum_size.x = 64
	_play.pressed.connect(func(): _set_playing(!_playing))
	controls.add_child(_play)
	_scrub = HSlider.new()
	_scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scrub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_scrub.step = 1
	_scrub.value_changed.connect(func(value : float): # Dragged: show that frame, paused
		_set_playing(false)
		_time = value / _current_fps()
		_show_output_frame(int(value)))
	controls.add_child(_scrub)
	_time_label = Label.new()
	_time_label.custom_minimum_size.x = 96
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	controls.add_child(_time_label)
	_set_playing(true)

func _set_playing(on : bool) -> void:
	_playing = on
	_play.text = "Pause" if on else "Play"
	if on and _plan_total > 0 and int(_time * _current_fps()) >= _plan_total - 1:
		_time = 0.0 # At the end: from the start again

func _current_fps() -> int:
	return FPS_CHOICES[_fps.selected] if _fps and _fps.selected >= 0 else 30

func _process(delta : float) -> void:
	if !visible or _plan_total == 0 or !_playing:
		return
	_time += delta
	var frame := int(_time * _current_fps())
	if frame >= _plan_total: # Loops
		_time = 0.0
		frame = 0
	_scrub.set_value_no_signal(frame)
	_show_output_frame(frame)

## Shows the recorded frame that output frame [param frame] is made of.
func _show_output_frame(frame : int) -> void:
	_time_label.text = "%.1f / %.1f s" % [float(frame) / _current_fps(), float(_plan_total) / _current_fps()]
	var item := _plan_starts.bsearch(frame, false) - 1 # The last item starting at or before it
	if item < 0 or item >= _plan.size():
		return
	var index : int = _plan[item][0]
	if index == _shown_frame:
		return
	var image := Timelapse.load_frame(_project, index)
	if image == null:
		return
	_shown_frame = index
	if _preview.texture is ImageTexture and Vector2i(_preview.texture.get_size()) == image.get_size():
		(_preview.texture as ImageTexture).update(image)
	else:
		_preview.texture = ImageTexture.create_from_image(image)

func _add_label(grid : GridContainer, text : String) -> void:
	var label := Label.new()
	label.text = text
	grid.add_child(label)

func _option_row(grid : GridContainer, text : String) -> OptionButton:
	_add_label(grid, text)
	var option := OptionButton.new()
	option.custom_minimum_size.x = 160
	grid.add_child(option)
	return option

## Shows the dialog for [param project] and waits for the answer.
func ask(project : Project) -> Dictionary:
	title = "Export Timelapse Video"
	_project = project
	_frame_count = Timelapse.frame_count(project)
	var last := Timelapse.load_frame(project, _frame_count)
	var shape := Vector2(last.get_size()) if last else project.canvas_size
	var fit := minf(PREVIEW_MAX.x / shape.x, PREVIEW_MAX.y / shape.y)
	_preview_back.custom_minimum_size = (shape * fit).round()
	var recorded := Timelapse.frame_size(project.canvas_size)
	_info.text = "%d frames recorded (%.1f MB)" % [_frame_count, Timelapse.size_on_disk(project) / 1048576.0]
	_size.clear()
	_sizes = [0]
	_size.add_item("As recorded (%d × %d)" % [recorded.x, recorded.y])
	for side in SIZES:
		if side < maxi(recorded.x, recorded.y):
			_sizes.append(side)
			_size.add_item("%d px long side" % side)
	_format.clear()
	_formats = []
	if TimelapseExport.mp4_encoder() != "":
		_formats.append(TimelapseExport.FORMAT_MP4)
		_format.add_item("MP4 (H.264, for sharing)")
	_formats.append(TimelapseExport.FORMAT_AVI)
	_format.add_item("AVI (MJPEG)")
	# The last choices
	_length.selected = _last.get("length", 0)
	_custom_length.value = _last.get("custom_length", 20.0)
	_fps.selected = _last.get("fps", 1)
	_size.selected = mini(_last.get("size", 0), _size.item_count - 1)
	_background.color = _last.get("background", Color.WHITE)
	_preview_back.color = _background.color
	_hold_end.value = _last.get("hold_end", 2.0)
	_finished_first.button_pressed = _last.get("finished_first", false)
	_format.selected = maxi(0, _formats.find(_last.get("format", _formats[0])))
	_options_changed()
	popup_centered(Vector2i(get_contents_minimum_size()))
	var result : Dictionary = await answered
	return result

## Seconds the drawing part lasts: the chosen length, the custom seconds, 0 for every frame.
func _duration() -> float:
	if _length.selected >= LENGTHS.size():
		return _custom_length.value
	return LENGTHS[_length.selected]

func _options_changed() -> void:
	var custom := _length.selected >= LENGTHS.size()
	_custom_label.visible = custom
	_custom_length.visible = custom
	if is_inside_tree() and visible: # The dialog fits its rows
		reset_size()
	var fps : int = FPS_CHOICES[_fps.selected]
	_plan = TimelapseExport.plan(_frame_count, fps, _duration(), _hold_end.value,
		1.0 if _finished_first.button_pressed else 0.0)
	_plan_starts = PackedInt32Array()
	_plan_total = 0
	for item in _plan:
		_plan_starts.append(_plan_total)
		_plan_total += item[1]
	_scrub.max_value = maxi(0, _plan_total - 1)
	var frame := mini(int(_time * fps), maxi(0, _plan_total - 1))
	_scrub.set_value_no_signal(frame)
	_shown_frame = -1 # The same moment may be another frame now
	if _project:
		_show_output_frame(frame)
	var drawing : float = _duration() if _duration() > 0.0 else float(_frame_count) / fps
	var total : float = drawing + _hold_end.value + (1.0 if _finished_first.button_pressed else 0.0)
	_length_info.text = "The video lasts %.1f seconds" % total

func _finish(ok : bool) -> void:
	if _answered:
		return
	_answered = true
	_hold_end.apply() # A value still being typed counts
	_custom_length.apply()
	_last = {"length": _length.selected, "custom_length": _custom_length.value, "fps": _fps.selected, "size": _size.selected,
		"background": _background.color, "hold_end": _hold_end.value,
		"finished_first": _finished_first.button_pressed, "format": _formats[_format.selected]}
	answered.emit({"ok": ok, "format": _formats[_format.selected], "fps": FPS_CHOICES[_fps.selected],
		"duration": _duration(), "hold_end": _hold_end.value,
		"finished_first": 1.0 if _finished_first.button_pressed else 0.0,
		"size": _sizes[_size.selected], "background": _background.color})
	hide()
	queue_free()
