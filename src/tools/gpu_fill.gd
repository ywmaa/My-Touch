extends Node
class_name GpuFill

## The flood fill (bucket, the Shading brush's color area, the magic wand) on the GPU: the same
## mask as ImageFillTools.fill_mask, in a few frames instead of over a second on a phone. Canvas
## shaders only (no compute), so it works on every renderer, the Web's too.
##
## Every pass draws a whole canvas-sized viewport, reading the pass before it through a
## BackBufferCopy, so many passes run in one frame in one render target; the fill viewport is
## never cleared, so the next frame goes on from there.
##
## "Every matching pixel" is one pass. "Connected": first, in a viewport per axis, every pixel
## finds where its run of matching pixels starts, along its row and along its column (pointer
## jumping, about log2(size) passes, once). Then rounds of 4 passes spread the fill along the rows, then the
## columns: each run's first pixel walks its run once to see whether anything in it is filled, and
## every pixel of the run takes that. The rounds needed follow the area's turns, not its size.
## After each frame a small viewport tells whether the last round added anything; when not, the
## mask is read back once. A frame does 2 rounds, then twice as many each frame (simple areas are
## done in a frame or two, twisty ones still get many rounds a frame).
##
## The viewports stay for the next fill (making them costs more than a simple fill on a phone),
## and go after [constant KEEP_SECONDS] unused.

const SHADER : Shader = preload("res://src/tools/shaders/gpu_fill.gdshader")
enum {MATCH, SEED, GATHER, SPREAD, COPY = 5, REDUCE, RUN_INIT, RUN_JUMP}
## Most passes drawn in a frame (each a full-canvas draw and a copy, about 2.5 ms at 1080p on a
## Mali-G610): the first two, then 4 per round.
const MAX_ROUNDS_PER_FRAME := 8
const PASSES_PER_FRAME := 2 + 4 * MAX_ROUNDS_PER_FRAME
## Unused this long, the kept viewports are freed.
const KEEP_SECONDS := 30.0
## The "anything added" check shrinks the canvas by this much per side.
const REDUCE_BLOCK := 16
## Gives up after this many frames (a maze of single pixels): the CPU fill takes over.
const MAX_FRAMES := 600
## One round: spread along the rows, then along the columns.
const ROUND := [{"mode": GATHER, "axis": 0, "new_round": true}, {"mode": SPREAD, "axis": 0},
	{"mode": GATHER, "axis": 1}, {"mode": SPREAD, "axis": 1}]

var _size : Vector2i
var _viewport : SubViewport
var _passes : Array[CanvasItem] = []
var _runs : Array[SubViewport] = [] # Along the rows, along the columns
var _reduce : SubViewport
var _busy := false
var _last_used := 0
## The viewports kept for the next fill (see KEEP_SECONDS).
static var _kept : GpuFill

## The color area under [param start] in [param canvas] (as ImageFillTools.fill_mask: tolerance
## 0..1, alpha counted, transparent matches transparent), only where [param allowed] isn't black
## (its red channel: a selection texture, or an L8 picture). {mask: L8 image cropped to the filled
## area, rect}; an empty mask when nothing is filled. Takes a few frames.
static func fill_mask(canvas : Texture2D, start : Vector2i, tolerance : float, contiguous : bool,
		allowed : Texture2D = null) -> Dictionary:
	var size := Vector2i(canvas.get_size())
	if start.x < 0 or start.y < 0 or start.x >= size.x or start.y >= size.y:
		return {"mask": Image.new(), "rect": Rect2i()}
	var runner := _kept if is_instance_valid(_kept) and !_kept._busy and _kept._size == size else null
	if runner == null:
		runner = GpuFill.new()
		runner._build(size)
		(Engine.get_main_loop() as SceneTree).root.add_child(runner)
		if !is_instance_valid(_kept) or !_kept._busy: # (One busy: this one is for once)
			if is_instance_valid(_kept):
				_kept.queue_free()
			_kept = runner
	runner._busy = true
	runner._configure(canvas, start, tolerance, allowed)
	var result : Dictionary = await runner._run(contiguous)
	runner._busy = false
	if runner == _kept:
		runner._free_when_unused()
	else:
		runner.queue_free()
	if result.is_empty(): # Gave up: the CPU fill, slower but sure
		var selected := PackedByteArray()
		if allowed:
			var bytes := allowed.get_image()
			bytes.convert(Image.FORMAT_R8)
			selected = bytes.get_data()
		result = ImageFillTools.fill_mask(canvas.get_image(), start, tolerance, contiguous, selected)
	return result

## One byte per pixel (0: never filled, e.g. the bucket's selection with guide walls) as a texture.
static func texture_from_bytes(bytes : PackedByteArray, size : Vector2i) -> Texture2D:
	return ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, bytes))

## Frees the kept viewports once they've gone unused for KEEP_SECONDS.
func _free_when_unused() -> void:
	_last_used = Time.get_ticks_msec()
	var used_at := _last_used
	await get_tree().create_timer(KEEP_SECONDS).timeout
	if is_instance_valid(self) and !_busy and _last_used == used_at:
		if _kept == self:
			_kept = null
		queue_free()

## The fill's own settings, on every pass.
func _configure(canvas : Texture2D, start : Vector2i, tolerance : float, allowed : Texture2D) -> void:
	var values := {"canvas": canvas, "allowed": allowed, "use_allowed": allowed != null, "start": start,
		"exact": tolerance <= 0.0, "max_distance": int(tolerance * 3.0 * 255.0 * 255.0)}
	var items : Array = _passes.duplicate()
	for runs in _runs:
		items.append_array(runs.get_children().filter(func(child): return child is ColorRect))
	for item in items:
		_set_all(item, values)

func _build(size : Vector2i) -> void:
	_size = size
	name = "GpuFill"
	var common := {"size": size}
	# Nested: a viewport inside another is drawn first in a frame (runs, then the fill, then the check)
	_reduce = _make_viewport(Vector2i((Vector2(size) / REDUCE_BLOCK).ceil()))
	_reduce.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(_reduce)
	_viewport = _make_viewport(size)
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER # Goes on from the last frame
	_reduce.add_child(_viewport)
	var reduce_rect := _rect(_reduce.size)
	_set_all(reduce_rect, {"mode": REDUCE, "source": _viewport.get_texture(), "source_size": size,
		"block": REDUCE_BLOCK, "size": _reduce.size})
	_reduce.add_child(reduce_rect)
	# The runs: used by connected fills only
	for axis in 2:
		var runs := _make_viewport(size)
		_viewport.add_child(runs)
		var jumps := 0
		while (1 << jumps) < size[axis]:
			jumps += 1
		for i in jumps + 1:
			_add_pass(runs, common.merged({"mode": RUN_INIT if i == 0 else RUN_JUMP, "axis": axis}))
		_runs.append(runs)
	common["runs_x"] = _runs[0].get_texture()
	common["runs_y"] = _runs[1].get_texture()
	for i in PASSES_PER_FRAME:
		_passes.append(_add_pass(_viewport, common))

static func _add_pass(viewport : SubViewport, values : Dictionary) -> CanvasItem:
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	viewport.add_child(copy)
	var pass_rect := _rect(viewport.size)
	_set_all(pass_rect, values)
	viewport.add_child(pass_rect)
	return pass_rect

static func _make_viewport(size : Vector2i) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size.max(Vector2i.ONE)
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	return viewport

static func _rect(size : Vector2i) -> ColorRect:
	var rect := ColorRect.new()
	rect.size = Vector2(size)
	rect.material = ShaderMaterial.new()
	rect.material.shader = SHADER
	return rect

static func _set_all(item : CanvasItem, values : Dictionary) -> void:
	for key in values:
		(item.material as ShaderMaterial).set_shader_parameter(key, values[key])

func _run(contiguous : bool) -> Dictionary:
	var first : Array = [{"mode": MATCH}]
	if !contiguous:
		await _draw_frame(first, false)
	else:
		for runs in _runs:
			runs.render_target_update_mode = SubViewport.UPDATE_ONCE # Once: the runs don't change
		first.append({"mode": SEED})
		var frames := 0
		var rounds := 2
		while true:
			var passes : Array = first.duplicate()
			first = []
			for i in rounds:
				passes.append_array(ROUND)
			rounds = mini(rounds * 2, MAX_ROUNDS_PER_FRAME)
			var added : bool = await _draw_frame(passes, true)
			frames += 1
			if !added:
				break
			if frames >= MAX_FRAMES:
				return {} # The caller falls back to the CPU
	var image := _viewport.get_texture().get_image()
	var rect := image.get_used_rect() # Alpha: filled
	if !rect.has_area():
		return {"mask": Image.new(), "rect": Rect2i()}
	var region := image.get_region(rect)
	region.convert(Image.FORMAT_R8)
	var mask := Image.create_from_data(rect.size.x, rect.size.y, false, Image.FORMAT_L8, region.get_data())
	return {"mask": mask, "rect": rect}

## Draws these passes in one frame; with [param check], whether the last round added anything.
func _draw_frame(passes : Array, check : bool) -> bool:
	for i in _passes.size():
		var item := _passes[i]
		var copy := _viewport.get_child(item.get_index() - 1) as CanvasItem
		item.visible = i < passes.size()
		copy.visible = item.visible
		if item.visible:
			_set_all(item, {"mode": passes[i].mode, "axis": passes[i].get("axis", 0),
				"new_round": passes[i].get("new_round", false)})
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if check:
		_reduce.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if !check:
		return false
	return _reduce.get_texture().get_image().get_used_rect().has_area()
