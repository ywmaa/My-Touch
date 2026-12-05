extends Window

func _ready() -> void:
	# The version comes from the project (application/config/version), so it's never out of date
	var label := $HBoxContainer/VBoxContainer/VBoxContainer/HBoxContainer2/RichTextLabel as RichTextLabel
	label.text = "[font_size=25][color=white]My-Touch[/color][/font_size]\n[font_size=20]V%s[/font_size]" \
			% str(ProjectSettings.get_setting("application/config/version"))
