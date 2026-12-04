extends Node
class_name MCPServer

## The live server: AI agents (MCP clients) call the app's commands while it's open.
##
## Two ways in, the same commands (the Commands registry) behind both:
## - stdio: the agent starts the app with `--no-header -- --mcp` and talks JSON-RPC lines on
##   stdin/stdout (the app's own prints are silenced so stdout stays clean)
## - a local HTTP port (Preferences: "Live server", port), MCP "Streamable HTTP": POST /mcp with
##   a JSON-RPC message, the answer as JSON. Only on this computer (127.0.0.1).
## - Web: the page hosting the app (an iframe's parent, or the page that opened it) sends the
##   same JSON-RPC messages with postMessage and gets the answers back the same way. Pages of the
##   app's own site always can; other sites only with "Live server" on, and the user allows each
##   site once per session. The app posts {jsonrpc: "2.0", method: "mytouch/ready"} to its
##   parent / opener when it's ready for messages.
##
## Commands that save or overwrite files ask the user first, as set in Preferences.

const PROTOCOL_VERSION := "2025-06-18"
const SERVER_NAME := "my-touch"

var _stdin_thread : Thread
var _stdin_lines : PackedStringArray = []
var _stdin_mutex := Mutex.new()
var _stdin_closed : bool = false
var _stdio_queue : PackedStringArray = []
var _stdio_busy : bool = false
var _tcp : TCPServer
var _tcp_port : int = -1
var _http_clients : Array = [] # [{peer, buffer}]
## Approved for this session (Preferences: "remember the approval for the session").
var _writes_approved_for_session : bool = false

## Set by "-- --live-server [port]": the HTTP server runs for this session, Preferences unchanged.
var _forced_port : int = -1

## Why the port couldn't be used ("" when listening or off).
var listen_error : String = ""
## The agents that said hello (initialize), newest last: [{name, version, via, msec}].
var agents : Array = []
## Recent tool calls, newest last: [{time, tool, ok, ms, via, error}].
var activity : Array = []
const MAX_ACTIVITY := 50
var request_count : int = 0
## Time.get_ticks_msec() of the last request, 0 before any.
var last_request_msec : int = 0
## The tool running now ("" when idle).
var busy_tool : String = ""
## A request this recent counts as "in use".
const IN_USE_SECONDS := 20.0
## Something changed (a call started or ended, the listener, an agent): status views refresh.
signal status_changed

func _ready():
	var args := OS.get_cmdline_user_args()
	if args.has("--mcp"):
		start_stdio()
	if OS.has_feature("web"):
		_start_web()
	var flag := args.find("--live-server")
	if flag != -1:
		_forced_port = args[flag + 1].to_int() if flag + 1 < args.size() and args[flag + 1].is_valid_int() else int(mt_globals.get_config("live_server_port"))

func _process(_delta):
	_process_stdio()
	_update_http_listener()
	_process_http()
	_process_web()

# -----------------------------------------------------------------------
#                                 stdio
# -----------------------------------------------------------------------

func start_stdio():
	# stdout is the protocol now: the app's prints and errors would corrupt it (they still go to
	# the log file)
	Engine.print_to_stdout = false
	Engine.print_error_messages = false
	_stdin_thread = Thread.new()
	_stdin_thread.start(_read_stdin)

func _read_stdin():
	while true:
		var line := OS.read_string_from_stdin(1 << 20)
		if line == "":
			_stdin_mutex.lock()
			_stdin_closed = true
			_stdin_mutex.unlock()
			return
		_stdin_mutex.lock()
		_stdin_lines.append(line)
		_stdin_mutex.unlock()

func _process_stdio():
	if _stdin_thread == null or _stdio_busy:
		return
	_stdin_mutex.lock()
	for line in _stdin_lines:
		for single in line.split("\n", false):
			_stdio_queue.append(single)
	_stdin_lines = PackedStringArray()
	var closed := _stdin_closed
	_stdin_mutex.unlock()
	if !_stdio_queue.is_empty():
		# One message at a time, in order: a command may take frames (strokes, fills)
		_stdio_busy = true
		var line : String = _stdio_queue[0]
		_stdio_queue.remove_at(0)
		await _answer_stdio(line)
		_stdio_busy = false
	elif closed:
		_stdin_thread.wait_to_finish()
		_stdin_thread = null
		get_tree().quit() # The agent went away and everything was answered

func _answer_stdio(line : String):
	var response := await handle_message(line, "stdio")
	if response.is_empty():
		return
	Engine.print_to_stdout = true
	printraw(JSON.stringify(response) + "\n")
	Engine.print_to_stdout = false

# -----------------------------------------------------------------------
#                         Local HTTP port (MCP HTTP)
# -----------------------------------------------------------------------

func _update_http_listener():
	if OS.has_feature("web"): # Browsers can't listen on ports: the page talks with postMessage
		return
	var wanted : bool = mt_globals.get_config("live_server") or _forced_port != -1
	var port : int = _forced_port if _forced_port != -1 else int(mt_globals.get_config("live_server_port"))
	if wanted and (_tcp == null or port != _tcp_port):
		_stop_http()
		_tcp = TCPServer.new()
		if _tcp.listen(port, "127.0.0.1") == OK:
			_tcp_port = port
			listen_error = ""
		else:
			push_warning("The live server couldn't use port %d" % port)
			listen_error = "Port %d is used by another program" % port
			_tcp = null
			_tcp_port = port # Don't retry every frame; changing the port tries again
		status_changed.emit()
	elif !wanted and (_tcp != null or listen_error != ""):
		_stop_http()
		listen_error = ""
		status_changed.emit()

func _stop_http():
	if _tcp:
		_tcp.stop()
	_tcp = null
	_tcp_port = -1
	for client in _http_clients:
		client.peer.disconnect_from_host()
	_http_clients.clear()

func is_listening() -> bool:
	return _tcp != null and _tcp.is_listening()

## Lets the next agent write files only after asking again.
func forget_write_approval():
	_writes_approved_for_session = false
	status_changed.emit()

## Everything a status view (or live_server.status) shows.
func get_status() -> Dictionary:
	var since := (Time.get_ticks_msec() - last_request_msec) / 1000.0 if last_request_msec > 0 else -1.0
	var http_on : bool = mt_globals.get_config("live_server") or _forced_port != -1
	var port : int = _forced_port if _forced_port != -1 else int(mt_globals.get_config("live_server_port"))
	var state := "off"
	if busy_tool != "":
		state = "working"
	elif since >= 0.0 and since < IN_USE_SECONDS:
		state = "in_use"
	elif is_listening() or _stdin_thread != null or _web_callback != null:
		state = "online"
	elif listen_error != "":
		state = "error"
	return {
		"state": state, # off, online, in_use, working, error
		"http": http_on, "listening": is_listening(), "port": port,
		"url": "http://127.0.0.1:%d/mcp" % port,
		"started_by_flag": _forced_port != -1, "stdio": _stdin_thread != null,
		"web": _web_callback != null, "web_sites_allowed": _web_sites.keys().filter(func(site): return _web_sites[site]),
		"error": listen_error, "busy_tool": busy_tool,
		"requests": request_count, "seconds_since_last_request": since,
		"agents": agents, "writes_approved_for_session": _writes_approved_for_session,
	}

func _process_http():
	if _tcp == null:
		return
	while _tcp.is_connection_available():
		_http_clients.append({"peer": _tcp.take_connection(), "buffer": PackedByteArray(), "busy": false})
	for client in _http_clients.duplicate():
		var peer : StreamPeerTCP = client.peer
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_http_clients.erase(client)
			continue
		var available := peer.get_available_bytes()
		if available > 0:
			client.buffer.append_array(peer.get_data(available)[1])
		if !client.busy:
			_try_http_request(client)

func _try_http_request(client : Dictionary):
	var text := (client.buffer as PackedByteArray).get_string_from_utf8()
	var header_end := text.find("\r\n\r\n")
	if header_end == -1:
		return
	var headers := text.substr(0, header_end).split("\r\n")
	var request_line := headers[0].split(" ")
	var length := 0
	for header in headers:
		if header.to_lower().begins_with("content-length:"):
			length = header.split(":")[1].strip_edges().to_int()
	var body_bytes : PackedByteArray = client.buffer.slice(header_end + 4)
	if body_bytes.size() < length:
		return # The rest of the body is still coming
	client.buffer = client.buffer.slice(header_end + 4 + length)
	var method := request_line[0] if request_line.size() > 0 else ""
	if method != "POST":
		_http_reply(client.peer, 405, "", "Allow: POST\r\n")
		return
	client.busy = true
	var response := await handle_message(body_bytes.slice(0, length).get_string_from_utf8())
	client.busy = false
	if response.is_empty():
		_http_reply(client.peer, 202, "") # A notification: nothing to answer
	else:
		_http_reply(client.peer, 200, JSON.stringify(response))

func _http_reply(peer : StreamPeerTCP, status : int, body : String, extra_headers := ""):
	var reason : String = {200: "OK", 202: "Accepted", 405: "Method Not Allowed"}.get(status, "OK")
	var bytes := body.to_utf8_buffer()
	var head := "HTTP/1.1 %d %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\n%sConnection: keep-alive\r\n\r\n" % [status, reason, bytes.size(), extra_headers]
	peer.put_data(head.to_utf8_buffer() + bytes)

# -----------------------------------------------------------------------
#                          Web (postMessage)
# -----------------------------------------------------------------------

## Listens to the page's messages, keeps only JSON-RPC requests (as text, so the app never
## handles page objects) and remembers who sent each, for the answer. Fixed code, no page data.
const _WEB_JS := """
(function () {
	if (window.mtWeb) return;
	var sources = {};
	var next = 1;
	window.mtWeb = {
		onMessage: null,
		reply: function (id, text, origin) {
			var source = sources[id];
			delete sources[id];
			if (!source) return;
			try { source.postMessage(JSON.parse(text), origin === 'null' ? '*' : origin); } catch (e) {}
		},
		announce: function (text) {
			var targets = [];
			if (window.parent && window.parent !== window) targets.push(window.parent);
			if (window.opener) targets.push(window.opener);
			targets.forEach(function (target) {
				try { target.postMessage(JSON.parse(text), '*'); } catch (e) {}
			});
		},
	};
	window.addEventListener('message', function (event) {
		var data = event.data;
		if (typeof data === 'string') {
			try { data = JSON.parse(data); } catch (e) { return; }
		}
		// Only requests: answers and other pages' messages aren't for the app
		if (!data || typeof data !== 'object' || data.jsonrpc !== '2.0' || typeof data.method !== 'string') return;
		if (!event.source || !window.mtWeb.onMessage) return;
		var id = next++;
		sources[id] = event.source;
		window.mtWeb.onMessage(JSON.stringify(data), event.origin, id, event.origin === window.location.origin);
	});
})();
"""

var _web_callback : JavaScriptObject
## Messages waiting, handled one at a time in order: [{text, origin, id, same_site}].
var _web_queue : Array = []
var _web_busy : bool = false
## Other sites the user answered for this session: origin -> allowed.
var _web_sites : Dictionary = {}

func _start_web():
	JavaScriptBridge.eval(_WEB_JS, true)
	var bridge = JavaScriptBridge.get_interface("mtWeb") # Untyped: its members are JS functions
	if bridge == null:
		return
	_web_callback = JavaScriptBridge.create_callback(_on_web_message)
	bridge.onMessage = _web_callback
	bridge.announce(JSON.stringify({"jsonrpc": "2.0", "method": "mytouch/ready",
		"params": {"server": SERVER_NAME, "protocolVersion": PROTOCOL_VERSION}}))
	status_changed.emit()

func _on_web_message(args : Array):
	if args.size() < 4:
		return
	_web_queue.append({"text": str(args[0]), "origin": str(args[1]), "id": args[2], "same_site": bool(args[3])})

func _process_web():
	if _web_busy or _web_queue.is_empty():
		return
	_web_busy = true
	var message : Dictionary = _web_queue.pop_front()
	var response : Dictionary
	if message.same_site or await _web_site_allowed(message.origin):
		response = await handle_message(message.text, "web")
	else:
		var request = JSON.parse_string(message.text)
		var id = request.get("id") if request is Dictionary else null
		response = _error(id, -32001, "My Touch doesn't take commands from %s (the user didn't allow it, or Live server is off in Preferences)" % message.origin) if id != null else {}
	if !response.is_empty():
		var bridge = JavaScriptBridge.get_interface("mtWeb")
		if bridge:
			bridge.reply(message.id, JSON.stringify(response), message.origin)
	_web_busy = false

## Pages of other sites: only with Live server on, and the user says yes once per session.
func _web_site_allowed(origin : String) -> bool:
	if !mt_globals.get_config("live_server"):
		return false
	if _web_sites.has(origin):
		return _web_sites[origin]
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	dialog.dialog_text = "The page %s wants to control My Touch: run its commands, see the canvas and your projects.\n\nAllow it for this session?" % origin
	dialog.get_ok_button().text = "Allow"
	dialog.add_cancel_button("Deny")
	mt_globals.main_window.add_child(dialog)
	_web_sites[origin] = await dialog.ask() == "ok"
	status_changed.emit()
	return _web_sites[origin]

# -----------------------------------------------------------------------
#                               JSON-RPC / MCP
# -----------------------------------------------------------------------

## One JSON-RPC message in, the answer out ({} for notifications).
func handle_message(text : String, via := "http") -> Dictionary:
	var message = JSON.parse_string(text)
	if !(message is Dictionary):
		return _error(null, -32700, "Parse error")
	var id = message.get("id")
	if id is float and id == floorf(id): # JSON numbers come in as floats; answer with the id as sent
		id = int(id)
	var method : String = message.get("method", "")
	var params : Dictionary = message.get("params", {}) if message.get("params") is Dictionary else {}
	if id == null: # Notifications (e.g. notifications/initialized) need no answer
		return {}
	request_count += 1
	last_request_msec = Time.get_ticks_msec()
	status_changed.emit()
	match method:
		"initialize":
			var client : Dictionary = params.get("clientInfo", {}) if params.get("clientInfo") is Dictionary else {}
			_note_agent(str(client.get("name", "an agent")), str(client.get("version", "")), via)
			return _result(id, {
				"protocolVersion": params.get("protocolVersion", PROTOCOL_VERSION),
				"capabilities": {"tools": {"listChanged": false}},
				"serverInfo": {"name": SERVER_NAME, "version": str(ProjectSettings.get_setting("application/config/actual_release", ""))},
				"instructions": "My Touch, a painting app. Every tool is one of its commands (tool names use _ for the dots in the command names). Call api_describe first: it explains coordinates, colors, layers and every command. canvas_snapshot returns a picture of the canvas so you can see your work. example_list shows built-in example projects.",
			})
		"ping":
			return _result(id, {})
		"tools/list":
			return _result(id, {"tools": Commands.describe_mcp()})
		"tools/call":
			var tool_name : String = params.get("name", "")
			var started := Time.get_ticks_msec()
			busy_tool = tool_name
			status_changed.emit()
			var result := await _call_tool(tool_name, params.get("arguments", {}) if params.get("arguments") is Dictionary else {})
			busy_tool = ""
			last_request_msec = Time.get_ticks_msec() # "In use" counts from the end of long calls
			var failed : bool = result.get("isError", false)
			activity.append({"time": Time.get_time_string_from_system(), "tool": tool_name, "ok": !failed,
				"ms": Time.get_ticks_msec() - started, "via": via,
				"error": result.content[0].get("text", "") if failed else ""})
			if activity.size() > MAX_ACTIVITY:
				activity.remove_at(0)
			status_changed.emit()
			return _result(id, result)
		_:
			return _error(id, -32601, "Method not found: " + method)

## An agent said hello: listed once per name and connection type, newest last.
func _note_agent(agent_name : String, version : String, via : String):
	for agent in agents.duplicate():
		if agent.name == agent_name and agent.via == via:
			agents.erase(agent)
	agents.append({"name": agent_name, "version": version, "via": via, "time": Time.get_time_string_from_system()})
	if agents.size() > 5:
		agents.remove_at(0)

func _call_tool(tool_name : String, arguments : Dictionary) -> Dictionary:
	var command := Commands.get_command(tool_name)
	if command == null: # MCP names use _ for the dots (layer_add is layer.add)
		for command_name in Commands.get_command_names():
			if command_name.replace(".", "_") == tool_name:
				command = Commands.get_command(command_name)
	if command:
		tool_name = command.name
	if command == null:
		return {"content": [{"type": "text", "text": "Unknown tool " + tool_name}], "isError": true}
	if command.writes_files and !await _allowed_to_write(tool_name, arguments):
		return {"content": [{"type": "text", "text": "The user didn't allow %s to write files." % tool_name}], "isError": true}
	var result : Dictionary = await Commands.execute(tool_name, arguments)
	if !result.ok:
		return {"content": [{"type": "text", "text": result.error}], "isError": true}
	var value = result.get("result")
	# A snapshot comes back as a picture the agent can look at
	if value is Dictionary and value.has("png_base64"):
		return {"content": [{"type": "image", "data": value.png_base64, "mimeType": "image/png"},
			{"type": "text", "text": "%dx%d canvas snapshot" % [value.width, value.height]}]}
	return {"content": [{"type": "text", "text": JSON.stringify(value)}]}

## Preferences: ask before an agent saves or overwrites files, once per session or every time.
func _allowed_to_write(tool_name : String, arguments : Dictionary) -> bool:
	if !mt_globals.get_config("live_server_ask_before_writing"):
		return true
	if _writes_approved_for_session and mt_globals.get_config("live_server_remember_approval"):
		return true
	var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
	var target : String = arguments.get("path", "the current project")
	dialog.dialog_text = "An AI agent (live server) wants to run %s, which writes files:\n%s\n\nAllow it?" % [tool_name, target]
	dialog.get_ok_button().text = "Allow"
	dialog.add_cancel_button("Deny")
	mt_globals.main_window.add_child(dialog)
	var allowed : bool = await dialog.ask() == "ok"
	if allowed:
		_writes_approved_for_session = true
	return allowed

static func _result(id, result : Dictionary) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "result": result}

static func _error(id, code : int, message : String) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}
