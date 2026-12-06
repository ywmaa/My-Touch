extends VBoxContainer

## The Node Editor panel: the active layer's effect graph (base_layer.effect_graph, see EffectGraph)
## as nodes to connect, like Blender's shader editor. Right click (or Add Node) adds a node, drag
## from an output to an input links them, drag a link's end off an input unlinks it, Delete (or a
## node's x) removes the selected nodes, the checkbox in a node's title switches it off. Every
## change is one undo step on the layer, so the Properties panel and layer.graph_* commands see
## the same graph.

## Port colors, as in Blender: colors yellow, numbers gray.
const PORT_COLORS := {EffectGraph.COLOR: Color(0.78, 0.78, 0.16), EffectGraph.FLOAT: Color(0.63, 0.63, 0.63)}
const PORT_TYPES := {EffectGraph.COLOR: 0, EffectGraph.FLOAT: 1}
## Value edits closer together than this (ms) on the same setting are one undo step (dragging).
const MERGE_TIME := 500

var _graph_edit := GraphEdit.new()
var _title := Label.new()
var _add_button := MenuButton.new()
var _message := Label.new()
var _add_menu := PopupMenu.new()

## The layer shown, and the graph the nodes were built from (a change from elsewhere rebuilds them).
var _layer : base_layer
var _built : Dictionary = {}
## Per node id: the names of its linkable inputs and of its outputs, in port order.
var _in_ports := {}
var _out_ports := {}
## Where a node added from the right-click menu goes (graph units); null: the middle of the view.
var _add_position = null
## The add menu's item ids, as node types.
var _menu_types : Array = []
var _last_edit := ""
var _last_edit_time := 0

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
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var bar := HBoxContainer.new()
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_title.clip_text = true
	bar.add_child(_title)
	_add_button.text = "Add Node"
	_add_button.flat = false
	_add_button.tooltip_text = "Add a node to the layer's effect graph (or right click the graph)"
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
	_graph_edit.add_valid_connection_type(0, 1) # A color's brightness as a number, a number as gray
	_graph_edit.add_valid_connection_type(1, 0)
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph_edit.end_node_move.connect(_on_end_node_move)
	_graph_edit.popup_request.connect(_on_popup_request)
	add_child(_graph_edit)
	_fill_add_menu(_add_button.get_popup())
	_add_button.get_popup().id_pressed.connect(func(id): _add_position = null; _add_node(id))
	_add_button.about_to_popup.connect(func(): _add_position = null)
	_fill_add_menu(_add_menu)
	_add_menu.id_pressed.connect(_add_node)
	add_child(_add_menu)
	_show(null)

func _process(_delta) -> void:
	var layer : base_layer = null
	var project := ProjectsManager.current_project
	if project and !project.layers_container.selected_layers.is_empty():
		layer = project.layers_container.selected_layers.front()
	if layer != _layer:
		_show(layer)

## Follows another layer (null: none).
func _show(layer : base_layer) -> void:
	if _layer and _layer.effect_graph_changed.is_connected(_on_graph_changed):
		_layer.effect_graph_changed.disconnect(_on_graph_changed)
	_layer = layer
	var usable := layer != null and layer.supports_effects()
	_graph_edit.visible = usable
	_add_button.disabled = !usable
	_message.visible = !usable
	_title.text = "" if layer == null else layer.name
	if layer and !usable:
		_message.text = "This layer can't have effects."
	elif layer == null:
		_message.text = "Select a layer to edit its effects as nodes."
	if !usable:
		_clear()
		return
	layer.effect_graph_changed.connect(_on_graph_changed)
	_rebuild()
	_frame_nodes()

func _on_graph_changed() -> void:
	if _layer and _layer.effect_graph != _built:
		_rebuild()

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

func _rebuild() -> void:
	_clear()
	_built = _layer.effect_graph
	var graph := _shown_graph()
	var nodes := EffectGraph.nodes(graph)
	var names := EffectGraph.names(graph)
	for id in nodes:
		_graph_edit.add_child(_make_node(graph, id, names.get(id, "")))
	for link in EffectGraph.links(graph):
		var from : int = _out_ports.get(link[0], []).find(link[1])
		var to : int = _in_ports.get(link[2], []).find(link[3])
		if from >= 0 and to >= 0:
			_graph_edit.connect_node(str(link[0]), from, str(link[2]), to)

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
	var outputs : Array = []
	for output in type.get("outputs", []):
		var label := Label.new()
		label.text = output[0].capitalize()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		graph_node.add_child(label)
		graph_node.set_slot(row, false, 0, Color.WHITE, true, PORT_TYPES[output[1]], PORT_COLORS[output[1]])
		outputs.append(output[0])
		row += 1
	var inputs : Array = []
	for input in type.get("inputs", []):
		var linked := !EffectGraph.link_into(graph, id, input.name).is_empty()
		var port := EffectGraph.is_port(input)
		graph_node.add_child(_make_input_row(graph, id, input, linked and port))
		if port:
			graph_node.set_slot(row, true, PORT_TYPES[input.type], PORT_COLORS[input.type], false, 0, Color.WHITE)
			inputs.append(input.name)
		row += 1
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

# -----------------------------------------------------------------------
#                         Linking, adding, removing
# -----------------------------------------------------------------------

func _on_connection_request(from_node : StringName, from_port : int, to_node : StringName, to_port : int) -> void:
	var from_id := int(String(from_node))
	var to_id := int(String(to_node))
	var graph := _shown_graph()
	if EffectGraph.would_loop(graph, from_id, to_id):
		return
	var linked := EffectGraph.connect_ports(graph, from_id, _out_ports[from_id][from_port], to_id, _in_ports[to_id][to_port])
	if linked != graph:
		_commit(linked, "Link nodes")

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
	if EffectGraph.is_empty(_layer.effect_graph):
		# The bare input and output: moving them alone doesn't make a graph
		_rebuild()
		return
	var graph := _layer.effect_graph
	for child in _graph_edit.get_children():
		if child is GraphNode and child.selected:
			graph = EffectGraph.set_position(graph, int(String(child.name)), child.position_offset)
	if graph != _layer.effect_graph:
		_commit(graph, "Move nodes", false, false)

func _on_popup_request(at_position : Vector2) -> void:
	_add_position = (at_position + _graph_edit.scroll_offset) / _graph_edit.zoom
	_add_menu.position = Vector2i(get_screen_position() + _graph_edit.position + at_position)
	_add_menu.reset_size()
	_add_menu.popup()

## Every node type that can be added, by category.
func _fill_add_menu(menu : PopupMenu) -> void:
	menu.clear()
	_menu_types.clear()
	var categories : Array = []
	for type in EffectGraph.TYPES:
		var category : String = EffectGraph.TYPES[type].category
		if category != "" and !categories.has(category):
			categories.append(category)
	for category in categories:
		menu.add_separator(category)
		for type in EffectGraph.TYPES:
			if EffectGraph.TYPES[type].category == category:
				menu.add_item(EffectGraph.TYPES[type].label, _menu_types.size())
				menu.set_item_tooltip(menu.item_count - 1, EffectGraph.TYPES[type].desc)
				_menu_types.append(type)

func _add_node(index : int) -> void:
	if _layer == null or index < 0 or index >= _menu_types.size():
		return
	var pos : Vector2 = _add_position if _add_position != null \
		else (_graph_edit.scroll_offset + _graph_edit.size / 2.0) / _graph_edit.zoom - Vector2(80, 40)
	var type : String = _menu_types[index]
	var added := EffectGraph.add_node(_layer.effect_graph, type, pos.snapped(Vector2(10, 10)))
	_commit(added[0], "Add " + EffectGraph.TYPES[type].label)
