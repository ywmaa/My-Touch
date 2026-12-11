shader_type canvas_item;
// A fill stroke in erase mode (a shape erased on a vector layer): takes away the layer's strokes
// under the mask (L8: white where erased), as the eraser's lines do (subtract blend).
render_mode blend_sub;

void fragment() {
	COLOR = vec4(1.0, 1.0, 1.0, texture(TEXTURE, UV).r);
}
