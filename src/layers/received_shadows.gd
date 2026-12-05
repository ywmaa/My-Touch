class_name ReceivedShadows

## 3D shadows falling onto other layers: a layer casting the 3D shadow effect (the caster) and one
## with receive_shadows (the receiver) both stand upright on the ground, each on its base line.
## The picture is an oblique view of that ground: a point h above the ground at depth z shows at
## y = tilt * z - h, so a layer's base line on the canvas says how far back it stands.
## A ray from the caster away from the light reaches the receiver's plane after
##   s = (caster ground - receiver ground) / (tilt * light.z)
## which only depends on the two layers, so the shadow on the receiver is the caster's silhouette
## shifted by (-s * light.x, receiver ground - caster ground + s * light.y), shown where the
## receiver has pixels and above its ground line (lower parts of the caster hit the ground first).
## The caster's ground shadow is hidden where the receiver blocks it.
## Exact for upright, flat layers facing the viewer; one receiver doesn't hide another from a caster.
## Runs every frame from the canvas, so moving layers and changing lights follow at once.

const SHADER : Shader = preload("res://src/layers/shaders/received_shadow.gdshader")
## Receivers one caster's ground shadow can be hidden behind (fake_shadow.gdshader's arrays).
const MAX_MASKS := 4

static func update(canvas : Node2D, project : Project) -> void:
	if project == null or project.layers_container == null:
		return
	var canvas_inverse := canvas.get_global_transform().affine_inverse()
	var caster_layers : Array = []
	var receiver_layers : Array = []
	for layer in project._all_layers(project.layers_container.layers):
		var shown : bool = !layer.hidden and layer.main_object and layer.main_object.is_inside_tree() \
			and layer.main_object.is_visible_in_tree()
		if layer.casts_3d_shadow() and is_instance_valid(layer._shadow_sprite):
			caster_layers.append(layer) # Hidden ones too: their masks are cleared below
		if shown and layer.receive_shadows:
			receiver_layers.append(layer)
		elif !layer.received_shadows.is_empty():
			layer.clear_received_shadows()
	var casters : Array = [] # Geometry dictionaries (see _geometry)
	var receivers : Array = []
	for layer in receiver_layers:
		var geometry = _geometry(layer, canvas_inverse)
		if geometry:
			receivers.append(geometry)
		else: # Its shape isn't known (yet): nothing lands on it
			layer.clear_received_shadows()
	for layer in caster_layers:
		var geometry = _geometry(layer, canvas_inverse) if !receivers.is_empty() else null
		if geometry and !layer.hidden and layer.main_object.is_visible_in_tree():
			casters.append(geometry)
		else:
			_clear_masks(layer)
	var masks := {} # caster layer -> [{receiver geometry, pair or null}], the blocking ones first
	for receiver in receivers:
		var kept := {}
		for caster in casters:
			if caster.layer == receiver.layer:
				continue
			var pair = _pair(caster, receiver, canvas_inverse)
			if pair != null:
				kept[caster.layer] = _show(caster, receiver, pair, canvas_inverse)
				masks[caster.layer] = [{"receiver": receiver, "pair": pair}] + masks.get(caster.layer, [])
			else:
				masks[caster.layer] = masks.get(caster.layer, []) + [{"receiver": receiver, "pair": null}]
		var layer : base_layer = receiver.layer
		for caster in layer.received_shadows.keys(): # Casters no longer reaching it
			if !kept.has(caster) and is_instance_valid(layer.received_shadows[caster]):
				layer.received_shadows[caster].queue_free()
		layer.received_shadows = kept
	for caster in casters:
		_set_masks(caster, masks.get(caster.layer, []), canvas_inverse)

## A layer's shape on the canvas: {layer, source (get_shadow_source), uv (texture UV -> canvas),
## bounds (used part of the texture), size, ground (canvas y of its ground line), top (canvas y)},
## or null while its shape isn't known.
static func _geometry(layer : base_layer, canvas_inverse : Transform2D):
	var source : Array = layer.get_shadow_source()
	if source.size() != 3 or source[0] == null or !is_instance_valid(source[1]) or !(source[1] as Node).is_inside_tree():
		return null
	var texture : Texture2D = source[0]
	var bounds := layer.shape_bounds(texture)
	if bounds.size == Vector2i.ZERO:
		return null
	var size := Vector2(texture.get_size())
	var uv := base_layer.shape_uv_to_canvas(source, canvas_inverse)
	return {"layer": layer, "source": source, "uv": uv, "bounds": bounds, "size": size,
		"ground": layer.ground_line(uv, bounds, size), "top": (uv * (Vector2(bounds.position) / size)).y}

## How the caster's shadow reaches the receiver, or null when it doesn't:
## {shift (canvas), cut (caster points above this canvas y reach it), to_receiver_uv (caster UV ->
## receiver UV), s (how far the light travels between them)}
static func _pair(caster : Dictionary, receiver : Dictionary, _canvas_inverse : Transform2D):
	var layer : base_layer = caster.layer
	var light := layer.shadow_light()
	var depth_per_step := layer.shadow_ground_tilt * light.z
	if depth_per_step <= 0.0001: # Light from behind or the side, or a ground seen edge-on
		return null
	var s : float = (caster.ground - receiver.ground) / depth_per_step
	if s <= 0.0: # The receiver stands in front of the caster
		return null
	var cut : float = caster.ground - s * light.y
	if caster.top >= cut: # The caster is too short to reach it
		return null
	var shift := Vector2(-s * light.x, receiver.ground - caster.ground + s * light.y)
	var to_receiver_uv : Transform2D = receiver.uv.affine_inverse() * Transform2D(0.0, shift) * caster.uv
	# Does any of the shifted caster land on the receiver?
	var caster_rect := Rect2(Vector2(caster.bounds.position) / caster.size, Vector2(caster.bounds.size) / caster.size)
	var receiver_rect := Rect2(Vector2(receiver.bounds.position) / receiver.size, Vector2(receiver.bounds.size) / receiver.size)
	if !(to_receiver_uv * caster_rect).intersects(receiver_rect):
		return null
	return {"shift": shift, "cut": cut, "to_receiver_uv": to_receiver_uv, "s": s}

## Places the caster's silhouette on the receiver (a sprite drawn over the receiver's content).
static func _show(caster : Dictionary, receiver : Dictionary, pair : Dictionary, canvas_inverse : Transform2D) -> Sprite2D:
	var layer : base_layer = caster.layer
	var receiver_layer : base_layer = receiver.layer
	var sprite : Sprite2D = receiver_layer.received_shadows.get(layer)
	if !is_instance_valid(sprite):
		sprite = Sprite2D.new()
		sprite.set_meta(base_layer.HELPER_META, true)
		sprite.centered = false
		sprite.material = ShaderMaterial.new()
		(sprite.material as ShaderMaterial).shader = SHADER
	var parent : CanvasItem = receiver.source[2]
	if sprite.get_parent() != parent:
		if sprite.get_parent():
			sprite.get_parent().remove_child(sprite)
		parent.add_child(sprite)
	elif sprite.get_index() != parent.get_child_count() - 1:
		parent.move_child(sprite, -1) # Over what the receiver drew since
	var parent_to_canvas : Transform2D = canvas_inverse * parent.get_global_transform()
	sprite.texture = caster.source[0]
	sprite.transform = parent_to_canvas.affine_inverse() * Transform2D(0.0, pair.shift) * caster.uv \
		* Transform2D(0.0, Vector2.ONE / caster.size, 0.0, Vector2.ZERO)
	var material := sprite.material as ShaderMaterial
	material.set_shader_parameter("shadow_color", layer.shadow_color)
	# Sharp where the shadow leaves the caster, softer the farther it goes (as on the ground)
	var spread : float = pair.s * layer.shadow_light().length() / maxf(caster.ground - caster.top, 1.0)
	material.set_shader_parameter("blur", layer.shadow_softness * clampf(0.15 + 2.0 * spread, 0.15, 3.0))
	material.set_shader_parameter("canvas_y_row", _row_y(caster.uv))
	material.set_shader_parameter("cut", pair.cut)
	material.set_shader_parameter("receiver_row_x", _row_x(pair.to_receiver_uv))
	material.set_shader_parameter("receiver_row_y", _row_y(pair.to_receiver_uv))
	material.set_shader_parameter("receiver_texture", receiver.source[0])
	return sprite

## Hides the caster's ground shadow where it lands on a receiver instead, and where a receiver
## stands in front of the ground it lies on.
static func _set_masks(caster : Dictionary, entries : Array, canvas_inverse : Transform2D) -> void:
	var shadow_sprite : Sprite2D = caster.layer._shadow_sprite
	var material := shadow_sprite.material as ShaderMaterial
	if material == null or (entries.is_empty() and _mask_count(material) == 0):
		return
	var count := mini(entries.size(), MAX_MASKS)
	var cuts := PackedFloat32Array()
	var grounds := PackedFloat32Array()
	var blocks_x := PackedVector3Array()
	var blocks_y := PackedVector3Array()
	var canvas_x := PackedVector3Array()
	var canvas_y := PackedVector3Array()
	var textures : Array[Texture2D] = []
	for i in MAX_MASKS:
		var entry : Dictionary = entries[mini(i, count - 1)] if count > 0 else {}
		var receiver : Dictionary = entry.get("receiver", {})
		var pair = entry.get("pair")
		var to_receiver : Transform2D = pair.to_receiver_uv if pair else Transform2D()
		var from_canvas : Transform2D = receiver.uv.affine_inverse() if receiver else Transform2D()
		cuts.append(pair.cut if pair else -1e9) # Without a pair nothing reaches it
		grounds.append(receiver.get("ground", -1e9))
		blocks_x.append(_row_x(to_receiver))
		blocks_y.append(_row_y(to_receiver))
		canvas_x.append(_row_x(from_canvas))
		canvas_y.append(_row_y(from_canvas))
		textures.append(receiver.source[0] if receiver else null)
	var local_to_canvas : Transform2D = canvas_inverse * shadow_sprite.get_global_transform()
	material.set_shader_parameter("receiver_count", count)
	material.set_shader_parameter("canvas_y_row", _row_y(caster.uv))
	material.set_shader_parameter("local_to_canvas_x", _row_x(local_to_canvas))
	material.set_shader_parameter("local_to_canvas_y", _row_y(local_to_canvas))
	material.set_shader_parameter("receiver_cuts", cuts)
	material.set_shader_parameter("receiver_grounds", grounds)
	material.set_shader_parameter("receiver_rows_x", blocks_x)
	material.set_shader_parameter("receiver_rows_y", blocks_y)
	material.set_shader_parameter("canvas_to_receiver_x", canvas_x)
	material.set_shader_parameter("canvas_to_receiver_y", canvas_y)
	material.set_shader_parameter("receiver_textures", textures)

## Back to an ordinary ground shadow.
static func _clear_masks(layer : base_layer) -> void:
	var material := layer._shadow_sprite.material as ShaderMaterial
	if material and _mask_count(material) != 0:
		material.set_shader_parameter("receiver_count", 0)

## A transform's rows, for shaders: dot(row, vec3(p, 1)) is the result's x (or y).
static func _row_x(t : Transform2D) -> Vector3:
	return Vector3(t.x.x, t.y.x, t.origin.x)

static func _row_y(t : Transform2D) -> Vector3:
	return Vector3(t.x.y, t.y.y, t.origin.y)

## Receivers the caster's ground shadow is masked by now (null until first set: 0).
static func _mask_count(material : ShaderMaterial) -> int:
	var count = material.get_shader_parameter("receiver_count")
	return int(count) if count != null else 0
