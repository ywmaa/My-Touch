extends VBoxContainer
class_name NodeGraphPanel

## The Node Editor panel: the active layer's effect graph (base_layer.effect_graph, see EffectGraph)
## as nodes to connect, like Blender's shader editor, with Blender's shortcuts while the mouse is
## over the graph (see [method _on_key]). Drag from an output to an input links them, drag a link's
## end off an input unlinks it, the checkbox in a node's title switches it off. Linking an input to
## the Layer Input node's empty socket exposes it: it becomes a layer setting, the only kind the
## Properties panel shows (as Blender's modifier panel shows a node group's inputs). Every change
## is one undo step on the layer, so the Properties panel and layer.graph_* commands see the same graph.

## Port colors, as in Blender: colors yellow, numbers gray.
## Settings (curves, options, a setting's color) have sockets too, which only take an exposed input
## of their kind; EMPTY is the Layer Input node's empty socket, which exposes what it's linked to.
const PORT_COLORS := {EffectGraph.COLOR: Color(0.78, 0.78, 0.16), EffectGraph.FLOAT: Color(0.63, 0.63, 0.63),
	EffectGraph.CURVES: Color(0.65, 0.45, 0.9), EffectGraph.ENUM: Color(0.25, 0.65, 0.55),
	EffectGraph.COLOR_SETTING: Color(0.9, 0.6, 0.2), EffectGraph.LAYER_REF: Color(0.55, 0.75, 0.95),
	EffectGraph.STRING: Color(0.85, 0.5, 0.65)}
const PORT_TYPES := {EffectGraph.COLOR: 0, EffectGraph.FLOAT: 1, EffectGraph.CURVES: 2, EffectGraph.ENUM: 3, EffectGraph.COLOR_SETTING: 4, EffectGraph.LAYER_REF: 5, EffectGraph.STRING: 6}
const EMPTY_PORT := 9
## The empty socket's port name (EffectGraph.RESERVED_NAMES has it).
const EMPTY_NAME := "+"
## Value edits closer together than this (ms) on the same setting are one undo step (dragging).
const MERGE_TIME := 500
## Copied nodes (EffectGraph.copy_nodes), shared by every Node Editor: paste into another layer.
static var clipboard : Dictionary = {}

var _graph_edit := GraphEdit.new()
var _title := Label.new()
var _add_button := Button.new()
var _message := Label.new()

## The layer shown, and the graph the nodes were built from (a change from elsewhere rebuilds them).
var _layer : base_layer
var _built : Dictionary = {}
## Per node id: the names of its linkable inputs and of its outputs, in port order.
var _in_ports := {}
var _out_ports := {}
## Where a node from the add menu goes (graph units); null: the middle of the view.
var _add_position = null
## Whether the node added from the add menu then follows the mouse (opened over the graph).
var _grab_after_add := false
var _last_edit := ""
var _last_edit_time := 0
## The layer's own settings shown on its input node (get_source_node), as shown: a change from
## elsewhere (Properties panel, undo) shows them again.
var _source_shown := {}

## The add menu: a search field (focused, so typing searches right away) over the node types.
var _add_popup := PopupPanel.new()
var _search := LineEdit.new()
var _results := Tree.new()

## Grab (G): the moved node ids with their start positions, the mouse start (graph units), the
## axis lock, and the undo step to merge into (the add or duplicate that started it) or "".
var _grab_start := {}
var _grab_mouse := Vector2.ZERO
var _grab_axis := Vector2.ONE
var _grab_action := ""
## A mouse button whose release the graph mustn't see (it confirmed or cancelled a grab).
var _swallow_release := MOUSE_BUTTON_NONE
## Cutting links (Ctrl + right drag): the path drawn, in the graph's own coordinates.
var _cutting := false
var _cut_path := PackedVector2Array()
var _cut_overlay := Control.new()
## Node timings (Preferences > show_node_timings): the GPU timer, the label on each node, the last
## times (node id -> ms) and total, and when the next measurement is due (ms; 0: none).
var _profiler := EffectProfiler.new()
var _timing_labels := {}
var _times := {}
var _total := -1.0
var _profile_due := 0
var _show_timings := false

## The nodes' body (the app theme only styles their title bar): links behind them don't show through.
var _node_body := _body_style(Color(0.4, 0.4, 0.45))
var _node_body_selected := _body_style(Color(0.9, 0.9, 0.9))

static func _body_style(border : Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.16, 0.16, 0.18, 0.96)
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 6
	return style

func _ready() -> void:
	add_to_group("node_editors")
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var bar := HBoxContainer.new()
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_title.clip_text = true
	bar.add_child(_title)
	_add_button.text = "Add Node"
	_add_button.tooltip_text = "Add a node to the layer's effect graph (or Shift+A / right click over the graph)"
	_add_button.pressed.connect(func():
		_open_add_menu(Vector2(_add_button.get_screen_position()) + Vector2(0, _add_button.size.y), null, false))
	bar.add_child(_add_button)
	add_child(bar)
	_message.text = "Select a layer to edit its effects as nodes."
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(_message)
	_graph_edit.size_flags_vertical = SIZE_EXPAND_FILL
	_graph_edit.right_disconnects = true
	_graph_edit.show_arrange_button = false
	_graph_edit.minimap_enabled = false # Docks are small: it would cover the nodes
	_graph_edit.panning_scheme = GraphEdit.SCROLL_ZOOMS # The wheel zooms, as in Blender
	_graph_edit.add_valid_connection_type(0, 1) # A color's brightness as a number, a number as gray
	_graph_edit.add_valid_connection_type(1, 0)
	for type in PORT_TYPES.values():
		_graph_edit.add_valid_connection_type(EMPTY_PORT, type)
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph_edit.begin_node_move.connect(func(): _mouse_moving = true)
	_fingers.panned.connect(func(by): _graph_edit.scroll_offset -= by)
	_fingers.zoomed.connect(_zoom_at)
	_graph_edit.end_node_move.connect(_on_end_node_move)
	_graph_edit.popup_request.connect(_on_popup_request)
	add_child(_graph_edit)
	_cut_overlay.top_level = true
	_cut_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	_cut_overlay.draw.connect(_draw_cut)
	add_child(_cut_overlay)
	_profiler.measured.connect(_on_measured)
	add_child(_profiler)
	_build_add_menu()
	_show(null)

func _process(_delta) -> void:
	var layer : base_layer = null
	var project := ProjectsManager.current_project
	if project and !project.layers_container.selected_layers.is_empty():
		layer = project.layers_container.selected_layers.front()
	if layer != _layer:
		_show(layer)
	_update_timings()
	_drop_target = _link_to_drop_on() if _mouse_moving or !_grab_start.is_empty() else []
	_highlight_link(_drop_target)

# -----------------------------------------------------------------------
#               Dropping a node on a link puts it in between (Blender)
# -----------------------------------------------------------------------

## A node is being dragged with the mouse (GraphEdit's own move).
var _mouse_moving := false
## Two fingers pan and zoom the view on touch screens.
var _fingers := TwoFingerPanZoom.new(func(): return _graph_edit.get_global_rect())

## Zooms by [param factor] keeping the graph point under [param center] (viewport coordinates) there.
func _zoom_at(factor : float, center : Vector2) -> void:
	var local := center - _graph_edit.global_position
	var point := (local + _graph_edit.scroll_offset) / _graph_edit.zoom
	_graph_edit.zoom *= factor # (GraphEdit keeps it within its limits)
	_graph_edit.scroll_offset = point * _graph_edit.zoom - local
## The link lit up as the drop target: [from GraphNode name, from port index, to name, to port index].
var _lit_link : Array = []
## What _link_to_drop_on found this frame: the drop goes where the lit link shows (the mouse
## position GraphEdit gives while it handles the release isn't the pointer's).
var _drop_target : Array = []

## The node being moved, when it's one node without links: [its id, the link under the mouse it would
## go into as [to id, to port name]], or [] for none.
func _link_to_drop_on() -> Array:
	var moved := _selected_ids()
	if moved.size() != 1 or !_layer or EffectGraph.is_empty(_layer.effect_graph):
		return []
	var id : int = moved[0]
	var graph := _layer.effect_graph
	if EffectGraph.links(graph).any(func(l): return l[0] == id or l[2] == id):
		return []
	var near := _graph_edit.get_closest_connection_at_point(_graph_edit.get_local_mouse_position(), 12.0)
	if near.is_empty():
		return []
	var to_id := int(String(near.to_node))
	var ports : Array = _in_ports.get(to_id, [])
	var to_port : String = ports[near.to_port] if near.to_port < ports.size() else ""
	if to_port == "" or EffectGraph.insert_on_link(graph, id, to_id, to_port) == graph:
		return [] # It can't go there (no fitting ports, or a loop)
	return [id, to_id, to_port, near]

## Lights up the link the node would go into (and dims the last one).
func _highlight_link(target : Array) -> void:
	var link : Array = []
	if !target.is_empty():
		var near : Dictionary = target[3]
		link = [near.from_node, near.from_port, near.to_node, near.to_port]
	if link == _lit_link:
		return
	if !_lit_link.is_empty():
		_graph_edit.set_connection_activity(_lit_link[0], _lit_link[1], _lit_link[2], _lit_link[3], 0.0)
	_lit_link = link
	if !link.is_empty():
		_graph_edit.set_connection_activity(link[0], link[1], link[2], link[3], 1.0)

## After a move: the moved node goes into the lit link. [param graph]: the graph with the move.
func _drop_on_link(graph : Dictionary) -> Dictionary:
	var target := _drop_target
	_drop_target = []
	_highlight_link([])
	if target.is_empty():
		return graph
	return EffectGraph.insert_on_link(graph, target[0], target[1], target[2])

## Follows another layer (null: none).
func _show(layer : base_layer) -> void:
	if _layer and _layer.effect_graph_changed.is_connected(_on_graph_changed):
		_layer.effect_graph_changed.disconnect(_on_graph_changed)
	if _layer and _layer.changed.is_connected(_on_layer_changed):
		_layer.changed.disconnect(_on_layer_changed)
	_layer = layer
	var usable := layer != null and layer.supports_effects()
	_graph_edit.visible = usable
	_add_button.disabled = !usable
	_message.visible = !usable
	_title.text = "" if layer == null else layer.name
	_times = {}
	_total = -1.0
	_schedule_timing()
	if layer and !usable:
		_message.text = "This layer can't have effects."
	elif layer == null:
		_message.text = "Select a layer to edit its effects as nodes."
	if !usable:
		_clear()
		return
	layer.effect_graph_changed.connect(_on_graph_changed)
	layer.changed.connect(_on_layer_changed)
	_rebuild()
	_frame_nodes()

func _on_graph_changed() -> void:
	_schedule_timing() # (Also value edits, which don't rebuild)
	if _layer and _layer.effect_graph != _built:
		_rebuild()

## The layer changed: its own settings on the input node follow (not while being edited there).
func _on_layer_changed() -> void:
	if _layer == null or _source_shown.is_empty():
		return
	for setting in _source_shown:
		if _layer.get(setting) != _source_shown[setting]:
			_rebuild()
			return

## The graph shown: the layer's, or just the input and output when it has no effects yet.
func _shown_graph() -> Dictionary:
	return EffectGraph.make_empty() if EffectGraph.is_empty(_layer.effect_graph) else _layer.effect_graph

## Changes the layer's graph (one undo step, or merged into the last for drags) without rebuilding
## the nodes (the edit already shows on them).
func _commit(graph : Dictionary, action : String, merge := false, rebuild := true) -> void:
	if !rebuild:
		_built = graph
	_layer.set_effect_graph_with_undo(graph, action, merge)

func _clear() -> void:
	_graph_edit.clear_connections()
	for child in _graph_edit.get_children():
		if child is GraphNode:
			_graph_edit.remove_child(child)
			child.queue_free()
	_in_ports.clear()
	_out_ports.clear()
	_timing_labels.clear()

func _rebuild() -> void:
	var selected := _selected_ids() # Kept across the rebuild (e.g. M on the selection)
	_clear()
	_built = _layer.effect_graph
	var graph := _shown_graph()
	var nodes := EffectGraph.nodes(graph)
	var names := EffectGraph.names(graph)
	for id in nodes:
		_graph_edit.add_child(_make_node(graph, id, names.get(id, "")))
	_show_times()
	for link in EffectGraph.links(graph):
		var from : int = _out_ports.get(link[0], []).find(link[1])
		var to : int = _in_ports.get(link[2], []).find(link[3])
		if from >= 0 and to >= 0:
			_graph_edit.connect_node(str(link[0]), from, str(link[2]), to)
	_select_ids(selected)

## Scrolls so the nodes are in view.
func _frame_nodes() -> void:
	var nodes := EffectGraph.nodes(_shown_graph())
	if nodes.is_empty():
		return
	var top_left := Vector2(INF, INF)
	for id in nodes:
		var pos : Vector2 = nodes[id].get("pos", Vector2.ZERO)
		top_left = Vector2(minf(top_left.x, pos.x), minf(top_left.y, pos.y))
	_graph_edit.scroll_offset = top_left * _graph_edit.zoom - Vector2(30, 60) # (Below the zoom bar)

# -----------------------------------------------------------------------
#                              The nodes
# -----------------------------------------------------------------------

func _make_node(graph : Dictionary, id : int, node_name : String) -> GraphNode:
	var node : Dictionary = EffectGraph.nodes(graph)[id]
	var type : Dictionary = EffectGraph.TYPES.get(node.type, {})
	var graph_node := GraphNode.new()
	graph_node.name = str(id)
	graph_node.title = type.get("label", node.type)
	graph_node.tooltip_text = "%s (%s): %s" % [type.get("label", node.type), node_name, type.get("desc", "")]
	graph_node.position_offset = node.get("pos", Vector2.ZERO)
	graph_node.add_theme_stylebox_override("panel", _node_body)
	graph_node.add_theme_stylebox_override("panel_selected", _node_body_selected)
	var muted : bool = node.get("muted", false)
	if muted:
		graph_node.modulate = Color(1, 1, 1, 0.55)
	if !(node.type in ["input", "output"]):
		_add_title_buttons(graph_node, id, muted)
	var row := 0
	if node.type == "input":
		row = _add_source_rows(graph_node)
	var outputs : Array = []
	for output in type.get("outputs", []):
		var label := Label.new()
		label.text = output[0].capitalize()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		graph_node.add_child(label)
		graph_node.set_slot(row, false, 0, Color.WHITE, true, PORT_TYPES[output[1]], PORT_COLORS[output[1]])
		outputs.append(output[0])
		row += 1
	if node.type == "input":
		for exposed in EffectGraph.inputs(graph):
			graph_node.add_child(_make_exposed_row(exposed))
			graph_node.set_slot(row, false, 0, Color.WHITE, true, PORT_TYPES.get(exposed.type, 1), PORT_COLORS.get(exposed.type, Color.WHITE))
			outputs.append(exposed.name)
			row += 1
		var empty := Label.new()
		empty.text = " "
		empty.tooltip_text = "Drag a node's input here to show it in the Properties panel (it becomes a layer setting)"
		empty.mouse_filter = MOUSE_FILTER_PASS
		graph_node.add_child(empty)
		graph_node.set_slot(row, false, 0, Color.WHITE, true, EMPTY_PORT, Color(1, 1, 1, 0.35))
		outputs.append(EMPTY_NAME)
		row += 1
	var inputs : Array = []
	for input in type.get("inputs", []):
		var linked := !EffectGraph.link_into(graph, id, input.name).is_empty()
		graph_node.add_child(_make_input_row(graph, id, input, linked))
		graph_node.set_slot(row, true, PORT_TYPES[input.type], PORT_COLORS[input.type], false, 0, Color.WHITE)
		inputs.append(input.name)
		row += 1
	var timing := Label.new() # Filled in by _show_times
	timing.add_theme_font_size_override("font_size", 11)
	timing.modulate = Color(1, 1, 1, 0.55)
	timing.visible = _show_timings and !(node.type in ["input", "output"])
	graph_node.add_child(timing)
	_timing_labels[id] = timing
	_in_ports[id] = inputs
	_out_ports[id] = outputs
	return graph_node

## The switch (on / muted) and the remove button in a node's title bar.
func _add_title_buttons(graph_node : GraphNode, id : int, muted : bool) -> void:
	var bar := graph_node.get_titlebar_hbox()
	var enabled := CheckBox.new()
	enabled.button_pressed = !muted
	enabled.focus_mode = FOCUS_NONE
	enabled.tooltip_text = "On: uncheck to switch the node off (its picture passes through unchanged)"
	enabled.toggled.connect(func(on):
		_commit(EffectGraph.set_muted(_layer.effect_graph, id, !on), ("Enable " if on else "Disable ") + graph_node.title))
	bar.add_child(enabled)
	var remove := Button.new()
	remove.text = "×"
	remove.flat = true
	remove.focus_mode = FOCUS_NONE
	remove.tooltip_text = "Remove the node"
	remove.pressed.connect(func(): _remove_nodes([id]))
	bar.add_child(remove)

## One input's row: its name, and while it isn't linked, the editor of its value.
func _make_input_row(graph : Dictionary, id : int, input : Dictionary, linked : bool) -> Control:
	var label := Label.new()
	label.text = input.name.capitalize()
	if input.has("desc"):
		label.tooltip_text = input.desc
		label.mouse_filter = MOUSE_FILTER_PASS
	var value = EffectGraph.value_of(graph, id, input.name)
	var editor : Control = null
	if linked:
		pass
	elif input.type == EffectGraph.CURVES:
		var curves := CurvesEdit.new()
		curves.custom_minimum_size.x = 220
		curves.curves = value
		curves.curves_changed.connect(func(v): _set_value(id, input.name, v))
		var box := VBoxContainer.new()
		box.add_child(label)
		box.add_child(curves)
		return box
	elif input.type == EffectGraph.ENUM:
		var options := OptionButton.new()
		for option in input.get("options", []):
			options.add_item(option)
		options.select(int(value))
		options.focus_mode = FOCUS_NONE
		options.item_selected.connect(func(i): _set_value(id, input.name, i))
		editor = options
	elif input.type == EffectGraph.STRING:
		editor = _string_editor(str(value), input, func(text): _set_value(id, input.name, text))
	elif input.type == EffectGraph.LAYER_REF: # The project's layers (only selection layers, or those with a picture)
		var options := OptionButton.new()
		options.add_item("(none)")
		var choices : Array = []
		var project : Project = _layer.parent_project if _layer else null
		if project:
			choices = project._all_layers(project.layers_container.layers) \
				.filter(func(l): return l is selection_layer if input.get("layers", "") == "selection" else (l != _layer and l.has_picture())).map(func(l): return l.name)
		if str(value) != "" and !choices.has(str(value)):
			choices.append(str(value)) # Picked, but gone: still shown
		for choice in choices:
			options.add_item(choice)
		options.select(choices.find(str(value)) + 1)
		options.focus_mode = FOCUS_NONE
		options.tooltip_text = input.get("desc", "")
		options.item_selected.connect(func(i): _set_value(id, input.name, "" if i == 0 else choices[i - 1]))
		editor = options
	elif value is Color:
		var picker : ColorPickerButton = ColorDragButton.new()
		picker.color = value
		picker.custom_minimum_size = Vector2(60, 24)
		picker.color_changed.connect(func(c): _set_value(id, input.name, c))
		editor = picker
	elif value is float or value is int:
		var number : FloatEdit = preload("res://UI/widgets/float_edit/float_edit.tscn").instantiate()
		number.min_value = input.get("min", -100.0)
		number.max_value = input.get("max", 100.0)
		number.step = input.get("step", 0.01)
		number.value = value
		number.custom_minimum_size.x = 70
		number.value_changed.connect(func(v): _set_value(id, input.name, v))
		editor = number
	else: # The layer's picture, when nothing is linked
		label.text += " (layer)"
	if editor == null:
		return label
	var row := HBoxContainer.new()
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(editor)
	return row

func _set_value(id : int, setting : String, value) -> void:
	var key := "%d.%s" % [id, setting]
	var now := Time.get_ticks_msec()
	var merge := key == _last_edit and now - _last_edit_time < MERGE_TIME
	_last_edit = key
	_last_edit_time = now
	var graph := EffectGraph.set_value(_layer.effect_graph, id, setting, value)
	_commit(graph, "Effect: " + setting.capitalize(), merge, false)

## A layer's own settings (get_source_node: a text layer's text, font...) at the top of its input
## node, titled like the node behind it ("Text"). Edits change the layer's settings, as the
## Properties panel does. Returns the rows added.
func _add_source_rows(graph_node : GraphNode) -> int:
	_source_shown = {}
	var source : Dictionary = _layer.get_source_node()
	if source.is_empty():
		return 0
	graph_node.title = source.label
	graph_node.tooltip_text = "%s (input): %s. Its color and alpha are the layer's picture." % [source.label, source.get("desc", "")]
	for setting in source.settings:
		var value = _layer.get(setting.name)
		_source_shown[setting.name] = value
		var label := Label.new()
		label.text = setting.name.capitalize()
		label.tooltip_text = setting.get("desc", "")
		label.mouse_filter = MOUSE_FILTER_PASS
		var set_it := func(v): _set_source_value(setting.name, v)
		var editor : Control
		if setting.type == EffectGraph.STRING:
			editor = _string_editor(str(value), setting, set_it)
		elif value is Color:
			var picker : ColorPickerButton = ColorDragButton.new()
			picker.color = value
			picker.custom_minimum_size = Vector2(60, 24)
			picker.color_changed.connect(set_it)
			editor = picker
		else:
			var number : FloatEdit = preload("res://UI/widgets/float_edit/float_edit.tscn").instantiate()
			number.min_value = setting.get("min", -100.0)
			number.max_value = setting.get("max", 100.0)
			number.step = setting.get("step", 0.01)
			number.value = value
			number.custom_minimum_size.x = 70
			var whole : bool = value is int
			number.value_changed.connect(func(v): set_it.call(int(v) if whole else v))
			editor = number
		var row := HBoxContainer.new()
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
		row.add_child(editor)
		graph_node.add_child(row)
	return source.settings.size()

## A text setting's field ([param input]'s "choices": "fonts" adds a list of the installed fonts).
func _string_editor(value : String, input : Dictionary, on_change : Callable) -> Control:
	var field := LineEdit.new()
	field.text = value
	field.custom_minimum_size.x = 140
	field.tooltip_text = input.get("desc", "")
	field.text_changed.connect(on_change)
	if input.get("choices", "") != "fonts":
		return field
	var box := HBoxContainer.new()
	box.add_child(field)
	var button := MenuButton.new()
	button.text = "▾"
	button.flat = false
	button.tooltip_text = "Choose an installed font"
	var popup := button.get_popup()
	popup.max_size = Vector2i(0, 480)
	popup.add_item("(App font)")
	for font_name in text_layer.system_fonts():
		popup.add_item(font_name)
	popup.index_pressed.connect(func(index):
		field.text = "" if index == 0 else popup.get_item_text(index)
		on_change.call(field.text))
	box.add_child(button)
	return box

## Changes one of the layer's own settings (one undo step; quick edits of the same one join).
func _set_source_value(setting : String, value) -> void:
	if _layer == null or _layer.get(setting) == value:
		return
	var key := "source.%s" % setting
	var now := Time.get_ticks_msec()
	var merge := key == _last_edit and now - _last_edit_time < MERGE_TIME
	_last_edit = key
	_last_edit_time = now
	_source_shown[setting] = value # (Already shown: no rebuild for it)
	if !_layer.parent_project:
		_layer.set(setting, value)
		return
	var history : ProjectHistory = _layer.parent_project.history
	history.create_action("Change " + setting.capitalize(), UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	history.add_do_property(_layer, setting, value)
	history.add_undo_property(_layer, setting, _layer.get(setting))
	history.commit_action()

# -----------------------------------------------------------------------
#                         Linking, adding, removing
# -----------------------------------------------------------------------

func _on_connection_request(from_node : StringName, from_port : int, to_node : StringName, to_port : int) -> void:
	var from_id := int(String(from_node))
	var to_id := int(String(to_node))
	var graph := _shown_graph()
	if EffectGraph.would_loop(graph, from_id, to_id):
		return
	if _out_ports[from_id][from_port] == EMPTY_NAME: # The empty socket: expose that input
		var exposed := EffectGraph.expose(graph, to_id, _in_ports[to_id][to_port], "", _layer.effect_names_taken())
		if exposed[1] != "":
			_commit(exposed[0], "Expose " + exposed[1].capitalize())
		return
	var linked := EffectGraph.connect_ports(graph, from_id, _out_ports[from_id][from_port], to_id, _in_ports[to_id][to_port])
	if linked != graph:
		_commit(linked, "Link nodes")

## An exposed input on the Layer Input node: its name (edit it to rename the setting) and a button
## removing it.
func _make_exposed_row(exposed : Dictionary) -> Control:
	var row := HBoxContainer.new()
	var remove := Button.new()
	remove.text = "×"
	remove.flat = true
	remove.focus_mode = FOCUS_NONE
	remove.tooltip_text = "Stop exposing it (the inputs it feeds keep its value)"
	remove.pressed.connect(func(): _commit(EffectGraph.unexpose(_layer.effect_graph, exposed.name), "Remove Input " + exposed.name))
	row.add_child(remove)
	var field := LineEdit.new()
	field.text = exposed.name
	field.flat = true
	field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.custom_minimum_size.x = 110
	field.tooltip_text = "A layer setting (Properties panel, layer.set): %s. Edit to rename it." % exposed.get("desc", "")
	var rename := func(text : String):
		if text != exposed.name and _layer:
			var renamed := EffectGraph.rename_input(_layer.effect_graph, exposed.name, text, _layer.effect_names_taken())
			if renamed[1] != "" and renamed[0] != _layer.effect_graph: # (Not again when the rebuild drops the field's focus)
				_commit(renamed[0], "Rename Input")
	field.text_submitted.connect(func(text): field.release_focus(); rename.call(text))
	field.focus_exited.connect(func(): rename.call(field.text))
	row.add_child(field)
	return row

func _on_disconnection_request(_from_node : StringName, _from_port : int, to_node : StringName, to_port : int) -> void:
	var to_id := int(String(to_node))
	if EffectGraph.is_empty(_layer.effect_graph):
		return # (The bare input and output: nothing to unlink)
	_commit(EffectGraph.disconnect_input(_layer.effect_graph, to_id, _in_ports[to_id][to_port]), "Unlink nodes")

func _on_delete_nodes_request(names : Array[StringName]) -> void:
	_remove_nodes(names.map(func(n): return int(String(n))))

func _remove_nodes(ids : Array) -> void:
	var graph := _layer.effect_graph
	for id in ids:
		if !EffectGraph.is_empty(graph):
			graph = EffectGraph.remove_node(graph, id)
	if graph != _layer.effect_graph:
		_commit(graph, "Remove nodes")

func _on_end_node_move() -> void:
	_mouse_moving = false
	if EffectGraph.is_empty(_layer.effect_graph):
		# The bare input and output: moving them alone doesn't make a graph
		_highlight_link([])
		_rebuild()
		return
	var graph := _layer.effect_graph
	for child in _graph_edit.get_children():
		if child is GraphNode and child.selected:
			graph = EffectGraph.set_position(graph, int(String(child.name)), child.position_offset)
	var linked := _drop_on_link(graph)
	if linked != graph:
		_commit(linked, "Insert Node") # (New links: rebuilt)
	elif graph != _layer.effect_graph:
		_commit(graph, "Move nodes", false, false)

func _on_popup_request(at_position : Vector2) -> void:
	_open_add_menu(_graph_edit.get_screen_position() + at_position, _to_graph(at_position), true)

## Graph units (node positions) of a point in the graph view's own coordinates.
func _to_graph(local : Vector2) -> Vector2:
	return (local + _graph_edit.scroll_offset) / _graph_edit.zoom

func _mouse_in_graph() -> Vector2:
	return _to_graph(_graph_edit.get_local_mouse_position())

func _add_node(type : String) -> void:
	if _layer == null or !EffectGraph.TYPES.has(type):
		return
	var pos : Vector2 = _add_position if _add_position != null \
		else _to_graph(_graph_edit.size / 2.0) - Vector2(80, 40)
	var action : String = "Add " + EffectGraph.TYPES[type].label
	var added := EffectGraph.add_node(_layer.effect_graph, type, pos.snapped(Vector2(10, 10)))
	_commit(added[0], action)
	_select_ids([added[1]])
	if _grab_after_add:
		_start_grab(action) # It follows the mouse until a click, like Blender

# -----------------------------------------------------------------------
#                       The add menu, with search
# -----------------------------------------------------------------------

func _build_add_menu() -> void:
	var box := VBoxContainer.new()
	_search.placeholder_text = "Search nodes…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(_fill_results)
	_search.text_submitted.connect(func(_t): _add_selected_result())
	_search.gui_input.connect(_on_search_input)
	box.add_child(_search)
	_results.hide_root = true
	_results.custom_minimum_size = Vector2(240, 300)
	_results.size_flags_vertical = SIZE_EXPAND_FILL
	_results.item_mouse_selected.connect(func(_p, _b): _add_selected_result())
	_results.item_activated.connect(_add_selected_result)
	box.add_child(_results)
	_add_popup.add_child(box)
	add_child(_add_popup)

## Opens the add menu at a screen position; the node goes at [param graph_position] (null: the
## middle of the view), then follows the mouse if [param grab].
func _open_add_menu(screen_position : Vector2, graph_position, grab : bool) -> void:
	if _layer == null or !_layer.supports_effects():
		return
	_add_position = graph_position
	_grab_after_add = grab
	_search.clear()
	_fill_results("")
	_add_popup.reset_size()
	var window_size := Vector2(get_window().size)
	var popup_size := Vector2(_add_popup.get_contents_minimum_size()) + Vector2(16, 16)
	var at := screen_position.clamp(Vector2.ZERO, (window_size - popup_size).max(Vector2.ZERO))
	_add_popup.popup(Rect2i(Vector2i(at), Vector2i(popup_size)))
	_search.grab_focus()

## Lists the node types by category, or with a search, the matching ones (name starts first).
func _fill_results(search : String) -> void:
	_results.clear()
	var root := _results.create_item()
	search = search.strip_edges().to_lower()
	var first : TreeItem = null
	if search == "":
		var categories : Array = []
		for type in EffectGraph.TYPES:
			var category : String = EffectGraph.TYPES[type].category
			if category != "" and !categories.has(category):
				categories.append(category)
		for category in categories:
			var header := _results.create_item(root)
			header.set_text(0, category)
			header.set_selectable(0, false)
			header.set_custom_color(0, Color(1, 1, 1, 0.5))
			for type in EffectGraph.TYPES:
				if EffectGraph.TYPES[type].category == category:
					var item := _result_item(root, type)
					if first == null:
						first = item
	else:
		var starts : Array = []
		var contains : Array = []
		for type in EffectGraph.TYPES:
			var info : Dictionary = EffectGraph.TYPES[type]
			if info.category == "":
				continue
			var label : String = info.label.to_lower()
			if label.begins_with(search) or type.begins_with(search):
				starts.append(type)
			elif label.contains(search) or info.category.to_lower().contains(search) or info.desc.to_lower().contains(search):
				contains.append(type)
		for type in starts + contains:
			var item := _result_item(root, type)
			if first == null:
				first = item
	if first:
		first.select(0)

func _result_item(root : TreeItem, type : String) -> TreeItem:
	var info : Dictionary = EffectGraph.TYPES[type]
	var item := _results.create_item(root)
	item.set_text(0, "    " + info.label if _search.text.strip_edges() == "" else "%s  (%s)" % [info.label, info.category])
	item.set_tooltip_text(0, info.desc)
	item.set_metadata(0, type)
	return item

## Up and down pick a result while typing.
func _on_search_input(event : InputEvent) -> void:
	if !(event is InputEventKey) or !event.pressed:
		return
	if event.keycode == KEY_DOWN or event.keycode == KEY_UP:
		var items : Array[TreeItem] = []
		var item := _results.get_root().get_first_child() if _results.get_root() else null
		while item:
			if item.is_selectable(0):
				items.append(item)
			item = item.get_next_in_tree()
		if items.is_empty():
			return
		var index := items.find(_results.get_selected())
		index = clampi(index + (1 if event.keycode == KEY_DOWN else -1), 0, items.size() - 1)
		items[index].select(0)
		_results.scroll_to_item(items[index])
		_search.accept_event()

func _add_selected_result() -> void:
	var item := _results.get_selected()
	if item == null or item.get_metadata(0) == null:
		return
	_add_popup.hide()
	_add_node(item.get_metadata(0))

# -----------------------------------------------------------------------
#                    Blender's shortcuts (mouse over the graph)
# -----------------------------------------------------------------------

## Whether the mouse is over a Node Editor's graph that takes keys (the layers panel's Delete
## leaves the keys to it then).
static func mouse_over_any(tree : SceneTree) -> bool:
	for panel in tree.get_nodes_in_group("node_editors"):
		if panel._takes_keys():
			return true
	return false

func _takes_keys() -> bool:
	if _layer == null or !_graph_edit.is_visible_in_tree() or _add_popup.visible:
		return false
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		return false
	return Rect2(Vector2.ZERO, _graph_edit.size).has_point(_graph_edit.get_local_mouse_position())

## Before the panels and the app's own shortcuts (M, Shift+D... pick tools there).
func _input(event : InputEvent) -> void:
	if is_visible_in_tree() and (_fingers.handle(event) or _fingers.swallow_mouse(event)):
		if _fingers.active():
			get_viewport().set_input_as_handled()
		return
	if _swallow_release != MOUSE_BUTTON_NONE and event is InputEventMouseButton and !event.pressed \
			and event.button_index == _swallow_release:
		_swallow_release = MOUSE_BUTTON_NONE
		get_viewport().set_input_as_handled()
		return
	if !_grab_start.is_empty():
		_grab_input(event)
		return
	if _cutting:
		_cut_input(event)
		return
	if !_takes_keys():
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.ctrl_pressed:
			_cutting = true
			_cut_path = PackedVector2Array([_graph_edit.get_local_mouse_position()])
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT and event.shift_pressed and _shift_click(event):
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and !event.echo:
		if _on_key(event):
			get_viewport().set_input_as_handled()

## The keys: G move, Shift+A add, X / Delete / Ctrl+X remove, Shift+D duplicate (Ctrl+Shift+D
## keeping the inputs' links), Ctrl+C / Ctrl+V copy and paste, A / Alt+A / Ctrl+I select all /
## none / inverse, M mute, F make links, Home or C frame all, numpad . frame the selection.
func _on_key(event : InputEventKey) -> bool:
	var key : Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	var ctrl : bool = event.ctrl_pressed or event.meta_pressed
	var shift : bool = event.shift_pressed
	var alt : bool = event.alt_pressed
	var plain := !ctrl and !shift and !alt
	match key:
		KEY_G when plain:
			_start_grab("")
		KEY_A when shift and !ctrl and !alt:
			_open_add_menu(get_screen_position_of_mouse(), _mouse_in_graph() - Vector2(20, 15), true)
		KEY_A when plain:
			_select_ids(_node_ids())
		KEY_A when alt and !ctrl and !shift:
			_select_ids([])
		KEY_I when ctrl and !shift and !alt:
			var selected := _selected_ids()
			_select_ids(_node_ids().filter(func(id): return !selected.has(id)))
		KEY_X when !shift and !alt:
			_remove_nodes(_selected_ids())
		KEY_DELETE when !ctrl and !alt:
			_remove_nodes(_selected_ids())
		KEY_D when shift and !alt:
			_duplicate(ctrl)
		KEY_C when ctrl and !shift and !alt:
			_copy()
		KEY_V when ctrl and !shift and !alt:
			_paste()
		KEY_M when plain:
			_toggle_mute()
		KEY_F when plain:
			_make_links()
		KEY_HOME when plain:
			_frame(_node_ids())
		KEY_C when plain: # The app's Center View key: here it centers the nodes, not the canvas
			_frame(_node_ids())
		KEY_KP_PERIOD when plain:
			_frame(_selected_ids())
		_:
			return false
	return true

func get_screen_position_of_mouse() -> Vector2:
	return _graph_edit.get_screen_position() + _graph_edit.get_local_mouse_position()

## Shift+click on a node toggles it in the selection (not on its fields and buttons).
func _shift_click(_event : InputEventMouseButton) -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	var control := hovered
	while control and !(control is GraphNode):
		if !(control is Label or control is HBoxContainer or control is VBoxContainer):
			return false
		control = control.get_parent() as Control
	if control == null or control.get_parent() != _graph_edit:
		return false
	control.selected = !control.selected
	return true

func _graph_nodes() -> Array[GraphNode]:
	var result : Array[GraphNode] = []
	for child in _graph_edit.get_children():
		if child is GraphNode:
			result.append(child)
	return result

func _node_ids() -> Array:
	return _graph_nodes().map(func(n): return int(String(n.name)))

func _selected_ids() -> Array:
	return _graph_nodes().filter(func(n): return n.selected).map(func(n): return int(String(n.name)))

func _select_ids(ids : Array) -> void:
	for node in _graph_nodes():
		node.selected = ids.has(int(String(node.name)))

func _copy() -> void:
	var copied := EffectGraph.copy_nodes(_shown_graph(), _selected_ids())
	if !copied.nodes.is_empty():
		clipboard = copied

## Pastes the copied nodes with their top left corner at the mouse, selected.
func _paste() -> void:
	if clipboard.get("nodes", {}).is_empty():
		return
	var corner := Vector2(INF, INF)
	for id in clipboard.nodes:
		corner = corner.min(clipboard.nodes[id].get("pos", Vector2.ZERO))
	var offset := (_mouse_in_graph() - corner).snapped(Vector2(10, 10))
	var pasted := EffectGraph.paste_nodes(_layer.effect_graph, clipboard, offset)
	_commit(pasted[0], "Paste Nodes")
	_select_ids(pasted[1])

## Copies of the selected nodes, following the mouse; [param keep_inputs]: linked to what fed them.
func _duplicate(keep_inputs : bool) -> void:
	var copied := EffectGraph.copy_nodes(_shown_graph(), _selected_ids())
	if copied.nodes.is_empty():
		return
	var pasted := EffectGraph.paste_nodes(_layer.effect_graph, copied, Vector2.ZERO, keep_inputs)
	_commit(pasted[0], "Duplicate Nodes")
	_select_ids(pasted[1])
	_start_grab("Duplicate Nodes")

## M: mutes the selected nodes, or unmutes them if they all are.
func _toggle_mute() -> void:
	var ids := _selected_ids().filter(func(id): return !(EffectGraph.nodes(_shown_graph())[id].type in ["input", "output"]))
	if ids.is_empty():
		return
	var all_muted := ids.all(func(id): return EffectGraph.nodes(_layer.effect_graph)[id].get("muted", false))
	var graph := _layer.effect_graph
	for id in ids:
		graph = EffectGraph.set_muted(graph, id, !all_muted)
	_commit(graph, "Unmute Nodes" if all_muted else "Mute Nodes")

func _make_links() -> void:
	var ids := _selected_ids()
	if ids.size() < 2:
		return
	var graph := EffectGraph.link_in_order(_shown_graph(), ids)
	if graph != _shown_graph():
		_commit(graph, "Make Links")

## Zooms and scrolls so the nodes fit the view (all of them when none are given).
func _frame(ids : Array) -> void:
	var rect := Rect2()
	var first := true
	for node in _graph_nodes():
		if ids.has(int(String(node.name))):
			var node_rect := Rect2(node.position_offset, node.size)
			rect = node_rect if first else rect.merge(node_rect)
			first = false
	if first:
		return
	var room := (_graph_edit.size - Vector2(60, 100)).max(Vector2(50, 50))
	var fit := minf(room.x / maxf(rect.size.x, 1.0), room.y / maxf(rect.size.y, 1.0))
	_graph_edit.zoom = clampf(fit, _graph_edit.zoom_min, 1.0)
	_graph_edit.scroll_offset = rect.get_center() * _graph_edit.zoom - _graph_edit.size / 2.0

# -----------------------------------------------------------------------
#                    Grab (G) and cutting links (Ctrl + right drag)
# -----------------------------------------------------------------------

## Moves the selected nodes with the mouse until a click (or Enter) places them; right click or
## Escape puts them back. X / Y lock the axis. [param action]: the undo step it belongs to.
func _start_grab(action : String) -> void:
	_grab_start.clear()
	for node in _graph_nodes():
		if node.selected:
			_grab_start[int(String(node.name))] = node.position_offset
	_grab_mouse = _mouse_in_graph()
	_grab_axis = Vector2.ONE
	_grab_action = action

func _grab_input(event : InputEvent) -> void:
	get_viewport().set_input_as_handled() # Nothing else while moving, as in Blender
	if event is InputEventMouseMotion:
		_update_grab(event.ctrl_pressed)
	elif event is InputEventMouseButton and event.pressed:
		_swallow_release = event.button_index
		if event.button_index == MOUSE_BUTTON_LEFT:
			_finish_grab(true)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_finish_grab(false)
	elif event is InputEventKey and event.pressed and !event.echo:
		match event.keycode:
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_finish_grab(true)
			KEY_ESCAPE:
				_finish_grab(false)
			KEY_X:
				_grab_axis = Vector2.ONE if _grab_axis == Vector2(1, 0) else Vector2(1, 0)
				_update_grab(event.ctrl_pressed)
			KEY_Y:
				_grab_axis = Vector2.ONE if _grab_axis == Vector2(0, 1) else Vector2(0, 1)
				_update_grab(event.ctrl_pressed)

## Ctrl snaps to the grid.
func _update_grab(snap : bool) -> void:
	var delta := (_mouse_in_graph() - _grab_mouse) * _grab_axis
	for node in _graph_nodes():
		var id := int(String(node.name))
		if _grab_start.has(id):
			var pos : Vector2 = _grab_start[id] + delta
			node.position_offset = pos.snapped(Vector2(20, 20)) if snap else pos

func _finish_grab(confirm : bool) -> void:
	var start := _grab_start.duplicate()
	_grab_start.clear()
	if !confirm or EffectGraph.is_empty(_layer.effect_graph):
		for node in _graph_nodes(): # Back where they were
			var id := int(String(node.name))
			if start.has(id):
				node.position_offset = start[id]
		return
	var graph := _layer.effect_graph
	for node in _graph_nodes():
		var id := int(String(node.name))
		if start.has(id):
			graph = EffectGraph.set_position(graph, id, node.position_offset)
	var linked := _drop_on_link(graph)
	if graph != _layer.effect_graph or linked != graph:
		var merge := _grab_action != ""
		_commit(linked, _grab_action if merge else ("Insert Node" if linked != graph else "Move Nodes"), merge, linked != graph)

func _cut_input(event : InputEvent) -> void:
	get_viewport().set_input_as_handled()
	if event is InputEventMouseMotion:
		_cut_path.append(_graph_edit.get_local_mouse_position())
		_cut_overlay.global_position = _graph_edit.global_position
		_cut_overlay.size = _graph_edit.size
		_cut_overlay.queue_redraw()
	elif event is InputEventMouseButton and !event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_cutting = false
		_cut_links(_cut_path)
		_cut_path = PackedVector2Array()
		_cut_overlay.queue_redraw()

func _draw_cut() -> void:
	if _cut_path.size() >= 2:
		_cut_overlay.draw_polyline(_cut_path, Color(1, 0.35, 0.3), 2.0, true)

## Unlinks every link the path crosses (one undo step).
func _cut_links(path : PackedVector2Array) -> void:
	if EffectGraph.is_empty(_layer.effect_graph):
		return
	var cut := {}
	for i in range(1, path.size()):
		var steps := maxi(1, ceili(path[i - 1].distance_to(path[i]) / 3.0))
		for s in steps + 1:
			var link : Dictionary = _graph_edit.get_closest_connection_at_point(path[i - 1].lerp(path[i], float(s) / steps), 5.0)
			if !link.is_empty():
				cut[[int(String(link.to_node)), int(link.to_port)]] = true
	var graph := _layer.effect_graph
	for key in cut:
		graph = EffectGraph.disconnect_input(graph, key[0], _in_ports[key[0]][key[1]])
	if graph != _layer.effect_graph:
		_commit(graph, "Cut Links")

# -----------------------------------------------------------------------
#                              Node timings
# -----------------------------------------------------------------------

## Measures again soon (after edits settle: dragging a value changes the graph every frame).
func _schedule_timing() -> void:
	_profile_due = Time.get_ticks_msec() + 400

## Follows the preference, and measures when due, while the graph shows and the window is in use.
func _update_timings() -> void:
	var show : bool = mt_globals.get_config("show_node_timings")
	if show != _show_timings:
		_show_timings = show
		for id in _timing_labels:
			_timing_labels[id].visible = show and !(EffectGraph.nodes(_shown_graph()).get(id, {}).get("type", "") in ["input", "output"]) if _layer else false
		if show:
			_schedule_timing()
		else:
			_profiler.stop()
		_show_times()
	if !show or _profile_due == 0 or Time.get_ticks_msec() < _profile_due:
		return
	if _layer == null or !_graph_edit.is_visible_in_tree() or !ToolsManager.window_has_keys(get_window()):
		return
	_profile_due = 0
	if EffectGraph.changes_picture(_layer.effect_graph):
		_profiler.measure(_layer, _layer.effect_graph)
	else:
		_profiler.stop()
		_times = {}
		_total = -1.0
		_show_times()

func _on_measured(times : Dictionary, total : float) -> void:
	_times = times
	_total = total
	_show_times()

## Each node's time (or why it has none), and the total in the title.
func _show_times() -> void:
	if _layer == null:
		return
	_title.text = _layer.name
	if _show_timings and _total >= 0.0:
		_title.text += "   ·   effects %s" % _ms(_total)
	var graph := _shown_graph()
	var used := EffectGraph.evaluation_order(graph)
	for id in _timing_labels:
		var node : Dictionary = EffectGraph.nodes(graph).get(id, {})
		var label : Label = _timing_labels[id]
		if node.get("muted", false):
			label.text = "muted"
		elif !used.has(id):
			label.text = "not connected to the output"
		elif _times.has(id):
			label.text = _ms(_times[id])
		else:
			label.text = "timing…"
		label.tooltip_text = "GPU time to draw this node over the whole canvas, each frame the layer redraws"

static func _ms(ms : float) -> String:
	return "< 0.01 ms" if ms < 0.01 else "%.2f ms" % ms
