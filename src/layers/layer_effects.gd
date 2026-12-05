class_name LayerEffects
extends RefCounted

## Draws a layer's effects (base_layer.effects: color corrections, blur): the layer's node goes
## inside a CanvasGroup that draws it through one generated shader. One group, not a chain: Godot
## ignores the shader of a CanvasGroup inside another one. So the blur (all of them, added up)
## works first, on the layer as it is, then the color effects in their order. The group stays the
## same node while the layer has effects, so changing them doesn't need the canvas to place its
## layers again. Canvas shaders only: works on every renderer.

## The effects, in the order of the "Add effect" menu. value: the setting's default; the
## shader line changes `rgb` (straight colors, 0..1) using `v`, the setting.
const TYPES := {
	"exposure": {label = "Exposure", value = 0.0, min = -5.0, max = 5.0, step = 0.05,
		desc = "brightness in stops: +1 doubles the light, -1 halves it",
		glsl = "rgb *= exp2(v);"},
	"contrast": {label = "Contrast", value = 1.0, min = 0.0, max = 3.0, step = 0.01,
		desc = "1 unchanged; higher pushes colors away from middle gray, lower toward it",
		glsl = "rgb = (rgb - 0.5) * v + 0.5;"},
	"saturation": {label = "Saturation", value = 1.0, min = 0.0, max = 3.0, step = 0.01,
		desc = "0 gray, 1 unchanged, 2 twice as colorful",
		glsl = "rgb = mix(vec3(dot(rgb, vec3(0.2126, 0.7152, 0.0722))), rgb, v);"},
	"gamma": {label = "Gamma", value = 1.0, min = 0.1, max = 5.0, step = 0.01,
		desc = "above 1 brightens the midtones, below 1 darkens them; black and white stay",
		glsl = "rgb = pow(max(rgb, vec3(0.0)), vec3(1.0 / max(v, 0.001)));"},
	"blur": {label = "Blur", value = 4.0, min = 0.0, max = 100.0, step = 0.5,
		desc = "blur radius in canvas pixels (blurs come before the color effects, whatever their place)"},
}

## Marks the effect group (so a layer's node can tell it's inside one).
const META := "mt_layer_effects"

var layer : base_layer
## The group holding the layer's node while it has effects (the canvas places it instead).
var group : CanvasGroup
var _code := "" # The shader the group has

func _init(owner_layer : base_layer) -> void:
	layer = owner_layer

## The names the effects go by as layer settings: the type, then "_2", "_3"... for more of a kind.
static func names(effects : Array) -> PackedStringArray:
	var result := PackedStringArray()
	var counts := {}
	for effect in effects:
		var type : String = effect.get("type", "")
		counts[type] = counts.get(type, 0) + 1
		result.append(type if counts[type] == 1 else "%s_%d" % [type, counts[type]])
	return result

## A new effect of a type, at its default setting.
static func make(type : String) -> Dictionary:
	return {type = type, value = TYPES[type].value, enabled = true}

## The enabled color effects' indices, in order.
func _color_ops() -> Array:
	var ops := []
	var effects : Array = layer.effects
	for i in effects.size():
		var effect : Dictionary = effects[i]
		if effect.get("enabled", true) and TYPES.has(effect.get("type", "")) and effect.type != "blur":
			ops.append(i)
	return ops

## The blur radius of the enabled blurs together (one after another add up like this).
func _blur_radius() -> float:
	var squares := 0.0
	for effect in layer.effects:
		if effect.get("enabled", true) and effect.get("type", "") == "blur":
			squares += pow(maxf(float(effect.value), 0.0), 2.0)
	return sqrt(squares)

## Whether the layer draws through the effect group (an enabled effect).
func active() -> bool:
	return !_color_ops().is_empty() or _blur_radius() > 0.0

## Puts the layer's node inside the group (made as needed) and returns the group.
func wrap(node : Node) -> Node:
	update()
	if group == null:
		group = CanvasGroup.new()
		group.set_meta(META, true)
		group.material = ShaderMaterial.new()
		update()
	if node.get_parent() != group:
		if node.get_parent():
			node.get_parent().remove_child(node)
		group.add_child(node)
	return group

## Takes the layer's node out of the group and drops it.
func unwrap(node : Node) -> void:
	if group == null:
		return
	if node and node.get_parent() == group:
		group.remove_child(node)
	group.queue_free()
	group = null
	_code = ""

## Follows the effects: a new shader when which ones are on changes, else only its parameters.
func update() -> void:
	if group == null:
		return
	var ops := _color_ops()
	var radius := _blur_radius()
	var code := _shader_code(ops, radius > 0.0)
	var material := group.material as ShaderMaterial
	if code != _code:
		material.shader = _shader(code)
		_code = code
	var effects : Array = layer.effects
	for j in ops.size():
		material.set_shader_parameter("v%d" % j, float(effects[ops[j]].value))
	material.set_shader_parameter("radius", radius)
	group.use_mipmaps = radius > 0.0 # The blur reads smaller copies of the picture
	group.fit_margin = 10.0 + radius # Blur spreads past the layer's edges
	group.clear_margin = 10.0 + radius

static var _shaders := {} # code -> Shader: layers with the same kind of effects share them

static func _shader(code : String) -> Shader:
	if !_shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]

## The group's shader. Its picture has premultiplied colors: blurred as they are (transparent
## pixels don't darken the edges), straightened for the color effects.
func _shader_code(ops : Array, blur : bool) -> String:
	var effects : Array = layer.effects
	var lines := PackedStringArray([
		"shader_type canvas_item;",
		"render_mode unshaded;",
		"uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;",
		"uniform float radius = 0.0;",
	])
	for j in ops.size():
		lines.append("uniform float v%d = 0.0;" % j)
	if blur:
		# A Gaussian (sigma a third of the radius) from 7 x 7 samples a third of the radius apart,
		# read from the mipmap whose pixels are about that size: smooth at any radius, one pass
		lines.append_array([
			"vec4 blurred(vec2 uv, vec2 pixel) {",
			"	float spacing = radius / 3.0;",
			"	float lod = log2(max(spacing, 1.0));",
			"	vec4 sum = vec4(0.0);",
			"	float total = 0.0;",
			"	for (int y = -3; y <= 3; y++) {",
			"		for (int x = -3; x <= 3; x++) {",
			"			vec2 o = vec2(float(x), float(y));",
			"			float w = exp(-0.5 * dot(o, o));",
			"			sum += textureLod(screen_texture, uv + o * spacing * pixel, lod) * w;",
			"			total += w;",
			"		}",
			"	}",
			"	return sum / total;",
			"}",
		])
	lines.append("void fragment() {")
	if blur:
		lines.append("	vec4 c = blurred(SCREEN_UV, SCREEN_PIXEL_SIZE);")
	else:
		lines.append("	vec4 c = textureLod(screen_texture, SCREEN_UV, 0.0);")
	lines.append("	vec3 rgb = c.a > 0.0001 ? c.rgb / c.a : vec3(0.0);")
	for j in ops.size():
		lines.append("	{ float v = v%d; %s }" % [j, TYPES[effects[ops[j]].type].glsl])
	lines.append("	COLOR = vec4(clamp(rgb, 0.0, 1.0), c.a);")
	lines.append("}")
	return "\n".join(lines)
