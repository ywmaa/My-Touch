extends ScrollContainer


@onready var tree : FlowContainer = $PanelContainer/ToolButtons
var has_focus
## The tool buttons' size (UI pixels), the bar is a bit thicker. See apply_layout.
var button_size : float = auto_button_size()
## A row along the top or bottom of the canvas view, else a column beside it.
var horizontal : bool = false
## Pressed to hide the toolbar (the canvas view shows an arrow to bring it back).
signal hide_pressed
var _box : BoxContainer
var _tool_colors : ToolColors
var _hide_button : ToolbarArrow
var _tool_button_scene: PackedScene = preload("res://UI/panels/tools bar/ToolButton.tscn")
func _ready():
	_add_tool_colors()
	create_menu(ToolsManager.TOOLS, ToolsManager, tree)
	apply_layout(false, 0.0, Vector2.LEFT)
	ToolsManager.connect("tool_changed", selected_tool_changed)
	self.connect("mouse_entered",_on_mouse_entered)
	self.connect("mouse_exited",_on_mouse_exited)

## The current tool's colors after the tool buttons, then the hide arrow. Not inside the buttons
## container: its children are matched to ToolsManager.TOOLS by index.
func _add_tool_colors():
	var holder : Container = tree.get_parent()
	_box = BoxContainer.new()
	holder.remove_child(tree)
	_box.add_child(tree)
	_tool_colors = ToolColors.new()
	_box.add_child(_tool_colors)
	_hide_button = ToolbarArrow.new()
	_hide_button.flat = true
	_hide_button.tooltip_text = "Hide the toolbar (the arrow at the edge of the canvas shows it again)"
	_hide_button.pressed.connect(hide_pressed.emit)
	_box.add_child(_hide_button)
	holder.add_child(_box)
	tree.owner = self # Lost when moved, the tool buttons size themselves from it

func create_menu(menu_def : Array, object, menu:FlowContainer):
	for child in menu.get_children():
		child.queue_free()
	for i in menu_def.size():
		var menu_item_name = menu_def[i].tool_name
		var menu_item_tip = menu_def[i].tool_desc
		var icon = menu_def[i].tool_icon
		var _shortcut = 0
		if menu_def[i].tool_button_shortcut != "":
			for s in menu_def[i].tool_button_shortcut.split("+"):
				if s == "Alt":
					_shortcut |= KEY_MASK_ALT
				elif s == "Control":
					#replace with KEY_MASK_CMD_OR_CTRL
					_shortcut |= KEY_MASK_CTRL
				elif s == "Shift":
					_shortcut |= KEY_MASK_SHIFT
				else:
					_shortcut |= OS.find_keycode_from_string(s)

		var tool_button : BaseButton = _tool_button_scene.instantiate()
		tool_button.name = menu_item_name
		tool_button.get_node("Background").modulate = ToolsManager.selected_tool_color
		tool_button.get_node("Icon").texture = icon
		tool_button.tooltip_text = menu_item_tip
		menu.add_child(tool_button)
		tool_button.connect("pressed", on_menu_item_pressed.bind(menu_def, object, i))
		tool_button.gui_input.connect(_on_tool_button_input.bind(menu_def[i]))
## The buttons' size when the preference is 0: finger-sized on phones.
static func auto_button_size() -> float:
	return 72.0 if OS.get_name() == "Android" or OS.get_name() == "iOS" else 32.0

## Lays the bar out as a row (horizontal) or a column, with buttons of that size (0: automatic).
## toward_edge: the canvas view's edge the bar is on, where the hide arrow points.
func apply_layout(p_horizontal : bool, p_button_size : float, toward_edge : Vector2) -> void:
	horizontal = p_horizontal
	button_size = p_button_size if p_button_size > 0.0 else auto_button_size()
	var thickness := roundf(button_size / 0.75)
	custom_minimum_size = Vector2(36.0, thickness) if horizontal else Vector2(thickness, 36.0)
	size_flags_horizontal = Control.SIZE_FILL
	size_flags_vertical = Control.SIZE_FILL
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if horizontal else ScrollContainer.SCROLL_MODE_AUTO
	tree.vertical = horizontal # A row: the buttons fill columns as tall as the bar, one button each
	_box.vertical = !horizontal
	_tool_colors.horizontal = horizontal
	for button in tree.get_children():
		if button is Control:
			button.custom_minimum_size = Vector2.ONE * button_size
	_hide_button.direction = toward_edge
	_hide_button.custom_minimum_size = Vector2(button_size * 0.5, button_size) if horizontal else Vector2(button_size, button_size * 0.5)

var popup : PopupPanel = PopupPanel.new()

func create_temp_tool_settings_panel(p_position:Vector2):
	if mt_globals.get_config("use_drawer"):
		mt_globals.main_window.collapsible.open_tween_toggle.call_deferred()
	else:
		add_child(popup)
		for child in popup.get_children():
			popup.remove_child(child)
			child.queue_free()
		var tool_settings = preload("res://UI/panels/tools bar/tool_settings.tscn").instantiate()
		tool_settings.custom_minimum_size = Vector2(300,300)
		popup.add_child(tool_settings)
		popup.position = p_position
		popup.visible = true





## A right click (a long press on touch screens) on a tool's button: its presets and quick actions.
func _on_tool_button_input(event : InputEvent, tool : ToolBase) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		accept_event()
		QuickActionsMenu.open(tool, mt_globals.main_window.get_global_mouse_position(), true)

func on_menu_item_pressed(menu_def, object, id) -> void:
	if ToolsManager.current_tool == ToolsManager.TOOLS[id]:
		create_temp_tool_settings_panel(get_global_mouse_position())
	else:
		object.assign_tool(menu_def[id].tool_name, id)
	

func selected_tool_changed(_tool):
	update_tool_buttons()

func update_tool_buttons() -> void:
	for child in tree.get_children():
		var background: NinePatchRect = child.get_node("Background")
		background.visible = ToolsManager.current_tool.tool_name == child.name

func _process(_delta: float) -> void:
	var buttons := tree.get_children()
	for i in buttons.size():
		if buttons[i] is BaseButton:
			buttons[i].disabled = ToolsManager.TOOLS[i].is_tool_disabled()
			buttons[i].visible = ToolsManager.is_tool_shown(ToolsManager.TOOLS[i]) # Painting mode shows a few

func _on_mouse_entered():
	has_focus = true


func _on_mouse_exited():
	has_focus = false
