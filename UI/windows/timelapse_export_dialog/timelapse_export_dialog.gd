extends PopupPanel

## File > Export Timelapse Video...: the video's length, frame rate, size, background, the hold on
## the finished picture and the format (see TimelapseExport). ask() returns {ok} plus
## TimelapseExport's options (without path).

signal answered(result : Dictionary)

## Length choices: seconds the drawing part lasts, 0: every recorded frame once.
const LENGTHS := [0.0, 10.0, 15.0, 30.0, 60.0]
const FPS_CHOICES := [24, 30, 60]
## Long sides offered (only those up to the recorded size, plus the recorded size itself).
const SIZES := [1080, 720, 480]

var _length : OptionButton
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
	var grid := GridContainer.new()
	grid.columns = 2
	_box.add_child(grid)
	_length = _option_row(grid, "Length:")
	for seconds in LENGTHS:
		_length.add_item("Every frame" if seconds == 0.0 else "%d seconds" % seconds)
	_fps = _option_row(grid, "Frame rate:")
	for fps in FPS_CHOICES:
		_fps.add_item("%d fps" % fps)
	_size = _option_row(grid, "Size:")
	_add_label(grid, "Background:")
	_background = ColorPickerButton.new()
	_background.color = Color.WHITE
	_background.edit_alpha = false
	_background.custom_minimum_size = Vector2(160, 28)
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
		option.connect("item_selected" if option is OptionButton else "toggled", func(_v): _update_length_info())
	_hold_end.value_changed.connect(func(_v): _update_length_info())
	popup_hide.connect(func(): if !_answered: _finish(false)) # Clicked outside: cancel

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
	_frame_count = Timelapse.frame_count(project)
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
	if TimelapseExport.ffmpeg_encoder() != "":
		_formats.append(TimelapseExport.FORMAT_MP4)
		_format.add_item("MP4 (H.264, for sharing)")
	_formats.append(TimelapseExport.FORMAT_AVI)
	_format.add_item("AVI (MJPEG)")
	# The last choices
	_length.selected = _last.get("length", 0)
	_fps.selected = _last.get("fps", 1)
	_size.selected = mini(_last.get("size", 0), _size.item_count - 1)
	_background.color = _last.get("background", Color.WHITE)
	_hold_end.value = _last.get("hold_end", 2.0)
	_finished_first.button_pressed = _last.get("finished_first", false)
	_format.selected = maxi(0, _formats.find(_last.get("format", _formats[0])))
	_update_length_info()
	popup_centered(Vector2i(get_contents_minimum_size()))
	var result : Dictionary = await answered
	return result

func _update_length_info() -> void:
	var fps : int = FPS_CHOICES[_fps.selected]
	var drawing : float = LENGTHS[_length.selected] if LENGTHS[_length.selected] > 0.0 else float(_frame_count) / fps
	var total : float = drawing + _hold_end.value + (1.0 if _finished_first.button_pressed else 0.0)
	_length_info.text = "The video lasts %.1f seconds" % total

func _finish(ok : bool) -> void:
	if _answered:
		return
	_answered = true
	_hold_end.apply() # A value still being typed counts
	_last = {"length": _length.selected, "fps": _fps.selected, "size": _size.selected,
		"background": _background.color, "hold_end": _hold_end.value,
		"finished_first": _finished_first.button_pressed, "format": _formats[_format.selected]}
	answered.emit({"ok": ok, "format": _formats[_format.selected], "fps": FPS_CHOICES[_fps.selected],
		"duration": LENGTHS[_length.selected], "hold_end": _hold_end.value,
		"finished_first": 1.0 if _finished_first.button_pressed else 0.0,
		"size": _sizes[_size.selected], "background": _background.color})
	hide()
	queue_free()
