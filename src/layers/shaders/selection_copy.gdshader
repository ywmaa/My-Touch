// Copies the canvas (premultiplied) into a selection layer's picture: only inside the boundary,
// the viewport being the boundary's size and place, so SCREEN_UV is the mask's UV.
shader_type canvas_item;
render_mode blend_disabled, unshaded;

uniform sampler2D mask : filter_nearest;

void fragment() {
	COLOR = texture(TEXTURE, UV) * texture(mask, SCREEN_UV).r;
}
