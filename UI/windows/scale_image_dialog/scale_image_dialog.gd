extends PopupPanel

## Image > Scale Image...: the new size in pixels or percent (kept in proportion unless unticked) and
## how pixels are resampled. ask() returns {ok, size, interpolation}.

signal answered(result : Dictionary)

const INTERPOLATION_LABELS := ["Nearest (hard pixel edges)", "Bilinear", "Cubic", "Lanczos (sharpest when shrinking)"]

var _old_size := Vector2.ONE
var _width : SpinBox
var _height : SpinBox
var _percent : SpinBox
var _keep : CheckBox
var _interpolation : OptionButton
var _answered := false
## A field being set from another: don't update the others back.
var _updating := false

## The last choice, for the next time (pixel art stays nearest).
static var _last_interpolation := 1

func _init() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	var heading := Label.new()
	heading.text = "Scale Image"
	heading.add_theme_font_size_override("font_size", 18)
	box.add_child(heading)
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	_width = _spin_row(grid, "Width:", 1, 16384, 1, " px")
	_height = _spin_row(grid, "Height:", 1, 16384, 1, " px")
	_percent = _spin_row(grid, "Scale:", 0.01, 10000, 0.01, " %")
	grid.add_child(Control.new())
	_keep = CheckBox.new()
	_keep.text = "Keep proportions"
	_keep.button_pressed = true
	grid.add_child(_keep)
	var label := Label.new()
	label.text = "Resample:"
	grid.add_child(label)
	_interpolation = OptionButton.new()
	for item in INTERPOLATION_LABELS:
		_interpolation.add_item(item)
	grid.add_child(_interpolation)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(buttons)
	var ok := Button.new()
	ok.text = "Scale"
	buttons.add_child(ok)
	var cancel := Button.new()
	cancel.text = "Cancel"
	buttons.add_child(cancel)
	ok.pressed.connect(func(): _finish(true))
	cancel.pressed.connect(func(): _finish(false))
	_width.value_changed.connect(_on_width_changed)
	_height.value_changed.connect(_on_height_changed)
	_percent.value_changed.connect(_on_percent_changed)
	_keep.toggled.connect(func(on): if on: _on_width_changed(_width.value))
	popup_hide.connect(func(): if !_answered: _finish(false)) # Clicked outside: cancel

func _spin_row(grid : GridContainer, text : String, min_value : float, max_value : float, step : float, suffix : String) -> SpinBox:
	var label := Label.new()
	label.text = text
	grid.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = step
	spin.suffix = suffix
	spin.custom_minimum_size.x = 160
	spin.select_all_on_focus = true
	grid.add_child(spin)
	return spin

## Shows the dialog for a canvas of [param canvas_size] and waits for the answer.
func ask(canvas_size : Vector2) -> Dictionary:
	title = "Scale Image"
	_old_size = canvas_size.max(Vector2.ONE)
	_updating = true
	_width.value = canvas_size.x
	_height.value = canvas_size.y
	_percent.value = 100
	_updating = false
	_interpolation.selected = _last_interpolation
	popup_centered(Vector2i(get_contents_minimum_size()))
	_width.get_line_edit().grab_focus()
	var result : Dictionary = await answered
	return result

func _on_width_changed(value : float) -> void:
	if _updating:
		return
	_updating = true
	var ratio := value / _old_size.x
	if _keep.button_pressed:
		_height.value = roundf(_old_size.y * ratio)
		_percent.value = ratio * 100.0
	_updating = false

func _on_height_changed(value : float) -> void:
	if _updating:
		return
	_updating = true
	var ratio := value / _old_size.y
	if _keep.button_pressed:
		_width.value = roundf(_old_size.x * ratio)
		_percent.value = ratio * 100.0
	_updating = false

func _on_percent_changed(value : float) -> void:
	if _updating:
		return
	_updating = true
	_width.value = roundf(_old_size.x * value / 100.0)
	_height.value = roundf(_old_size.y * value / 100.0)
	_updating = false

func _finish(ok : bool) -> void:
	if _answered:
		return
	_answered = true
	_last_interpolation = _interpolation.selected
	# A value still being typed counts
	for spin in [_width, _height]:
		spin.apply()
	answered.emit({"ok": ok, "size": Vector2(_width.value, _height.value),
		"interpolation": ImageTransforms.INTERPOLATIONS[_interpolation.selected]})
	hide()
	queue_free()
