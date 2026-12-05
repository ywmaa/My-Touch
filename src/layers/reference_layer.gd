extends base_layer
class_name reference_layer

## The Shading Reference as a temporary layer: a drawing reference that sits in the layers list
## and is moved, rotated, scaled and reordered like any layer (its place decides what it shows
## above), but is never part of the picture. It is drawn on its own render layer, which the canvas
## render (exports, thumbnails, the bucket fill, the color picker) skips; only the canvas view
## shows it (editor.view_render). Made by dragging the Shading Reference view onto the canvas.

## The visibility_layer bit it draws on (layer 2), skipped by the canvas render.
const RENDER_LAYER := 2
## Size of the rendered reference in pixels, at scale 1.
const BASE_SIZE := 900.0

## The Shading Reference panel's settings (model, light, colors, rotation...).
@export var settings : Dictionary = {}

var sprite := Sprite2D.new()

## (No effects: it draws on its own render layer, which effect groups would lose.)
func supports_effects() -> bool:
	return false

func _init():
	type = LAYER_TYPE.REFERENCE
	sprite.visibility_layer = RENDER_LAYER
	# Only render the reference while the layer is in the canvas (not when deleted, or in an
	# undo history). Weak: the sprite holding the layer would keep both alive forever.
	var me : WeakRef = weakref(self)
	sprite.tree_entered.connect(func(): if me.get_ref(): ShadingBackground.set_rendering(me.get_ref(), true))
	sprite.tree_exited.connect(func(): if me.get_ref(): ShadingBackground.set_rendering(me.get_ref(), false))

func init(_name : String, project : Project, panel_settings : Dictionary, parent_layer : base_layer = null):
	name = _name
	settings = panel_settings
	parent_project = project
	refresh()
	parent_project.layers_container.add_layer(self, parent_layer)

func get_canvas_node() -> Node:
	return sprite

func refresh():
	sprite.name = name
	if sprite.texture == null and parent_project:
		sprite.texture = ShadingBackground.texture_for(self)

## Things inside it would be skipped by the canvas render too (and so missing from exports).
func accepts_children() -> bool:
	return false

func get_copy(_name : String = "copy"):
	var layer := reference_layer.new()
	layer.init(_name, parent_project, settings.duplicate(true), parent)
	for k in get_inspector_properties()[1].keys(): # Copy Properties
		layer.set(k, get(k))
	return layer

func get_thumbnail() -> Texture2D:
	return sprite.texture

## Changes the reference's look (the panel's settings).
func apply_settings(new_settings : Dictionary) -> void:
	settings = new_settings
	ShadingBackground.apply_settings(self)
	emit_changed()
