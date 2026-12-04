// A vector stroke drawn inside a pixel selection keeps that selection as its clip mask
// (L8, white = selected) at clip_position in the stroke's space: it only shows inside it.
uniform sampler2D clip_mask : filter_linear;
uniform vec2 clip_position = vec2(0.0);
uniform vec2 clip_size = vec2(1.0);

varying vec2 clip_uv;

// Set clip_uv = clip_uv_of(VERTEX) in vertex() (varyings are only assigned there)
vec2 clip_uv_of(vec2 local_vertex) {
	return (local_vertex - clip_position) / clip_size;
}

float clip_amount(vec2 uv) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 0.0;
	}
	return texture(clip_mask, uv).r;
}
