class_name TextSource
extends RefCounted

## A Text node's picture (EffectGraph "text"): its text drawn into a viewport of its own, sized to
## the text, redrawn only when a setting changes. The layer's effect shader reads it (LayerEffects).
## Its colors are premultiplied (drawn over a transparent viewport).

var viewport : SubViewport
var label : RichTextLabel
var _settings := {}
var _size := Vector2i.ZERO
## Counts the redraws (a text layer's shadow follows them).
var version := 0

func _init() -> void:
	viewport = SubViewport.new()
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.size = Vector2i(2, 2)
	label = RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(label)
	var tree := Engine.get_main_loop() as SceneTree
	var holder : Node = mt_globals.main_window.get_node_or_null("AppRender") if mt_globals.main_window else null
	var parent : Node = holder if holder else tree.root
	var weak : WeakRef = weakref(viewport)
	(func(): # Deferred: the canvas may be busy placing its nodes right now
		var made : SubViewport = weak.get_ref()
		if made and !made.is_queued_for_deletion() and made.get_parent() == null:
			parent.add_child(made)).call_deferred()

## Drops the viewport (also when nothing holds the source any more, e.g. the node timings').
func free_viewport() -> void:
	if is_instance_valid(viewport):
		viewport.queue_free()
	viewport = null

func _notification(what : int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(viewport): # (No method calls while being deleted)
		viewport.queue_free()

func texture() -> Texture2D:
	return viewport.get_texture()

## The text's size in pixels.
func size() -> Vector2:
	return Vector2(_size)

## Takes the node's settings ({text, text_color, font_size, font, font_weight}); redraws if they changed.
func set_settings(settings : Dictionary) -> void:
	if settings == _settings:
		return
	if settings.get("font") != _settings.get("font") or settings.get("font_weight") != _settings.get("font_weight"):
		apply_font(label, str(settings.get("font", "")), int(settings.get("font_weight", 400)))
	_settings = settings.duplicate()
	apply_font_size(label, maxi(int(settings.get("font_size", 48)), 1))
	label.add_theme_color_override("default_color", settings.get("text_color", Color.WHITE))
	label.text = str(settings.get("text", ""))
	_fit()

## Sizes the viewport to the text (the label lays it out at once) and draws it once.
func _fit() -> void:
	label.size = Vector2.ZERO
	label.reset_size()
	var content := Vector2i(ceili(label.get_content_width()), ceili(label.get_content_height()))
	_size = content.max(Vector2i.ONE)
	viewport.size = _size
	label.size = Vector2(_size)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_counted = false

## Whether the latest drawing is counted in version (once the viewport can draw it: in the tree).
var _counted := true

## Called every frame while used: the layout may settle a frame late (fonts loading).
func check_size() -> void:
	if !is_instance_valid(label) or !label.is_inside_tree():
		return
	if !_counted: # Drawn this frame: what reads the picture after it (a shadow) waits for this
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		version += 1
		_counted = true
	var content := Vector2i(ceili(label.get_content_width()), ceili(label.get_content_height())).max(Vector2i.ONE)
	if content != _size:
		_fit()

# -----------------------------------------------------------------------
#                                 Fonts
# -----------------------------------------------------------------------

static var _system_fonts : Array = []

## The installed fonts, sorted (font settings' lists). Read once: asking the system is slow.
static func system_fonts() -> Array:
	if _system_fonts.is_empty():
		var found := {}
		for name_found in OS.get_system_fonts():
			found[name_found] = true
		_system_fonts = found.keys()
		_system_fonts.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return _system_fonts

## Sets [param label]'s fonts: [param font_name] (an installed font or a file; empty: the app's
## font) at [param weight], [b] text 300 bolder. Text nodes and the font lists use these.
static func apply_font(label : RichTextLabel, font_name : String, weight : int) -> void:
	for slot in ["normal_font", "bold_font", "italics_font", "bold_italics_font"]:
		label.remove_theme_font_override(slot)
	if font_name.strip_edges() == "":
		return
	var normal := load_font(font_name, weight, false)
	if normal == null:
		return
	label.add_theme_font_override("normal_font", normal)
	label.add_theme_font_override("bold_font", load_font(font_name, mini(weight + 300, 900), false))
	label.add_theme_font_override("italics_font", load_font(font_name, weight, true))
	label.add_theme_font_override("bold_italics_font", load_font(font_name, mini(weight + 300, 900), true))

## Sets [param label]'s text size in every style.
static func apply_font_size(label : RichTextLabel, pixels : int) -> void:
	for slot in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
		label.add_theme_font_size_override(slot, pixels)

## The font at a weight: a file as is, an installed font through the system's font list. Variable
## fonts are set to the exact weight; others use the closest style the system finds (or embolden).
static func load_font(font_name : String, weight : int, italic : bool) -> Font:
	var path := font_name
	if !FileAccess.file_exists(path):
		path = OS.get_system_font_path(font_name, weight, 100, italic)
		if path == "":
			return null
	var file := FontFile.new()
	if file.load_dynamic_font(path) != OK:
		return null
	var variation := FontVariation.new()
	variation.base_font = file
	var wght := TextServerManager.get_primary_interface().name_to_tag("wght")
	if file.get_supported_variation_list().has(wght):
		variation.variation_opentype = {wght: weight}
	elif weight - file.font_weight >= 200: # A regular face asked to be bold
		variation.variation_embolden = 0.6
	if italic and !(file.font_style & TextServer.FONT_ITALIC):
		variation.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.2, 1), Vector2.ZERO)
	return variation
