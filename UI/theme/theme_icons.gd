class_name ThemeIcons
extends RefCounted

## The app's own icons are white pictures (tools, layer buttons...): on a light theme they're
## tinted dark, as the Godot editor darkens its icons there. A theme sets the tint with its
## Editor/icon_tint color (white, no change, when it has none).

static func tint(control : Control) -> Color:
	return control.get_theme_color("icon_tint", "Editor") if control.has_theme_color("icon_tint", "Editor") else Color.WHITE
