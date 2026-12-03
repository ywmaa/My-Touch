shader_type canvas_item;
// Writes pixels as they are (no blending): loading a layer, undo/redo of a changed area.
render_mode blend_disabled;

void fragment() {
	COLOR = texture(TEXTURE, UV);
}
