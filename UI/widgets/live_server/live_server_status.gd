extends ScrollContainer
class_name LiveServerStatus

## The live server at a glance: whether it's on, its address, whether an agent is using it now,
## who connected, the recent calls, and its settings (the same ones as in Preferences).
## Used as the "Live Server" panel and in the top bar's popup.

## Status colors, also used by the top bar indicator.
const STATE_COLORS := {
	"off": Color(0.5, 0.5, 0.5),
	"online": Color(0.3, 0.8, 0.4),
	"in_use": Color(0.35, 0.65, 1.0),
	"working": Color(0.35, 0.65, 1.0),
	"error": Color(0.95, 0.35, 0.3),
}
const STATE_NAMES := {
	"off": "Off",
	"online": "Online, waiting for agents",
	"in_use": "In use",
	"working": "Working",
	"error": "Couldn't start",
}

var _dot : LiveServerDot
var _title : Label
var _detail : Label
var _address : LineEdit
var _copy_address : Button
var _copy_setup : Button
var _enabled : CheckBox
var _flag_note : Label
var _port : SpinBox
var _ask : CheckBox
var _ask_once : CheckBox
var _forget : Button
var _agents : Label
var _activity : RichTextLabel

func _ready():
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(box)

	var header := HBoxContainer.new()
	_dot = LiveServerDot.new()
	_dot.custom_minimum_size = Vector2(14, 14)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_dot)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	header.add_child(_title)
	box.add_child(header)
	_detail = _wrapping_label()
	box.add_child(_detail)

	var address_row := HBoxContainer.new()
	_address = LineEdit.new()
	_address.editable = false
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address.tooltip_text = "MCP clients connect here (Streamable HTTP), from this computer only"
	address_row.add_child(_address)
	_copy_address = Button.new()
	_copy_address.text = "Copy"
	_copy_address.pressed.connect(func(): DisplayServer.clipboard_set(_address.text); _flash(_copy_address, "Copied"))
	address_row.add_child(_copy_address)
	box.add_child(address_row)
	_copy_setup = Button.new()
	_copy_setup.text = "Copy the MCP client config (JSON)"
	_copy_setup.tooltip_text = "Add it to your MCP client's servers: it can then use the app while it's open"
	_copy_setup.pressed.connect(func():
		DisplayServer.clipboard_set(JSON.stringify({"mcpServers": {"my-touch": {"type": "http", "url": _address.text}}}, "  "))
		_flash(_copy_setup, "Copied"))
	box.add_child(_copy_setup)

	box.add_child(HSeparator.new())
	box.add_child(_section("Settings"))
	_enabled = CheckBox.new()
	_enabled.text = "Let AI agents use the app (on this computer only)"
	_enabled.toggled.connect(func(on): mt_globals.set_config("live_server", on); _refresh())
	box.add_child(_enabled)
	_flag_note = _wrapping_label()
	_flag_note.text = "On for this session: the app was started with --live-server."
	_flag_note.modulate = Color(1, 1, 1, 0.7)
	box.add_child(_flag_note)
	var port_row := HBoxContainer.new()
	var port_label := Label.new()
	port_label.text = "Port"
	port_row.add_child(port_label)
	_port = SpinBox.new()
	_port.min_value = 1024
	_port.max_value = 65535
	_port.step = 1
	_port.value_changed.connect(func(v): mt_globals.set_config("live_server_port", int(v)); _refresh())
	port_row.add_child(_port)
	box.add_child(port_row)
	_ask = CheckBox.new()
	_ask.text = "Ask before an agent saves or overwrites files"
	_ask.toggled.connect(func(on): mt_globals.set_config("live_server_ask_before_writing", on); _refresh())
	box.add_child(_ask)
	_ask_once = CheckBox.new()
	_ask_once.text = "Ask only once per session"
	_ask_once.toggled.connect(func(on): mt_globals.set_config("live_server_remember_approval", on); _refresh())
	box.add_child(_ask_once)
	_forget = Button.new()
	_forget.text = "Ask again before the next file write"
	_forget.tooltip_text = "You allowed file writes for this session; this takes that back"
	_forget.pressed.connect(func(): _server().forget_write_approval())
	box.add_child(_forget)

	box.add_child(HSeparator.new())
	box.add_child(_section("Agents"))
	_agents = _wrapping_label()
	box.add_child(_agents)
	box.add_child(_section("Recent calls"))
	_activity = RichTextLabel.new()
	_activity.bbcode_enabled = true
	_activity.fit_content = true
	_activity.scroll_active = false
	_activity.selection_enabled = true
	_activity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_activity)

	var server := _server()
	if server:
		server.status_changed.connect(_refresh)
	# "3 s ago" and in use -> online as time passes
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_refresh)
	add_child(timer)
	_refresh()

func _server() -> MCPServer:
	return Commands.mcp_server if Commands else null

## Shows a short confirmation on a button for a moment.
func _flash(button : Button, text : String):
	var original := button.text
	button.text = text
	await get_tree().create_timer(1.2).timeout
	if is_instance_valid(button):
		button.text = original

func _section(text : String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	return label

func _wrapping_label() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 160
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _refresh():
	var server := _server()
	if server == null or !is_inside_tree():
		return
	var status := server.get_status()
	var state : String = status.state
	_dot.color = STATE_COLORS[state]
	_dot.pulsing = state == "working"
	_title.text = STATE_NAMES[state]
	_detail.text = describe(status)
	_address.text = status.url
	_address.modulate.a = 1.0 if status.listening else 0.5
	_copy_setup.disabled = !status.http

	_enabled.set_pressed_no_signal(status.http)
	_enabled.disabled = status.started_by_flag # Turning the setting off wouldn't stop it
	_flag_note.visible = status.started_by_flag
	_port.set_value_no_signal(status.port)
	_port.editable = !status.started_by_flag
	_ask.set_pressed_no_signal(mt_globals.get_config("live_server_ask_before_writing"))
	_ask_once.set_pressed_no_signal(mt_globals.get_config("live_server_remember_approval"))
	_ask_once.disabled = !_ask.button_pressed
	_forget.visible = status.writes_approved_for_session

	# No client names here: the panel stays the same whichever agent connects
	var agent_lines := PackedStringArray()
	for i in range(status.agents.size() - 1, -1, -1):
		var agent : Dictionary = status.agents[i]
		agent_lines.append("An agent connected at %s (%s)" % [agent.time, "local port" if agent.via == "http" else "started the app, stdio"])
	_agents.text = "\n".join(agent_lines) if !agent_lines.is_empty() else "No agent has connected yet."

	var lines := PackedStringArray()
	for i in range(server.activity.size() - 1, maxi(server.activity.size() - 16, 0) - 1, -1):
		var entry : Dictionary = server.activity[i]
		var mark := "[color=#5c5]✓[/color]" if entry.ok else "[color=#e55]✗[/color]"
		var line := "%s %s  [b]%s[/b]  %d ms" % [mark, entry.time, entry.tool, entry.ms]
		if !entry.ok:
			line += "\n    [color=#e88]%s[/color]" % String(entry.error).left(140).replace("[", "[lb]")
		lines.append(line)
	_activity.text = "\n".join(lines) if !lines.is_empty() else "Nothing yet."

## One or two sentences about the state, for the panel and the indicator's tooltip.
static func describe(status : Dictionary) -> String:
	var parts := PackedStringArray()
	match status.state:
		"off":
			parts.append("AI agents can't use the app. Turn it on below (or in Preferences).")
		"error":
			parts.append(status.error + ". Choose another port below.")
		"working":
			parts.append("An agent is running %s now." % status.busy_tool)
		_:
			if status.listening:
				parts.append("Listening at %s." % status.url)
	if status.stdio:
		parts.append("An agent started the app and talks to it directly (stdio).")
	if status.requests > 0:
		var since : float = status.seconds_since_last_request
		parts.append("%d requests, the last one %s ago." % [status.requests, _ago(since)])
	return " ".join(parts)

static func _ago(seconds : float) -> String:
	if seconds < 60.0:
		return "%d s" % int(seconds)
	if seconds < 3600.0:
		return "%d min" % int(seconds / 60.0)
	return "%d h" % int(seconds / 3600.0)

## A round status light; pulses while a call runs.
class LiveServerDot extends Control:
	var color := Color.GRAY:
		set(v):
			if v != color:
				color = v
				queue_redraw()
	var pulsing := false

	func _process(_delta):
		if pulsing:
			queue_redraw()

	func _draw():
		var radius := minf(size.x, size.y) * 0.5
		var shown := color
		if pulsing:
			shown.a = 0.55 + 0.45 * sin(Time.get_ticks_msec() / 150.0)
		draw_circle(size * 0.5, radius, shown)
