class_name TextSource
extends RefCounted

## A Text node's picture (EffectGraph "text"): its text drawn into a viewport of its own, sized to
## the text, redrawn only when a setting changes. The layer's effect shader reads it (LayerEffects).
## Its colors are premultiplied (drawn over a transparent viewport).

var viewport : SubViewport
var label : RichTextLabel
var _settings := {}
var _size := Vector2i.ZERO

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
	if what == NOTIFICATION_PREDELETE:
		free_viewport()

func texture() -> Texture2D:
	return viewport.get_texture()

## The text's size in pixels.
func size() -> Vector2:
	return Vector2(_size)

## Takes the node's settings ({text, color, font_size, font, font_weight}); redraws if they changed.
func set_settings(settings : Dictionary) -> void:
	if settings == _settings:
		return
	if settings.get("font") != _settings.get("font") or settings.get("font_weight") != _settings.get("font_weight"):
		text_layer.apply_font(label, str(settings.get("font", "")), int(settings.get("font_weight", 400)))
	_settings = settings.duplicate()
	text_layer.apply_font_size(label, maxi(int(settings.get("font_size", 48)), 1))
	label.add_theme_color_override("default_color", settings.get("color", Color.WHITE))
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

## Called every frame while used: the layout may settle a frame late (fonts loading).
func check_size() -> void:
	if !is_instance_valid(label) or !label.is_inside_tree():
		return
	var content := Vector2i(ceili(label.get_content_width()), ceili(label.get_content_height())).max(Vector2i.ONE)
	if content != _size:
		_fit()
