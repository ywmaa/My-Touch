class_name EffectProfiler
extends SubViewport

## Times a layer's effect nodes on the GPU, for the Node Editor. The graph is one shader, so a node
## can't be timed alone: the graph cut after each node (the node drawn as the layer's output) is
## drawn here, at the canvas size, with the GPU's timer on; a node's time is that minus the time of
## the cut it reads from (the slowest one, if several). Exact for chains, close for branches.
## The picture drawn is a plain one: what the nodes cost doesn't depend on what it shows.

## Node id -> milliseconds; [param total]: the whole graph's milliseconds. Not emitted when the GPU
## can't time (the Compatibility renderer may not).
signal measured(times : Dictionary, total : float)

## Bigger canvases are timed at this size (keeping their shape): it's a guide, not a benchmark.
const MAX_SIZE := 2048
## Frames to wait after changing the shader (compiling, and the timer reads a few frames late),
## then frames to time (the fastest counts: the others had something else in the way).
const SETTLE_FRAMES := 4
const SAMPLE_FRAMES := 6

var _group := CanvasGroup.new()
var _picture := Sprite2D.new()
## Bumped by every measure(): a measurement still going stops when it sees a newer one.
var _run := 0

func _ready() -> void:
	transparent_bg = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_group.material = ShaderMaterial.new()
	_picture.centered = false
	_group.add_child(_picture)
	add_child(_group)
	RenderingServer.viewport_set_measure_render_time(get_viewport_rid(), true)

## Whether a measurement is going on.
func busy() -> bool:
	return render_target_update_mode != SubViewport.UPDATE_DISABLED

## Times [param graph]'s nodes (the ones making the output; muted ones pass the picture through,
## so they get 0), then emits measured. A new call stops the one going on.
func measure(layer : base_layer, graph : Dictionary) -> void:
	_run += 1
	var run := _run
	_set_size(layer.parent_project.canvas_size if layer.parent_project else Vector2(1024, 1024))
	var effects := LayerEffects.new(layer)
	var base := await _time(effects, EffectGraph.make_empty(), run)
	if run != _run:
		return
	var times := {}
	var cumulative := {}
	var timed := base > 0.0
	for id in EffectGraph.evaluation_order(graph):
		var node : Dictionary = EffectGraph.nodes(graph)[id]
		if node.type in ["input", "output"]:
			continue
		var upstream := base
		for link in EffectGraph.links(graph):
			if link[2] == id and cumulative.has(link[0]):
				upstream = maxf(upstream, cumulative[link[0]])
		if node.get("muted", false):
			cumulative[id] = upstream
			times[id] = 0.0
			continue
		var t := await _time(effects, cut_at(graph, id), run)
		if run != _run:
			return
		timed = timed or t > 0.0
		cumulative[id] = t
		times[id] = maxf(t - upstream, 0.0)
	var total := await _time(effects, graph, run)
	if run != _run:
		return
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	if timed:
		measured.emit(times, maxf(total - base, 0.0))

## Stops the measurement going on (no measured signal for it).
func stop() -> void:
	_run += 1
	render_target_update_mode = SubViewport.UPDATE_DISABLED

## The graph drawing [param id]'s first output as the layer's colors (a number as gray), with the
## layer's own alpha: only the nodes it reads are left in the shader.
static func cut_at(graph : Dictionary, id : int) -> Dictionary:
	var output := EffectGraph.find_type(graph, "output")
	var input := EffectGraph.find_type(graph, "input")
	var outputs : Array = EffectGraph.TYPES.get(EffectGraph.nodes(graph)[id].type, {}).get("outputs", [])
	if output < 0 or input < 0 or outputs.is_empty():
		return graph
	var cut := EffectGraph.connect_ports(graph, id, outputs[0][0], output, "color")
	return EffectGraph.connect_ports(cut, input, "alpha", output, "alpha")

func _set_size(canvas_size : Vector2) -> void:
	var scale := minf(1.0, MAX_SIZE / maxf(canvas_size.x, canvas_size.y))
	var new_size := Vector2i((canvas_size * scale).max(Vector2.ONE))
	if new_size == size and _picture.texture:
		return
	size = new_size
	var image := Image.create(new_size.x, new_size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.6, 0.45, 0.3))
	_picture.texture = ImageTexture.create_from_image(image)

## Draws [param graph] for a few frames: its GPU milliseconds (the fastest frame), or -1 if a newer
## measurement started meanwhile.
func _time(effects : LayerEffects, graph : Dictionary, run : int) -> float:
	var built : Dictionary = effects._build(graph)
	var material := _group.material as ShaderMaterial
	material.shader = LayerEffects._shader(built.code)
	for uniform in built.uniforms:
		material.set_shader_parameter(uniform, built.uniforms[uniform])
	_group.use_mipmaps = built.max_radius > 0.0
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var best := INF
	for frame in SETTLE_FRAMES + SAMPLE_FRAMES:
		await RenderingServer.frame_post_draw
		if run != _run or !is_inside_tree():
			return -1.0
		if frame >= SETTLE_FRAMES:
			best = minf(best, RenderingServer.viewport_get_measured_render_time_gpu(get_viewport_rid()))
	return best
