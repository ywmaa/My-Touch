extends RefCounted
class_name MTCommand

## One thing the app can do, callable from the command line, script files, the live server
## (AI agents) and the app itself. Registered in the Commands autoload, which also describes
## every command for AI models (api.describe).
##
## Parameter specs are dictionaries:
##   name: String, type: String (see TYPES), description: String,
##   optional: default, min, max, step, options (for "enum"), required: bool

## Parameter types, with how they're written in command lines and JSON.
const TYPES := {
	"int": "a whole number",
	"float": "a number",
	"bool": "true or false",
	"string": "text (quote it in command lines if it has spaces)",
	"color": "#rrggbb or #rrggbbaa, or a color name (red, white...)",
	"vector2": "x,y (or [x, y] in JSON)",
	"points": "\"x,y x,y ...\" (or [[x, y], ...] in JSON), canvas pixels",
	"floats": "\"a b c ...\" (or [a, b, ...] in JSON)",
	"enum": "one of the listed options (name or index)",
	"gradient": "color ramp stops as offset:color, optionally after linear, constant or smooth: \"smooth 0:#000000 0.5:#ff0000 1:#ffffff\"",
	"curves": "a curve per channel, channels separated by |, each its name (rgb, r, g, b) then x,y points from 0,0 to 1,1: \"rgb 0,0 0.25,0.2 0.75,0.85 1,1 | r 0,0 1,0.9\" (channels left out stay straight)",
	"layer": "a layer name",
	"path": "a file path",
}

var name : String
var description : String
var params : Array[Dictionary] = []
## When set, returns the parameter specs at call time (e.g. a tool's current settings).
var params_provider : Callable
## Accepts parameters not in the list (checked by the command itself), e.g. layer.set.
var open_params : bool = false
var result_description : String = ""
var examples : PackedStringArray = []
var category : String = ""
## Saves or overwrites files: the permission settings apply (ask / approve per session).
var writes_files : bool = false
## Opens a dialog or a menu that needs someone at the screen.
var interactive : bool = false
## func(args : Dictionary) -> Variant. May await. Return MTCommand.fail("...") on errors.
var run : Callable

func get_params() -> Array[Dictionary]:
	if params_provider.is_valid():
		var provided : Array[Dictionary] = []
		provided.assign(params_provider.call())
		return params + provided
	return params

func find_param(param_name : String) -> Dictionary:
	for spec in get_params():
		if spec.name == param_name:
			return spec
	return {}

# -----------------------------------------------------------------------
#                                 Builders
# -----------------------------------------------------------------------

static func param(p_name : String, type : String, p_description : String, default = null, extra := {}) -> Dictionary:
	var spec := {"name": p_name, "type": type, "description": p_description, "required": default == null}
	if default != null:
		spec.default = default
	spec.merge(extra)
	return spec

func with_examples(p_examples : Array) -> MTCommand:
	examples = PackedStringArray(p_examples)
	return self

func with_result(text : String) -> MTCommand:
	result_description = text
	return self

func writing_files() -> MTCommand:
	writes_files = true
	return self

# -----------------------------------------------------------------------
#                       Values from text or JSON to the type
# -----------------------------------------------------------------------

## Converts a value written in a command line (String) or JSON to the parameter's type.
## Returns [value, error] (error "" when fine).
static func coerce(value, spec : Dictionary) -> Array:
	var type : String = spec.get("type", "string")
	match type:
		"int", "float":
			var number : float
			if value is String:
				if !value.is_valid_float():
					return [null, "%s must be a number, got \"%s\"" % [spec.name, value]]
				number = value.to_float()
			elif value is int or value is float:
				number = value
			else:
				return [null, "%s must be a number" % spec.name]
			if spec.has("min"): number = maxf(number, spec.min)
			if spec.has("max"): number = minf(number, spec.max)
			return [int(round(number)) if type == "int" else number, ""]
		"bool":
			if value is bool: return [value, ""]
			if value is String and value.to_lower() in ["true", "1", "yes", "on"]: return [true, ""]
			if value is String and value.to_lower() in ["false", "0", "no", "off"]: return [false, ""]
			if value is int or value is float: return [value != 0, ""]
			return [null, "%s must be true or false" % spec.name]
		"color":
			if value is Color: return [value, ""]
			if value is String:
				var text : String = value
				var parsed := Color.from_string(text, Color(0, 0, 0, -1))
				if parsed.a < 0.0 and !text.begins_with("#"):
					parsed = Color.from_string("#" + text, Color(0, 0, 0, -1))
				if parsed.a < 0.0:
					return [null, "%s: \"%s\" is not a color" % [spec.name, text]]
				return [parsed, ""]
			if value is Array and value.size() >= 3:
				return [Color(value[0], value[1], value[2], value[3] if value.size() > 3 else 1.0), ""]
			return [null, "%s must be a color" % spec.name]
		"gradient":
			if value is Gradient: return [value, ""]
			if value is String:
				var parsed := GradientText.from_text(value)
				return [parsed[0], "%s: %s" % [spec.name, parsed[1]] if parsed[1] != "" else ""]
			return [null, "%s must be a color ramp like \"0:#000000 1:#ffffff\"" % spec.name]
		"curves":
			if value is Dictionary: return [LayerCurves.normalize(value), ""]
			if value is String:
				var parsed := LayerCurves.from_text(value)
				return [parsed[0], "%s: %s" % [spec.name, parsed[1]] if parsed[1] != "" else ""]
			return [null, "%s must be curves like \"rgb 0,0 0.5,0.6 1,1\"" % spec.name]
		"vector2":
			var numbers := _numbers(value)
			if numbers.size() != 2:
				return [null, "%s must be x,y" % spec.name]
			return [Vector2(numbers[0], numbers[1]), ""]
		"points":
			var points := PackedVector2Array()
			if value is String:
				for pair in value.split(" ", false):
					var xy := _numbers(pair)
					if xy.size() != 2:
						return [null, "%s: \"%s\" is not x,y" % [spec.name, pair]]
					points.append(Vector2(xy[0], xy[1]))
			elif value is Array:
				for item in value:
					var xy := _numbers(item)
					if xy.size() != 2:
						return [null, "%s must be a list of [x, y]" % spec.name]
					points.append(Vector2(xy[0], xy[1]))
			else:
				return [null, "%s must be points" % spec.name]
			return [points, ""]
		"floats":
			var list := PackedFloat32Array()
			if value is String:
				for item in value.replace(",", " ").split(" ", false):
					if !item.is_valid_float():
						return [null, "%s: \"%s\" is not a number" % [spec.name, item]]
					list.append(item.to_float())
			elif value is Array:
				for item in value:
					list.append(float(item))
			else:
				return [null, "%s must be a list of numbers" % spec.name]
			return [list, ""]
		"enum":
			var options : Array = spec.get("options", [])
			if value is int or value is float:
				if int(value) >= 0 and int(value) < options.size():
					return [int(value), ""]
			elif value is String:
				if value.is_valid_int() and int(value) >= 0 and int(value) < options.size():
					return [int(value), ""]
				for i in options.size():
					if String(options[i]).to_lower() == value.to_lower():
						return [i, ""]
			return [null, "%s must be one of: %s" % [spec.name, ", ".join(options)]]
		_: # string, layer, path
			return [str(value), ""]

static func _numbers(value) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if value is Vector2:
		return PackedFloat32Array([value.x, value.y])
	if value is Array:
		for item in value:
			if item is int or item is float:
				result.append(item)
			elif item is String and item.is_valid_float():
				result.append(item.to_float())
		return result
	if value is String:
		for item in value.replace("[", "").replace("]", "").split(",", false):
			if item.strip_edges().is_valid_float():
				result.append(item.strip_edges().to_float())
	return result

# -----------------------------------------------------------------------
#                                Describing
# -----------------------------------------------------------------------

## For api.describe: a plain dictionary (JSON friendly).
func to_dict() -> Dictionary:
	var dict := {"name": name, "description": description, "category": category, "params": []}
	for spec in get_params():
		var out := spec.duplicate()
		for key in out.keys():
			out[key] = _json_value(out[key])
		dict.params.append(out)
	if result_description != "": dict.result = result_description
	if !examples.is_empty(): dict.examples = Array(examples)
	if writes_files: dict.writes_files = true
	if interactive: dict.interactive = true
	if open_params: dict.accepts_other_params = true
	return dict

## As an MCP tool: name, description and a JSON schema of the parameters.
func to_mcp_tool() -> Dictionary:
	var properties := {}
	var required : Array = []
	for spec in get_params():
		properties[spec.name] = _json_schema(spec)
		if spec.get("required", false):
			required.append(spec.name)
	var text := description
	if result_description != "":
		text += " Returns: " + result_description
	# MCP clients (and model APIs) allow only letters, digits, _ and - in tool names: layer.add -> layer_add
	return {"name": name.replace(".", "_"), "description": text,
		"inputSchema": {"type": "object", "properties": properties, "required": required,
			"additionalProperties": open_params}}

static func _json_schema(spec : Dictionary) -> Dictionary:
	var schema := {"description": spec.get("description", "")}
	match spec.type:
		"int": schema.type = "integer"
		"float": schema.type = "number"
		"bool": schema.type = "boolean"
		"enum":
			schema.type = "string"
			schema.enum = spec.get("options", [])
		"vector2":
			schema.type = "array"
			schema.items = {"type": "number"}
			schema.minItems = 2
			schema.maxItems = 2
		"points":
			schema.type = "array"
			schema.items = {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2}
		"floats":
			schema.type = "array"
			schema.items = {"type": "number"}
		_:
			schema.type = "string"
	if spec.type == "color": schema.description += " (#rrggbb[aa] or a color name)"
	if spec.has("min"): schema.minimum = spec.min
	if spec.has("max"): schema.maximum = spec.max
	if spec.has("default"): schema.default = _json_value(spec.default)
	return schema

static func _json_value(value):
	if value is Color: return "#" + value.to_html(value.a < 1.0)
	if value is Vector2: return [value.x, value.y]
	if value is Vector2i: return [value.x, value.y]
	if value is PackedStringArray: return Array(value)
	if value is Gradient: return GradientText.to_text(value)
	if value is Dictionary and value.has("rgb"): return LayerCurves.to_text(value) # Curves
	return value

## Returned by a command's run to report a failure: return MTCommand.fail("why").
class Failure extends RefCounted:
	var message : String
	func _init(p_message : String):
		message = p_message

static func fail(message : String) -> Failure:
	return Failure.new(message)
