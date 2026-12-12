class_name PalettePanel
extends PanelContainer

## Palette panel: swatches to paint with (MTPalette). Shows the app's palette (the same in every
## project) or the current project's (saved with it, changed with undo). Click a swatch to use it
## as color 1; right-click (or hold on a touch screen) for color 2, moving and removing it. + adds
## the current color 1; dropping a color on the panel adds it; swatches drag like any color (onto
## the canvas, a color picker or the toolbar colors). Hovering a swatch: Ctrl+C copies its color,
## Delete removes it. "Palette effect" constrains the active layer to these colors (a Palette node).

const SWATCH_SIZE := 28.0
const HOLD_SECONDS := 0.5

var _scope : OptionButton
var _add : Button
var _effect : Button
var _flow : HFlowContainer
var _hint : Label
var _menu : PopupMenu
var _menu_index := -1
## What the swatches show, to rebuild them only when it changes.
var _shown : Array = []

func _ready():
	custom_minimum_size = Vector2(160, 90)
	var box := VBoxContainer.new()
	add_child(box)
	var bar := HBoxContainer.new()
	box.add_child(bar)
	_scope = OptionButton.new()
	_scope.add_item("App palette")
	_scope.add_item("Project palette")
	_scope.tooltip_text = "Which palette: the app's (the same in every project) or this project's own (saved with it)"
	_scope.selected = clampi(int(mt_globals.get_config("palette_scope")), 0, 1)
	_scope.item_selected.connect(func(index): mt_globals.set_config("palette_scope", index))
	_scope.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scope.clip_text = true
	bar.add_child(_scope)
	_add = Button.new()
	_add.text = "+"
	_add.tooltip_text = "Add color 1 to the palette"
	_add.pressed.connect(_add_color_1)
	bar.add_child(_add)
	_effect = Button.new()
	_effect.text = "Effect"
	_effect.tooltip_text = "Palette effect: constrain the active layer's colors to this palette (adds a Palette node, editable later)"
	_effect.pressed.connect(_add_effect)
	bar.add_child(_effect)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_flow = HFlowContainer.new()
	_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flow.add_theme_constant_override("h_separation", 2)
	_flow.add_theme_constant_override("v_separation", 2)
	scroll.add_child(_flow)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 12)
	_hint.modulate = Color(1, 1, 1, 0.5)
	box.add_child(_hint)
	_menu = PopupMenu.new()
	_menu.add_item("Use as color 1", 0)
	_menu.add_item("Use as color 2", 1)
	_menu.add_separator()
	_menu.add_item("Move left", 2)
	_menu.add_item("Move right", 3)
	_menu.add_separator()
	_menu.add_item("Remove", 4)
	_menu.id_pressed.connect(_on_menu)
	add_child(_menu)

func scope() -> int:
	return _scope.selected

func _process(_delta):
	if !is_visible_in_tree():
		return
	var project : Project = ProjectsManager.current_project
	var needs_project := scope() == MTPalette.SCOPE.PROJECT and project == null
	var colors := MTPalette.colors(scope())
	var key : Array = [scope(), project, colors]
	if key == _shown:
		return
	_shown = key
	_add.disabled = needs_project
	_effect.disabled = colors.is_empty() or project == null
	for child in _flow.get_children():
		child.queue_free()
	for i in colors.size():
		var swatch := _Swatch.new()
		swatch.panel = self
		swatch.index = i
		swatch.color = colors[i]
		_flow.add_child(swatch)
	if needs_project:
		_hint.text = "No project open."
	elif colors.is_empty():
		_hint.text = "Empty: + adds color 1, or drop a color here."
	else:
		_hint.text = ""

## The tool whose colors the swatches set (the current one, or the last one with colors).
func _color_tool() -> ToolBase:
	var tool := ToolsManager.current_tool
	if tool != null and "drawing_color1" in tool:
		return tool
	return ToolsManager.last_color_tool

func use(index : int, second := false) -> void:
	var colors := MTPalette.colors(scope())
	var tool := _color_tool()
	if tool == null or index < 0 or index >= colors.size():
		return
	var property := "drawing_color2" if second and "drawing_color2" in tool else "drawing_color1"
	tool.set(property, colors[index])
	tool.changed.emit()

func _add_color_1() -> void:
	var tool := _color_tool()
	if tool:
		MTPalette.add(scope(), tool.get("drawing_color1"))

func _add_effect() -> void:
	var project : Project = ProjectsManager.current_project
	var layer : base_layer = project.layers_container.get_active_layer() if project else null
	if layer:
		layer.add_effect("palette", MTPalette.to_text(MTPalette.colors(scope())))

func open_menu(index : int, at : Vector2) -> void:
	_menu_index = index
	var count := MTPalette.colors(scope()).size()
	_menu.set_item_disabled(_menu.get_item_index(2), index <= 0)
	_menu.set_item_disabled(_menu.get_item_index(3), index >= count - 1)
	_menu.popup(Rect2i(Vector2i(at), Vector2i.ZERO))

func _on_menu(id : int) -> void:
	match id:
		0: use(_menu_index)
		1: use(_menu_index, true)
		2: MTPalette.move(scope(), _menu_index, _menu_index - 1)
		3: MTPalette.move(scope(), _menu_index, _menu_index + 1)
		4: MTPalette.remove(scope(), _menu_index)

func _can_drop_data(_at_position : Vector2, data) -> bool:
	return ColorDrag.is_color(data) and !(scope() == MTPalette.SCOPE.PROJECT and ProjectsManager.current_project == null)

func _drop_data(_at_position : Vector2, data) -> void:
	MTPalette.add(scope(), data)

## One color: click uses it, right-click or a long press opens its menu, drags like any color.
class _Swatch extends Control:
	var panel : PalettePanel
	var index : int
	var color : Color
	var _held := -1.0 # Seconds a touch has been held, -1 when not
	var _held_at := Vector2.ZERO

	func _ready():
		custom_minimum_size = Vector2.ONE * PalettePanel.SWATCH_SIZE
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "#%s: click to use it as color 1, right-click (hold) for more, drag it onto the canvas or a color" % color.to_html(color.a < 1.0)

	func _draw():
		var rect := Rect2(Vector2.ONE, size - Vector2.ONE * 2.0)
		if color.a < 1.0: # Checker behind see-through colors
			draw_rect(rect, Color(0.8, 0.8, 0.8))
			draw_rect(Rect2(rect.position, rect.size * 0.5), Color(0.5, 0.5, 0.5))
			draw_rect(Rect2(rect.position + rect.size * 0.5, rect.size * 0.5), Color(0.5, 0.5, 0.5))
		draw_rect(rect, color)
		draw_rect(rect, Color(0, 0, 0, 0.5), false, 1.0)

	func _process(delta):
		if _held < 0.0:
			return
		_held += delta
		if _held >= PalettePanel.HOLD_SECONDS:
			_held = -1.0
			panel.open_menu(index, get_screen_transform() * _held_at)

	func _gui_input(event : InputEvent):
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				panel.open_menu(index, get_screen_transform() * event.position)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed:
					if event.device == InputEvent.DEVICE_ID_EMULATION: # A finger: hold for the menu
						_held = 0.0
						_held_at = event.position
				else:
					var was_held := _held
					_held = -1.0
					if was_held != -1.0 or event.device != InputEvent.DEVICE_ID_EMULATION:
						panel.use(index)
					accept_event()
		elif event is InputEventMouseMotion and _held >= 0.0 and event.position.distance_to(_held_at) > 8.0:
			_held = -1.0 # Dragging, not holding

	func _get_drag_data(_at_position : Vector2):
		_held = -1.0
		return ColorDrag.begin(self, color)

	func _can_drop_data(_at_position : Vector2, data) -> bool:
		return ColorDrag.is_color(data)

	func _drop_data(_at_position : Vector2, data) -> void:
		MTPalette.add(panel.scope(), data)

	## Hovering: Ctrl+C copies the color, Delete removes it.
	func _input(event : InputEvent):
		if !is_visible_in_tree() or !get_global_rect().has_point(get_global_mouse_position()):
			return
		if event is InputEventKey and event.pressed and !event.echo and event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
			MTPalette.remove(panel.scope(), index)
			get_viewport().set_input_as_handled()
			return
		ColorDrag.handle_copy_paste(self, event, func(): return color, func(pasted : Color): MTPalette.add(panel.scope(), pasted))
