class_name EffectGraph
extends RefCounted

## A layer's effects as a node graph (base_layer.effect_graph), like Blender's shader nodes: the
## Layer Input node gives the layer's picture, nodes change it, the Layer Output node takes the
## result. LayerEffects turns it into one shader. Plain data, so it saves with the project and
## undoes as one value:
##   {nodes: {id: {type, pos: Vector2, values: {setting: value}, muted: bool}},
##    links: [[from_id, from_port, to_id, to_port], ...], next_id: int,
##    inputs: [{name, type, value, min, max, step, options, desc}]}
## An input takes one link; unlinked, it uses its value (or the layer's picture, see "layer").
## "inputs" are the exposed inputs, like a Blender node group's: more outputs of the Layer Input
## node, linked to node inputs (settings too: a curve, a blend mode), and the layer's settings in
## the Properties panel and for layer.set. Only they show there, not the nodes' own values.
## {} is no graph (no effects). These functions return changed copies (the layer sets the whole
## graph, which is how undo works).

## Port and setting types.
const COLOR := "color"
const FLOAT := "float"
const CURVES := "curves" # A LayerCurves value (a setting, not a port)
const ENUM := "enum" # An option index (a setting)
const COLOR_SETTING := "color_setting" # A Color (a setting)
const LAYER_REF := "layer_ref" # Another layer's name (a setting, e.g. a selection layer). Its input's "layers":
## "selection" lists only selection layers in the Node Editor, else every layer with a picture.
const STRING := "string" # Text (a setting). Its input's "choices": "fonts" offers the installed fonts.
const GRADIENT := "gradient" # A color ramp (a setting), kept as text (GradientText: "0:#000000 1:#ffffff")
const VEC2 := "vec2" # A point (a setting), in the layer's own pixels
## Nodes drawing a picture of their own over what comes in (a template layer's picture: effects
## added to the layer go after them).
const DRAWING_NODES := ["text", "gradient", "image", "paint", "strokes", "selection"]

## The math node's operations: label, then GLSL with {a} and {b}.
const MATH_OPS := [
	["Add", "{a} + {b}"], ["Subtract", "{a} - {b}"], ["Multiply", "{a} * {b}"],
	["Divide", "({b} != 0.0 ? {a} / {b} : 0.0)"], ["Power", "pow(max({a}, 0.0), {b})"],
	["Minimum", "min({a}, {b})"], ["Maximum", "max({a}, {b})"],
	["Greater Than", "({a} > {b} ? 1.0 : 0.0)"], ["Less Than", "({a} < {b} ? 1.0 : 0.0)"],
	["Absolute", "abs({a})"],
]
## The mix node's blend modes: label, then GLSL blending {a} and {b} (colors).
const MIX_MODES := [
	["Mix", "{b}"], ["Multiply", "{a} * {b}"], ["Screen", "1.0 - (1.0 - {a}) * (1.0 - {b})"],
	["Add", "{a} + {b}"], ["Subtract", "{a} - {b}"],
	["Overlay", "mix(2.0 * {a} * {b}, 1.0 - 2.0 * (1.0 - {a}) * (1.0 - {b}), step(0.5, {a}))"],
	["Difference", "abs({a} - {b})"], ["Darken", "min({a}, {b})"], ["Lighten", "max({a}, {b})"],
]

## The node types. inputs: ports (color, float) and settings (curves, enum, color_setting), each
## {name, type, value (default; "layer" / "layer_alpha": the layer's picture), min, max, step,
## options, desc}. outputs: [[name, type]]. code: GLSL setting the outputs ({o.name}) from the
## inputs ({i.name}), {u.name} being a setting's uniform and {t} a name for temporaries.
## main: the setting the layer setting named like the node changes (layer.set saturation=1.5).
## chain: the color input "Add effect" connects the picture to (the node goes in the chain).
## category: where the add menu lists it ("" for the input and output nodes, never added).
## reads_picture: the node reads the layer's picture around each pixel itself (blur, line art), so
## "Add effect" starts the chain with it; margin: its setting saying how far (canvas pixels) it reads.
const TYPES := {
	"input": {label = "Layer Input", category = "", inputs = [],
		outputs = [["color", COLOR], ["alpha", FLOAT]],
		desc = "the layer's picture: its colors and alpha"},
	"output": {label = "Layer Output", category = "", outputs = [],
		inputs = [{name = "color", type = COLOR, value = "layer"}, {name = "alpha", type = FLOAT, value = "layer_alpha"}],
		desc = "what the layer draws"},
	"exposure": {label = "Exposure", category = "Color", chain = "color", main = "stops",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "stops", type = FLOAT, value = 0.0, min = -5.0, max = 5.0, step = 0.05, desc = "brightness in stops: +1 doubles the light, -1 halves it"}],
		outputs = [["color", COLOR]], code = "{o.color} = {i.color} * exp2({i.stops});",
		desc = "brightness in stops: +1 doubles the light, -1 halves it"},
	"contrast": {label = "Contrast", category = "Color", chain = "color", main = "contrast",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "contrast", type = FLOAT, value = 1.0, min = 0.0, max = 3.0, step = 0.01, desc = "1 unchanged; higher pushes colors away from middle gray, lower toward it"}],
		outputs = [["color", COLOR]], code = "{o.color} = ({i.color} - 0.5) * {i.contrast} + 0.5;",
		desc = "1 unchanged; higher pushes colors away from middle gray, lower toward it"},
	"saturation": {label = "Saturation", category = "Color", chain = "color", main = "saturation",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "saturation", type = FLOAT, value = 1.0, min = 0.0, max = 3.0, step = 0.01, desc = "0 gray, 1 unchanged, 2 twice as colorful"}],
		outputs = [["color", COLOR]], code = "{o.color} = mix(vec3(luma({i.color})), {i.color}, {i.saturation});",
		desc = "0 gray, 1 unchanged, 2 twice as colorful"},
	"gamma": {label = "Gamma", category = "Color", chain = "color", main = "gamma",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "gamma", type = FLOAT, value = 1.0, min = 0.1, max = 5.0, step = 0.01, desc = "above 1 brightens the midtones, below 1 darkens them; black and white stay"}],
		outputs = [["color", COLOR]], code = "{o.color} = pow(max({i.color}, vec3(0.0)), vec3(1.0 / max({i.gamma}, 0.001)));",
		desc = "above 1 brightens the midtones, below 1 darkens them; black and white stay"},
	"curves": {label = "Curves", category = "Color", chain = "color", main = "curves",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "curves", type = CURVES, desc = "a curve per channel mapping input brightness to output: rgb for all three colors, then r, g, b each on its own. As text: \"rgb 0,0 0.25,0.2 0.75,0.85 1,1 | r 0,0 1,0.9\" (points from 0,0 to 1,1, channels left out stay straight)"}],
		outputs = [["color", COLOR]], code = "{o.color} = apply_curves({i.color}, {u.curves});",
		desc = "a curve per channel mapping input brightness to output (rgb, then r, g, b)"},
	"blur": {label = "Blur", category = "Filter", chain = "color", main = "radius", reads_picture = true, margin = "radius",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what to blur: the layer's picture unless linked (linked: the nodes before it run again for each of its 49 samples, slower)"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha blurred with the color: the layer's unless linked"},
			{name = "radius", type = FLOAT, value = 4.0, min = 0.0, max = 100.0, step = 0.5, desc = "blur radius in canvas pixels"}],
		outputs = [["color", COLOR], ["alpha", FLOAT]],
		code = "vec4 {t} = blurred(SCREEN_UV, SCREEN_PIXEL_SIZE, {i.radius}); {o.color} = {t}.a > 0.0001 ? {t}.rgb / {t}.a : vec3(0.0); {o.alpha} = {t}.a;",
		desc = "blurs its color and alpha (radius in canvas pixels): the layer's picture, or the result of the nodes linked into it"},
	"line_art": {label = "Line Art", category = "Filter", main = "strength", reads_picture = true, margin = "width",
		inputs = [{name = "strength", type = FLOAT, value = 0.15, min = 0.0, max = 2.0, step = 0.01, desc = "how different neighboring pixels must be for a line: lower draws more lines (more detail)"},
			{name = "width", type = FLOAT, value = 1.0, min = 0.5, max = 20.0, step = 0.5, desc = "how far apart the compared pixels are (canvas pixels): thicker lines"},
			{name = "line_color", type = COLOR, value = Color(0, 0, 0)},
			{name = "mode", type = ENUM, value = 0, options = ["Lines only", "Lines over the picture"], desc = "only the lines (the rest transparent), or the lines drawn over the picture"}],
		outputs = [["color", COLOR], ["alpha", FLOAT]], code = "", # Made from the mode (see LayerEffects)
		desc = "line art: lines where neighboring colors differ (edges and outlines), like an ink drawing of the picture; it reads the picture itself, so it starts a chain"},
	"mix": {label = "Mix", category = "Color", chain = "a", main = "factor",
		inputs = [{name = "factor", type = FLOAT, value = 0.5, min = 0.0, max = 1.0, step = 0.01, desc = "how much of the blend shows: 0 only A, 1 fully blended"},
			{name = "a", type = COLOR, value = "layer"},
			{name = "b", type = COLOR, value = Color(0.5, 0.5, 0.5)},
			{name = "mode", type = ENUM, value = 0, options = ["Mix", "Multiply", "Screen", "Add", "Subtract", "Overlay", "Difference", "Darken", "Lighten"], desc = "how B blends onto A"}],
		outputs = [["color", COLOR]], code = "", # Made from the mode (see LayerEffects)
		desc = "blends color B onto color A (mix, multiply, screen, add, subtract, overlay, difference, darken, lighten)"},
	"math": {label = "Math", category = "Math", main = "a",
		inputs = [{name = "a", type = FLOAT, value = 0.5, min = -10.0, max = 10.0, step = 0.01},
			{name = "b", type = FLOAT, value = 0.5, min = -10.0, max = 10.0, step = 0.01},
			{name = "operation", type = ENUM, value = 0, options = ["Add", "Subtract", "Multiply", "Divide", "Power", "Minimum", "Maximum", "Greater Than", "Less Than", "Absolute"]}],
		outputs = [["value", FLOAT]], code = "",
		desc = "a math operation on two numbers (add, subtract, multiply, divide, power, minimum, maximum, greater than, less than, absolute)"},
	"value": {label = "Value", category = "Input", main = "value",
		inputs = [{name = "value", type = FLOAT, value = 1.0, min = -10.0, max = 10.0, step = 0.01, setting = true}],
		outputs = [["value", FLOAT]], code = "{o.value} = {i.value};",
		desc = "a number to connect to other nodes"},
	"color_value": {label = "Color", category = "Input", main = "color",
		inputs = [{name = "color", type = COLOR_SETTING, value = Color(1, 0.5, 0.2)}],
		outputs = [["color", COLOR]], code = "{o.color} = {u.color};",
		desc = "a color to connect to other nodes"},
	"selection_mask": {label = "Selection Mask", category = "Input",
		inputs = [{name = "layer", type = LAYER_REF, value = "", layers = "selection", desc = "the selection layer whose boundary to use (where it is now: it follows the layer when moved)"},
			{name = "area", type = ENUM, value = 0, options = ["Inside", "Outside"], desc = "1 inside the boundary (0 outside), or the other way around"}],
		outputs = [["mask", FLOAT]], code = "", # Made from the layer (see LayerEffects)
		desc = "a selection layer's boundary as a number for each pixel: 1 inside, 0 outside (soft at its edges). Connect it to a Mix node's factor to apply effects only inside a selection"},
	"layer_picture": {label = "Layer", category = "Input",
		inputs = [{name = "layer", type = LAYER_REF, value = "", desc = "the layer whose picture to read (where it is now: it follows the layer when moved; its own effects aren't applied; it can be hidden)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT]], code = "", # Made from the layer (see LayerEffects)
		desc = "another layer's picture at each pixel: its color and alpha (0 where it has nothing). Mix it with this layer, use its alpha as a mask, or hide that layer and use it only here"},
	"text": {label = "Text", category = "Input", chain = "color", main = "text",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what the text is drawn over: the layer's picture unless linked"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha of what it's drawn over: the layer's unless linked"},
			{name = "text", type = STRING, value = "Text", desc = "the text, with BBCode for parts of it: [font_size=64], [color=#ffcc00], [b]bold[/b], [i]italic[/i]"},
			{name = "text_color", type = COLOR_SETTING, value = Color(1, 1, 1), desc = "the text's color ([color=...] in the text still wins)"},
			{name = "font_size", type = FLOAT, value = 48.0, min = 1.0, max = 1000.0, step = 1.0, setting = true, desc = "the text's size in canvas pixels"},
			{name = "font", type = STRING, value = "", choices = "fonts", desc = "an installed font's name (see font.list) or a font file path; empty: the app's font"},
			{name = "font_weight", type = FLOAT, value = 400.0, min = 100.0, max = 900.0, step = 100.0, setting = true, desc = "100 thin, 400 regular, 700 bold, 900 black"},
			{name = "offset_x", type = FLOAT, value = 0.0, min = -10000.0, max = 10000.0, step = 1.0, setting = true, desc = "where the text's top left is, from the layer's origin (canvas pixels, the layer's own axes)"},
			{name = "offset_y", type = FLOAT, value = 0.0, min = -10000.0, max = 10000.0, step = 1.0, setting = true, desc = "where the text's top left is, from the layer's origin (canvas pixels, the layer's own axes)"},
			{name = "draw", type = ENUM, value = 0, options = ["Over the input", "Under the input"], desc = "the text over its color input (a caption on a picture), or under it (what comes in covers the text: a text layer's children and the shadows it receives)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT], ["mask", FLOAT]], code = "", # Drawn into a texture of its own (see LayerEffects)
		desc = "text drawn over its color and alpha (the layer's picture unless linked): color and alpha are the result, mask the letters alone (1 on them, 0 elsewhere; a stencil into the output's alpha). A text layer is this node with its settings exposed. Shows only where the layer draws: a paint layer covers the canvas, a text layer the text"},
	"gradient": {label = "Gradient", category = "Input", chain = "color", main = "ramp",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what the gradient is drawn over: the layer's picture unless linked"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha of what it's drawn over: the layer's unless linked"},
			{name = "ramp", type = GRADIENT, value = "0:#000000 1:#ffffff", desc = "the colors along the gradient, as text: \"0:#000000 0.5:#ff0000 1:#ffffff\" (offset:color stops; first word linear, constant or smooth)"},
			{name = "start_point", type = VEC2, value = Vector2(0, 0), desc = "where the gradient starts (its first color), in the layer's own pixels"},
			{name = "end_point", type = VEC2, value = Vector2(100, 0), desc = "where it ends (its last color), in the layer's own pixels"},
			{name = "shape", type = ENUM, value = 0, options = ["Linear", "Radial", "Reflected", "Conic", "Box"], desc = "linear: along the line; radial: circles around the start; reflected: both ways from the start; conic: once around the start, from the line's direction; box: squares around the start, turned with the line"},
			{name = "draw", type = ENUM, value = 0, options = ["Over the input", "Under the input"], desc = "the gradient over its color input, or under it (what comes in covers it: a gradient layer's children)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT], ["mask", FLOAT], ["factor", FLOAT]], code = "", # Made from the shape (see LayerEffects)
		desc = "a gradient drawn over its color and alpha (the layer's picture unless linked): color and alpha are the result, mask the gradient's own alpha, factor where each pixel is along it (0 at the start, 1 at the end; e.g. into a Mix node's factor). A gradient layer is this node with its settings exposed"},
	"image": {label = "Image", category = "Input", chain = "color", main = "image",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what the image is drawn over: the layer's picture unless linked"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha of what it's drawn over: the layer's unless linked"},
			{name = "image", type = STRING, value = "", choices = "images", desc = "the image file: a name in the project's folder (where imported images go), or a full path"},
			{name = "offset_x", type = FLOAT, value = 0.0, min = -10000.0, max = 10000.0, step = 1.0, setting = true, desc = "where the image's center is, from the layer's origin (canvas pixels, the layer's own axes)"},
			{name = "offset_y", type = FLOAT, value = 0.0, min = -10000.0, max = 10000.0, step = 1.0, setting = true, desc = "where the image's center is, from the layer's origin (canvas pixels, the layer's own axes)"},
			{name = "draw", type = ENUM, value = 0, options = ["Over the input", "Under the input"], desc = "the image over its color input, or under it (what comes in covers it: an image layer's children and the shadows it receives)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT], ["mask", FLOAT]], code = "", # Read from the file (see LayerEffects)
		desc = "an image file drawn over its color and alpha (the layer's picture unless linked), its center at the layer's origin: color and alpha are the result, mask the image's own alpha. An image layer is this node with its settings exposed. Shows only where the layer draws"},
	"paint": {label = "Paint", category = "Input",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what the pixels are drawn over: the layer's picture unless linked"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha of what they're drawn over: the layer's unless linked"},
			{name = "draw", type = ENUM, value = 0, options = ["Over the input", "Under the input"], desc = "the pixels over the color input, or under it (what comes in covers them: a paint layer's children and the shadows it receives)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT], ["mask", FLOAT]], code = "", # The layer's pixels (see LayerEffects)
		desc = "the layer's own pixels (what's painted on a paint layer; on other layers their own picture) drawn over its color and alpha: color and alpha are the result, mask the pixels' alpha. A paint layer is this node: switch it off and its painting hides, leaving its children"},
	"strokes": {label = "Brush Strokes", category = "Input",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what the strokes are drawn over: the layer's picture unless linked"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha of what they're drawn over: the layer's unless linked"},
			{name = "draw", type = ENUM, value = 0, options = ["Over the input", "Under the input"], desc = "the strokes over the color input, or under it (what comes in covers them: a vector brush layer's children)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT], ["mask", FLOAT]], code = "", # The layer's strokes (see LayerEffects)
		desc = "the layer's vector brush strokes (lines, fills and gradients kept as editable strokes, see the Stroke Edit tool) drawn over its color and alpha. A vector brush layer is this node; on any layer it makes the Brush paint strokes there. Rewired (drawn by the shader) it shows a drawing of them, updated a few times a second while they change"},
	"selection": {label = "Saved Selection", category = "Input",
		inputs = [{name = "color", type = COLOR, value = "layer", desc = "what the picture is drawn over: the layer's picture unless linked"},
			{name = "alpha", type = FLOAT, value = "layer_alpha", desc = "the alpha of what it's drawn over: the layer's unless linked"},
			{name = "draw", type = ENUM, value = 0, options = ["Over the input", "Under the input"], desc = "the picture over the color input, or under it"}],
		outputs = [["color", COLOR], ["alpha", FLOAT], ["mask", FLOAT]], code = "", # The selection layer's picture (see LayerEffects)
		desc = "a selection layer's own picture (Copy mode: what was copied inside its boundary; Cut a hole: the hole) drawn over its color and alpha: color and alpha are the result, mask the picture's alpha. A selection layer is this node (only selection layers have one's boundary and picture): without it the layer shows nothing, its boundary still works (Load as selection, the Selection Mask node)"},
	"separate_rgb": {label = "Separate RGB", category = "Convert", chain = "color",
		inputs = [{name = "color", type = COLOR, value = "layer"}],
		outputs = [["r", FLOAT], ["g", FLOAT], ["b", FLOAT]],
		code = "{o.r} = {i.color}.r; {o.g} = {i.color}.g; {o.b} = {i.color}.b;",
		desc = "a color's red, green and blue as numbers"},
	"combine_rgb": {label = "Combine RGB", category = "Convert",
		inputs = [{name = "r", type = FLOAT, value = 0.0, min = 0.0, max = 1.0, step = 0.01},
			{name = "g", type = FLOAT, value = 0.0, min = 0.0, max = 1.0, step = 0.01},
			{name = "b", type = FLOAT, value = 0.0, min = 0.0, max = 1.0, step = 0.01}],
		outputs = [["color", COLOR]], code = "{o.color} = vec3({i.r}, {i.g}, {i.b});",
		desc = "a color from red, green and blue numbers"},
	"color_ramp": {label = "Color Ramp", category = "Convert", chain = "fac", main = "ramp",
		inputs = [{name = "fac", type = FLOAT, value = 0.5, min = 0.0, max = 1.0, step = 0.01, desc = "where on the ramp, 0 to 1 (a color linked here gives its brightness)"},
			{name = "ramp", type = GRADIENT, value = "0:#000000 1:#ffffff", desc = "the colors along the ramp, as text: \"0:#000000 0.5:#ff0000 1:#ffffff\" (offset:color stops; first word linear, constant or smooth)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT]],
		code = "vec4 {t} = texture({u.ramp}, vec2(clamp({i.fac}, 0.0, 1.0), 0.5)); {o.color} = {t}.rgb; {o.alpha} = {t}.a;",
		desc = "a color for a number, from a color ramp, like Blender's: 0 gives the first stop's color, 1 the last. Added as an effect it's a gradient map: the picture's brightness picks the colors (its alpha output is the ramp's alpha; the layer's alpha stays)"},
	"invert": {label = "Invert", category = "Color", chain = "color", main = "invert",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "invert", type = FLOAT, value = 1.0, min = 0.0, max = 1.0, step = 0.01, desc = "how much: 0 unchanged, 1 fully inverted (a negative)"}],
		outputs = [["color", COLOR]], code = "{o.color} = mix({i.color}, vec3(1.0) - {i.color}, clamp({i.invert}, 0.0, 1.0));",
		desc = "inverts the colors, like a photo negative (alpha stays): 0 unchanged, 1 fully inverted"},
	"hue": {label = "Hue", category = "Color", chain = "color", main = "hue",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "hue", type = FLOAT, value = 0.0, min = -180.0, max = 180.0, step = 1.0, desc = "how far the colors turn around the color wheel, in degrees (120: red to green, 180: to the opposite color); grays stay"}],
		outputs = [["color", COLOR]], code = "{o.color} = hue_shift({i.color}, {i.hue});",
		desc = "turns the colors around the color wheel (in degrees), keeping their saturation and brightness; with Saturation and Exposure it makes a Hue / Saturation / Value adjustment"},
	"palette": {label = "Palette", category = "Color", chain = "color", main = "colors",
		inputs = [{name = "color", type = COLOR, value = "layer"},
			{name = "colors", type = STRING, value = "#000000 #ffffff", desc = "the palette: colors as hex codes separated by spaces or commas (\"#1a1c2c #5d275d #b13e53 #ef7d57\"), up to 64"},
			{name = "amount", type = FLOAT, value = 1.0, min = 0.0, max = 1.0, step = 0.01, desc = "how much: 0 unchanged, 1 every color snapped to the palette"}],
		outputs = [["color", COLOR]], code = "", # Made from the colors (see LayerEffects)
		desc = "constrains the colors to a palette: each pixel takes the palette color closest to it (pixel art, limited color looks); alpha stays"},
	"outline": {label = "Outline", category = "Filter", main = "width", reads_picture = true, margin = "width",
		inputs = [{name = "width", type = FLOAT, value = 2.0, min = 0.0, max = 32.0, step = 0.5, desc = "how thick the outline is, in canvas pixels"},
			{name = "outline_color", type = COLOR, value = Color(0, 0, 0)},
			{name = "mode", type = ENUM, value = 0, options = ["Outline and picture", "Outline only"], desc = "the outline around the picture, or the outline alone (the rest transparent)"}],
		outputs = [["color", COLOR], ["alpha", FLOAT]], code = "", # Made from the mode (see LayerEffects)
		desc = "an outline around the picture's shape (where it's transparent next to what's drawn), like a sticker's border; it reads the picture itself, so it starts a chain"},
}

## The types "Add effect" (Properties panel, layer.effect_add) can put in the chain.
static func chain_types() -> Array:
	return TYPES.keys().filter(func(t): return TYPES[t].has("chain") or TYPES[t].get("reads_picture", false))

## Whether a port is linkable (else it's a setting edited on the node).
static func is_port(input : Dictionary) -> bool:
	return input.type in [COLOR, FLOAT] and !input.get("setting", false)

static func input_def(type : String, port : String) -> Dictionary:
	for input in TYPES.get(type, {}).get("inputs", []):
		if input.name == port:
			return input
	return {}

static func output_type(type : String, port : String) -> String:
	for output in TYPES.get(type, {}).get("outputs", []):
		if output[0] == port:
			return output[1]
	return ""

## A node's output type in this graph: the Layer Input node also gives the exposed inputs.
static func output_type_in(graph : Dictionary, id : int, port : String) -> String:
	var type : String = nodes(graph).get(id, {}).get("type", "")
	if type == "input" and !(port in ["color", "alpha"]):
		return exposed(graph, port).get("type", "")
	return output_type(type, port)

## The exposed inputs (see the top).
static func inputs(graph : Dictionary) -> Array:
	return graph.get("inputs", [])

## The exposed input with this name, or {}.
static func exposed(graph : Dictionary, input_name : String) -> Dictionary:
	for input in inputs(graph):
		if input.name == input_name:
			return input
	return {}

## The exposed input a node's input is linked to, or {}.
static func exposed_into(graph : Dictionary, id : int, port : String) -> Dictionary:
	var link := link_into(graph, id, port)
	if link.is_empty() or nodes(graph).get(link[0], {}).get("type", "") != "input" or link[1] in ["color", "alpha"]:
		return {}
	return exposed(graph, link[1])

## Whether an output of this type can go into this input: colors and numbers mix (converted);
## settings (curves, options, a setting's color) only take an exposed input of their own type.
static func accepts(input : Dictionary, from_type : String) -> bool:
	if input.is_empty() or from_type == "":
		return false
	if is_port(input):
		return from_type in [COLOR, FLOAT]
	return from_type == input.type

## A setting's default (a fresh copy).
static func default_value(input : Dictionary):
	if input.type == CURVES:
		return LayerCurves.identity()
	return input.get("value", 0.0)

# -----------------------------------------------------------------------
#                              Reading
# -----------------------------------------------------------------------

static func is_empty(graph : Dictionary) -> bool:
	return graph.get("nodes", {}).is_empty()

static func nodes(graph : Dictionary) -> Dictionary:
	return graph.get("nodes", {})

static func links(graph : Dictionary) -> Array:
	return graph.get("links", [])

## The node of a type ("input", "output"), or -1.
static func find_type(graph : Dictionary, type : String) -> int:
	for id in nodes(graph):
		if nodes(graph)[id].type == type:
			return id
	return -1

## The link into an input port, or [].
static func link_into(graph : Dictionary, id : int, port : String) -> Array:
	for link in links(graph):
		if link[2] == id and link[3] == port:
			return link
	return []

## A setting's value on a node (its default if never set).
static func value_of(graph : Dictionary, id : int, setting : String):
	var exposed_input := exposed_into(graph, id, setting)
	if !exposed_input.is_empty():
		return exposed_input.value
	var node : Dictionary = nodes(graph).get(id, {})
	var values : Dictionary = node.get("values", {})
	if values.has(setting):
		return values[setting]
	return default_value(input_def(node.get("type", ""), setting))

## The nodes' names as settings: their type, then "_2", "_3"... in id order (the input and output
## nodes are "input" and "output"). {id: name}
static func names(graph : Dictionary) -> Dictionary:
	var result := {}
	var counts := {}
	var ids := nodes(graph).keys()
	ids.sort()
	for id in ids:
		var type : String = nodes(graph)[id].type
		counts[type] = counts.get(type, 0) + 1
		result[id] = type if counts[type] == 1 else "%s_%d" % [type, counts[type]]
	return result

static func id_named(graph : Dictionary, node_name : String) -> int:
	var all := names(graph)
	for id in all:
		if all[id] == node_name:
			return id
	return -1

## The nodes that make the output, inputs first (each after the nodes it reads). Nodes not
## connected to the output aren't in it.
static func evaluation_order(graph : Dictionary) -> Array:
	var order : Array = []
	var output := find_type(graph, "output")
	if output >= 0:
		_visit(graph, output, order, {})
	return order

static func _visit(graph : Dictionary, id : int, order : Array, seen : Dictionary) -> void:
	if seen.has(id):
		return
	seen[id] = true
	for link in links(graph):
		if link[2] == id and nodes(graph).has(link[0]):
			_visit(graph, link[0], order, seen)
	order.append(id)

## Every node, for showing them (Properties panel, effect_list): the ones making the output first,
## in order, then the others by id.
static func display_order(graph : Dictionary) -> Array:
	var order := evaluation_order(graph)
	var rest := nodes(graph).keys().filter(func(id): return !order.has(id))
	rest.sort()
	return order + rest

## Whether linking from -> to would make a loop (to already feeds from).
static func would_loop(graph : Dictionary, from_id : int, to_id : int) -> bool:
	if from_id == to_id:
		return true
	var stack := [to_id]
	var seen := {}
	while !stack.is_empty():
		var id : int = stack.pop_back()
		if id == from_id:
			return true
		if seen.has(id):
			continue
		seen[id] = true
		for link in links(graph):
			if link[0] == id:
				stack.append(link[2])
	return false

## Whether the graph changes the picture: a node other than the input and output makes the output.
static func changes_picture(graph : Dictionary) -> bool:
	for id in evaluation_order(graph):
		if !(nodes(graph)[id].type in ["input", "output"]):
			return true
	return false

# -----------------------------------------------------------------------
#                    Changing (each returns a changed copy)
# -----------------------------------------------------------------------

## A graph with only the input and output nodes, the picture passing through.
static func make_empty() -> Dictionary:
	return {nodes = {1: {type = "input", pos = Vector2(0, 0)}, 2: {type = "output", pos = Vector2(480, 0)}},
		links = [[1, "color", 2, "color"], [1, "alpha", 2, "alpha"]], next_id = 3, inputs = []}

## Adds a node (not linked) and returns [graph, its id].
static func add_node(graph : Dictionary, type : String, pos : Vector2) -> Array:
	var result := make_empty() if is_empty(graph) else graph.duplicate(true)
	var id : int = result.get("next_id", 1)
	result.next_id = id + 1
	result.nodes[id] = {type = type, pos = pos, values = {}, muted = false}
	return [result, id]

## Links an output to an input (replacing the input's link). Unchanged if it would loop or the
## ports don't exist.
static func connect_ports(graph : Dictionary, from_id : int, from_port : String, to_id : int, to_port : String) -> Dictionary:
	if !nodes(graph).has(from_id) or !nodes(graph).has(to_id) or would_loop(graph, from_id, to_id):
		return graph
	if !accepts(input_def(nodes(graph)[to_id].type, to_port), output_type_in(graph, from_id, from_port)):
		return graph
	var result := disconnect_input(graph, to_id, to_port)
	result.links.append([from_id, from_port, to_id, to_port])
	return result

## Puts an unlinked node into the link going into [param to_id]'s [param to_port], as dropping a
## node on a link does in Blender: what fed that input goes into the node's first input that takes
## it, and the node's first output the input takes goes there instead. Unchanged if the node has
## links already, there's no such link, or the node has no fitting input and output.
static func insert_on_link(graph : Dictionary, id : int, to_id : int, to_port : String) -> Dictionary:
	var link := link_into(graph, to_id, to_port)
	if link.is_empty() or !nodes(graph).has(id) or id == to_id or link[0] == id:
		return graph
	if links(graph).any(func(l): return l[0] == id or l[2] == id):
		return graph
	var type : String = nodes(graph)[id].type
	var from_type := output_type_in(graph, link[0], link[1])
	var into := input_def(nodes(graph)[to_id].type, to_port)
	var node_input := ""
	for input in TYPES.get(type, {}).get("inputs", []):
		if is_port(input) and accepts(input, from_type):
			node_input = input.name
			break
	var node_output := ""
	for output in TYPES.get(type, {}).get("outputs", []):
		if accepts(into, output[1]):
			node_output = output[0]
			break
	if node_input == "" or node_output == "":
		return graph
	var result := connect_ports(graph, link[0], link[1], id, node_input)
	result = connect_ports(result, id, node_output, to_id, to_port) # (Replaces the old link)
	return result if links(result).size() == links(graph).size() + 1 else graph

static func disconnect_input(graph : Dictionary, to_id : int, to_port : String) -> Dictionary:
	var result := graph.duplicate(true)
	result.links = links(result).filter(func(l): return !(l[2] == to_id and l[3] == to_port))
	return result

static func set_value(graph : Dictionary, id : int, setting : String, value) -> Dictionary:
	var result := graph.duplicate(true)
	if result.nodes.has(id):
		if !result.nodes[id].has("values"):
			result.nodes[id].values = {}
		result.nodes[id].values[setting] = value
	return result

## Layer references (Selection Mask nodes) to [param old_name] follow a rename. The graph itself if
## none did.
static func rename_layer_refs(graph : Dictionary, old_name : String, new_name : String) -> Dictionary:
	var result := graph
	for id in nodes(graph):
		for input in TYPES.get(nodes(graph)[id].type, {}).get("inputs", []):
			if input.type == LAYER_REF and value_of(graph, id, input.name) == old_name:
				result = set_value(result, id, input.name, new_name)
	return result

static func set_muted(graph : Dictionary, id : int, muted : bool) -> Dictionary:
	var result := graph.duplicate(true)
	if result.nodes.has(id):
		result.nodes[id].muted = muted
	return result

static func set_position(graph : Dictionary, id : int, pos : Vector2) -> Dictionary:
	var result := graph.duplicate(true)
	if result.nodes.has(id):
		result.nodes[id].pos = pos
	return result

## Removes a node. What it gave on through its chain input carries on: links from its color
## outputs come from what fed that input instead (from the layer if nothing). Without effect nodes
## left, the graph is {}.
static func remove_node(graph : Dictionary, id : int) -> Dictionary:
	var node : Dictionary = nodes(graph).get(id, {})
	if node.is_empty() or node.type in ["input", "output"]:
		return graph
	var result := graph.duplicate(true)
	var feed : Array = []
	var chain : String = TYPES.get(node.type, {}).get("chain", "")
	if chain != "":
		feed = link_into(graph, id, chain)
	var input := find_type(graph, "input")
	var kept : Array = []
	for link in links(graph):
		if link[2] == id:
			continue
		if link[0] == id:
			var through := link_into(graph, id, link[1]) # An output named like a linked input (a blur's alpha): what fed it
			if !through.is_empty() and link[1] != chain:
				kept.append([through[0], through[1], link[2], link[3]])
			elif output_type(node.type, link[1]) == COLOR:
				if !feed.is_empty():
					kept.append([feed[0], feed[1], link[2], link[3]])
				elif input >= 0:
					kept.append([input, "color", link[2], link[3]])
			continue # (Other outputs: the input falls back to its own value)
		kept.append(link)
	result.links = kept
	result.nodes.erase(id)
	result = _drop_unused_inputs(result, graph)
	for other in result.nodes:
		if !(result.nodes[other].type in ["input", "output"]):
			return result
	# Only the input and output left: no graph, unless it's a template's (its node removed: the
	# layer then draws nothing of its own, a plain layer; kept so the template isn't put back)
	return result if result.has("template") else {}

## A copy of some nodes for pasting (the input and output nodes stay out): {nodes: {id: node},
## links: [links between them], inputs: [links into them from other nodes]}. Plain data.
static func copy_nodes(graph : Dictionary, ids : Array) -> Dictionary:
	var copied := {}
	for id in ids:
		var node : Dictionary = nodes(graph).get(id, {})
		if !node.is_empty() and !(node.type in ["input", "output"]):
			copied[id] = node.duplicate(true)
	var inner : Array = []
	var inputs : Array = []
	for link in links(graph):
		if copied.has(link[2]):
			if copied.has(link[0]):
				inner.append(link.duplicate())
			else:
				inputs.append(link.duplicate())
	return {nodes = copied, links = inner, inputs = inputs}

## Adds a copy made by [method copy_nodes], moved by [param offset], with its links between the
## copied nodes; with [param keep_inputs], also the links into them from nodes still in the graph.
## Returns [graph, the new ids].
static func paste_nodes(graph : Dictionary, copied : Dictionary, offset : Vector2, keep_inputs := false) -> Array:
	if copied.get("nodes", {}).is_empty():
		return [graph, []]
	var result := make_empty() if is_empty(graph) else graph.duplicate(true)
	var new_ids := {}
	var old_ids : Array = copied.nodes.keys()
	old_ids.sort() # Keeps their names in the same order
	for old in old_ids:
		var node : Dictionary = copied.nodes[old].duplicate(true)
		node.pos = node.get("pos", Vector2.ZERO) + offset
		var id : int = result.get("next_id", 1)
		result.next_id = id + 1
		result.nodes[id] = node
		new_ids[old] = id
	for link in copied.get("links", []):
		result = connect_ports(result, new_ids[link[0]], link[1], new_ids[link[2]], link[3])
	if keep_inputs:
		for link in copied.get("inputs", []):
			result = connect_ports(result, link[0], link[1], new_ids[link[2]], link[3])
	return [result, new_ids.values()]

## Links the nodes left to right (by position), like Blender's Make Links: each node's first output
## goes into the next node's first free input of the same type (else its first of that type).
static func link_in_order(graph : Dictionary, ids : Array) -> Dictionary:
	var sorted := ids.filter(func(id): return nodes(graph).has(id))
	sorted.sort_custom(func(a, b): return nodes(graph)[a].get("pos", Vector2.ZERO).x < nodes(graph)[b].get("pos", Vector2.ZERO).x)
	var result := graph
	for i in sorted.size() - 1:
		var from : int = sorted[i]
		var to : int = sorted[i + 1]
		var outputs : Array = TYPES.get(nodes(result)[from].type, {}).get("outputs", [])
		if outputs.is_empty():
			continue
		var port := _input_for(result, to, outputs[0][1])
		if port != "":
			result = connect_ports(result, from, outputs[0][0], to, port)
	return result

## A node's input port to link a [param type] output into: the first free one of that type, else
## the first of that type, else the first free port.
static func _input_for(graph : Dictionary, id : int, type : String) -> String:
	var same : Array = []
	var free : Array = []
	for input in TYPES.get(nodes(graph)[id].type, {}).get("inputs", []):
		if !is_port(input):
			continue
		var unlinked := link_into(graph, id, input.name).is_empty()
		if input.type == type:
			if unlinked:
				return input.name
			same.append(input.name)
		elif unlinked:
			free.append(input.name)
	if !same.is_empty():
		return same[0]
	return free[0] if !free.is_empty() else ""

# -----------------------------------------------------------------------
#                    Exposed inputs (the layer's settings)
# -----------------------------------------------------------------------

## Names an exposed input can't have: the Layer Input node's own outputs (and "+", its empty one).
const RESERVED_NAMES := ["color", "alpha", "+"]

## Exposes a node's input (links it to a new output of the Layer Input node, starting at the
## input's current value) and returns [graph, the name]. [param input_name]: the wanted name
## (default: the input's), made unique and a valid setting name; [param taken]: names to avoid too
## (the layer's own properties).
static func expose(graph : Dictionary, id : int, port : String, input_name := "", taken : Array = []) -> Array:
	var input := input_def(nodes(graph).get(id, {}).get("type", ""), port)
	if input.is_empty() or input.type == LAYER_REF: # (A layer is picked on the node itself)
		return [graph, ""]
	var result := make_empty() if is_empty(graph) else graph.duplicate(true)
	if !result.has("inputs"):
		result.inputs = []
	var source := find_type(result, "input")
	if source < 0:
		return [graph, ""]
	var value = value_of(result, id, port)
	if value is String and is_port(input): # A picture input: exposed as a color to pick
		value = Color(0.5, 0.5, 0.5)
	var entry := {name = unique_input_name(result, input_name if input_name != "" else port, taken),
		type = input.type, value = value, desc = input.get("desc", port.capitalize())}
	for key in ["min", "max", "step", "options", "choices"]:
		if input.has(key):
			entry[key] = input[key]
	result.inputs.append(entry)
	result = disconnect_input(result, id, port)
	result.links.append([source, entry.name, id, port])
	return [result, entry.name]

## A valid setting name (lowercase letters, digits, _) not used yet.
static func unique_input_name(graph : Dictionary, wanted : String, taken : Array = []) -> String:
	var base := ""
	for ch in wanted.strip_edges().to_lower().replace(" ", "_"):
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			base += ch
	if base == "" or (base[0] >= "0" and base[0] <= "9"):
		base = "input_" + base
	var result := base
	var n := 2
	while !exposed(graph, result).is_empty() or RESERVED_NAMES.has(result) or taken.has(result):
		result = "%s_%d" % [base, n]
		n += 1
	return result

## Removes an exposed input: the inputs it fed keep its value as their own.
static func unexpose(graph : Dictionary, input_name : String) -> Dictionary:
	var entry := exposed(graph, input_name)
	if entry.is_empty():
		return graph
	var result := graph.duplicate(true)
	var source := find_type(result, "input")
	for link in links(graph):
		if link[0] == source and link[1] == input_name:
			result = set_value(result, link[2], link[3], entry.value)
	result.links = links(result).filter(func(l): return !(l[0] == source and l[1] == input_name))
	result.inputs = inputs(result).filter(func(i): return i.name != input_name)
	return result

## Renames an exposed input (made unique, see [method unique_input_name]); returns [graph, name].
static func rename_input(graph : Dictionary, old_name : String, new_name : String, taken : Array = []) -> Array:
	if exposed(graph, old_name).is_empty():
		return [graph, ""]
	if new_name == old_name:
		return [graph, old_name]
	var final_name := unique_input_name(graph, new_name, taken)
	var result := graph.duplicate(true)
	var source := find_type(result, "input")
	for input in result.inputs:
		if input.name == old_name:
			input.name = final_name
	for link in result.links:
		if link[0] == source and link[1] == old_name:
			link[1] = final_name
	return [result, final_name]

## A template layer's graph (base_layer: text, gradient...): [param graph] with a [param type] node
## starting the chain. What read the Layer Input's picture reads that node's now (projects with
## effects on such a layer keep them), and so do inputs reading the picture unlinked (a Blur, the
## output). [param settings]: [[node setting, layer setting name]] exposed under [param group],
## set from [param values] (layer setting name -> value). [param node_values]: the node's own.
## Marked "template" so it's done once: a node removed later stays removed.
static func apply_template(graph : Dictionary, type : String, settings : Array, group : String, values : Dictionary, node_values : Dictionary) -> Dictionary:
	var result := make_empty() if is_empty(graph) else graph.duplicate(true)
	var input := find_type(result, "input")
	var output := find_type(result, "output")
	var added := add_node(result, type, result.nodes[input].pos + Vector2(220, 0))
	result = added[0]
	var id : int = added[1]
	for setting in node_values:
		result = set_value(result, id, setting, node_values[setting])
	for link in result.links:
		if link[0] == input and link[1] in ["color", "alpha"]:
			link[0] = id
	for other in nodes(result):
		if other == id:
			continue
		for port in TYPES.get(result.nodes[other].type, {}).get("inputs", []):
			if is_port(port) and port.get("value") is String and link_into(result, other, port.name).is_empty():
				result = connect_ports(result, id, "color" if port.value == "layer" else "alpha", other, port.name)
	result = connect_ports(result, input, "color", id, "color")
	result = connect_ports(result, input, "alpha", id, "alpha")
	result.nodes[output].pos = result.nodes[output].pos.max(result.nodes[id].pos + Vector2(260, 0))
	for pair in settings:
		var exposed := expose(result, id, pair[0], pair[1])
		result = set_input_group(exposed[0], exposed[1], group)
		if values.has(pair[1]):
			result = set_input_value(result, exposed[1], values[pair[1]])
	result.template = type
	return result

## Puts an exposed input in a group of the Properties panel (a template's: "Text Properties"; else
## "Effects").
static func set_input_group(graph : Dictionary, input_name : String, group : String) -> Dictionary:
	var result := graph.duplicate(true)
	for input in result.get("inputs", []):
		if input.name == input_name:
			input.group = group
	return result

static func set_input_value(graph : Dictionary, input_name : String, value) -> Dictionary:
	var result := graph.duplicate(true)
	for input in result.get("inputs", []):
		if input.name == input_name:
			input.value = value
	return result

## Exposed inputs no node reads any more go (after removing a node: an effect added from the
## Properties panel takes its settings with it). [param before]: the graph before, to tell which
## were in use then (ones never linked stay).
static func _drop_unused_inputs(graph : Dictionary, before : Dictionary) -> Dictionary:
	var source := find_type(before, "input")
	var used_before := {}
	for link in links(before):
		if link[0] == source:
			used_before[link[1]] = true
	var used_now := {}
	for link in links(graph):
		if link[0] == source:
			used_now[link[1]] = true
	if graph.has("inputs"):
		graph.inputs = graph.inputs.filter(func(i): return used_now.has(i.name) or !used_before.has(i.name))
	return graph

## Exposes what "Add effect" shows of a node: every input but the picture it works on, named like
## the layer settings were ("saturation" for the main one, "mix_b" for others). Returns the graph.
static func expose_settings(graph : Dictionary, id : int, taken : Array = []) -> Dictionary:
	var type : Dictionary = TYPES.get(nodes(graph).get(id, {}).get("type", ""), {})
	var node_name : String = names(graph).get(id, "")
	var result := graph
	for input in type.get("inputs", []):
		if input.name == type.get("chain", "") or (input.get("value") is String and is_port(input)) or !link_into(result, id, input.name).is_empty():
			continue
		var wanted : String = node_name if type.get("main", "") == input.name else "%s_%s" % [node_name, input.name]
		result = expose(result, id, input.name, wanted, taken)[0]
	return result

## Graphs saved before exposed inputs: every node's unlinked settings were layer settings, so they
## become exposed inputs with the same names (the Properties panel and layer.set stay the same).
static func upgrade(graph : Dictionary) -> Dictionary:
	if is_empty(graph) or graph.has("inputs"):
		return graph
	var result := graph.duplicate(true)
	result.inputs = []
	for id in display_order(result):
		if !(nodes(result)[id].type in ["input", "output"]):
			result = expose_settings(result, id)
	return result

## Adds an effect at the end of the chain (before the output) and returns [graph, id]: what fed the
## output's color goes into its chain input. Blur and Line Art read the layer's picture, so they go at
## the start instead, and the output's alpha comes from them.
static func add_to_chain(graph : Dictionary, type : String) -> Array:
	var result := make_empty() if is_empty(graph) else graph.duplicate(true)
	var output := find_type(result, "output")
	var input := find_type(result, "input")
	if output < 0:
		var made := add_node(result, "output", Vector2(480, 0))
		result = made[0]
		output = made[1]
	var out_pos : Vector2 = result.nodes[output].pos
	var added := add_node(result, type, out_pos)
	result = added[0]
	var id : int = added[1]
	result.nodes[output].pos = out_pos + Vector2(240, 0)
	if TYPES[type].get("reads_picture", false):
		result.nodes[id].pos = (result.nodes[input].pos if input >= 0 else Vector2.ZERO) + Vector2(0, 200)
		# What the chain starts from: the node reading the input's color nearest the output's color
		var start := _chain_start(result, output)
		# After a Text or Gradient node (a template layer's picture): it reads that, not the layer's own drawing
		var after_text : bool = !start.is_empty() and nodes(result).get(start[0], {}).get("type", "") in DRAWING_NODES and !input_def(type, "color").is_empty()
		if start.is_empty():
			result = connect_ports(result, id, "color", output, "color")
		else:
			result = connect_ports(result, id, "color", start[2], start[3])
		if after_text:
			result.nodes[id].pos = result.nodes[start[0]].pos + Vector2(260, 0) # Between the text and what follows
			result = connect_ports(result, start[0], "color", id, "color")
			result = connect_ports(result, start[0], "alpha", id, "alpha")
		var alpha := link_into(result, output, "alpha")
		# (The output's alpha from the node it took the place of, e.g. a paint layer's Paint node: from it now)
		if alpha.is_empty() or (input >= 0 and alpha[0] == input) or (!start.is_empty() and alpha[0] == start[0]):
			result = connect_ports(result, id, "alpha", output, "alpha")
		return [result, id]
	var chain : String = TYPES[type].chain
	var feed := link_into(result, output, "color")
	if !feed.is_empty():
		result = connect_ports(result, feed[0], feed[1], id, chain)
	elif input >= 0:
		result = connect_ports(result, input, "color", id, chain)
	result = connect_ports(result, id, "color", output, "color")
	return [result, id]

## The link where the chain into the output's color starts: following chain inputs back from the
## output, the first link coming from the input node (or [] when the output reads it directly).
static func _chain_start(graph : Dictionary, output : int) -> Array:
	var link := link_into(graph, output, "color")
	var guard := 0
	while !link.is_empty() and guard < 1000:
		guard += 1
		var from : Dictionary = nodes(graph).get(link[0], {})
		if from.get("type", "") == "input":
			return [] if link[2] == output else link
		if from.get("type", "") in DRAWING_NODES: # A text or gradient layer's picture: the chain starts after it
			return link
		var chain : String = TYPES.get(from.get("type", ""), {}).get("chain", "")
		if chain == "":
			return []
		var next := link_into(graph, link[0], chain)
		if next.is_empty():
			return []
		if nodes(graph).get(next[0], {}).get("type", "") == "input":
			return next
		if nodes(graph).get(next[0], {}).get("type", "") in DRAWING_NODES:
			return next
		link = next
	return []

## The graph for an effect list (base_layer.effects, before the graph): a chain, the blurs first
## (added up into one blur, as they were drawn).
static func from_list(effects : Array) -> Dictionary:
	if effects.is_empty():
		return {}
	var graph := make_empty()
	var squares := 0.0
	var blur_enabled := false
	for effect in effects:
		if effect.get("type", "") == "blur":
			squares += pow(maxf(float(effect.get("value", 0.0)), 0.0), 2.0)
			blur_enabled = blur_enabled or effect.get("enabled", true)
	if squares > 0.0:
		var added := add_to_chain(graph, "blur")
		graph = set_value(added[0], added[1], "radius", sqrt(squares))
		graph = set_muted(graph, added[1], !blur_enabled)
	for effect in effects:
		var type : String = effect.get("type", "")
		if type == "blur" or !TYPES.has(type):
			continue
		var added := add_to_chain(graph, type)
		graph = set_value(added[0], added[1], TYPES[type].main, effect.get("value"))
		graph = set_muted(graph, added[1], !effect.get("enabled", true))
	graph.erase("inputs") # Their settings were all layer settings: upgrade exposes them
	return upgrade(graph)

## The node types for api.describe: [{type, label, description, inputs: [{name, type, setting,
## default, min, max, options}], outputs: [{name, type}]}].
static func describe_types() -> Array:
	var result := []
	for type in TYPES:
		var inputs := []
		for input in TYPES[type].inputs:
			var type_names := {CURVES: "curves", ENUM: "enum", COLOR_SETTING: "color", LAYER_REF: "layer name", STRING: "text", GRADIENT: "color ramp", VEC2: "vector2"}
			var entry := {"name": input.name, "type": type_names.get(input.type, input.type), "setting": !is_port(input)}
			var value = input.get("value")
			if input.type == LAYER_REF:
				entry.default = "" # (None picked)
			elif value is String and input.type in [STRING, GRADIENT]:
				entry.default = value
			elif value is String:
				entry.default = "the layer's picture" if value == "layer" else "the layer's alpha"
			elif value != null:
				entry.default = MTCommand._json_value(value)
			for key in ["min", "max", "options"]:
				if input.has(key):
					entry[key] = input[key]
			inputs.append(entry)
		result.append({"type": type, "label": TYPES[type].label, "description": TYPES[type].desc, "inputs": inputs,
			"outputs": TYPES[type].outputs.map(func(o): return {"name": o[0], "type": o[1]})})
	return result
