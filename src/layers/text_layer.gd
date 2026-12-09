extends base_layer
class_name text_layer

## Text on the canvas, in one color and size (settings), with BBCode for parts ([font_size=..], [color=..], [b]...). Its font can be any font
## installed on the computer (by name) or a font file.

var text_label : RichTextLabel = RichTextLabel.new()

@export var text : String:
	set(v):
		text_label.text = v
		emit_changed()
	get:
		return text_label.text

## An installed font's name (e.g. "Noto Kufi Arabic") or a font file's path. Empty: the app's font.
@export var font : String = "":
	set(v):
		font = v
		_apply_font()
		emit_changed()
## Thin (100) to black (900). Variable fonts take any weight, others the closest style.
@export var font_weight : int = 400:
	set(v):
		font_weight = clampi(v, 100, 900)
		_apply_font()
		emit_changed()

## The text's color ([color=...] in the text still wins). White: what texts had before it was a setting.
@export var color : Color = Color.WHITE:
	set(v):
		color = v
		text_label.add_theme_color_override("default_color", v)
		emit_changed()
## The text's size in pixels ([font_size=...] in the text still wins). 16: what texts had before.
@export var font_size : int = 16:
	set(v):
		font_size = maxi(v, 1)
		apply_font_size(text_label, font_size)
		emit_changed()

func get_inspector_properties() -> Array:
	var PropertiesView : Array = super.get_inspector_properties()
	PropertiesView[0].append("Text Properties")
	var PropertiesToShow : Dictionary = {}
	PropertiesToShow["text"] = "Text Properties"
	PropertiesToShow["color"] = "Text Properties"
	PropertiesToShow["font_size:minvalue:1:maxvalue:1000:step:1"] = "Text Properties"
	PropertiesToShow["font:choices"] = "Text Properties"
	PropertiesToShow["font_weight:minvalue:100:maxvalue:900:step:100"] = "Text Properties"
	PropertiesView[1].merge(PropertiesToShow)
	return PropertiesView

static var _system_fonts : Array = []

func get_property_choices(property : String) -> Array:
	return system_fonts() if property == "font" else []

## The installed fonts, sorted (font settings' lists). Read once: asking the system is slow.
static func system_fonts() -> Array:
	if _system_fonts.is_empty():
		var found := {}
		for name_found in OS.get_system_fonts():
			found[name_found] = true
		_system_fonts = found.keys()
		_system_fonts.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return _system_fonts

## The Text node behind the layer: its settings show on the layer's input node in the Node Editor.
func get_source_node() -> Dictionary:
	var descriptions := get_property_descriptions()
	var settings : Array = []
	for input in EffectGraph.TYPES.text.inputs:
		if descriptions.has(input.name): # (Not the node's offset: the layer's position is that)
			var setting : Dictionary = input.duplicate()
			setting.desc = descriptions[input.name]
			settings.append(setting)
	return {label = "Text", settings = settings,
		desc = "the text layer's text: the layer's own settings (as in the Properties panel)"}

## The list's first entry, emptying the font: the app's font.
func get_empty_choice_label(_property : String) -> String:
	return "(App font)"

func get_property_descriptions() -> Dictionary:
	return {
		"text": "the text, with BBCode for parts of it: [font_size=64], [color=#ffcc00], [b]bold[/b], [i]italic[/i]",
		"color": "the text's color (BBCode [color=...] overrides it for a part)",
		"font_size": "the text's size in pixels (BBCode [font_size=...] overrides it for a part)",
		"font": "an installed font's name (see font.list) or a font file path; empty: the app's font. Letters the font lacks come from other installed fonts",
		"font_weight": "100 thin, 400 regular, 700 bold, 900 black ([b] adds 300)",
	}

func init(_name: String, project:Project, parent_layer:base_layer=null):
	name = _name
	parent_project = project
	text_label.text = "Hello World" #Default Text
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func _init():
	type = LAYER_TYPE.TEXT
	affect_children_opacity = true
	text_label.fit_content = true
	text_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	text_label.bbcode_enabled = true
	color = color # Set the label's color and size even when a project doesn't change them
	font_size = font_size

func get_canvas_node() -> Node:
	if text_label == null:
		return null
	return text_label

func refresh():
	pass

## Sets the label's fonts from font and font_weight ([b] text one step bolder).
func _apply_font():
	apply_font(text_label, font, font_weight)

## Sets [param label]'s fonts: [param font_name] (an installed font or a file; empty: the app's
## font) at [param weight], [b] text 300 bolder. Shared with the Text node (TextSource).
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
static func apply_font_size(label : RichTextLabel, size : int) -> void:
	for slot in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
		label.add_theme_font_size_override(slot, size)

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

func get_copy(_name: String = "copy"):
	var layer = text_layer.new()
	layer.init(_name, parent_project, parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties
		var property : String = k.split(":")[0].split(",")[0]
		if !(get(property) is Callable):
			layer.set(property, get(property))
	return layer

func get_local_bounds() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(text_label.get_content_width(), text_label.get_content_height()))

func uses_shape_snapshot() -> bool:
	return true

func get_shape_signature():
	return [text, font, font_weight, font_size]

func get_rect() -> Rect2:
	var text_size = Vector2(text_label.get_content_width(),text_label.get_content_height())
	return Rect2(position,text_size*scale)
