extends VBoxContainer

## Shading reference: a model lit by one light, with the light and shadow colors picked by the
## artist, to look at how the shading of a form should look before painting it.
## Drag to move the light, right drag (or Shift+drag, or "Drag rotates model") to turn the model.

const SHADING_SHADER : Shader = preload("res://UI/panels/shading_reference/shading.gdshader")

enum E_MODEL { SPHERE, HEAD, CUBE, CYLINDER, CUSTOM }
const MODEL_NAMES := ["Sphere", "Planar Head", "Cube", "Cylinder", "Load model (.glb/.gltf)..."]

## Light setups: direction as azimuth (0 = from the viewer, negative = from the viewer's left)
## and elevation, in degrees.
const LIGHT_PRESETS := [
	{name = "Rembrandt", azimuth = -45.0, elevation = 40.0},
	{name = "Loop", azimuth = -30.0, elevation = 30.0},
	{name = "Split", azimuth = -90.0, elevation = 5.0},
	{name = "Butterfly", azimuth = 0.0, elevation = 50.0},
	{name = "Broad side", azimuth = 50.0, elevation = 25.0},
	{name = "Top light", azimuth = 0.0, elevation = 85.0},
	{name = "Rim / Back light", azimuth = 155.0, elevation = 20.0},
	{name = "Under light", azimuth = 0.0, elevation = -50.0},
]

const COLOR_PRESETS := [
	{name = "Warm light, cool shadow", light = Color(1.0, 0.94, 0.82), shadow = Color(0.2, 0.22, 0.32), bounce = Color(0.5, 0.38, 0.3), base = Color(0.85, 0.85, 0.85)},
	{name = "Neutral studio", light = Color(1.0, 1.0, 1.0), shadow = Color(0.22, 0.22, 0.22), bounce = Color(0.35, 0.35, 0.35), base = Color(0.85, 0.85, 0.85)},
	{name = "Golden hour", light = Color(1.0, 0.72, 0.42), shadow = Color(0.25, 0.2, 0.4), bounce = Color(0.6, 0.35, 0.25), base = Color(0.9, 0.85, 0.8)},
	{name = "Overcast", light = Color(0.86, 0.9, 0.95), shadow = Color(0.42, 0.45, 0.5), bounce = Color(0.4, 0.42, 0.45), base = Color(0.85, 0.85, 0.85)},
	{name = "Moonlight", light = Color(0.68, 0.78, 1.0), shadow = Color(0.04, 0.06, 0.14), bounce = Color(0.1, 0.12, 0.22), base = Color(0.8, 0.8, 0.85)},
	{name = "Skin, warm light", light = Color(1.0, 0.9, 0.78), shadow = Color(0.35, 0.18, 0.2), bounce = Color(0.7, 0.35, 0.25), base = Color(0.93, 0.76, 0.65)},
	{name = "Notan (black & white)", light = Color(1.0, 1.0, 1.0), shadow = Color(0.0, 0.0, 0.0), bounce = Color(0.0, 0.0, 0.0), base = Color(1.0, 1.0, 1.0)},
]

var azimuth := -45.0
var elevation := 40.0
var camera_distance := 5.8

var viewport_container : SubViewportContainer
var viewport : SubViewport
var camera : Camera3D
var light : DirectionalLight3D
var light_marker : MeshInstance3D
var model_root : Node3D
var ground : MeshInstance3D
var environment : Environment
var shading_material := ShaderMaterial.new()

var model_option : OptionButton
var light_preset_option : OptionButton
var color_preset_option : OptionButton
var faceted_check : CheckBox
var ground_check : CheckBox
var shadows_check : CheckBox
var drag_model_check : CheckBox
var bands_spin : SpinBox
var planes_slider : HSlider
var softness_slider : HSlider
var halftones_slider : HSlider
var bounce_slider : HSlider
var specular_slider : HSlider
var light_color_button : ColorPickerButton
var shadow_color_button : ColorPickerButton
var bounce_color_button : ColorPickerButton
var base_color_button : ColorPickerButton
var background_color_button : ColorPickerButton

var current_model : int = E_MODEL.HEAD
var custom_model : Node3D
var custom_model_path : String = ""

## Emitted whenever the view changes (light, colors, model...): canvas backgrounds follow it.
signal settings_changed
## Renders off screen at a fixed size for a canvas background (no controls shown).
var background_mode : bool = false
const BACKGROUND_SIZE := Vector2i(900, 900)
static var head_mesh : Mesh # Loaded once, shared by all shading reference panels

func _ready():
	shading_material.shader = SHADING_SHADER
	_build_scene()
	_build_controls()
	_apply_color_preset(0)
	_set_model(E_MODEL.HEAD)
	_update_light()
	_update_material()

# -----------------------------------------------------------------------
#                                 Scene
# -----------------------------------------------------------------------

func _build_scene():
	viewport_container = SubViewportContainer.new()
	viewport_container.stretch = true
	viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport_container.custom_minimum_size = Vector2(64, 64)
	viewport_container.gui_input.connect(_on_view_input)
	add_child(viewport_container)

	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	if background_mode: # Hidden, so render every frame anyway, at a fixed size
		viewport_container.stretch = false
		viewport.size = BACKGROUND_SIZE
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport_container.add_child(viewport)

	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.32, 0.32, 0.34)
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	viewport.add_child(world_environment)

	camera = Camera3D.new()
	camera.fov = 30.0
	viewport.add_child(camera)
	_update_camera()

	light = DirectionalLight3D.new()
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 12.0
	light.shadow_bias = 0.05
	light.shadow_normal_bias = 3.0
	viewport.add_child(light)

	model_root = Node3D.new()
	viewport.add_child(model_root)

	# Shows where the light comes from
	light_marker = MeshInstance3D.new()
	var marker_mesh := SphereMesh.new()
	marker_mesh.radius = 0.07
	marker_mesh.height = 0.14
	light_marker.mesh = marker_mesh
	light_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var marker_material := StandardMaterial3D.new()
	marker_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light_marker.material_override = marker_material
	light_marker.visible = !background_mode # The light dot helps in the panel, not in a drawing reference
	viewport.add_child(light_marker)

	ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 12)
	ground.mesh = plane
	ground.position.y = -1.0
	ground.material_override = shading_material
	ground.visible = false
	viewport.add_child(ground)

func _update_camera():
	camera.position = Vector3(0, 0.0, camera_distance)
	camera.look_at(Vector3(0, -0.2, 0))
	settings_changed.emit()

func _update_light():
	var direction := get_light_direction()
	light.look_at_from_position(direction * 5.0, Vector3.ZERO, Vector3.UP if absf(direction.y) < 0.99 else Vector3.FORWARD)
	light_marker.position = direction * 1.9
	settings_changed.emit()

## Unit vector pointing from the model towards the light.
func get_light_direction() -> Vector3:
	var az := deg_to_rad(azimuth)
	var el := deg_to_rad(elevation)
	return Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el))

func _update_material():
	shading_material.set_shader_parameter("light_color", light_color_button.color)
	shading_material.set_shader_parameter("shadow_color", shadow_color_button.color)
	shading_material.set_shader_parameter("bounce_color", bounce_color_button.color)
	shading_material.set_shader_parameter("base_color", base_color_button.color)
	shading_material.set_shader_parameter("bounce_strength", bounce_slider.value)
	shading_material.set_shader_parameter("softness", softness_slider.value)
	shading_material.set_shader_parameter("halftones", halftones_slider.value)
	shading_material.set_shader_parameter("specular", specular_slider.value)
	shading_material.set_shader_parameter("bands", int(bands_spin.value))
	shading_material.set_shader_parameter("faceted", faceted_check.button_pressed)
	# Plane size 0..1 to 300..20 plane directions
	shading_material.set_shader_parameter("plane_count", int(round(20.0 * pow(15.0, 1.0 - planes_slider.value))))
	shading_material.set_shader_parameter("cast_shadows", shadows_check.button_pressed)
	(light_marker.material_override as StandardMaterial3D).albedo_color = light_color_button.color
	environment.background_color = background_color_button.color
	ground.visible = ground_check.button_pressed
	_place_ground()
	settings_changed.emit()

func _set_model(model : int):
	if model == E_MODEL.CUSTOM:
		_pick_custom_model()
		return
	current_model = model
	for child in model_root.get_children():
		model_root.remove_child(child)
		if child != custom_model:
			child.queue_free()
	model_root.rotation = Vector3.ZERO
	match model:
		E_MODEL.SPHERE:
			var mesh := SphereMesh.new()
			mesh.radius = 0.9
			mesh.height = 1.8
			mesh.radial_segments = 48
			mesh.rings = 24
			_add_mesh(mesh)
		E_MODEL.CUBE:
			var mesh := BoxMesh.new()
			mesh.size = Vector3.ONE * 1.2
			_add_mesh(mesh)
			model_root.rotation = Vector3(deg_to_rad(-20), deg_to_rad(35), 0)
		E_MODEL.CYLINDER:
			var mesh := CylinderMesh.new()
			mesh.top_radius = 0.6
			mesh.bottom_radius = 0.6
			mesh.height = 1.7
			mesh.radial_segments = 48
			_add_mesh(mesh)
			model_root.rotation.x = deg_to_rad(15)
		E_MODEL.HEAD:
			if head_mesh == null:
				head_mesh = PlanarHeadBuilder.load_or_build()
			_add_mesh(head_mesh, Vector3(0, 0.1, 0))
		E_MODEL.CUSTOM:
			if custom_model:
				model_root.add_child(custom_model)
	# The planar look is the point of the head, smooth for the others
	faceted_check.set_pressed_no_signal(model == E_MODEL.HEAD)
	_update_material()

func _add_mesh(mesh : Mesh, position_offset := Vector3.ZERO, rotation_offset := Vector3.ZERO):
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = shading_material
	instance.position = position_offset
	instance.rotation = rotation_offset
	model_root.add_child(instance)

func _pick_custom_model():
	model_option.select(current_model)
	var paths : PackedStringArray = await MTStorage.pick_files(PackedStringArray(["*.glb, *.gltf ; 3D model"]), false)
	if paths.is_empty():
		return
	var model := load_model(paths[0])
	if model == null:
		push_warning("Could not load the model: " + paths[0])
		return
	custom_model_path = paths[0]
	if custom_model:
		custom_model.queue_free()
	custom_model = model
	model_option.select(E_MODEL.CUSTOM)
	_set_model(E_MODEL.CUSTOM)

## Loads a glTF model, fitted to the view and using the shading shading_material.
func load_model(path : String) -> Node3D:
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_buffer(data, path.get_base_dir(), state) != OK:
		return null
	var scene := document.generate_scene(state) as Node3D
	if scene == null:
		return null
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	if meshes.is_empty():
		scene.free()
		return null
	var bounds := AABB()
	var first := true
	for mesh_instance : MeshInstance3D in meshes:
		mesh_instance.material_override = shading_material
		var mesh_bounds : AABB = _transform_relative_to(mesh_instance, scene) * mesh_instance.get_aabb()
		bounds = mesh_bounds if first else bounds.merge(mesh_bounds)
		first = false
	# Fit it in the same space as the built-in models, centered
	var fit_scale := 2.0 / maxf(bounds.get_longest_axis_size(), 0.0001)
	var holder := Node3D.new()
	holder.add_child(scene)
	scene.scale = Vector3.ONE * fit_scale
	scene.position = -bounds.get_center() * fit_scale
	return holder

func _transform_relative_to(node : Node3D, root : Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current : Node = node
	while current and current != root:
		if current is Node3D:
			result = (current as Node3D).transform * result
		current = current.get_parent()
	return result

# -----------------------------------------------------------------------
#                                 Input
# -----------------------------------------------------------------------

func _on_view_input(event : InputEvent):
	if event is InputEventMouseMotion:
		var rotate_model : bool = event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE) \
				or (event.button_mask & MOUSE_BUTTON_MASK_LEFT and (event.shift_pressed or drag_model_check.button_pressed))
		if rotate_model:
			model_root.rotation.y += event.relative.x * 0.01
			model_root.rotation.x = clampf(model_root.rotation.x + event.relative.y * 0.01, -PI * 0.5, PI * 0.5)
			_place_ground()
			settings_changed.emit()
			accept_event()
		elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			azimuth = wrapf(azimuth + event.relative.x * 0.5, -180.0, 180.0)
			elevation = clampf(elevation - event.relative.y * 0.5, -89.0, 89.0)
			light_preset_option.select(-1)
			_update_light()
			accept_event()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.92)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / 0.92)
			accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / event.factor)
		accept_event()

func _zoom(factor : float):
	camera_distance = clampf(camera_distance * factor, 2.0, 12.0)
	_update_camera()

# -----------------------------------------------------------------------
#                                Controls
# -----------------------------------------------------------------------

func _build_controls():
	# Everything but the view scrolls, so the panel fits in small docks
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 0.6
	add_child(scroll)
	var controls := VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(controls)
	var top := HFlowContainer.new()
	controls.add_child(top)

	model_option = OptionButton.new()
	for model_name in MODEL_NAMES:
		model_option.add_item(model_name)
	model_option.select(E_MODEL.HEAD)
	model_option.item_selected.connect(_set_model)
	model_option.tooltip_text = "Model"
	model_option.clip_text = true
	model_option.fit_to_longest_item = false
	model_option.custom_minimum_size.x = 90
	top.add_child(model_option)

	light_preset_option = OptionButton.new()
	for preset in LIGHT_PRESETS:
		light_preset_option.add_item(preset.name)
	light_preset_option.select(0)
	light_preset_option.item_selected.connect(_apply_light_preset)
	light_preset_option.tooltip_text = "Light setup (drag in the view to move the light)"
	light_preset_option.clip_text = true
	light_preset_option.fit_to_longest_item = false
	light_preset_option.custom_minimum_size.x = 90
	top.add_child(light_preset_option)

	color_preset_option = OptionButton.new()
	for preset in COLOR_PRESETS:
		color_preset_option.add_item(preset.name)
	color_preset_option.item_selected.connect(_apply_color_preset)
	color_preset_option.tooltip_text = "Colors"
	color_preset_option.clip_text = true
	color_preset_option.fit_to_longest_item = false
	color_preset_option.custom_minimum_size.x = 90
	top.add_child(color_preset_option)

	var colors := HFlowContainer.new()
	controls.add_child(colors)
	light_color_button = _add_color(colors, "Light", "Color of the lit side")
	shadow_color_button = _add_color(colors, "Shadow", "Color of the form and cast shadows")
	bounce_color_button = _add_color(colors, "Bounce", "Reflected light, coming back into the shadow side")
	base_color_button = _add_color(colors, "Local", "Local color of the object")
	background_color_button = _add_color(colors, "Background", "")
	background_color_button.color = environment.background_color

	var options := HFlowContainer.new()
	controls.add_child(options)
	softness_slider = _add_slider(options, "Edge", 0.0, 1.0, 0.15, "Softness of the terminator, the edge between light and shadow")
	halftones_slider = _add_slider(options, "Halftones", 0.0, 1.0, 0.6, "How much the lit side darkens as it turns away from the light")
	bounce_slider = _add_slider(options, "Bounce", 0.0, 1.0, 0.25, "Strength of the reflected light")
	specular_slider = _add_slider(options, "Shine", 0.0, 1.0, 0.15, "Specular highlight")
	var bands_box := HBoxContainer.new()
	var bands_label := Label.new()
	bands_label.text = "Values"
	bands_box.add_child(bands_label)
	bands_spin = SpinBox.new()
	bands_spin.min_value = 0
	bands_spin.max_value = 8
	bands_spin.value = 0
	bands_spin.tooltip_text = "Number of value steps: 0 smooth, 2 light and shadow only (notan), 3+ posterized"
	bands_spin.value_changed.connect(_update_material.unbind(1))
	bands_box.add_child(bands_spin)
	options.add_child(bands_box)

	faceted_check = _add_check(options, "Planes", false, "Flat planes instead of smooth shading")
	planes_slider = _add_slider(options, "Plane size", 0.0, 1.0, 0.5, "Bigger or smaller planes, when \"Planes\" is on")
	shadows_check = _add_check(options, "Cast shadows", true, "")
	ground_check = _add_check(options, "Ground", false, "A floor to catch the cast shadow")
	drag_model_check = _add_check(options, "Drag rotates model", false, "Dragging turns the model instead of moving the light (right drag or Shift+drag always does)")
	_build_background_controls(controls)

func _add_color(parent : Control, label_text : String, tooltip : String) -> ColorPickerButton:
	var box := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	box.add_child(label)
	var button := ColorDragButton.new()
	button.custom_minimum_size = Vector2(36, 24)
	button.tooltip_text = tooltip
	button.edit_alpha = false
	button.color_changed.connect(_on_color_changed.unbind(1))
	box.add_child(button)
	parent.add_child(box)
	return button

func _add_slider(parent : Control, label_text : String, min_value : float, max_value : float, value : float, tooltip : String) -> HSlider:
	var box := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	box.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = 0.01
	slider.value = value
	slider.custom_minimum_size = Vector2(80, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = tooltip
	slider.value_changed.connect(_update_material.unbind(1))
	box.add_child(slider)
	box.tooltip_text = tooltip
	parent.add_child(box)
	return slider

func _add_check(parent : Control, text : String, pressed : bool, tooltip : String) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.button_pressed = pressed
	check.tooltip_text = tooltip
	check.toggled.connect(_update_material.unbind(1))
	parent.add_child(check)
	return check

func _on_color_changed():
	color_preset_option.select(-1)
	_update_material()

func _apply_light_preset(index : int):
	azimuth = LIGHT_PRESETS[index].azimuth
	elevation = LIGHT_PRESETS[index].elevation
	_update_light()

func _apply_color_preset(index : int):
	var preset : Dictionary = COLOR_PRESETS[index]
	light_color_button.color = preset.light
	shadow_color_button.color = preset.shadow
	bounce_color_button.color = preset.bounce
	base_color_button.color = preset.base
	color_preset_option.select(index)
	# Notan only makes sense with two values and a hard edge
	if preset.name.begins_with("Notan"):
		bands_spin.set_value_no_signal(2)
		bounce_slider.set_value_no_signal(0.0)
	elif bands_spin.value == 2 and bounce_slider.value == 0.0:
		bands_spin.set_value_no_signal(0)
		bounce_slider.set_value_no_signal(0.25)
	_update_material()


## Puts the floor right under the model, wherever it's turned.
func _place_ground():
	if !ground.visible:
		return
	var lowest := INF
	for mesh_instance : MeshInstance3D in model_root.find_children("*", "MeshInstance3D", true, false):
		var bounds : AABB = mesh_instance.global_transform * mesh_instance.get_aabb()
		lowest = minf(lowest, bounds.position.y)
	ground.position.y = lowest if lowest != INF else -1.0

# -----------------------------------------------------------------------
#          Settings (for canvas backgrounds and saving them)
# -----------------------------------------------------------------------

## Everything that sets how the view looks, as plain values (saved with the project).
func get_settings() -> Dictionary:
	return {
		"model": current_model, "custom_model_path": custom_model_path,
		"model_rotation": model_root.rotation,
		"azimuth": azimuth, "elevation": elevation, "camera_distance": camera_distance,
		"light_color": light_color_button.color, "shadow_color": shadow_color_button.color,
		"bounce_color": bounce_color_button.color, "base_color": base_color_button.color,
		"background_color": background_color_button.color,
		"softness": softness_slider.value, "halftones": halftones_slider.value,
		"bounce": bounce_slider.value, "specular": specular_slider.value,
		"plane_size": planes_slider.value, "bands": int(bands_spin.value),
		"faceted": faceted_check.button_pressed, "cast_shadows": shadows_check.button_pressed,
		"ground": ground_check.button_pressed,
	}

func apply_settings(settings : Dictionary):
	if settings.is_empty():
		return
	var model : int = settings.get("model", current_model)
	var path : String = settings.get("custom_model_path", "")
	if model == E_MODEL.CUSTOM and path != custom_model_path and path != "":
		var loaded := load_model(path)
		if loaded:
			if custom_model:
				custom_model.queue_free()
			custom_model = loaded
			custom_model_path = path
	if model != current_model and (model != E_MODEL.CUSTOM or custom_model):
		_set_model(model)
		model_option.select(model)
	model_root.rotation = settings.get("model_rotation", model_root.rotation)
	azimuth = settings.get("azimuth", azimuth)
	elevation = settings.get("elevation", elevation)
	camera_distance = settings.get("camera_distance", camera_distance)
	light_color_button.color = settings.get("light_color", light_color_button.color)
	shadow_color_button.color = settings.get("shadow_color", shadow_color_button.color)
	bounce_color_button.color = settings.get("bounce_color", bounce_color_button.color)
	base_color_button.color = settings.get("base_color", base_color_button.color)
	background_color_button.color = settings.get("background_color", background_color_button.color)
	softness_slider.set_value_no_signal(settings.get("softness", softness_slider.value))
	halftones_slider.set_value_no_signal(settings.get("halftones", halftones_slider.value))
	bounce_slider.set_value_no_signal(settings.get("bounce", bounce_slider.value))
	specular_slider.set_value_no_signal(settings.get("specular", specular_slider.value))
	planes_slider.set_value_no_signal(settings.get("plane_size", planes_slider.value))
	bands_spin.set_value_no_signal(settings.get("bands", bands_spin.value))
	faceted_check.set_pressed_no_signal(settings.get("faceted", faceted_check.button_pressed))
	shadows_check.set_pressed_no_signal(settings.get("cast_shadows", shadows_check.button_pressed))
	ground_check.set_pressed_no_signal(settings.get("ground", ground_check.button_pressed))
	_update_camera()
	_update_light()
	_update_material()

# -----------------------------------------------------------------------
#         Canvas background: drag this view behind the painting
# -----------------------------------------------------------------------

var _background_box : Control
var _background_opacity : HSlider
var _background_size : HSlider

func _build_background_controls(parent : Control):
	if background_mode:
		return
	var box := HFlowContainer.new()
	parent.add_child(box)
	var handle := _BackgroundHandle.new()
	handle.panel = self
	handle.text = "Drag onto the canvas"
	handle.tooltip_text = "Drag (or tap) to show this view behind the painting as a drawing reference. It isn't part of the picture, and follows this panel's settings."
	box.add_child(handle)
	_background_box = HFlowContainer.new()
	box.add_child(_background_box)
	_background_opacity = _add_slider(_background_box, "Background opacity", 0.0, 1.0, 1.0, "Opacity of the canvas background")
	_background_size = _add_slider(_background_box, "Size", 0.1, 4.0, 1.0, "Size of the canvas background")
	for slider in [_background_opacity, _background_size]:
		slider.value_changed.connect(func(_v): ShadingBackground.set_options(ProjectsManager.current_project,
			{"opacity": _background_opacity.value, "scale": _background_size.value}))
	var remove := Button.new()
	remove.text = "Remove background"
	remove.pressed.connect(func(): ShadingBackground.remove(ProjectsManager.current_project))
	_background_box.add_child(remove)

func _process(_delta):
	if background_mode or _background_box == null:
		return
	var project := ProjectsManager.current_project
	var data : Dictionary = project.reference_background if project else {}
	_background_box.visible = !data.is_empty()
	if !data.is_empty():
		_background_opacity.set_value_no_signal(data.get("opacity", 1.0))
		_background_size.set_value_no_signal(data.get("scale", 1.0))

## The drag source: a button that drags this panel's view onto the canvas (or places it in the
## middle when tapped).
class _BackgroundHandle extends Button:
	var panel

	func _get_drag_data(_at_position : Vector2):
		var preview := TextureRect.new()
		preview.texture = panel.viewport.get_texture()
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.size = Vector2(96, 96)
		preview.modulate.a = 0.8
		set_drag_preview(preview)
		return {"type": "shading_reference", "panel": panel}

	func _pressed():
		var project := ProjectsManager.current_project
		if project:
			ShadingBackground.place(project, panel, project.canvas_size * 0.5)
