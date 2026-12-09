class_name LayerEffects
extends RefCounted

## Draws a layer's effect graph (base_layer.effect_graph, see EffectGraph): the layer's node goes
## inside a CanvasGroup drawing it through one shader made from the graph. One group, not one per
## node: Godot ignores the shader of a CanvasGroup inside another one, and one shader has no limits
## on how nodes connect. The group stays the same node while the layer has effects, so changing them
## doesn't need the canvas to place its layers again. Canvas shaders only: works on every renderer.

## Marks the effect group (so a layer's node can tell it's inside one).
const META := "mt_layer_effects"
const COLOR_TYPE := EffectGraph.COLOR
const FLOAT_TYPE := EffectGraph.FLOAT

var layer : base_layer
## The group holding the layer's node while it has effects (the canvas places it instead).
var group : CanvasGroup
var _code := "" # The shader the group has
## Post mode (post_process_layer: the node shows the layers below it): the effects can be mixed with
## the picture as it was (set_amount).
var post := false

func _init(owner_layer : base_layer) -> void:
	layer = owner_layer

## Whether the layer draws through the effect group (the graph changes its picture).
func active() -> bool:
	return EffectGraph.changes_picture(layer.effect_graph) and !layer.draws_graph_itself()

## The group is the layer's own node: a CanvasGroup without a material of its own (a Vector Brush
## layer's strokes). Nested in a group of ours it drew as a white box: the effects go on it instead.
var _own_group := false

## Puts the layer's node inside the group (made as needed) and returns the group.
func wrap(node : Node) -> Node:
	if group == null:
		_own_group = node is CanvasGroup and (node as CanvasGroup).material == null
		group = node if _own_group else CanvasGroup.new()
		group.set_meta(META, true)
		group.material = ShaderMaterial.new()
	update()
	if !_own_group and node.get_parent() != group:
		if node.get_parent():
			node.get_parent().remove_child(node)
		group.add_child(node)
	return group

## Takes the layer's node out of the group and drops it.
func unwrap(node : Node) -> void:
	if group == null:
		return
	if _own_group: # The layer's own node: back as it was
		group.material = null
		group.remove_meta(META)
		group.use_mipmaps = false
		group.fit_margin = 10.0
		group.clear_margin = 10.0
	else:
		if node and node.get_parent() == group:
			group.remove_child(node)
		group.queue_free()
	group = null
	_own_group = false
	_code = ""
	_masks = {}
	_follow_masks()
	_drop_texts({})

## Follows the graph: a new shader when its shape changes, else only its uniforms.
func update() -> void:
	if group == null:
		return
	var built := _build(layer.effect_graph)
	var material := group.material as ShaderMaterial
	if built.code != _code:
		material.shader = _shader(built.code)
		_code = built.code
	for uniform in built.uniforms:
		material.set_shader_parameter(uniform, built.uniforms[uniform])
	_masks = built.masks
	_follow_masks()
	_sync_masks()
	_drop_texts(built.texts)
	var radius : float = built.max_radius
	group.use_mipmaps = built.mipmaps # The blur reads smaller copies of the picture
	group.fit_margin = 10.0 + radius # Blur and line art spread past the layer's edges
	group.clear_margin = 10.0 + radius

## Post mode: how much of the effects shows (0 the picture as it was, 1 fully).
func set_amount(amount : float) -> void:
	if group:
		(group.material as ShaderMaterial).set_shader_parameter("amount", amount)

var _luts := {} # Node id -> [curves, ImageTexture]: remade only when its curves change

## The lookup texture for a curves node.
func _lut(id : int, curves) -> ImageTexture:
	var cached : Array = _luts.get(id, [])
	if !cached.is_empty() and cached[0] == curves:
		return cached[1]
	var image := LayerCurves.lut_image(LayerCurves.normalize(curves))
	var texture : ImageTexture = cached[1] if !cached.is_empty() else null
	if texture:
		texture.update(image)
	else:
		texture = ImageTexture.create_from_image(image)
	_luts[id] = [curves.duplicate(true), texture]
	return texture

static var _shaders := {} # code -> Shader: layers with the same kind of graph share them

# -----------------------------------------------------------------------
#   Selection Mask and Layer nodes: other layers' boundaries and pictures, followed every frame
# -----------------------------------------------------------------------

## The nodes of the current shader reading other layers: {node id: [node type, layer name]}.
var _masks := {}

## Follows the layers the graph reads every frame: they may move, get a new boundary or picture.
func _follow_masks() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var following := tree.process_frame.is_connected(_sync_masks)
	if !_masks.is_empty() and group != null and !following:
		tree.process_frame.connect(_sync_masks)
	elif (_masks.is_empty() or group == null) and following:
		tree.process_frame.disconnect(_sync_masks)

func _sync_masks() -> void:
	if group == null:
		return
	_report_text_bounds()
	var material := group.material as ShaderMaterial
	for id in _masks:
		var values : Dictionary
		match _masks[id][0]:
			"layer_picture": values = picture_uniforms(layer, id, _masks[id][1])
			"text": values = _text_uniforms(id)
			"gradient": values = _gradient_uniforms(id)
			"image": values = _image_uniforms(id)
			"paint": values = _paint_uniforms(id)
			_: values = mask_uniforms(layer, id, _masks[id][1])
		for uniform in values:
			material.set_shader_parameter(uniform, values[uniform])

## The uniforms of a Selection Mask node (id) reading the selection layer [param layer_name] of
## [param owner]'s project: its boundary, and from canvas pixels to the boundary's UV.
static func mask_uniforms(owner : base_layer, id : int, layer_name : String) -> Dictionary:
	var prefix := "u%d_mask" % id
	var source : selection_layer = null
	if owner and owner.parent_project and layer_name != "":
		for other in owner.parent_project._all_layers(owner.parent_project.layers_container.layers):
			if other is selection_layer and other.name == layer_name and other.mask_texture:
				source = other
				break
	if source == null:
		return {prefix + "_on": false}
	var to_uv : Transform2D = source.canvas_to_mask_uv()
	return {prefix: source.mask_texture, prefix + "_on": true, prefix + "_x": to_uv.x, prefix + "_y": to_uv.y, prefix + "_o": to_uv.origin}

## The uniforms of a Layer node (id) reading the layer [param layer_name] of [param owner]'s project:
## its picture, whether premultiplied, and from canvas pixels to the picture's UV.
static func picture_uniforms(owner : base_layer, id : int, layer_name : String) -> Dictionary:
	var prefix := "u%d_pic" % id
	var source : Array = []
	if owner and owner.parent_project and layer_name != "":
		for other in owner.parent_project._all_layers(owner.parent_project.layers_container.layers):
			if other.name == layer_name and other.has_picture():
				source = other.get_picture_source()
				break
	if source.is_empty() or !(source[1] as Node).is_inside_tree():
		return {prefix + "_on": false}
	var to_uv := base_layer.shape_uv_to_canvas(source, _canvas_inverse(source[1])).affine_inverse()
	return {prefix: source[0], prefix + "_on": true, prefix + "_premul": source[2], prefix + "_x": to_uv.x, prefix + "_y": to_uv.y, prefix + "_o": to_uv.origin}

## The Text nodes' pictures: {node id: TextSource}, kept while the shader uses them.
var _texts := {}

## A Text node's picture (made as needed), redrawn when its settings change.
func _text_source(graph : Dictionary, id : int) -> TextSource:
	var source : TextSource = _texts.get(id)
	if source == null:
		source = TextSource.new()
		_texts[id] = source
	var settings := {}
	for setting in ["text", "text_color", "font_size", "font", "font_weight"]:
		settings[setting] = EffectGraph.value_of(graph, id, setting)
	source.set_settings(settings)
	return source

## The first Text node drawing: [TextSource, its offset (layer pixels)], or [] (a text layer's
## shadows and Layer nodes reading it use its picture).
func first_text() -> Array:
	var ids := _texts.keys()
	ids.sort()
	for id in ids:
		return [_texts[id], _text_offset(id)]
	return []

func _text_offset(id : int) -> Vector2:
	return Vector2(float(EffectGraph.value_of(layer.effect_graph, id, "offset_x")), float(EffectGraph.value_of(layer.effect_graph, id, "offset_y")))

## Tells the layer where its Text nodes draw (layer pixels), when it wants to know (a text layer's
## node marks that area, see text_layer).
func _report_text_bounds() -> void:
	if !layer.has_method("_set_source_bounds") or layer.layer_draws_template() >= 0: # (It tells its own then)
		return
	var bounds := Rect2()
	var first := true
	var versions := 0
	for id in _texts:
		_texts[id].check_size()
		versions += _texts[id].version
		var rect := Rect2(_text_offset(id), _texts[id].size())
		bounds = rect if first else bounds.merge(rect)
		first = false
	layer._set_source_bounds(bounds, versions)

## Drops the pictures of Text nodes no longer drawn ([param used]: the ids still drawn).
func _drop_texts(used : Dictionary) -> void:
	for id in _texts.keys():
		if !used.has(id):
			_texts[id].free_viewport()
			_texts.erase(id)
	_report_text_bounds()

## A Text node's uniforms (the same as a Layer node's): its picture, and from canvas pixels to its
## UV: the text's top left at the node's offset from the layer's origin, along the layer's axes.
func _text_uniforms(id : int) -> Dictionary:
	var prefix := "u%d_pic" % id
	var source : TextSource = _texts.get(id)
	var node := layer.main_object as CanvasItem
	if source == null or node == null or !node.is_inside_tree():
		return {prefix + "_on": false}
	source.check_size()
	var offset := _text_offset(id)
	var placed := _canvas_inverse(node) * node.get_global_transform() * Transform2D(0.0, source.size(), 0.0, offset)
	var to_uv := placed.affine_inverse()
	return {prefix: source.texture(), prefix + "_on": true, prefix + "_premul": true, prefix + "_x": to_uv.x, prefix + "_y": to_uv.y, prefix + "_o": to_uv.origin}

## How a drawing node's picture ({t}) and what comes in ({t}u) combine: the picture over or under
## it, or only what comes in when the layer draws the picture itself (inside the group, under
## what comes in already: see base_layer.layer_draws_template).
func _composite(graph : Dictionary, id : int) -> String:
	if id == layer.layer_draws_template():
		return "{t}u"
	return "{t}u + {t} * (1.0 - {t}u.a)" if int(EffectGraph.value_of(graph, id, "draw")) == 1 else "{t} + {t}u * (1.0 - {t}.a)"

## Whether only a node's color and alpha outputs are linked (not its mask, factor...).
static func _only_color_used(graph : Dictionary, id : int) -> bool:
	return !EffectGraph.links(graph).any(func(l): return l[0] == id and !(l[1] in ["color", "alpha"]))

## A Paint node's uniforms (the same as a Layer node's): the layer's own pixels and from canvas
## pixels to their UV.
func _paint_uniforms(id : int) -> Dictionary:
	var prefix := "u%d_pic" % id
	var source : Array = layer.get_shadow_source()
	if source.is_empty() or source[0] == null or !(source[1] as Node).is_inside_tree():
		return {prefix + "_on": false}
	var to_uv := base_layer.shape_uv_to_canvas(source, _canvas_inverse(source[1])).affine_inverse()
	return {prefix: source[0], prefix + "_on": true, prefix + "_premul": layer.picture_is_premultiplied(), prefix + "_x": to_uv.x, prefix + "_y": to_uv.y, prefix + "_o": to_uv.origin}

## The Image nodes' pictures while the shader uses them: {node id: texture} (kept alive here).
var _images := {}

## An Image node's uniforms (the same as a Layer node's): its file's picture, and from canvas pixels
## to its UV: the image's center at the node's offset from the layer's origin, along the layer's axes.
func _image_uniforms(id : int) -> Dictionary:
	var prefix := "u%d_pic" % id
	var graph : Dictionary = layer.effect_graph
	var texture := image_layer.texture_for(layer.parent_project, str(EffectGraph.value_of(graph, id, "image")))
	var node := layer.main_object as CanvasItem
	if texture == null or node == null or !node.is_inside_tree():
		_images.erase(id)
		return {prefix + "_on": false}
	_images[id] = texture
	var size := Vector2(texture.get_size())
	var center := Vector2(float(EffectGraph.value_of(graph, id, "offset_x")), float(EffectGraph.value_of(graph, id, "offset_y")))
	var placed := _canvas_inverse(node) * node.get_global_transform() * Transform2D(0.0, size, 0.0, center - size * 0.5)
	var to_uv := placed.affine_inverse()
	return {prefix: texture, prefix + "_on": true, prefix + "_premul": false, prefix + "_x": to_uv.x, prefix + "_y": to_uv.y, prefix + "_o": to_uv.origin}

## Gradient nodes' color ramps baked into textures: {node id: [ramp text, texture]}.
var _ramps := {}

func _ramp_texture(id : int, ramp : String) -> GradientTexture1D:
	var cached : Array = _ramps.get(id, [])
	if !cached.is_empty() and cached[0] == ramp:
		return cached[1]
	var texture : GradientTexture1D = cached[1] if !cached.is_empty() else GradientTexture1D.new()
	texture.width = 1024 # Sharp enough for Constant steps
	var gradient = GradientText.from_text(ramp)[0]
	texture.gradient = gradient if gradient is Gradient else GradientText.two_colors(Color.BLACK, Color.WHITE)
	_ramps[id] = [ramp, texture]
	return texture

## A Gradient node's uniforms: from canvas pixels to the layer's own (its start and end points are
## there), followed every frame (the layer moves).
func _gradient_uniforms(id : int) -> Dictionary:
	var prefix := "u%d_grad" % id
	var node := layer.main_object as CanvasItem
	var to_local := Transform2D.IDENTITY
	if node != null and node.is_inside_tree():
		to_local = (_canvas_inverse(node) * node.get_global_transform()).affine_inverse()
	return {prefix + "_x": to_local.x, prefix + "_y": to_local.y, prefix + "_o": to_local.origin}

## The canvas node's global transform above [param node], inverted (canvas space: the effect groups').
static func _canvas_inverse(node : Node) -> Transform2D:
	var above : Node = node
	while above != null and !(above is Canvas):
		above = above.get_parent()
	return (above as Node2D).get_global_transform().affine_inverse() if above is Node2D else Transform2D.IDENTITY

static func _shader(code : String) -> Shader:
	if !_shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]

# -----------------------------------------------------------------------
#                          The graph as a shader
# -----------------------------------------------------------------------

## The shader for a graph: {code, uniforms: {name: value}, max_radius, mipmaps}. The group's picture has
## premultiplied colors: blurred as they are (transparent pixels don't darken the edges),
## straightened for the nodes (layer_rgb, layer_a). Unlinked ports read uniforms (u<id>_<port>), so
## changing a value doesn't change the code; options (math operation, blend mode) do.
func _build(graph : Dictionary) -> Dictionary:
	var nodes := EffectGraph.nodes(graph)
	var ctx := {uniforms = {}, declarations = PackedStringArray(), masks = {}, max_radius = 0.0, uses_blur = false,
		uses_line_art = false, functions = PackedStringArray(), canvas_pos = false, texts = {}}
	var body := PackedStringArray()
	var result_rgb := "layer_rgb"
	var result_a := "layer_a"
	for id in EffectGraph.evaluation_order(graph):
		var node : Dictionary = nodes[id]
		var type : Dictionary = EffectGraph.TYPES.get(node.type, {})
		if node.type == "input" or type.is_empty():
			continue # (An unknown node: the nodes reading it fall back to their values)
		if node.type == "output":
			result_rgb = _input_expr(graph, id, "color", COLOR_TYPE, ctx.uniforms, ctx.declarations)
			result_a = _input_expr(graph, id, "alpha", FLOAT_TYPE, ctx.uniforms, ctx.declarations)
			continue
		for output in type.outputs:
			body.append("	%s n%d_%s;" % ["vec3" if output[1] == COLOR_TYPE else "float", id, output[0]])
		body.append("	" + _node_code(graph, id, ctx, false))
	var uniforms : Dictionary = ctx.uniforms
	var declarations := PackedStringArray()
	for declaration in ctx.declarations: # (Nodes also emitted in a blur's function declare twice)
		if !declarations.has(declaration):
			declarations.append(declaration)
	var masks : Dictionary = ctx.masks
	var max_radius : float = ctx.max_radius
	var uses_blur : bool = ctx.uses_blur
	var uses_line_art : bool = ctx.uses_line_art
	var lines := PackedStringArray([
		"shader_type canvas_item;",
		"render_mode unshaded;",
		"uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;",
	])
	if post:
		lines.append("uniform float amount = 1.0;")
	lines.append_array(declarations)
	lines.append_array([
		"float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }",
		"vec3 apply_curves(vec3 c, sampler2D lut) {",
		"	c = clamp(c, 0.0, 1.0) * (255.0 / 256.0) + 0.5 / 256.0;",
		"	return vec3(texture(lut, vec2(c.r, 0.5)).r, texture(lut, vec2(c.g, 0.5)).g, texture(lut, vec2(c.b, 0.5)).b);",
		"}",
	])
	if uses_blur:
		# A Gaussian (sigma a third of the radius) from 7 x 7 samples a third of the radius apart,
		# read from the mipmap whose pixels are about that size: smooth at any radius, one pass
		lines.append_array([
			"vec4 blurred(vec2 uv, vec2 pixel, float radius) {",
			"	float spacing = max(radius, 0.0) / 3.0;",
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
	if uses_line_art:
		# Line art (after "Line art" by Ayano on godotshaders.com, CC0): how much the premultiplied
		# color differs from its neighbors [width] pixels away, eased into a line from [strength] on
		lines.append_array([
			"float line_amount(vec2 uv, vec2 pixel, float width, float strength) {",
			"	vec4 c = textureLod(screen_texture, uv, 0.0);",
			"	vec2 o = pixel * max(width, 0.5);",
			"	float d = length(c - textureLod(screen_texture, uv + vec2(o.x, 0.0), 0.0));",
			"	d = max(d, length(c - textureLod(screen_texture, uv - vec2(o.x, 0.0), 0.0)));",
			"	d = max(d, length(c - textureLod(screen_texture, uv + vec2(0.0, o.y), 0.0)));",
			"	d = max(d, length(c - textureLod(screen_texture, uv - vec2(0.0, o.y), 0.0)));",
			"	return smoothstep(strength, strength * 1.25 + 0.02, d);",
			"}",
		])
	if ctx.canvas_pos or !masks.is_empty():
		# (Selection Mask and Layer nodes)
		# Where the pixel is on the canvas: the group's own space is the canvas's (it stands where
		# the layer's node was, with no transform of its own)
		lines.append_array([
			"varying vec2 canvas_pos;",
			"void vertex() { canvas_pos = VERTEX; }",
			"float selection_at(sampler2D mask, bool on, vec2 x, vec2 y, vec2 o, vec2 at) {",
			"	if (!on) { return 0.0; }",
			"	vec2 uv = x * at.x + y * at.y + o;",
			"	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return 0.0; }",
			"	return texture(mask, uv).r;",
			"}",
		])
		lines.append_array([
			"vec4 picture_at(sampler2D picture, bool on, bool premul, vec2 x, vec2 y, vec2 o, vec2 at) {",
			"	if (!on) { return vec4(0.0); }",
			"	vec2 uv = x * at.x + y * at.y + o;",
			"	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return vec4(0.0); }",
			"	vec4 p = texture(picture, uv);",
			"	return premul ? p : vec4(p.rgb * p.a, p.a);",
			"}",
		])
	lines.append_array(ctx.functions)
	lines.append("void fragment() {")
	lines.append("	vec4 c = textureLod(screen_texture, SCREEN_UV, 0.0);")
	lines.append("	vec3 layer_rgb = c.a > 0.0001 ? c.rgb / c.a : vec3(0.0);")
	lines.append("	float layer_a = c.a;")
	lines.append_array(body)
	lines.append("	vec3 out_rgb = clamp(%s, 0.0, 1.0);" % result_rgb)
	lines.append("	float out_a = clamp(%s, 0.0, 1.0);" % result_a)
	if post:
		lines.append("	vec4 p = mix(c, vec4(out_rgb * out_a, out_a), amount);")
		lines.append("	COLOR = vec4(p.a > 0.0001 ? p.rgb / p.a : vec3(0.0), p.a);")
	else:
		lines.append("	COLOR = vec4(out_rgb, out_a);")
	lines.append("}")
	return {code = "\n".join(lines), uniforms = uniforms, max_radius = max_radius, mipmaps = uses_blur and max_radius > 0.0, masks = masks, texts = ctx.texts}

## One node's code (its outputs n<id>_<port> are declared before). [param ctx]: what the shader
## gathers ({uniforms, declarations, masks, max_radius, uses_blur, uses_line_art, functions,
## canvas_pos}). [param in_function]: inside a blur's sampling function (no blur of blurs there:
## those read the picture as it is).
func _node_code(graph : Dictionary, id : int, ctx : Dictionary, in_function : bool) -> String:
	var node : Dictionary = EffectGraph.nodes(graph)[id]
	var type : Dictionary = EffectGraph.TYPES[node.type]
	var uniforms : Dictionary = ctx.uniforms
	var declarations : PackedStringArray = ctx.declarations
	var masks : Dictionary = ctx.masks
	if node.get("muted", false):
		return _muted_code(graph, id, uniforms, declarations)
	var code : String = type.get("code", "")
	if node.type == "blur" and !in_function and _blur_reads_nodes(graph, id):
		code = "vec4 {t} = blurred_n%d(SCREEN_UV, SCREEN_PIXEL_SIZE, canvas_pos, {i.radius}); {o.color} = {t}.a > 0.0001 ? {t}.rgb / {t}.a : vec3(0.0); {o.alpha} = {t}.a;" % id
		ctx.functions.append(_blur_function(graph, id, ctx))
		ctx.canvas_pos = true
	if node.type == "mix":
		var mode : Array = EffectGraph.MIX_MODES[clampi(int(EffectGraph.value_of(graph, id, "mode")), 0, EffectGraph.MIX_MODES.size() - 1)]
		code = "{o.color} = mix({i.a}, %s, clamp({i.factor}, 0.0, 1.0));" % mode[1].replace("{a}", "{i.a}").replace("{b}", "{i.b}")
	elif node.type == "line_art":
		var over := int(EffectGraph.value_of(graph, id, "mode")) == 1
		code = "float {t} = line_amount(SCREEN_UV, SCREEN_PIXEL_SIZE, {i.width}, {i.strength}); " + \
			("{o.color} = mix(layer_rgb * layer_a, {i.line_color}, {t}); {o.alpha} = max(layer_a, {t}); {o.color} = {o.alpha} > 0.0001 ? {o.color} / {o.alpha} : vec3(0.0);" if over \
			else "{o.color} = {i.line_color}; {o.alpha} = {t};")
	elif node.type == "selection_mask":
		var prefix := "u%d_mask" % id
		declarations.append("uniform sampler2D %s : filter_linear, repeat_disable;" % prefix)
		declarations.append("uniform bool %s_on = false;" % prefix)
		for suffix in ["_x", "_y", "_o"]:
			declarations.append("uniform vec2 %s%s;" % [prefix, suffix])
		code = "{o.mask} = selection_at(%s, %s_on, %s_x, %s_y, %s_o, canvas_pos);" % [prefix, prefix, prefix, prefix, prefix]
		if int(EffectGraph.value_of(graph, id, "area")) == 1:
			code += " {o.mask} = 1.0 - {o.mask};"
		var layer_name := str(EffectGraph.value_of(graph, id, "layer"))
		masks[id] = ["selection_mask", layer_name]
		uniforms.merge(mask_uniforms(layer, id, layer_name), true)
	elif node.type in EffectGraph.DRAWING_NODES and id == layer.layer_draws_template() and _only_color_used(graph, id):
		# The layer draws this picture itself, under what comes in (see base_layer.layer_draws_template)
		code = "{o.color} = {i.color}; {o.alpha} = {i.alpha};"
	elif node.type in ["layer_picture", "text", "image", "paint"]:
		var prefix := "u%d_pic" % id
		declarations.append("uniform sampler2D %s : filter_linear, repeat_disable;" % prefix)
		declarations.append("uniform bool %s_on = false;" % prefix)
		declarations.append("uniform bool %s_premul = true;" % prefix)
		for suffix in ["_x", "_y", "_o"]:
			declarations.append("uniform vec2 %s%s;" % [prefix, suffix])
		code = "vec4 {t} = picture_at(%s, %s_on, %s_premul, %s_x, %s_y, %s_o, canvas_pos); {o.alpha} = {t}.a; {o.color} = {t}.a > 0.0001 ? {t}.rgb / {t}.a : vec3(0.0);" % [prefix, prefix, prefix, prefix, prefix, prefix]
		if node.type == "text":
			# The letters over what comes in, or under it (premultiplied: a over b is a + b * (1 - a.a))
			code = "vec4 {t} = picture_at(%s, %s_on, true, %s_x, %s_y, %s_o, canvas_pos); vec4 {t}u = vec4({i.color} * {i.alpha}, {i.alpha}); {t}u = %s; {o.mask} = {t}.a; {o.alpha} = {t}u.a; {o.color} = {t}u.a > 0.0001 ? {t}u.rgb / {t}u.a : vec3(0.0);" % [prefix, prefix, prefix, prefix, prefix, _composite(graph, id)]
			_text_source(graph, id)
			ctx.texts[id] = true
			masks[id] = ["text", ""]
			uniforms.merge(_text_uniforms(id), true)
		elif node.type == "image":
			# The image over what comes in, or under it (straight colors from the file)
			code = "vec4 {t} = picture_at(%s, %s_on, false, %s_x, %s_y, %s_o, canvas_pos); vec4 {t}u = vec4({i.color} * {i.alpha}, {i.alpha}); {t}u = %s; {o.mask} = {t}.a; {o.alpha} = {t}u.a; {o.color} = {t}u.a > 0.0001 ? {t}u.rgb / {t}u.a : vec3(0.0);" % [prefix, prefix, prefix, prefix, prefix, _composite(graph, id)]
			masks[id] = ["image", ""]
			uniforms.merge(_image_uniforms(id), true)
		elif node.type == "paint":
			# The layer's own pixels over what comes in, or under it
			code = "vec4 {t} = picture_at(%s, %s_on, %s_premul, %s_x, %s_y, %s_o, canvas_pos); vec4 {t}u = vec4({i.color} * {i.alpha}, {i.alpha}); {t}u = %s; {o.mask} = {t}.a; {o.alpha} = {t}u.a; {o.color} = {t}u.a > 0.0001 ? {t}u.rgb / {t}u.a : vec3(0.0);" % [prefix, prefix, prefix, prefix, prefix, prefix, _composite(graph, id)]
			masks[id] = ["paint", ""]
			uniforms.merge(_paint_uniforms(id), true)
		else:
			var layer_name := str(EffectGraph.value_of(graph, id, "layer"))
			masks[id] = ["layer_picture", layer_name]
			uniforms.merge(picture_uniforms(layer, id, layer_name), true)
	elif node.type == "gradient":
		# Where the pixel is in the layer's own space (the points are there), then along the ramp
		var prefix := "u%d_grad" % id
		for suffix in ["_x", "_y", "_o"]:
			declarations.append("uniform vec2 %s%s;" % [prefix, suffix])
		if !"\n".join(ctx.functions).contains("float gradient_factor("):
			ctx.functions.append("\n".join([
				"float gradient_factor(vec2 p, vec2 start, vec2 end, int shape) {",
				"	vec2 dir = end - start;",
				"	float len_sq = max(dot(dir, dir), 0.000001);",
				"	float t = shape == 1 ? length(p - start) / sqrt(len_sq) : dot(p - start, dir) / len_sq;",
				"	return clamp(shape == 2 ? abs(t) : t, 0.0, 1.0);",
				"}"]))
		var shape := clampi(int(EffectGraph.value_of(graph, id, "shape")), 0, 2)
		code = ("vec2 {t}p = %s_x * canvas_pos.x + %s_y * canvas_pos.y + %s_o; {o.factor} = gradient_factor({t}p, {u.start_point}, {u.end_point}, %d); " % [prefix, prefix, prefix, shape]) + \
			"vec4 {t} = texture({u.ramp}, vec2({o.factor}, 0.5)); {t}.rgb *= {t}.a; vec4 {t}u = vec4({i.color} * {i.alpha}, {i.alpha}); {t}u = %s; {o.mask} = {t}.a; {o.alpha} = {t}u.a; {o.color} = {t}u.a > 0.0001 ? {t}u.rgb / {t}u.a : vec3(0.0);" \
			% (_composite(graph, id))
		masks[id] = ["gradient", ""]
		uniforms.merge(_gradient_uniforms(id), true)
	elif node.type == "math":
		var op : Array = EffectGraph.MATH_OPS[clampi(int(EffectGraph.value_of(graph, id, "operation")), 0, EffectGraph.MATH_OPS.size() - 1)]
		code = "{o.value} = %s;" % op[1].replace("{a}", "{i.a}").replace("{b}", "{i.b}")
	for input in type.inputs:
		var key := "{i.%s}" % input.name
		if code.contains(key):
			code = code.replace(key, _input_expr(graph, id, input.name, input.type, uniforms, declarations))
		var ukey := "{u.%s}" % input.name
		if code.contains(ukey):
			var uniform := "u%d_%s" % [id, input.name]
			code = code.replace(ukey, uniform)
			if input.type == EffectGraph.CURVES:
				declarations.append("uniform sampler2D %s : filter_linear, repeat_disable;" % uniform)
				uniforms[uniform] = _lut(id, EffectGraph.value_of(graph, id, input.name))
			elif input.type == EffectGraph.COLOR_SETTING:
				declarations.append("uniform vec3 %s : source_color;" % uniform)
				var color : Color = EffectGraph.value_of(graph, id, input.name)
				uniforms[uniform] = Vector3(color.r, color.g, color.b)
			elif input.type == EffectGraph.VEC2:
				declarations.append("uniform vec2 %s;" % uniform)
				uniforms[uniform] = Vector2(EffectGraph.value_of(graph, id, input.name))
			elif input.type == EffectGraph.GRADIENT:
				declarations.append("uniform sampler2D %s : filter_linear, repeat_disable;" % uniform)
				uniforms[uniform] = _ramp_texture(id, str(EffectGraph.value_of(graph, id, input.name)))
	for output in type.outputs:
		code = code.replace("{o.%s}" % output[0], "n%d_%s" % [id, output[0]])
	code = code.replace("{t}", "t%d" % id)
	if node.type in ["selection_mask", "layer_picture", "text", "gradient", "image", "paint"] and code.contains("canvas_pos"):
		ctx.canvas_pos = true
	ctx.uses_blur = ctx.uses_blur or node.type == "blur"
	ctx.uses_line_art = ctx.uses_line_art or node.type == "line_art"
	var margin : String = type.get("margin", "")
	if margin != "": # How far around it reads the picture (the group draws that much more)
		var linked := !EffectGraph.link_into(graph, id, margin).is_empty() and EffectGraph.exposed_into(graph, id, margin).is_empty()
		ctx.max_radius = maxf(ctx.max_radius, 100.0 if linked else float(EffectGraph.value_of(graph, id, margin)))
	return code

## Whether a Blur node blurs other nodes' result (its color or alpha linked from a node other than
## Layer Input), not only the layer's picture.
static func _blur_reads_nodes(graph : Dictionary, id : int) -> bool:
	for port in ["color", "alpha"]:
		var link := EffectGraph.link_into(graph, id, port)
		if !link.is_empty() and EffectGraph.exposed_into(graph, id, port).is_empty() \
				and EffectGraph.nodes(graph).has(link[0]) and EffectGraph.nodes(graph)[link[0]].type != "input":
			return true
	return false

## The nodes [param id]'s inputs depend on (not the Layer Input), in evaluation order.
static func _upstream(graph : Dictionary, id : int) -> Array:
	var nodes := EffectGraph.nodes(graph)
	var found := {}
	var todo : Array = [id]
	while !todo.is_empty():
		var at : int = todo.pop_back()
		var type : Dictionary = EffectGraph.TYPES.get(nodes[at].type, {})
		for input in type.get("inputs", []):
			var link := EffectGraph.link_into(graph, at, input.name)
			if !link.is_empty() and nodes.has(link[0]) and !found.has(link[0]) and nodes[link[0]].type != "input":
				found[link[0]] = true
				todo.append(link[0])
	return EffectGraph.evaluation_order(graph).filter(func(n): return found.has(n))

## A Blur node blurring other nodes' result: the nodes before it run again at each of its
## samples (in a function taking where the sample is), then the samples average like the
## layer's picture does (7 x 7, a third of the radius apart, from the matching mipmap).
func _blur_function(graph : Dictionary, id : int, ctx : Dictionary) -> String:
	var nodes := EffectGraph.nodes(graph)
	var lines := PackedStringArray(["vec4 sample_n%d(vec2 suv, vec2 px, vec2 cpos, float lod) {" % id,
		"	vec4 c = textureLod(screen_texture, suv, lod);",
		"	vec3 layer_rgb = c.a > 0.0001 ? c.rgb / c.a : vec3(0.0);",
		"	float layer_a = c.a;"])
	for at in _upstream(graph, id):
		var type : Dictionary = EffectGraph.TYPES.get(nodes[at].type, {})
		if type.is_empty():
			continue
		for output in type.outputs:
			lines.append("	%s n%d_%s;" % ["vec3" if output[1] == COLOR_TYPE else "float", at, output[0]])
		lines.append("	" + _node_code(graph, at, ctx, true).replace("SCREEN_UV", "suv").replace("SCREEN_PIXEL_SIZE", "px").replace("canvas_pos", "cpos"))
	var color := _input_expr(graph, id, "color", COLOR_TYPE, ctx.uniforms, ctx.declarations)
	var alpha := _input_expr(graph, id, "alpha", FLOAT_TYPE, ctx.uniforms, ctx.declarations)
	lines.append("	float a = clamp(%s, 0.0, 1.0);" % alpha)
	lines.append("	return vec4(clamp(%s, 0.0, 1.0) * a, a);" % color)
	lines.append("}")
	lines.append_array(["vec4 blurred_n%d(vec2 uv, vec2 pixel, vec2 cpos, float radius) {" % id,
		"	float spacing = max(radius, 0.0) / 3.0;",
		"	float lod = log2(max(spacing, 1.0));",
		"	vec4 sum = vec4(0.0);",
		"	float total = 0.0;",
		"	for (int y = -3; y <= 3; y++) {",
		"		for (int x = -3; x <= 3; x++) {",
		"			vec2 o = vec2(float(x), float(y));",
		"			float w = exp(-0.5 * dot(o, o));",
		"			sum += sample_n%d(uv + o * spacing * pixel, pixel, cpos + o * spacing, lod) * w;" % id,
		"			total += w;",
		"		}",
		"	}",
		"	return sum / total;",
		"}"])
	return "\n".join(lines)

## What an input port reads: the linked output (converted between number and color), else its
## value as a uniform, or the layer's picture.
func _input_expr(graph : Dictionary, id : int, port : String, type : String, uniforms : Dictionary, declarations : PackedStringArray) -> String:
	var link := EffectGraph.link_into(graph, id, port)
	var nodes := EffectGraph.nodes(graph)
	var from_exposed := !EffectGraph.exposed_into(graph, id, port).is_empty()
	if !link.is_empty() and nodes.has(link[0]) and !from_exposed: # (Exposed: a value, below)
		var from : Dictionary = nodes[link[0]]
		var from_type := EffectGraph.output_type(from.type, link[1])
		var expr := ""
		if from.type == "input":
			expr = "layer_rgb" if link[1] == "color" else "layer_a"
		elif from_type != "" and !(from.type in ["output"]):
			expr = "n%d_%s" % [link[0], link[1]]
		if expr != "":
			if from_type == type:
				return expr
			return ("vec3(%s)" % expr) if type == COLOR_TYPE else ("luma(%s)" % expr)
	var input := EffectGraph.input_def(nodes[id].type, port)
	var value = input.get("value", 0.0)
	if value is String and value == "layer" and !from_exposed:
		return "layer_rgb"
	if value is String and value == "layer_alpha" and !from_exposed:
		return "layer_a"
	var uniform := "u%d_%s" % [id, port]
	var current = EffectGraph.value_of(graph, id, port)
	if type == COLOR_TYPE:
		if !declarations.has("uniform vec3 %s : source_color;" % uniform):
			declarations.append("uniform vec3 %s : source_color;" % uniform)
		var color : Color = current if current is Color else Color(0.5, 0.5, 0.5)
		uniforms[uniform] = Vector3(color.r, color.g, color.b)
	else:
		if !declarations.has("uniform float %s;" % uniform):
			declarations.append("uniform float %s;" % uniform)
		uniforms[uniform] = float(current)
	return uniform

## A muted node passes on what comes in: color outputs get its chain input (the layer's picture if
## it has none), alpha its alpha input (else the layer's alpha), other numbers its first number input (else 0).
func _muted_code(graph : Dictionary, id : int, uniforms : Dictionary, declarations : PackedStringArray) -> String:
	var node : Dictionary = EffectGraph.nodes(graph)[id]
	var type : Dictionary = EffectGraph.TYPES[node.type]
	var lines := PackedStringArray()
	var chain : String = type.get("chain", "")
	var first_float := ""
	for input in type.inputs:
		if EffectGraph.is_port(input) and input.type == FLOAT_TYPE:
			first_float = input.name
			break
	for output in type.outputs:
		var target := "n%d_%s" % [id, output[0]]
		if output[1] == COLOR_TYPE:
			lines.append("%s = %s;" % [target, _input_expr(graph, id, chain, COLOR_TYPE, uniforms, declarations) if chain != "" else "layer_rgb"])
		elif output[0] == "alpha": # Its alpha input when it has one (after a template's node: that picture's), else the layer's
			lines.append("%s = %s;" % [target, _input_expr(graph, id, "alpha", FLOAT_TYPE, uniforms, declarations) if !EffectGraph.input_def(node.type, "alpha").is_empty() else "layer_a"])
		else:
			lines.append("%s = %s;" % [target, _input_expr(graph, id, first_float, FLOAT_TYPE, uniforms, declarations) if first_float != "" else "0.0"])
	return " ".join(lines)
