extends RefCounted
class_name MTScript

## Runs command scripts: plain command lines (one per line, or several split by ";"), plus a small
## language for loops and values:
##
##   set n = 5                       a variable, from an expression
##   get info = project.info         a command's result into a variable
##   for i in range(n) ... end       also: while <expr>, if <expr> / elif / else / end, break, continue
##   selection.rect x={i * 40} y=10  {expression} inside a command's values ({{ and }} for { and })
##   echo info.canvas_size           shows a value in the results
##
## Expressions are Godot expressions (math, comparisons, and/or/not, [lists], {dictionaries},
## value.key, value.method()), sandboxed: names must be script variables or the functions in
## ALLOWED_NAMES, so a script can't reach the engine, files or the system.

## Functions and constants expressions may use (besides the script's variables).
const ALLOWED_NAMES := [
	"true", "false", "null", "and", "or", "not", "in", "PI", "TAU", "INF", "NAN",
	"abs", "sign", "min", "max", "clamp", "clampf", "clampi", "lerp", "inverse_lerp", "remap",
	"round", "floor", "ceil", "snapped", "sqrt", "pow", "exp", "log", "sin", "cos", "tan", "asin",
	"acos", "atan", "atan2", "deg_to_rad", "rad_to_deg", "fmod", "fposmod", "posmod", "wrapf", "wrapi",
	"randf", "randi", "randf_range", "randi_range", "str", "int", "float", "bool", "len", "range",
	"Color", "Vector2", "Vector2i",
]
const KEYWORDS := ["set", "get", "for", "while", "if", "elif", "else", "end", "echo", "break", "continue"]
## A loop that runs this many times stops the script (it's probably endless).
const MAX_LOOP_ITERATIONS := 100000

var _registry
var _group # CommandRegistry.UndoGroup or null
## Commands that undo or redo: they run outside the script's undo step (see _run_command).
const HISTORY_COMMANDS := ["edit.undo", "edit.redo", "history.jump", "menu.edit_undo", "menu.edit_redo"]
var _variables : Dictionary = {}
var _results : Array = []
var _error : String = ""
var _error_line : int = 0
var _breaking : bool = false
var _continuing : bool = false

## The script language, for api.describe and API.md.
static func describe() -> Dictionary:
	return {
		"summary": "Scripts (script.run, --run, --run-file, script files) are command lines plus variables, loops and conditions. Plain command lines work as they are. A whole script undoes in one step.",
		"syntax": {
			"set name = expression": "a variable (numbers, text, [lists], {dictionaries}, Color(...), Vector2(...))",
			"get name = command line": "a command's result into a variable, e.g. get info = project.info, then info.canvas_size",
			"{expression}": "inside any command value: x={i * 40} color={colors[i % 3]} (lists of 2 numbers become x,y, lists of points become \"x,y x,y\"). Write {{ and }} for literal braces",
			"for name in expression ... end": "over a list, range(n), range(a, b, step), a number, or a dictionary's keys",
			"while expression ... end": "stops after %d rounds" % MAX_LOOP_ITERATIONS,
			"if expression ... elif expression ... else ... end": "conditions: == != < > <= >= and or not in",
			"break / continue": "leave a loop / go to its next round",
			"echo expression": "adds a value to the results (to read values back)",
			"expressions": "math, comparisons, value.key, value[index], value.method(), and only these functions: " + ", ".join(ALLOWED_NAMES.slice(7)),
		},
		"example": "set colors = [\"#e04040\", \"#40a0e0\", \"#f0c040\"]\nlayer.add type=RASTER name=dots\nfor i in range(6)\n    selection.ellipse x={10 + i * 48} y=40 width=40 height=40\n    selection.fill color={colors[i % len(colors)]} layer=dots\nend\nselection.none\nget info = project.info\necho info.canvas_size",
	}

func _init(registry, group = null):
	_registry = registry
	_group = group

## Runs the script. Returns {ok, results: [...], error, line}.
func run(text : String) -> Dictionary:
	var statements := _split_statements(text)
	var parsed := _parse_block(statements, 0, [])
	if _error != "":
		return _failed()
	await _run_block(parsed.body)
	if _error != "":
		return _failed()
	return {"ok": true, "results": _results}

func _failed() -> Dictionary:
	return {"ok": false, "line": _error_line, "error": _error, "results": _results}

func _fail(line : int, message : String):
	if _error == "":
		_error = message
		_error_line = line

# -----------------------------------------------------------------------
#                                 Parsing
# -----------------------------------------------------------------------

## [{line, text}] for every statement, without comments and empty lines.
func _split_statements(text : String) -> Array:
	var statements : Array = []
	var line_number := 0
	for line in text.split("\n"):
		line_number += 1
		var stripped := line.strip_edges()
		if stripped == "" or stripped.begins_with("#"):
			continue
		for part in _registry._split_outside_quotes(stripped, ";"):
			if part.strip_edges() != "":
				statements.append({"line": line_number, "text": part.strip_edges()})
	return statements

## Parses statements from index until one of the stop words (end, elif, else). Returns
## {body: [nodes], index: where it stopped, stopped_by: the word or ""}.
func _parse_block(statements : Array, index : int, stop_words : Array) -> Dictionary:
	var body : Array = []
	while index < statements.size():
		var statement : Dictionary = statements[index]
		var text : String = statement.text
		var line : int = statement.line
		var word := text.get_slice(" ", 0)
		var rest := text.substr(word.length()).strip_edges().trim_suffix(":").strip_edges()
		if word in stop_words:
			return {"body": body, "index": index, "stopped_by": word, "rest": rest}
		index += 1
		match word:
			"set", "get":
				var equals := rest.find("=")
				var var_name := rest.substr(0, equals).strip_edges() if equals != -1 else ""
				if equals == -1 or !var_name.is_valid_identifier() or rest.substr(equals + 1).strip_edges() == "":
					_fail(line, "Write it as: %s name = %s" % [word, "expression" if word == "set" else "command"])
					return {"body": body, "index": index, "stopped_by": ""}
				if var_name in ALLOWED_NAMES or var_name in KEYWORDS:
					_fail(line, "\"%s\" is a reserved name" % var_name)
					return {"body": body, "index": index, "stopped_by": ""}
				body.append({"type": word, "line": line, "name": var_name, "value": rest.substr(equals + 1).strip_edges()})
			"echo":
				body.append({"type": "echo", "line": line, "expr": rest})
			"break", "continue":
				body.append({"type": word, "line": line})
			"for":
				var parts := rest.split(" in ", true, 1)
				if parts.size() != 2 or !parts[0].strip_edges().is_valid_identifier():
					_fail(line, "Write it as: for name in expression")
					return {"body": body, "index": index, "stopped_by": ""}
				var inner := _parse_block(statements, index, ["end"])
				if !_closed(inner, line, "for"):
					return {"body": body, "index": inner.index, "stopped_by": ""}
				index = inner.index + 1
				body.append({"type": "for", "line": line, "name": parts[0].strip_edges(), "expr": parts[1].strip_edges(), "body": inner.body})
			"while":
				var inner := _parse_block(statements, index, ["end"])
				if !_closed(inner, line, "while"):
					return {"body": body, "index": inner.index, "stopped_by": ""}
				index = inner.index + 1
				body.append({"type": "while", "line": line, "expr": rest, "body": inner.body})
			"if":
				if rest == "":
					_fail(line, "Write it as: if expression")
					return {"body": body, "index": index, "stopped_by": ""}
				var node := {"type": "if", "line": line, "branches": [], "else": []}
				var condition := rest
				while true:
					var inner := _parse_block(statements, index, ["elif", "else", "end"])
					if !_closed(inner, line, "if"):
						return {"body": body, "index": inner.index, "stopped_by": ""}
					index = inner.index + 1
					if condition != "":
						node.branches.append([condition, inner.body])
					else:
						node.else = inner.body
					if inner.stopped_by == "end":
						break
					if inner.stopped_by == "elif":
						if condition == "":
							_fail(statements[inner.index].line, "elif after else")
							return {"body": body, "index": index, "stopped_by": ""}
						condition = inner.rest
					else: # else
						if condition == "":
							_fail(statements[inner.index].line, "Two else in one if")
							return {"body": body, "index": index, "stopped_by": ""}
						condition = ""
				body.append(node)
			"end", "elif", "else":
				_fail(line, "\"%s\" without a matching if / for / while" % word)
				return {"body": body, "index": index, "stopped_by": ""}
			_:
				body.append({"type": "command", "line": line, "text": text})
		if _error != "":
			return {"body": body, "index": index, "stopped_by": ""}
	return {"body": body, "index": index, "stopped_by": ""}

func _closed(inner : Dictionary, line : int, opener : String) -> bool:
	if _error != "":
		return false
	if inner.stopped_by == "":
		_fail(line, "This %s has no end" % opener)
		return false
	return true

# -----------------------------------------------------------------------
#                                 Running
# -----------------------------------------------------------------------

func _run_block(body : Array) -> void:
	for node in body:
		if _error != "" or _breaking or _continuing:
			return
		match node.type:
			"command":
				await _run_command(node.text, node.line)
			"set":
				var value = _eval(node.value, node.line)
				if _error == "":
					_variables[node.name] = value
			"get":
				var result = await _run_command(node.value, node.line)
				if _error == "":
					_variables[node.name] = result
			"echo":
				var value = _eval(node.expr, node.line)
				if _error == "":
					_results.append({"line": node.line, "echo": _to_json(value)})
			"break":
				_breaking = true
			"continue":
				_continuing = true
			"if":
				var ran := false
				for branch in node.branches:
					var condition = _eval(branch[0], node.line)
					if _error != "":
						return
					if condition:
						await _run_block(branch[1])
						ran = true
						break
				if !ran:
					await _run_block(node.else)
			"for":
				var items = _eval(node.expr, node.line)
				if _error != "":
					return
				if items is int:
					items = range(items)
				elif items is Dictionary:
					items = items.keys()
				elif items is String:
					items = Array(items.split(""))
				if !(items is Array):
					_fail(node.line, "for needs a list, a number or a dictionary, got %s" % type_string(typeof(items)))
					return
				if items.size() > MAX_LOOP_ITERATIONS:
					_fail(node.line, "for over %d items: more than %d" % [items.size(), MAX_LOOP_ITERATIONS])
					return
				for item in items:
					_variables[node.name] = item
					await _run_block(node.body)
					_continuing = false
					if _breaking or _error != "":
						break
				_breaking = false
			"while":
				var count := 0
				while _error == "":
					var condition = _eval(node.expr, node.line)
					if _error != "" or !condition:
						break
					count += 1
					if count > MAX_LOOP_ITERATIONS:
						_fail(node.line, "This while ran %d times, stopping (is it endless?)" % MAX_LOOP_ITERATIONS)
						break
					await _run_block(node.body)
					_continuing = false
					if _breaking:
						break
				_breaking = false

## Runs one command line ({expressions} in its values filled in). Returns its result.
func _run_command(text : String, line : int):
	var parsed : Dictionary = _registry.parse_line(text)
	if parsed.has("error"):
		_fail(line, parsed.error)
		return null
	var command_name : String = _interpolate(parsed.name, line)
	var args := {}
	for key in parsed.args:
		args[key] = _interpolate(parsed.args[key], line)
	if _error != "":
		return null
	if _group and _leaves_group(command_name.replace(" ", ".")):
		# Undoing past the script's own steps, or a history jump: the real history's turn. The steps
		# so far become one first (the commands after start a new one)
		_group.finish("Script")
	elif _group:
		_group.watch_current()
	var result : Dictionary = await _registry.execute(command_name, args)
	if _group:
		_group.watch_current() # It may have made or opened another project
	_results.append({"command": command_name, "line": line, "result": result})
	if !result.ok:
		_fail(line, result.error)
		return null
	return result.get("result")

## Whether [param command_name] moves through the real history: undo and redo act on the script's own
## steps while it has some to undo / redo, then reach the real history; history jumps always do.
func _leaves_group(command_name : String) -> bool:
	if !(command_name in HISTORY_COMMANDS):
		return false
	var own : UndoRedo = _group.recording(ProjectsManager.current_project)
	if own == null:
		return true
	if command_name in ["edit.undo", "menu.edit_undo"]:
		return !own.has_undo()
	if command_name in ["edit.redo", "menu.edit_redo"]:
		return !own.has_redo()
	return true

# -----------------------------------------------------------------------
#                               Expressions
# -----------------------------------------------------------------------

## Evaluates an expression with the script's variables. Fails the script on errors.
func _eval(text : String, line : int):
	var checked := _check_names(text)
	var unknown : String = checked[1]
	if unknown != "":
		_fail(line, "Unknown name \"%s\" in \"%s\": set it first (set %s = ...), or use one of the functions in api.describe > scripts" % [unknown, text, unknown])
		return null
	var expression := Expression.new()
	if expression.parse(checked[0], PackedStringArray(_variables.keys())) != OK:
		_fail(line, "\"%s\": %s" % [text, expression.get_error_text()])
		return null
	# The helper only gives range() and len(): every other name was checked above
	var value = expression.execute(_variables.values(), _FUNCTIONS, false, false)
	if expression.has_execute_failed():
		_fail(line, "\"%s\": %s" % [text, expression.get_error_text()])
		return null
	return value

## [the expression ready for Expression, the first name that's neither a variable nor allowed (""
## if none)]. Names after a "." (keys, methods of values) are fine: values are plain data (numbers,
## text, lists, dictionaries). range() and len() become the helper's methods.
func _check_names(text : String) -> Array:
	var i := 0
	var previous := ""
	var out := ""
	while i < text.length():
		var character := text[i]
		var start := i
		if character == "\"" or character == "'":
			var end := i + 1
			while end < text.length() and text[end] != character:
				end += 2 if text[end] == "\\" else 1
			i = mini(end + 1, text.length())
			previous = "\""
		elif character.is_valid_int() or (character == "." and i + 1 < text.length() and text[i + 1].is_valid_int() and previous != "name"):
			var end := i + 1
			while end < text.length() and (text[end].is_valid_hex_number() or text[end] in ["x", "X", "b", "B", ".", "_"]):
				end += 1
			i = end
			previous = "number"
		elif character == "_" or character.to_lower() != character.to_upper():
			var end := i + 1
			while end < text.length() and (text[end] == "_" or text[end].is_valid_int() or text[end].to_lower() != text[end].to_upper()):
				end += 1
			var word := text.substr(i, end - i)
			i = end
			if previous != ".":
				if !_variables.has(word) and !(word in ALLOWED_NAMES):
					return [text, word]
				if word in HELPER_FUNCTIONS and !_variables.has(word):
					out += "_mt_" + word
					previous = "name"
					continue
			previous = "name"
		else:
			if character != " " and character != "\t":
				previous = character
			i += 1
		out += text.substr(start, i - start)
	return [out, ""]

## Fills in {expression} parts of a command's value; {{ and }} stand for { and }.
func _interpolate(text : String, line : int) -> String:
	if !("{" in text) and !("}" in text):
		return text
	var out := ""
	var i := 0
	while i < text.length():
		var character := text[i]
		if character == "{" and i + 1 < text.length() and text[i + 1] == "{":
			out += "{"
			i += 2
		elif character == "}" and i + 1 < text.length() and text[i + 1] == "}":
			out += "}"
			i += 2
		elif character == "{":
			var depth := 1
			var end := i + 1
			while end < text.length() and depth > 0:
				if text[end] == "{": depth += 1
				elif text[end] == "}": depth -= 1
				end += 1
			if depth != 0:
				_fail(line, "A { without its } in \"%s\"" % text)
				return text
			out += format_value(_eval(text.substr(i + 1, end - i - 2), line))
			i = end
		else:
			out += character
			i += 1
	return out

## A value written the way command lines take it: Vector2 / [x, y] as x,y, a list of points as
## "x,y x,y", a list of numbers as "a b c", a color as #rrggbb, whole numbers without ".0".
static func format_value(value) -> String:
	if value is String:
		return value
	if value is bool:
		return "true" if value else "false"
	if value is float and value == floorf(value) and absf(value) < 1e15:
		return str(int(value))
	if value is int or value is float:
		return str(value)
	if value is Color:
		return "#" + value.to_html(value.a < 1.0)
	if value is Vector2 or value is Vector2i:
		return "%s,%s" % [format_value(float(value.x)), format_value(float(value.y))]
	if value is Array:
		if value.size() == 2 and value.all(func(v): return v is int or v is float):
			return "%s,%s" % [format_value(value[0]), format_value(value[1])]
		if !value.is_empty() and value.all(func(v): return v is Vector2 or (v is Array and v.size() == 2)):
			return " ".join(value.map(func(v): return format_value(v)))
		if value.all(func(v): return v is int or v is float):
			return " ".join(value.map(func(v): return format_value(v)))
	return JSON.stringify(_to_json(value))

static func _to_json(value):
	if value is Array:
		return value.map(func(v): return _to_json(v))
	if value is Dictionary:
		var out := {}
		for key in value:
			out[key] = _to_json(value[key])
		return out
	return MTCommand._json_value(value)

## GDScript's range() and len() aren't in Godot's Expression: scripts get them from here. The
## name check above only lets these two through (renamed), nothing else of this object.
const HELPER_FUNCTIONS := ["range", "len"]
static var _FUNCTIONS := _Functions.new()

class _Functions extends RefCounted:
	func _mt_range(a, b = null, step = 1) -> Array:
		var start : int = 0 if b == null else int(a)
		var stop : int = int(a) if b == null else int(b)
		if int(step) == 0:
			return []
		var count := maxi(0, ceili(float(stop - start) / float(step)))
		if count > MTScript.MAX_LOOP_ITERATIONS:
			count = MTScript.MAX_LOOP_ITERATIONS + 1 # The loop reports it
		var result : Array = []
		for k in count:
			result.append(start + k * int(step))
		return result

	func _mt_len(value) -> int:
		if value is String or value is Array or value is Dictionary or value is PackedStringArray:
			return value.size() if !(value is String) else value.length()
		return 0
