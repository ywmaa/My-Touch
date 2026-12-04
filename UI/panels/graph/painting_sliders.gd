class_name PaintingSliders
extends PanelContainer

## Painting mode: the current tool's brush size and strength as two vertical sliders on the left
## of the canvas (what F and Shift+F change). Shown only in painting mode, with a brush tool.

## The biggest brush size (the brush tool's limit).
const MAX_SIZE := 1024.0

var size_slider : VSlider
var strength_slider : VSlider
var size_label : Label
var strength_label : Label
var _dragging : bool = false

func _init():
	var touch := OS.get_name() == "Android" or OS.get_name() == "iOS"
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.1, 0.1, 0.1, 0.6)
	background.set_corner_radius_all(10)
	background.set_content_margin_all(6)
	add_theme_stylebox_override("panel", background)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var slider_size := Vector2(40, 200) if touch else Vector2(26, 150)
	size_label = _label(box)
	# Size goes along a curve (1 at the bottom, MAX_SIZE at the top) so small sizes get room too
	size_slider = _slider(box, 0.0, 1.0, 0.001, slider_size, "Brush size")
	var gap := HSeparator.new() # Without it the two tracks read as one
	gap.custom_minimum_size.y = 18
	box.add_child(gap)
	strength_slider = _slider(box, 0.0, 100.0, 1.0, slider_size, "Strength (opacity)")
	strength_label = _label(box)
	size_slider.value_changed.connect(_on_size_changed)
	strength_slider.value_changed.connect(_on_strength_changed)
	ToolsManager.canvas_overlays.append(self)
	visible = false

func _label(parent : Control) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 12)
	parent.add_child(label)
	return label

func _slider(parent : Control, min_value : float, max_value : float, step : float, min_size : Vector2, tip : String) -> VSlider:
	var slider := VSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = min_size
	slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = tip
	slider.focus_mode = Control.FOCUS_NONE # Keys stay with the canvas (F, B, undo...)
	slider.drag_started.connect(func(): _dragging = true)
	slider.drag_ended.connect(func(_changed): _dragging = false; _notify_tool())
	parent.add_child(slider)
	return slider

func _exit_tree():
	ToolsManager.canvas_overlays.erase(self)

func _tool() -> ToolBase:
	var tool := ToolsManager.current_tool
	return tool if tool and "brushsize" in tool and "opacity" in tool else null

func _process(_delta):
	var tool := _tool()
	visible = ToolsManager.painting_mode and tool != null
	if !visible:
		return
	if !_dragging: # Follow changes made elsewhere (F, the drawer, presets)
		size_slider.set_value_no_signal(log(maxf(tool.brushsize, 1.0)) / log(MAX_SIZE))
		strength_slider.set_value_no_signal(tool.opacity * 100.0)
	size_label.text = str(int(tool.brushsize))
	strength_label.text = "%d%%" % int(round(tool.opacity * 100.0))

func _on_size_changed(value : float):
	var tool := _tool()
	if tool:
		tool.brushsize = maxf(1.0, round(pow(MAX_SIZE, value)))
		if !_dragging:
			_notify_tool()

func _on_strength_changed(value : float):
	var tool := _tool()
	if tool:
		tool.opacity = value / 100.0
		if !_dragging:
			_notify_tool()

## The tool settings refresh once the slider is let go, not on every step.
func _notify_tool():
	var tool := _tool()
	if tool:
		tool.changed.emit()
