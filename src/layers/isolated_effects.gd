extends Node2D
class_name IsolatedEffects

## A layer with effects inside a layer with effects: Godot ignores the shader of a CanvasGroup
## inside another one, so the inner layer's effect group draws in a viewport of its own (here,
## placed where the parent's space is on the canvas), and a sprite shows that render inside the
## parent instead (the parent's effects then apply on top). The viewport sits in the canvas's
## render (AppRender), so it renders first each frame (no frame of delay). Its own World2D: the
## canvas's 2D lights don't reach it.

## The canvas-sized render, its sprite in the parent's node, and what to follow.
var viewport := SubViewport.new()
var sprite := Sprite2D.new()
var _canvas : WeakRef
var _parent_node : WeakRef
var _project : WeakRef

func _init():
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.world_2d = World2D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.add_child(self)
	sprite.centered = false
	sprite.texture = viewport.get_texture()
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA # The render's colors are premultiplied
	sprite.material = material

## Draws [param placed] (the layer's effect group) here, shown in [param parent_node] (where the
## canvas would have put it). Returns the sprite, for the canvas to place instead.
func place(placed : Node, parent_node : Node, canvas : Node2D, project : Project) -> Sprite2D:
	_canvas = weakref(canvas)
	_parent_node = weakref(parent_node)
	_project = weakref(project)
	if placed.get_parent() != self:
		if placed.get_parent():
			placed.get_parent().remove_child(placed)
		add_child(placed)
	if viewport.get_parent() == null and mt_globals.main_window:
		mt_globals.main_window.app_render.add_child(viewport)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_follow()
	return sprite

## Not needed anymore (the layer isn't nested in effects now): stops rendering.
func release() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if sprite.get_parent():
		sprite.get_parent().remove_child(sprite)
	if viewport.get_parent():
		viewport.get_parent().remove_child.call_deferred(viewport)

func _process(_delta):
	_follow()

## The parent's space on the canvas may move: this node takes it, the sprite the opposite (so
## the render, canvas-sized, lands back on the canvas).
func _follow() -> void:
	var canvas : Node2D = _canvas.get_ref() if _canvas else null
	var parent_node := (_parent_node.get_ref() if _parent_node else null) as CanvasItem
	var project : Project = _project.get_ref() if _project else null
	if canvas == null or parent_node == null or project == null or !parent_node.is_inside_tree() or !canvas.is_inside_tree():
		return
	var size := Vector2i(project.canvas_size.ceil()).max(Vector2i.ONE)
	if viewport.size != size:
		viewport.size = size
	var parent_to_canvas := canvas.get_global_transform().affine_inverse() * parent_node.get_global_transform()
	transform = parent_to_canvas
	sprite.transform = parent_to_canvas.affine_inverse()

func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		if is_instance_valid(sprite):
			sprite.queue_free()
		if is_instance_valid(viewport):
			viewport.queue_free()
