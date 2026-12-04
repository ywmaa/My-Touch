extends Node
class_name MCPServer

## The live server: AI agents (MCP clients) call the app's commands while it's open.
##
## Two ways in, the same commands (the Commands registry) behind both:
## - stdio: the agent starts the app with `--no-header -- --mcp` and talks JSON-RPC lines on
##   stdin/stdout (the app's own prints are silenced so stdout stays clean)
## - a local HTTP port (Preferences: "Live server", port), MCP "Streamable HTTP": POST /mcp with
##   a JSON-RPC message, the answer as JSON. Only on this computer (127.0.0.1).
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

func _ready():
	if OS.get_cmdline_user_args().has("--mcp"):
		start_stdio()

func _process(_delta):
	_process_stdio()
	_update_http_listener()
	_process_http()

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
	var response := await handle_message(line)
	if response.is_empty():
		return
	Engine.print_to_stdout = true
	printraw(JSON.stringify(response) + "\n")
	Engine.print_to_stdout = false

# -----------------------------------------------------------------------
#                         Local HTTP port (MCP HTTP)
# -----------------------------------------------------------------------

func _update_http_listener():
	var wanted : bool = mt_globals.get_config("live_server")
	var port : int = int(mt_globals.get_config("live_server_port"))
	if wanted and (_tcp == null or port != _tcp_port):
		_stop_http()
		_tcp = TCPServer.new()
		if _tcp.listen(port, "127.0.0.1") == OK:
			_tcp_port = port
		else:
			push_warning("The live server couldn't use port %d" % port)
			_tcp = null
			_tcp_port = port # Don't retry every frame; changing the port tries again
	elif !wanted and _tcp != null:
		_stop_http()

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
#                               JSON-RPC / MCP
# -----------------------------------------------------------------------

## One JSON-RPC message in, the answer out ({} for notifications).
func handle_message(text : String) -> Dictionary:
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
	match method:
		"initialize":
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
			return _result(id, await _call_tool(params.get("name", ""), params.get("arguments", {}) if params.get("arguments") is Dictionary else {}))
		_:
			return _error(id, -32601, "Method not found: " + method)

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
