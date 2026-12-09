extends Node

## Commands autoload: the one list of everything the app can do, for the command line, script
## files, the live server (AI agents) and the app itself. api.describe explains every command so
## an AI model can use the app after one read.
##
## Adding a feature? Register its commands (with a description, typed parameters and an example)
## in src/commands/builtin_commands.gd, or let the automatic ones cover it:
## - every tool gets <tool>.set / <tool>.get from its inspector settings
## - function settings of tools (e.g. switch_color_function) become <tool>.<action>
## - every editor menu item becomes menu.<command>
##
## Command line (after "--" when running from Godot):
##   --describe [file.json]     the API as JSON (stdout or a file)
##   --describe-md [file.md]    the API as Markdown (API.md)
##   --run "cmd a=1; cmd b=2"   run commands, then quit (add --keep-open to stay)
##   --run-file script.txt      run a script file, then quit (add --keep-open to stay)
##   --no-drafts                projects made by the run don't become drafts
##   --mcp                      MCP server on stdin/stdout for AI agents (start with --no-header)
##   --live-server [port]       the MCP HTTP server for this session (Preferences unchanged)

signal command_executed(command_name : String, args : Dictionary, result : Dictionary)

var _commands : Dictionary = {} # name -> MTCommand
var _automatic_ready : bool = false

## The live server for AI agents (MCP over stdio with -- --mcp, or the local port in Preferences).
var mcp_server : MCPServer

func _ready():
	BuiltinCommands.register_all(self)
	mcp_server = MCPServer.new()
	add_child(mcp_server)
	_run_command_line.call_deferred()

# -----------------------------------------------------------------------
#                               Registering
# -----------------------------------------------------------------------

## Adds (or replaces) a command. Returns it, to add examples or a result description.
func register(command_name : String, description : String, params : Array, run : Callable, category := "") -> MTCommand:
	var command := MTCommand.new()
	command.name = command_name
	command.description = description
	command.params.assign(params)
	command.run = run
	command.category = category if category != "" else command_name.get_slice(".", 0)
	_commands[command_name] = command
	return command

func unregister(command_name : String):
	_commands.erase(command_name)

func has_command(command_name : String) -> bool:
	_ensure_automatic()
	return _commands.has(command_name)

func get_command(command_name : String) -> MTCommand:
	_ensure_automatic()
	return _commands.get(command_name)

func get_command_names() -> PackedStringArray:
	_ensure_automatic()
	var names := PackedStringArray(_commands.keys())
	names.sort()
	return names

## Tool and menu commands are made on first use: the tools and the editor exist by then.
func _ensure_automatic():
	if _automatic_ready or mt_globals.main_window == null:
		return
	_automatic_ready = true
	BuiltinCommands.register_automatic(self)

# -----------------------------------------------------------------------
#                                 Running
# -----------------------------------------------------------------------

## Runs one command. Returns {ok: true, result} or {ok: false, error}. Await it: some commands
## take a few frames (painting, fills, snapshots).
func execute(command_name : String, args : Dictionary = {}) -> Dictionary:
	var command := get_command(command_name.replace(" ", "."))
	if command == null:
		return _finish(command_name, args, {"ok": false, "error": "Unknown command \"%s\". Run api.describe for the list." % command_name})
	var checked := {}
	for spec in command.get_params():
		if args.has(spec.name):
			var converted := MTCommand.coerce(args[spec.name], spec)
			if converted[1] != "":
				return _finish(command_name, args, {"ok": false, "error": converted[1]})
			checked[spec.name] = converted[0]
		elif spec.get("required", false):
			return _finish(command_name, args, {"ok": false, "error": "%s needs %s (%s)" % [command.name, spec.name, spec.get("description", "")]})
		elif spec.has("default"):
			# Typed like given values (e.g. an enum name to its index); "" defaults mean "not given"
			var converted_default := MTCommand.coerce(spec.default, spec)
			checked[spec.name] = converted_default[0] if converted_default[1] == "" else spec.default
	for key in args.keys():
		if !checked.has(key):
			if !command.open_params:
				return _finish(command_name, args, {"ok": false, "error": "%s has no parameter \"%s\"" % [command.name, key]})
			checked[key] = args[key]
	var result = await command.run.call(checked) if DisplayServer.get_name() != "headless" else await _run_headless(command, checked)
	if result is MTCommand.Failure:
		return _finish(command.name, args, {"ok": false, "error": result.message})
	return _finish(command.name, args, {"ok": true, "result": MTCommand._json_value(result)})

## Without a display (--headless) nothing is drawn, so commands waiting for a drawn frame
## (painting, fills, snapshots, paint layers) would wait forever: they fail after this long.
const HEADLESS_TIMEOUT_MS := 10000

func _run_headless(command : MTCommand, checked : Dictionary):
	var state := {"done": false, "result": null}
	var runner := func():
		state.result = await command.run.call(checked)
		state.done = true
	runner.call()
	var started := Time.get_ticks_msec()
	while !state.done:
		if Time.get_ticks_msec() - started > HEADLESS_TIMEOUT_MS:
			return MTCommand.fail("%s didn't finish: it needs the GPU, which --headless runs don't have (run with a display instead)" % command.name)
		await get_tree().process_frame
	return state.result

func _finish(command_name : String, args : Dictionary, result : Dictionary) -> Dictionary:
	command_executed.emit(command_name, args, result)
	return result

## Runs a script (see MTScript): command lines, one per line or several separated by ";", "#"
## starts a comment, plus set/get/for/while/if and {expressions}. Stops at the first error. Returns {ok, results: [...], error, line}.
## one_undo_step: everything the script changes in a project undoes (and redoes) in one go,
## even when it stopped at an error.
func run_script(text : String, one_undo_step := true) -> Dictionary:
	var group := UndoGroup.new() if one_undo_step else null
	var result : Dictionary = await MTScript.new(self, group).run(text)
	if group:
		group.finish("Script")
	return result

## Makes many changes one undo step. Godot's nested actions only run their changes when the
## outermost one commits, which breaks commands that build on the previous one (layer.add, then
## layer.set on it). So instead each project records into a temporary history of its own while the
## commands run normally, and at the end that whole history becomes one action of the real
## history: undoing it rewinds the temporary history, redoing replays it. The project's
## ProjectHistory records the steps apart meanwhile, and saves the group as one step doing them all.
class UndoGroup extends RefCounted:
	var _real : Dictionary = {} # Project -> its real UndoRedo, while the temporary one records

	## Swaps in a temporary history for the current project (once per project).
	func watch_current():
		var project : Project = ProjectsManager.current_project
		if project == null or _real.has(project) or project.undo_redo == null:
			return
		_real[project] = project.undo_redo
		project.undo_redo = UndoRedo.new()
		project.history.begin_group()

	## The temporary history recording [param project]'s changes, null when it isn't watched.
	func recording(project : Project) -> UndoRedo:
		return project.undo_redo if project != null and _real.has(project) else null

	## Puts the real histories back, each with the recorded changes as one action.
	func finish(action_name : String):
		for project in _real.keys():
			if !is_instance_valid(project):
				continue # Closed meanwhile: its history went with it
			var recorded : UndoRedo = project.undo_redo
			var real : UndoRedo = _real[project]
			project.undo_redo = real
			var group_steps : Array = project.history.end_group()
			var steps := recorded.get_current_action() + 1 # Steps undone at the end don't count
			if steps <= 0:
				recorded.free()
				continue
			var ops := ProjectHistory.combine(group_steps, steps)
			if group_steps.size() != recorded.get_history_count():
				ops.savable = false # Some changes didn't go through the history
			# The recorded UndoRedo is freed with the action when a new change replaces it
			project.history.commit_step("%s (%d steps)" % [action_name, steps] if steps > 1 else action_name,
				UndoGroup._replay.bind(recorded, steps - 1), UndoGroup._rewind.bind(recorded), recorded,
				ops.do, ops.undo, ops.savable)
			project.grouped_changes += steps - 1
		_real.clear()

	static func _replay(recorded : UndoRedo, last_action : int):
		while recorded.get_current_action() < last_action and recorded.has_redo():
			recorded.redo()

	static func _rewind(recorded : UndoRedo):
		while recorded.has_undo():
			recorded.undo()

## "bucket.fill x=10 y=20 color=#ff0000" or "bucket fill x=10 ..." -> {name, args}.
func parse_line(line : String) -> Dictionary:
	var tokens := _split_outside_quotes(line.strip_edges(), " ")
	var name_parts : PackedStringArray = []
	var args := {}
	for token in tokens:
		if token == "":
			continue
		var equals := token.find("=")
		if equals == -1:
			if !args.is_empty():
				return {"error": "\"%s\": parameters are written name=value" % token}
			name_parts.append(token)
		else:
			var value := token.substr(equals + 1)
			if value.length() >= 2 and value.begins_with("\"") and value.ends_with("\""):
				value = value.substr(1, value.length() - 2)
			args[token.substr(0, equals)] = value
	if name_parts.is_empty():
		return {"error": "No command in \"%s\"" % line}
	return {"name": ".".join(name_parts), "args": args}

static func _split_outside_quotes(text : String, separator : String) -> PackedStringArray:
	var parts : PackedStringArray = []
	var current := ""
	var quoted := false
	var braces := 0 # {expressions} in scripts may hold spaces and ;
	for character in text:
		if character == "\"":
			quoted = !quoted
		elif character == "{" and !quoted:
			braces += 1
		elif character == "}" and braces > 0 and !quoted:
			braces -= 1
		if character == separator and !quoted and braces == 0:
			parts.append(current)
			current = ""
		else:
			current += character
	parts.append(current)
	return parts

# -----------------------------------------------------------------------
#                                Describing
# -----------------------------------------------------------------------

## Everything an AI model needs to use the app: how to call commands, every command, the tools,
## the layer types and the open project.
func describe() -> Dictionary:
	_ensure_automatic()
	var commands : Array = []
	for command_name in get_command_names():
		commands.append(_commands[command_name].to_dict())
	return {
		"app": "My Touch",
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"about": "A painting and image editing app. Projects hold layers (paint, vector brush, image, gradient, text...) drawn on a canvas. Everything the app does is a command listed here.",
		"how_to_call": {
			"command_line": "name param=value param=\"text with spaces\"; next.command ...  (the space form also works: \"layer add\" = layer.add)",
			"script_files": "one command per line (or several separated by ;), # starts a comment, stops at the first error. A whole script is one undo step. Scripts also have variables, loops and conditions (see scripts)",
			"results": "every command returns {ok: true, result} or {ok: false, error}",
			"coordinates": "canvas pixels, (0, 0) at the top left of the canvas",
			"colors": "#rrggbb or #rrggbbaa, or a color name",
			"layers": "by name (see project.info or layer.list)",
		},
		"scripts": MTScript.describe(),
		"param_types": MTCommand.TYPES,
		"layer_types": base_layer.LAYER_TYPE.keys(),
		"graph_node_types": EffectGraph.describe_types(),
		"tools": BuiltinCommands.describe_tools(),
		"project": BuiltinCommands.project_state(),
		"commands": commands,
	}

## The commands as MCP tools (tools/list).
func describe_mcp() -> Array:
	var tools : Array = []
	for command_name in get_command_names():
		tools.append(_commands[command_name].to_mcp_tool())
	return tools

## The API as Markdown (API.md), for people and for agents that read files.
func describe_markdown() -> String:
	var api := describe()
	var md := "# My Touch API\n\n"
	md += "Generated by the app from its command registry (`--describe-md`), do not edit by hand.\n\n"
	md += api.about + "\n\n## How to call commands\n\n"
	for key in api.how_to_call:
		md += "- **%s:** %s\n" % [key.capitalize(), api.how_to_call[key]]
	md += "\nFrom a terminal: `my-touch -- --run \"layer.add type=RASTER name=sky; bucket.fill x=10 y=10 color=#88ccff\"`, "
	md += "`--run-file script.txt`, `--describe api.json`.\n\n## Scripts\n\n" + api.scripts.summary + "\n\n"
	for key in api.scripts.syntax:
		md += "- `%s`: %s\n" % [key, api.scripts.syntax[key]]
	md += "\n```\n" + api.scripts.example + "\n```\n\n## Connecting an AI agent (MCP)\n\n"
	md += "- **The agent starts the app** (stdio): command `my-touch` (or `godot --path <project>`) with arguments `--no-header -- --mcp`. Add `--headless` for no window (no GPU drawing then).\n"
	md += "- **The app is already open** (HTTP): turn on Preferences > Live server, then connect to `http://127.0.0.1:7464/mcp` (the port is in Preferences). Only this computer can connect.\n"
	md += "- **The Web version, from the page hosting it** (postMessage): the page that embeds the app in an iframe (or opened it) posts the same JSON-RPC messages to it and gets the answers as messages. Wait for `{jsonrpc: \"2.0\", method: \"mytouch/ready\"}` from the app first. Pages of the app's own site always can; other sites only with Preferences > Live server on, after the user allows the site.\n"
	md += "  ```js\n  frame.contentWindow.postMessage({jsonrpc: \"2.0\", id: 1, method: \"tools/call\", params: {name: \"layer_add\", arguments: {type: \"RASTER\"}}}, \"*\");\n  window.addEventListener(\"message\", (event) => { if (event.data.id === 1) console.log(event.data.result); });\n  ```\n"
	md += "- Every command is an MCP tool, named with _ for the dots (`layer_add` is `layer.add`). `canvas_snapshot` returns an image. Commands that save or overwrite files ask the user first (Preferences).\n\n## Parameter types\n\n"
	for type in api.param_types:
		md += "- `%s`: %s\n" % [type, api.param_types[type]]
	md += "\n## Layer types\n\n" + ", ".join(api.layer_types) + "\n\n## Effect graph node types\n\nEvery layer that draws a picture has an effect graph (layer.graph_get): Layer Input gives its picture, Layer Output takes what it draws. Inputs marked (setting) can't be linked.\n\n"
	for node in api.graph_node_types:
		var ins : PackedStringArray = []
		for input in node.inputs:
			ins.append("`%s` (%s%s)" % [input.name, input.type, ", setting" if input.setting else ""])
		md += "- `%s` (%s): %s. In: %s. Out: %s\n" % [node.type, node.label, node.description, ", ".join(ins) if !ins.is_empty() else "none", ", ".join(node.outputs.map(func(o): return "`%s` (%s)" % [o.name, o.type])) if !node.outputs.is_empty() else "none"]
	md += "\n## Tools\n\n"
	for tool in api.tools:
		md += "- **%s** (`%s`): %s\n" % [tool.name, tool.id, tool.description]
	var category := ""
	md += "\n## Commands\n"
	for command in api.commands:
		if command.category != category:
			category = command.category
			md += "\n### %s\n" % category
		md += "\n#### `%s`\n\n%s\n" % [command.name, command.description]
		var flags : PackedStringArray = []
		if command.get("writes_files", false): flags.append("writes files")
		if command.get("interactive", false): flags.append("opens a dialog")
		if command.get("accepts_other_params", false): flags.append("accepts other parameters")
		if !flags.is_empty():
			md += "\n_%s_\n" % ", ".join(flags)
		if !command.params.is_empty():
			md += "\n| Parameter | Type | Default | Description |\n|---|---|---|---|\n"
			for spec in command.params:
				var type : String = spec.type
				if spec.has("options"): type += ": " + " / ".join(spec.options)
				if spec.has("min") or spec.has("max"): type += " (%s to %s)" % [str(spec.get("min", "")), str(spec.get("max", ""))]
				var default := "required" if spec.get("required", false) else str(spec.get("default", ""))
				md += "| `%s` | %s | %s | %s |\n" % [spec.name, type, default, spec.get("description", "")]
		if command.has("result"):
			md += "\nReturns: %s\n" % command.result
		if command.has("examples"):
			md += "\n```\n%s\n```\n" % "\n".join(command.examples)
	return md

# -----------------------------------------------------------------------
#                               Command line
# -----------------------------------------------------------------------

func _run_command_line():
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	# The editor and the tools are set up a few frames after start
	while mt_globals.main_window == null or !mt_globals.main_window.is_node_ready():
		await get_tree().process_frame
	for i in 5:
		await get_tree().process_frame
	var keep_open := args.has("--keep-open")
	if args.has("--no-drafts"): # Scripted runs (tests) shouldn't leave drafts behind
		ProjectsManager.drafts_paused = true
	var handled := false
	var failed := false
	for i in args.size():
		var next : String = args[i + 1] if i + 1 < args.size() and !args[i + 1].begins_with("--") else ""
		match args[i]:
			"--describe":
				handled = true
				_output(JSON.stringify(describe(), "\t"), next)
			"--describe-md":
				handled = true
				_output(describe_markdown(), next)
			"--run":
				handled = true
				var result := await run_script(next)
				print(JSON.stringify(result))
				failed = failed or !result.ok
			"--run-file":
				handled = true
				var text := FileAccess.get_file_as_string(next)
				var result := await run_script(text) if text != "" else {"ok": false, "error": "Can't read " + next}
				print(JSON.stringify(result))
				failed = failed or !result.ok
	if handled and !keep_open:
		get_tree().quit(1 if failed else 0)

func _output(text : String, path : String):
	if path == "":
		print(text)
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("Can't write ", path)
		return
	file.store_string(text)
	print("Wrote ", path)
