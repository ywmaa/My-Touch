shader_type canvas_item;
// See raster_smudge.gdshaderinc: SMUDGE_ADD with Pigment mixing, reading the pixels as they are.
render_mode blend_add;
#define SMUDGE_ADD
#define READS_PIXELS
#include "res://src/layers/shaders/raster_smudge.gdshaderinc"
