class_name TutorialWindow
extends Window

## Shows one of the built-in tutorials (see Tutorials) a page at a time, with Back and Next.

const PAGE_SIZE := Vector2(520, 340)

var tutorial : Dictionary
var page := 0

var _icon : TextureRect
var _title : Label
var _text : RichTextLabel
var _count : Label
var _back : Button
var _next : Button

## Opens a tutorial (by Tutorials id) over the editor. Returns the window, or null if there's no
## such tutorial.
static func open(parent : Node, id : String) -> TutorialWindow:
	var found := Tutorials.find(id)
	if found.is_empty():
		return null
	var window := TutorialWindow.new()
	window.tutorial = found
	parent.add_child(window)
	window.popup_centered()
	return window

func _init() -> void:
	wrap_controls = true
	transient = true
	close_requested.connect(queue_free)

func _ready() -> void:
	title = "Tutorial: " + str(tutorial.title)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	box.add_child(header)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(32, 32)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(_icon)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_count = Label.new()
	header.add_child(_count)

	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.custom_minimum_size = PAGE_SIZE
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.selection_enabled = false
	box.add_child(_text)

	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	_back = Button.new()
	_back.text = "Back"
	_back.pressed.connect(func(): show_page(page - 1))
	buttons.add_child(_back)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(space)
	_next = Button.new()
	_next.pressed.connect(_on_next)
	buttons.add_child(_next)
	show_page(0)

func show_page(index : int) -> void:
	var pages : Array = tutorial.pages
	page = clampi(index, 0, pages.size() - 1)
	var shown : Dictionary = pages[page]
	_title.text = shown.title
	_icon.texture = load(shown.icon) if shown.icon != "" else null
	_icon.visible = _icon.texture != null
	_text.text = shown.text
	_text.scroll_to_line(0)
	_count.text = "%d / %d" % [page + 1, pages.size()]
	_back.disabled = page == 0
	_next.text = "Done" if page == pages.size() - 1 else "Next"

func _on_next() -> void:
	if page == tutorial.pages.size() - 1:
		queue_free()
	else:
		show_page(page + 1)
