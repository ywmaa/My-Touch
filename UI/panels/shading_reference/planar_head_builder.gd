class_name PlanarHeadBuilder

## Builds the generic study head of the shading reference (a simplified head, not a copy of any
## specific sculpture). The head is modeled as a signed distance field (smooth unions of simple
## shapes), and the mesh is made by finding that surface along rays from inside the head.
## Building takes a few seconds, so the result is saved in HEAD_MESH_PATH. To rebuild it:
##   godot --headless --path . --script res://UI/panels/shading_reference/build_planar_head.gd
##
## Units: the head is about 2 tall (top of the skull at y 1, chin at y -1), looking at +Z.
## Eyes on the middle line (y 0), brow at 0.12, bottom of the nose at -0.4, mouth at -0.6.

const HEAD_MESH_PATH := "res://UI/panels/shading_reference/planar_head.res"
const RAY_ORIGIN := Vector3(0.0, -0.15, 0.05)
const NECK_BOTTOM := -1.75

static func load_or_build() -> Mesh:
	if ResourceLoader.exists(HEAD_MESH_PATH):
		var mesh := load(HEAD_MESH_PATH) as Mesh
		if mesh:
			return mesh
	return build()

static func build(rings := 72, segments := 96) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in rings + 1:
		var theta := PI * float(ring) / float(rings)
		for segment in segments + 1:
			var phi := TAU * float(segment) / float(segments)
			var direction := Vector3(sin(theta) * sin(phi), cos(theta), sin(theta) * cos(phi))
			surface.set_uv(Vector2(float(segment) / segments, float(ring) / rings))
			surface.add_vertex(_find_surface(direction))
	for ring in rings:
		for segment in segments:
			var a := ring * (segments + 1) + segment
			var b := a + segments + 1
			surface.add_index(a); surface.add_index(a + 1); surface.add_index(b)
			surface.add_index(b); surface.add_index(a + 1); surface.add_index(b + 1)
	surface.generate_normals()
	return surface.commit()

## Walks in from outside along the ray until it reaches the surface (the outermost one).
static func _find_surface(direction : Vector3) -> Vector3:
	var distance := 2.6
	for i in 96:
		var d := sdf(RAY_ORIGIN + direction * distance)
		if d < 0.0005:
			break
		distance -= maxf(d, 0.002)
		if distance <= 0.0:
			distance = 0.0
			break
	return RAY_ORIGIN + direction * distance

# -----------------------------------------------------------------------
#                            Distance field
# -----------------------------------------------------------------------

static func _ellipsoid(p : Vector3, r : Vector3) -> float:
	# Approximate distance, good enough for smooth unions
	var k0 := (p / r).length()
	var k1 := (p / (r * r)).length()
	return k0 * (k0 - 1.0) / maxf(k1, 0.000001)

static func _capsule(p : Vector3, a : Vector3, b : Vector3, radius : float) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length() - radius

static func _union(a : float, b : float, k : float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)

static func _subtract(a : float, b : float, k : float) -> float: # a minus b
	var h := clampf(0.5 - 0.5 * (a + b) / k, 0.0, 1.0)
	return lerpf(a, -b, h) + k * h * (1.0 - h)

static func _intersect(a : float, b : float, k : float) -> float:
	var h := clampf(0.5 - 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) + k * h * (1.0 - h)

static func sdf(p : Vector3) -> float:
	var mirrored := Vector3(absf(p.x), p.y, p.z) # Both sides at once
	# Cranium, with flat temples and a flatter back
	var d := _ellipsoid(p - Vector3(0.0, 0.18, -0.1), Vector3(0.7, 0.84, 0.92))
	d = _intersect(d, absf(p.x) - 0.64, 0.12)
	# Face mass and the jaw, narrowing to the chin
	d = _union(d, _ellipsoid(p - Vector3(0.0, -0.42, 0.14), Vector3(0.5, 0.56, 0.6)), 0.25)
	d = _union(d, _ellipsoid(mirrored - Vector3(0.4, -0.5, -0.08), Vector3(0.17, 0.3, 0.3)), 0.2)
	d = _union(d, _capsule(mirrored, Vector3(0.38, -0.66, -0.12), Vector3(0.12, -0.92, 0.36), 0.07), 0.14) # Jaw line
	# Chin and the barrel of the mouth
	d = _union(d, _ellipsoid(p - Vector3(0.0, -0.9, 0.44), Vector3(0.2, 0.12, 0.14)), 0.12)
	d = _union(d, _ellipsoid(p - Vector3(0.0, -0.6, 0.52), Vector3(0.28, 0.19, 0.22)), 0.14)
	d = _subtract(d, _capsule(p, Vector3(-0.14, -0.62, 0.74), Vector3(0.14, -0.62, 0.74), 0.012), 0.03) # Between the lips
	d = _subtract(d, _ellipsoid(p - Vector3(0.0, -0.76, 0.7), Vector3(0.14, 0.035, 0.06)), 0.04) # Under the lower lip
	# Cheekbones
	d = _union(d, _ellipsoid(mirrored - Vector3(0.36, -0.12, 0.46), Vector3(0.18, 0.12, 0.18)), 0.12)
	# Brow ridge, then the eye sockets under it and the eyes in them
	d = _union(d, _ellipsoid(p - Vector3(0.0, 0.13, 0.66), Vector3(0.5, 0.09, 0.14)), 0.1)
	d = _subtract(d, _ellipsoid(mirrored - Vector3(0.24, -0.01, 0.8), Vector3(0.15, 0.11, 0.14)), 0.07)
	d = _union(d, _ellipsoid(mirrored - Vector3(0.24, -0.01, 0.64), Vector3(0.12, 0.09, 0.1)), 0.03)
	# Nose: bridge to tip, the ball of the nose and the nostril wings
	d = _union(d, _capsule(p, Vector3(0.0, 0.06, 0.72), Vector3(0.0, -0.32, 0.93), 0.05), 0.06)
	d = _union(d, _ellipsoid(p - Vector3(0.0, -0.34, 0.9), Vector3(0.08, 0.07, 0.08)), 0.05)
	d = _union(d, _ellipsoid(mirrored - Vector3(0.09, -0.37, 0.8), Vector3(0.07, 0.055, 0.07)), 0.04)
	# Ears
	d = _union(d, _ellipsoid(mirrored - Vector3(0.66, -0.18, -0.08), Vector3(0.08, 0.26, 0.16)), 0.05)
	# Neck, ending round (a flat cut would come out jagged along the rays)
	d = _union(d, _capsule(p, Vector3(0.0, -0.55, -0.22), Vector3(0.0, NECK_BOTTOM + 0.36, -0.3), 0.36), 0.18)
	return d
