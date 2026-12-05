class_name LayerCurves
extends RefCounted

## The Curves effect's setting: a curve per channel mapping input brightness to output (0..1 both
## ways). "rgb" works on the three colors, then "r", "g", "b" on their own one. Stored as
## {rgb: PackedVector2Array, r: ..., g: ..., b: ...} (plain values: saved and undone like any
## setting), each curve its points sorted left to right. Drawn through a small lookup texture.

const CHANNELS : PackedStringArray = ["rgb", "r", "g", "b"]
## Lookup texture width: one texel per input level.
const LUT_SIZE := 256

## The straight curve (changes nothing): ends at 0,0 and 1,1.
static func identity() -> Dictionary:
	var curves := {}
	for channel in CHANNELS:
		curves[channel] = PackedVector2Array([Vector2.ZERO, Vector2.ONE])
	return curves

## A valid curves value from anything close: missing channels straight, points inside 0..1 and
## sorted, at least two per curve, none at the same x.
static func normalize(value) -> Dictionary:
	var curves := identity()
	if !(value is Dictionary):
		return curves
	for channel in CHANNELS:
		var points := PackedVector2Array()
		var given = value.get(channel)
		if given is PackedVector2Array or given is Array:
			for point in given:
				var p := Vector2(point[0], point[1]) if point is Array else point as Vector2
				points.append(p.clamp(Vector2.ZERO, Vector2.ONE))
		var sorted := Array(points)
		sorted.sort_custom(func(a, b): return a.x < b.x)
		points = PackedVector2Array()
		for p in sorted:
			if points.is_empty() or p.x - points[points.size() - 1].x > 0.001:
				points.append(p)
		if points.size() >= 2:
			curves[channel] = points
	return curves

## The curve's output at x: a smooth curve through the points that doesn't overshoot them
## (monotone cubic, Fritsch-Carlson), flat past the ends.
static func sample(points : PackedVector2Array, x : float) -> float:
	var n := points.size()
	if n == 0:
		return x
	if x <= points[0].x:
		return points[0].y
	if x >= points[n - 1].x:
		return points[n - 1].y
	var tangents := _tangents(points)
	var i := 0
	while i < n - 2 and x > points[i + 1].x:
		i += 1
	return _hermite(points, tangents, i, x)

## Every output level at once (LUT_SIZE values), for the lookup texture and the editor's line.
static func bake(points : PackedVector2Array, count := LUT_SIZE) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(count)
	var tangents := _tangents(points)
	var n := points.size()
	var i := 0
	for k in count:
		var x := float(k) / float(count - 1)
		if x <= points[0].x:
			result[k] = points[0].y
		elif x >= points[n - 1].x:
			result[k] = points[n - 1].y
		else:
			while i < n - 2 and x > points[i + 1].x:
				i += 1
			result[k] = clampf(_hermite(points, tangents, i, x), 0.0, 1.0)
	return result

static func _hermite(points : PackedVector2Array, tangents : PackedFloat32Array, i : int, x : float) -> float:
	var a := points[i]
	var b := points[i + 1]
	var h := b.x - a.x
	var t := (x - a.x) / h
	var t2 := t * t
	var t3 := t2 * t
	return (2.0 * t3 - 3.0 * t2 + 1.0) * a.y + (t3 - 2.0 * t2 + t) * h * tangents[i] \
		+ (-2.0 * t3 + 3.0 * t2) * b.y + (t3 - t2) * h * tangents[i + 1]

## Slopes at the points that keep each piece between its two points (no bumps past them).
static func _tangents(points : PackedVector2Array) -> PackedFloat32Array:
	var n := points.size()
	var tangents := PackedFloat32Array()
	tangents.resize(n)
	if n < 2:
		return tangents
	var slopes := PackedFloat32Array()
	for i in n - 1:
		slopes.append((points[i + 1].y - points[i].y) / maxf(points[i + 1].x - points[i].x, 0.0001))
	tangents[0] = slopes[0]
	tangents[n - 1] = slopes[n - 2]
	for i in range(1, n - 1):
		tangents[i] = 0.0 if slopes[i - 1] * slopes[i] <= 0.0 else (slopes[i - 1] + slopes[i]) * 0.5
	for i in n - 1:
		if is_zero_approx(slopes[i]):
			tangents[i] = 0.0
			tangents[i + 1] = 0.0
			continue
		var alpha := tangents[i] / slopes[i]
		var beta := tangents[i + 1] / slopes[i]
		var length := alpha * alpha + beta * beta
		if length > 9.0:
			var scale := 3.0 / sqrt(length)
			tangents[i] = scale * alpha * slopes[i]
			tangents[i + 1] = scale * beta * slopes[i]
	return tangents

## The lookup texture's picture: texel x holds what input level x becomes, per color (the rgb
## curve, then the color's own). Half floats: smooth gradients don't band.
static func lut_image(curves : Dictionary) -> Image:
	var master := bake(curves.rgb)
	var red := bake(curves.r)
	var green := bake(curves.g)
	var blue := bake(curves.b)
	var image := Image.create_empty(LUT_SIZE, 1, false, Image.FORMAT_RGBAH)
	for k in LUT_SIZE:
		var m := master[k] * (LUT_SIZE - 1)
		image.set_pixel(k, 0, Color(_lerp_baked(red, m), _lerp_baked(green, m), _lerp_baked(blue, m), 1.0))
	return image

static func _lerp_baked(values : PackedFloat32Array, at : float) -> float:
	var i := clampi(int(at), 0, values.size() - 2)
	return lerpf(values[i], values[i + 1], clampf(at - i, 0.0, 1.0))

# -----------------------------------------------------------------------
#                 As text, for commands: "rgb 0,0 0.5,0.6 1,1 | r 0,0 1,0.9"
# -----------------------------------------------------------------------

## The curves as text: the channels that aren't straight, each its name then its points.
static func to_text(curves : Dictionary) -> String:
	var parts := PackedStringArray()
	for channel in CHANNELS:
		var points : PackedVector2Array = curves.get(channel, PackedVector2Array())
		if points == PackedVector2Array([Vector2.ZERO, Vector2.ONE]) and channel != "rgb":
			continue
		var words := PackedStringArray([channel])
		for p in points:
			words.append("%s,%s" % [_number(p.x), _number(p.y)])
		parts.append(" ".join(words))
	return " | ".join(parts)

## Parses to_text's form: [curves, error] (error "" when fine). Channels left out stay straight;
## points without a channel name are the rgb curve's.
static func from_text(text : String) -> Array:
	var curves := identity()
	for part in text.split("|", false):
		var words := part.strip_edges().split(" ", false)
		if words.is_empty():
			continue
		var channel := "rgb"
		if words[0].to_lower() in CHANNELS:
			channel = words[0].to_lower()
			words.remove_at(0)
		var points := PackedVector2Array()
		for word in words:
			var xy := word.split(",")
			if xy.size() != 2 or !xy[0].is_valid_float() or !xy[1].is_valid_float():
				return [null, "\"%s\" is not x,y (curve points go from 0,0 to 1,1)" % word]
			points.append(Vector2(xy[0].to_float(), xy[1].to_float()))
		if points.size() < 2:
			return [null, "the %s curve needs two points or more" % channel]
		curves[channel] = points
	return [normalize(curves), ""]

## A number short: "0.25", "1", not "1.0".
static func _number(x : float) -> String:
	return ("%.3f" % x).rstrip("0").rstrip(".")
