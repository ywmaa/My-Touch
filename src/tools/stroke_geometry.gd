class_name StrokeGeometry

## Turns a hand-drawn path into clean geometry ("correct geometry" brush mode): a straight line,
## a circular arc or circle when it's close to one, else a smooth curve.

enum MODE { OFF, AUTO, STRAIGHTEN, SMOOTH }

## Returns {points: PackedVector2Array, pressures: PackedFloat32Array, shape: String}.
## tolerance 0..1: how far from a perfect shape the drawing may be and still snap to it.
static func correct(points : PackedVector2Array, pressures : PackedFloat32Array, mode : MODE, tolerance : float) -> Dictionary:
	var result := {"points": points, "pressures": pressures, "shape": "none"}
	if mode == MODE.OFF or points.size() < 3:
		return result
	var length := path_length(points)
	if length < 4.0:
		return result
	var corrected := PackedVector2Array()
	var shape := ""
	if mode == MODE.STRAIGHTEN or (mode == MODE.AUTO and line_error(points) / length < lerpf(0.01, 0.08, tolerance)):
		corrected = PackedVector2Array([points[0], points[-1]])
		shape = "line"
	elif mode == MODE.AUTO:
		var arc := fit_arc(points, lerpf(0.02, 0.12, tolerance))
		if !arc.is_empty():
			corrected = arc
			shape = "arc"
	if corrected.is_empty():
		corrected = smooth(points, 1.5 + tolerance * 6.0)
		shape = "curve"
	corrected = densify(corrected, 3.0) # Enough points to carry the pen pressure along it
	result.points = corrected
	result.pressures = resample_pressures(points, pressures, corrected)
	result.shape = shape
	return result

static func path_length(points : PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total

## The farthest any point is from the line between the ends.
static func line_error(points : PackedVector2Array) -> float:
	var worst := 0.0
	for point in points:
		worst = maxf(worst, Geometry2D.get_closest_point_to_segment(point, points[0], points[-1]).distance_to(point))
	return worst

## A circular arc through the points (or a full circle when the path closes), sampled as a
## polyline. Empty when the points aren't close enough to a circle.
static func fit_arc(points : PackedVector2Array, max_relative_error : float) -> PackedVector2Array:
	var circle := fit_circle(points)
	if circle.is_empty():
		return PackedVector2Array()
	var center : Vector2 = circle.center
	var radius : float = circle.radius
	var length := path_length(points)
	if radius <= 0.0 or radius > length * 4.0: # Nearly straight: not an arc
		return PackedVector2Array()
	var error := 0.0
	for point in points:
		error += pow(point.distance_to(center) - radius, 2.0)
	error = sqrt(error / points.size()) / radius
	if error > max_relative_error:
		return PackedVector2Array()
	# Follow the drawing's direction around the center
	var start_angle := (points[0] - center).angle()
	var swept := 0.0
	var previous := start_angle
	for point in points:
		var angle := (point - center).angle()
		swept += wrapf(angle - previous, -PI, PI)
		previous = angle
	var closed := points[0].distance_to(points[-1]) < length * 0.12 and absf(swept) > PI * 1.5
	if closed:
		swept = TAU * signf(swept)
	var segments := maxi(8, int(absf(swept) * radius / 4.0))
	var arc := PackedVector2Array()
	for i in segments + 1:
		arc.append(center + Vector2.from_angle(start_angle + swept * i / segments) * radius)
	return arc

## Least-squares circle (Kåsa method): {center, radius}, empty if the points are on a line.
static func fit_circle(points : PackedVector2Array) -> Dictionary:
	var mean := Vector2.ZERO
	for point in points:
		mean += point
	mean /= points.size()
	var suu := 0.0; var svv := 0.0; var suv := 0.0
	var suuu := 0.0; var svvv := 0.0; var suvv := 0.0; var svuu := 0.0
	for point in points:
		var u := point.x - mean.x
		var v := point.y - mean.y
		suu += u * u; svv += v * v; suv += u * v
		suuu += u * u * u; svvv += v * v * v
		suvv += u * v * v; svuu += v * u * u
	var determinant := suu * svv - suv * suv
	if absf(determinant) < 0.000001:
		return {}
	var b1 := 0.5 * (suuu + suvv)
	var b2 := 0.5 * (svvv + svuu)
	var uc := (b1 * svv - b2 * suv) / determinant
	var vc := (suu * b2 - suv * b1) / determinant
	var radius := sqrt(uc * uc + vc * vc + (suu + svv) / points.size())
	return {"center": mean + Vector2(uc, vc), "radius": radius}

## Removes the hand's wobble: simplify (Ramer-Douglas-Peucker), then a Catmull-Rom curve
## through what's left.
static func smooth(points : PackedVector2Array, epsilon : float) -> PackedVector2Array:
	var key_points := simplify(points, epsilon)
	if key_points.size() < 3:
		return key_points
	var curve := PackedVector2Array()
	for i in key_points.size() - 1:
		var p0 := key_points[maxi(i - 1, 0)]
		var p1 := key_points[i]
		var p2 := key_points[i + 1]
		var p3 := key_points[mini(i + 2, key_points.size() - 1)]
		var steps := maxi(2, int(p1.distance_to(p2) / 3.0))
		for s in steps:
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			curve.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	curve.append(key_points[-1])
	return curve

static func simplify(points : PackedVector2Array, epsilon : float) -> PackedVector2Array:
	if points.size() < 3:
		return points
	var worst := 0.0
	var worst_index := 0
	for i in range(1, points.size() - 1):
		var distance := Geometry2D.get_closest_point_to_segment(points[i], points[0], points[-1]).distance_to(points[i])
		if distance > worst:
			worst = distance
			worst_index = i
	if worst <= epsilon:
		return PackedVector2Array([points[0], points[-1]])
	var left := simplify(points.slice(0, worst_index + 1), epsilon)
	var right := simplify(points.slice(worst_index), epsilon)
	left.resize(left.size() - 1)
	return left + right

## Pressure along the new path, taken from the drawn path at the same share of the length.
static func resample_pressures(original : PackedVector2Array, pressures : PackedFloat32Array, corrected : PackedVector2Array) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if pressures.size() != original.size():
		result.resize(corrected.size())
		result.fill(1.0)
		return result
	var original_length := path_length(original)
	var distances := PackedFloat32Array([0.0])
	for i in range(1, original.size()):
		distances.append(distances[-1] + original[i - 1].distance_to(original[i]))
	var corrected_length := maxf(path_length(corrected), 0.0001)
	var travelled := 0.0
	for i in corrected.size():
		if i > 0:
			travelled += corrected[i - 1].distance_to(corrected[i])
		var target := travelled / corrected_length * original_length
		var j := distances.bsearch(target)
		j = clampi(j, 1, distances.size() - 1)
		var span := maxf(distances[j] - distances[j - 1], 0.0001)
		result.append(lerpf(pressures[j - 1], pressures[j], clampf((target - distances[j - 1]) / span, 0.0, 1.0)))
	return result

## Adds points so none are farther apart than spacing.
static func densify(points : PackedVector2Array, spacing : float) -> PackedVector2Array:
	if points.size() < 2:
		return points
	var dense := PackedVector2Array([points[0]])
	for i in range(1, points.size()):
		var steps := maxi(1, ceili(points[i - 1].distance_to(points[i]) / spacing))
		for s in range(1, steps + 1):
			dense.append(points[i - 1].lerp(points[i], float(s) / steps))
	return dense
