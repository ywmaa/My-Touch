extends PopupPanel

## Shown when a file to share is ready (an exported timelapse video): what it is, where it went, and
## what this platform can do with it (see MTShare): Share... (the share sheet on Android and in
## browsers that have one), Show in folder and Open (computers), and the sites' upload pages.

var _path := ""
var _mime := ""
var _title := ""

## Shows the dialog for the file at [param path].
## [param details]: a line about it (name, size, length); [param note]: where it was saved, if
## somewhere else too (the gallery, a download).
func show_file(title_text : String, path : String, mime : String, details : String, note := "") -> void:
	_path = path
	_mime = mime
	_title = title_text
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 360
	add_child(box)
	var heading := Label.new()
	heading.text = title_text
	heading.add_theme_font_size_override("font_size", 18)
	box.add_child(heading)
	var details_label := Label.new()
	details_label.text = details
	box.add_child(details_label)
	if note != "":
		var note_label := Label.new()
		note_label.text = note
		note_label.modulate.a = 0.7
		note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(note_label)
	var buttons := HFlowContainer.new()
	box.add_child(buttons)
	if MTShare.can_share_files():
		_add_button(buttons, "Share...", _share)
	if MTShare.is_computer():
		_add_button(buttons, "Show in folder", func(): MTShare.show_in_file_manager(_path))
		_add_button(buttons, "Open", func(): OS.shell_open(ProjectSettings.globalize_path(_path)))
	if !MTShare.android(): # Phones' share sheet already reaches the apps
		var upload := Label.new()
		upload.text = "Post it on:"
		box.add_child(upload)
		var links := HFlowContainer.new()
		links.add_theme_constant_override("h_separation", 14)
		box.add_child(links)
		for page in MTShare.UPLOAD_PAGES:
			var link := LinkButton.new()
			link.text = page.name
			link.tooltip_text = page.url
			link.uri = page.url
			links.add_child(link)
	var close := Button.new()
	close.text = "Close"
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(hide)
	box.add_child(close)
	popup_hide.connect(queue_free)
	popup_centered(Vector2i(get_contents_minimum_size()))

func _add_button(parent : Control, text : String, action : Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)

func _share() -> void:
	var error := MTShare.share_file(_path, _mime, _title)
	if error != "":
		var message = get_node_or_null("/root/Editor/MessageLabel")
		if message:
			message.show_message(error)
