class_name QuickActionsMenu
extends RefCounted

## A tool's quick actions in a popup, like Blender's context menus: its presets (when it has
## some) and its actions (ToolBase.get_quick_actions). Opened by a right click on the canvas while
## the tool isn't busy, by Ctrl+A, and by a right click (a long press on touch screens) on the
## tool's toolbar button.

## Opens the menu for [param tool] at [param at] (the main window's position). [param select_tool]:
## picking a preset also makes it the current tool (from the toolbar).
static func open(tool : ToolBase, at : Vector2, select_tool := false) -> void:
	if tool == null or mt_globals.main_window == null:
		return
	var menu := PopupMenu.new()
	var runs := {} # id -> Callable
	menu.add_separator(tool.tool_name)
	if tool.has_method("get_preset_names"):
		var names : PackedStringArray = tool.get_preset_names()
		if !names.is_empty():
			menu.add_separator("Presets")
			for preset_name in names:
				var id := runs.size()
				menu.add_radio_check_item(preset_name, id)
				menu.set_item_checked(menu.get_item_index(id), tool.get("_current_preset") == preset_name)
				runs[id] = func():
					if select_tool and ToolsManager.current_tool != tool:
						ToolsManager.select_tool(tool.tool_name)
					tool.load_preset(preset_name)
	var actions : Array = tool.get_quick_actions()
	if !actions.is_empty():
		menu.add_separator("Actions")
		for action in actions:
			if action.has("items"): # A submenu
				var sub := PopupMenu.new()
				for item in action.items:
					var id := runs.size()
					sub.add_item(item.label, id)
					runs[id] = item.run
				sub.id_pressed.connect(func(id): _run(runs, id))
				menu.add_submenu_node_item(action.label, sub)
			else:
				var id := runs.size()
				menu.add_item(action.label, id)
				runs[id] = action.run
	if runs.is_empty():
		menu.add_item("(No presets or actions)")
		menu.set_item_disabled(menu.item_count - 1, true)
	menu.id_pressed.connect(func(id): _run(runs, id))
	menu.popup_hide.connect(menu.queue_free.call_deferred)
	mt_globals.main_window.add_child(menu)
	menu.position = Vector2i(at) # (Popups are embedded in the window, as the Add Layer menu)
	menu.popup()

static func _run(runs : Dictionary, id : int) -> void:
	if runs.has(id):
		runs[id].call()

## Opens the current tool's menu at the mouse (Ctrl+A).
static func open_for_current_tool() -> void:
	if ToolsManager.current_tool and ProjectsManager.current_project:
		open(ToolsManager.current_tool, mt_globals.main_window.get_global_mouse_position())
