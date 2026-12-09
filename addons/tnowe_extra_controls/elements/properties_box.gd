class_name PropertiesBox
extends VBoxContainer

## A form to input multiple values of different types. Supports numbers, strings, and options (as in [UnfoldedOptionButton])

signal value_changed(key : StringName, new_value : Variant)
signal vector2_changed(key : StringName, new_value : Vector2)
signal resource_changed(key : StringName, new_value : base_resource)
signal number_changed(key : StringName, new_value : float)
signal string_changed(key : StringName, new_value : String)
signal image_changed(key : StringName, new_value : String)
signal color_changed(key : StringName, new_value : Color)
signal bool_changed(key : StringName, new_value : bool)
signal button_pressed(key : StringName, new_value : Callable)

const UnfoldedOptionButton := preload("res://addons/tnowe_extra_controls/elements/unfolded_option_button.gd")

@export var _group_indent := 8.0

var _keys := {}
var _editors := []
var _group_stack := []

## Removes all property editors.
func clear():
	_keys.clear()
	_editors.clear()
	_group_stack.clear()
	for x in get_children():
		x.queue_free()

func update():
	var index = 0
	for key in _keys:
		#print(_keys[key])
		var editor = _editors[index]
		if _keys[key] is Callable: index += 1; continue
		if editor is CurvesEdit: editor.curves = _keys[key]; index += 1; continue
		if editor is ColorRampEdit: editor.gradient = _keys[key]; index += 1; continue
		if editor is ColorPickerButton: editor.color = _keys[key]; index += 1; continue
		if editor is ResourceEdit: index += 1;editor.current_resource = _keys[key]; editor._refresh(); continue
		if editor is ImageEdit: index += 1;editor.init(_keys[key]); continue
		if editor is OptionButton: editor.select(int(_keys[key])); index += 1; continue # (Before Button: it is one)
		if editor is Button: editor.button_pressed = _keys[key]; index += 1; continue
		if editor is SpinBox: editor.value = _keys[key]; index += 1; continue
		if editor is FloatEdit: editor.value = _keys[key]; index += 1; continue
		if editor is Vector2Edit: editor.value = _keys[key]; index += 1; continue
		if editor is LineEdit: editor.text = _keys[key]; index += 1; continue
		if editor is TextEdit: editor.text = _keys[key]; index += 1; continue
		if editor is RichTextLabel: editor.text = str(_keys[key]); index += 1; continue
		if editor is UnfoldedOptionButton: editor.value = _keys[key]; index += 1; continue
## Adds a [Button]. Retrieve the value with [method get_button].
func add_button(key : StringName, value : Callable):
	var editor = Button.new()
	editor.text = String(key).trim_suffix("_function").trim_suffix("_dialog").capitalize() # e.g. switch_color_function: "Switch Color"
	editor.pressed.connect(value)
	# Not through _on_button_pressed: pressed has no value to pass it (it failed on every press)
	_add_property_editor(key, value, editor, editor.pressed, _on_button_pressed, false)
## Adds a [CheckBox]. Retrieve the value with [method get_bool].
func add_bool(key : StringName, value : bool = false):
	var editor = CheckBox.new()
	editor.button_pressed = value
	_add_property_editor(key, value, editor, editor.toggled, _on_bool_changed)

func add_color(key : StringName, value : Color = Color.RED):
	var editor : ColorPickerButton = ColorDragButton.new() # Colors can be dragged between pickers and onto the canvas
	editor.color = value
	_add_property_editor(key, value, editor, editor.color_changed, _on_color_changed)

## Adds a color ramp editor (ColorRampEdit), under its name: it needs the whole width.
func add_gradient(key : StringName, value : Gradient):
	var editor := ColorRampEdit.new()
	editor.gradient = value
	_keys[key] = value
	_editors.append(editor)
	var box := VBoxContainer.new()
	var label := Label.new()
	label.text = String(key).replace("_", " ").capitalize()
	box.add_child(label)
	box.add_child(editor)
	_get_box().add_child(box)
	editor.gradient_changed.connect(func(gradient): value_changed.emit(key, gradient))

## Adds a curves editor (CurvesEdit, a LayerCurves value) under its name: it needs the whole width.
func add_curves(key : StringName, value : Dictionary):
	var editor := CurvesEdit.new()
	editor.curves = value
	_keys[key] = value
	_editors.append(editor)
	var box := VBoxContainer.new()
	var label := Label.new()
	label.text = String(key).replace("_", " ").capitalize()
	box.add_child(label)
	box.add_child(editor)
	_get_box().add_child(box)
	editor.curves_changed.connect(func(curves): value_changed.emit(key, curves))

func add_resource(key : StringName, value : base_resource):
	var editor : ResourceEdit = preload("res://UI/widgets/resource_edit/resource_edit.tscn").instantiate()
	editor.init(value)
	_add_property_editor(key, value, editor, editor.resource_changed, _on_resource_changed)

func add_image_edit(key : StringName, value : String):
	var editor : ImageEdit = preload("res://UI/widgets/image_edit/image_edit.tscn").instantiate()
	editor.init(value)
	_add_property_editor(key, value, editor, editor.image_path_changed, _on_image_changed)


func add_vector2(key : StringName, value : Vector2 = Vector2.ZERO, lock_aspect_key : StringName = "", lock_aspect_value : bool = false):
	var editor : Vector2Edit = preload("res://UI/widgets/vector2_edit/vector2_edit.tscn").instantiate()
	editor.value = value
	if lock_aspect_key != "":
		editor.lock_aspect = lock_aspect_value
		editor.lock_aspect_changed.connect(_on_bool_changed.bind(lock_aspect_key))
	_add_property_editor(key, value, editor, editor.value_changed, _on_vector2_changed)

## Adds a [SpinBox]. Retrieve the value with [method get_float] or [method get_int].
## If both [code]minvalue[/code] and [code]maxvalue[/code] are specified, also creates an [HSlider].
func add_int(key : StringName, value : int = 0, minvalue : int = -2147483648, maxvalue : int = 2147483648):
	add_float(key, value, minvalue, maxvalue, 1)

## Adds a [SpinBox]. Retrieve the value with [method get_float] or [method get_int].
## If both [code]minvalue[/code] and [code]maxvalue[/code] are specified, also creates an [HSlider].
func add_float(key : StringName, value : float = 0.0, minvalue : float = -2147483648.0, maxvalue : float = 2147483648.0, step : float = 0.1):
	var editor : FloatEdit = preload("res://UI/widgets/float_edit/float_edit.tscn").instantiate()
	var is_slider = minvalue > -2147483648 && maxvalue < 2147483648
	editor.step = step
	editor.allow_greater = true if not is_slider else false
	editor.allow_lesser = true if not is_slider else false
	editor.min_value = 0 if not is_slider else minvalue#minvalue
	editor.max_value = 100 if not is_slider else maxvalue#maxvalue
	editor.value = value
	_add_property_editor(key, value, editor, editor.value_changed, _on_number_changed)
#	if is_slider:
#		var box = HBoxContainer.new()
#		var slider = HSlider.new()
#		editor.get_parent().add_child(box)
#		editor.get_parent().remove_child(editor)
#		box.add_child(editor)
#		box.add_child(slider)
#
#		box.size_flags_horizontal = SIZE_EXPAND_FILL
#		slider.size_flags_horizontal = SIZE_EXPAND_FILL
#		slider.size_flags_vertical = SIZE_FILL
#		editor.size_flags_horizontal = SIZE_FILL
#
#		slider.value = value
#		slider.step = step
#		slider.min_value = minvalue
#		slider.max_value = maxvalue
#
#		slider.value_changed.connect(editor.set_value)
#		editor.value_changed.connect(slider.set_value)
#		slider.value_changed.connect(_on_number_changed.bind(key))

## Adds a [LineEdit]. Retrieve the value with [method get_string].
func add_string(key : StringName, value : String = ""):
	var editor = LineEdit.new()
	editor.text = value
	
	editor.connect("focus_exited", focus_lost.bind(key, editor))
	_add_property_editor(key, value, editor, editor.text_changed, _on_string_changed)

## A [LineEdit] with a ▾ button listing [param choices] (e.g. the installed fonts): pick one or
## type anything (a font file's path). [param empty_label]: the choice that empties the field.
func add_string_choices(key : StringName, value : String, choices : Array, empty_label := ""):
	add_string(key, value)
	var editor : LineEdit = _editors[_editors.size() - 1]
	var button := MenuButton.new()
	button.text = "▾"
	button.flat = false
	button.tooltip_text = "Choose from the list"
	var popup := button.get_popup()
	popup.max_size = Vector2i(0, 480) # Long lists scroll
	if empty_label != "":
		popup.add_item(empty_label)
	for choice in choices:
		popup.add_item(String(choice))
	popup.index_pressed.connect(func(index):
		var picked := "" if empty_label != "" and index == 0 else popup.get_item_text(index)
		editor.text = picked
		_on_string_changed(picked, key))
	editor.get_parent().add_child(button)

func focus_lost(key, editor):
	_on_string_changed(editor.text, key)

func add_label(key : StringName, value : String = ""):
	var editor = RichTextLabel.new()
	editor.text = value
	editor.fit_content = true
	editor.context_menu_enabled = true
	editor.selection_enabled = true
	_add_property_editor(key, value, editor, editor.child_entered_tree, _on_string_changed, false)



## Adds an [UnfoldedOptionButton]. Retrieve the value with [method get_option].
## Options are input as an array of strings.
func add_options(key : StringName, options : Array, default_value : int = 0, flags : bool = false):
	var editor = UnfoldedOptionButton.new()
	var options_cast : Array[String] = []
	options_cast.resize(options.size())
	for i in options.size():
		options_cast[i] = options[i]

	editor.flags = flags
	editor.options = options_cast
	editor.value = default_value
	_add_property_editor(key, default_value, editor, editor.value_changed, _on_number_changed)

## Adds a drop-down list ([OptionButton]) of options: for many options, where a row of buttons
## would be too wide. The value is the option's index.
func add_dropdown(key : StringName, options : Array, default_value : int = 0):
	var editor := OptionButton.new()
	for option in options:
		editor.add_item(String(option))
	editor.select(clampi(default_value, 0, options.size() - 1))
	editor.fit_to_longest_item = false
	editor.clip_text = true
	_add_property_editor(key, default_value, editor, editor.item_selected, _on_number_changed)

## Adds an [UnfoldedOptionButton]. Retrieve the value with [method get_option].
## Option names are retrieved from a Locale Prefix, appending a 0-based index then translating.
## If it's "format_", the options are "format_0", "format_1", "format_2"...
func add_options_locale(key : StringName, option_locale_prefix : String, option_count : int, default_value : int = 0, flags : bool = false):
	var options = []
	options.resize(option_count)
	for i in option_count:
		options[i] = option_locale_prefix + str(i)

	add_options(key, options, default_value, flags)

## Creates a foldable group to add properties into. Groups can be nested.
## To go back to adding properties in the group above, call [method end_group].
func add_group(label : String):
	var title = Button.new()
	var outer_box = VBoxContainer.new()
	var offset_box = HBoxContainer.new()
	var offset = Control.new()
	var inner_box = VBoxContainer.new()

	title.text = label
	title.toggle_mode = true
	title.button_pressed = true
	title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.icon = get_theme_icon("arrow", "Tree")
	title.toggled.connect(offset_box.set_visible)
	# The arrow points down while the group is open, sideways when it's folded
	title.toggled.connect(func(open : bool): title.icon = title.get_theme_icon("arrow" if open else "arrow_collapsed", "Tree"))
	offset_box.size_flags_horizontal = SIZE_EXPAND_FILL
	offset_box.add_theme_constant_override("separation", 0)
	offset.custom_minimum_size = Vector2(_group_indent, 0)
	inner_box.size_flags_horizontal = SIZE_EXPAND_FILL

	outer_box.add_child(title)
	outer_box.add_child(offset_box)
	offset_box.add_child(offset)
	offset_box.add_child(inner_box)
	_get_box().add_child.call_deferred(outer_box)

	_group_stack.append(inner_box)

## Ends the last group added by [method add_group].
func end_group():
	if _group_stack.size() >= 1:
		_group_stack.remove_at(_group_stack.size() - 1)

## Get a dictionary containing all keys and values.
func get_all() -> Dictionary:
	var result = {}
	for x in _keys:
		result[x.key] = get_value_at(x.value)

	return result

## Retrieve a value, whatever the type.
func get_value(key : StringName) -> Variant:
	return get_value_at(_keys[key])

## Retrieve a value of whatever type, from a property by its index in the box.
func get_value_at(index : int) -> Variant:
	var editor = _editors[index]
	if editor is ResourceEdit: return editor.current_resource
	if editor is ImageEdit: return editor.image_path
	if editor is OptionButton: return editor.selected
	if editor is Button: return editor.pressed
	if editor is SpinBox: return editor.value
	if editor is FloatEdit: return editor.value
	if editor is LineEdit: return editor.text
	if editor is TextEdit: return editor.text
	if editor is RichTextLabel: return editor.text
	if editor is UnfoldedOptionButton: return editor.value
	return null


func get_button(key : StringName) -> bool:
	var editor = _editors[_keys[key]]
	return editor.pressed

## Retrieve a boolean.
func get_bool(key : StringName) -> bool:
	var editor = _editors[_keys[key]]
	return editor.pressed

## Retrieve a number.
func get_resource(key : StringName) -> base_resource:
	var editor = _editors[_keys[key]]
	return editor.current_resource

## Retrieve a number.
func get_vector2(key : StringName) -> Vector2:
	var editor = _editors[_keys[key]]
	return editor.value

## Retrieve a number or option.
func get_int(key : StringName) -> int:
	var editor = _editors[_keys[key]]
	if editor is SpinBox:
		return editor.value

	elif editor is UnfoldedOptionButton:
		return editor.value

	return 0

## Retrieve a number.
func get_float(key : StringName) -> float:
	var editor = _editors[_keys[key]]
	return editor.value

## Retrieve a string.
func get_string(key : StringName) -> String:
	var editor = _editors[_keys[key]]
	if editor is LineEdit:
		return editor.text

	elif editor is TextEdit:
		return editor.text

	return ""

## Retrieve an option as an integer number.
func get_option(key : StringName) -> int:
	return get_int(key)


func _get_box() -> Control:
	if _group_stack.size() == 0:
		return self

	else:
		return _group_stack[_group_stack.size() - 1]


func _add_property_editor(key : StringName, value, editor : Control, editor_signal : Signal, signal_handler : Callable, editable:bool=true):
	_keys[key] = value
	_editors.append(editor)

	var box = HBoxContainer.new()
	var label = Label.new()
	label.text = String(key).trim_suffix("_function").trim_suffix("_dialog").replace("_", " ").capitalize()
	label.clip_text = true
	label.size_flags_vertical = 0
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	editor.size_flags_horizontal = SIZE_EXPAND_FILL

	box.add_child(label)
	box.add_child(editor)
	_get_box().add_child(box)
	if editable:
		editor_signal.connect(signal_handler.bind(key))

func _on_vector2_changed(value : Vector2, key : StringName):
	vector2_changed.emit(key, value)
	value_changed.emit(key, value)

func _on_resource_changed(value : base_resource, key : StringName):
	resource_changed.emit(key, value)
	value_changed.emit(key, value)

func _on_image_changed(value : String, key : StringName):
	image_changed.emit(key, value)
	value_changed.emit(key, value)

func _on_number_changed(value : float, key : StringName):
	number_changed.emit(key, value)
	value_changed.emit(key, value)


func _on_string_changed(value : String, key : StringName):
	string_changed.emit(key, value)
	value_changed.emit(key, value)

func _on_color_changed(value : Color, key : StringName):
	color_changed.emit(key, value)
	value_changed.emit(key, value)

func _on_bool_changed(value : bool, key : StringName):
	bool_changed.emit(key, value)
	value_changed.emit(key, value)

func _on_button_pressed(value : Callable, key : StringName):
	button_pressed.emit(key, value)
	value_changed.emit(key, value)
