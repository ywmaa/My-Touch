class_name GradientText

## Color ramps (Gradient) as text, for commands and the API:
##   "0:#000000 0.5:#ff0000 1:#ffffff"          stops as offset:color (commas work too)
##   "constant 0:#000000 0.5:#ff0000 1:#ffffff" first word: linear (default), constant or smooth

const INTERPOLATIONS := ["linear", "constant", "smooth"]
const MODES := [Gradient.GRADIENT_INTERPOLATE_LINEAR, Gradient.GRADIENT_INTERPOLATE_CONSTANT, Gradient.GRADIENT_INTERPOLATE_CUBIC]

static func to_text(gradient : Gradient) -> String:
	var parts : PackedStringArray = []
	var mode := MODES.find(gradient.interpolation_mode)
	if mode > 0:
		parts.append(INTERPOLATIONS[mode])
	for i in gradient.get_point_count():
		var color := gradient.get_color(i)
		parts.append("%s:#%s" % [String.num(gradient.get_offset(i), 3), color.to_html(color.a < 1.0)])
	return " ".join(parts)

## [Gradient, ""] or [null, "what's wrong"].
static func from_text(text : String) -> Array:
	var words := text.replace(",", " ").split(" ", false)
	var mode := Gradient.GRADIENT_INTERPOLATE_LINEAR
	if !words.is_empty() and words[0].to_lower() in INTERPOLATIONS:
		mode = MODES[INTERPOLATIONS.find(words[0].to_lower())]
		words.remove_at(0)
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for word in words:
		var split := word.find(":")
		if split <= 0 or !word.substr(0, split).is_valid_float():
			return [null, "\"%s\" is not offset:color (e.g. 0.5:#ff0000)" % word]
		var color_text := word.substr(split + 1)
		var color := Color.from_string(color_text, Color(0, 0, 0, -1))
		if color.a < 0.0:
			color = Color.from_string("#" + color_text, Color(0, 0, 0, -1))
		if color.a < 0.0:
			return [null, "\"%s\" is not a color" % color_text]
		offsets.append(clampf(word.substr(0, split).to_float(), 0.0, 1.0))
		colors.append(color)
	if offsets.size() < 1:
		return [null, "a color ramp needs at least one offset:color stop"]
	return [make(offsets, colors, mode), ""]

## A Gradient from stops in any order (sorted here).
static func make(offsets : PackedFloat32Array, colors : PackedColorArray, mode := Gradient.GRADIENT_INTERPOLATE_LINEAR) -> Gradient:
	var order : Array = range(offsets.size())
	order.sort_custom(func(a, b): return offsets[a] < offsets[b])
	var gradient := Gradient.new()
	var sorted_offsets := PackedFloat32Array()
	var sorted_colors := PackedColorArray()
	for i in order:
		sorted_offsets.append(offsets[i])
		sorted_colors.append(colors[i])
	gradient.offsets = sorted_offsets
	gradient.colors = sorted_colors
	gradient.interpolation_mode = mode
	return gradient

## A two-color ramp.
static func two_colors(start : Color, end : Color) -> Gradient:
	return make(PackedFloat32Array([0.0, 1.0]), PackedColorArray([start, end]))

## The same ramp with every stop's alpha multiplied (opacity).
static func with_alpha_scaled(gradient : Gradient, factor : float) -> Gradient:
	var copy : Gradient = gradient.duplicate()
	var colors := copy.colors
	for i in colors.size():
		colors[i].a *= factor
	copy.colors = colors
	return copy
