extends LayerDrawing
class_name GradientDrawing

## A Gradient node's picture: a polygon covering the layer (the canvas viewport clips it) drawn with
## the gradient shader. A gradient layer's Mode (Erase) applies while drawn by the layer.

const EXTENT := 32768.0
const FILL_SHADER : Shader = preload("res://src/layers/shaders/gradient_fill.gdshader")
const ERASE_SHADER : Shader = preload("res://src/layers/shaders/gradient_erase.gdshader")

var polygon := Polygon2D.new()
var material := ShaderMaterial.new()
var _ramp_texture := GradientTexture1D.new()
var _drawn := [] # What the material was last given (set again only when it changes)

func _init(owner_layer : base_layer, node_id : int) -> void:
	super(owner_layer, node_id)
	polygon.polygon = PackedVector2Array([Vector2(-EXTENT, -EXTENT), Vector2(EXTENT, -EXTENT), Vector2(EXTENT, EXTENT), Vector2(-EXTENT, EXTENT)])
	polygon.material = LayerDrawing.area_material()
	_ramp_texture.width = 1024 # Sharp enough for Constant steps

func canvas_item() -> CanvasItem:
	return polygon

func update(graph : Dictionary, own : bool) -> void:
	if !own:
		polygon.material = LayerDrawing.area_material()
		return
	var layer := get_layer()
	var ramp := str(EffectGraph.value_of(graph, id, "ramp"))
	var drawn := [ramp, Vector2(EffectGraph.value_of(graph, id, "start_point")), Vector2(EffectGraph.value_of(graph, id, "end_point")),
		int(EffectGraph.value_of(graph, id, "shape")), int(layer.get("mode")) == 1 if layer and "mode" in layer else false]
	if drawn == _drawn and polygon.material == material:
		return
	_drawn = drawn
	if _ramp_texture.gradient == null or GradientText.to_text(_ramp_texture.gradient) != ramp:
		var gradient = GradientText.from_text(ramp)[0]
		_ramp_texture.gradient = gradient if gradient is Gradient else GradientText.two_colors(Color.BLACK, Color.WHITE)
	material.shader = ERASE_SHADER if drawn[4] else FILL_SHADER
	material.set_shader_parameter("start_point", drawn[1])
	material.set_shader_parameter("end_point", drawn[2])
	material.set_shader_parameter("ramp", _ramp_texture)
	material.set_shader_parameter("shape", drawn[3])
	polygon.material = material

## The canvas (where it shows).
func local_bounds() -> Rect2:
	var layer := get_layer()
	return Rect2(Vector2.ZERO, layer.parent_project.canvas_size) if layer and layer.parent_project else Rect2()
