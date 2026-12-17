class_name TimelapseExport
extends RefCounted

## Turns a project's timelapse frames (see Timelapse) into a video file.
## The output frames are planned first (plan()): the recorded frames sampled or held to fill the
## length asked for, the finished picture held at the end and, if asked, shown first. Each one is
## drawn over a background color (frames keep their transparency) and fitted into the size of the
## finished picture (earlier frames of a canvas resized since get bars).
## Formats: MP4 (H.264) through ffmpeg on computers where it's installed (raw frames piped in) or
## MediaCodec on Android (the My Touch Android plugin, see MTShare),
## and an MJPEG AVI written here, which works everywhere (VLC, mpv and most desktop players open
## it; social sites want the MP4), and in browsers through WebCodecs (WebVideo).
## The work runs on a thread (where there are threads) and writes a temporary file, copied to the
## destination at the end (so Android's picked files and downloads on the Web work the same).
## Usage: var export := TimelapseExport.new(project, options); var result := await export.run()
## -> {ok, error?, path, format, encoder, frames, seconds, width, height}. progress / cancel().

const FORMAT_AUTO := "auto"
const FORMAT_MP4 := "mp4"
const FORMAT_AVI := "avi"
const FORMATS := [FORMAT_AUTO, FORMAT_MP4, FORMAT_AVI]
## JPEG quality of the AVI's frames.
const JPEG_QUALITY := 0.9
## The longest an export may get (frames): 30 minutes at 60 fps.
const MAX_OUTPUT_FRAMES := 108000

## The options and their defaults: format (FORMATS), fps, duration (seconds the drawing part lasts;
## 0: every recorded frame once), hold_end (seconds on the finished picture), finished_first
## (seconds of the finished picture before it starts; 0: none), size (the long side in pixels;
## 0: as recorded), background (behind transparent parts), path (where to write; "" only makes
## the temporary file, for tests).
static func default_options() -> Dictionary:
	return {"format": FORMAT_AUTO, "fps": 30, "duration": 0.0, "hold_end": 2.0, "finished_first": 0.0,
		"size": 0, "background": Color.WHITE, "path": ""}

## 0 to 1 while it runs (read from the main thread).
var progress : float:
	get:
		_mutex.lock()
		var value := _progress
		_mutex.unlock()
		return value

var _options : Dictionary
var _folder : String # The frames' folder
var _frame_count : int
var _plan : Array = [] # [[recorded frame index, how many output frames]]
var _total_frames := 0
var _size := Vector2i.ONE
var _format := ""
var _encoder := ""
var _temp_path := ""
var _error := ""
var _cancelled := false
var _progress := 0.0
var _mutex := Mutex.new()
var _thread : Thread
var _done := false
var _last_frame : Image # The finished picture, fitted
var _last_bytes : PackedByteArray # ... encoded (the hold and the start reuse it)
# AVI
var _file : FileAccess
var _avi_index : Array = [] # [offset in movi, size]
var _avi_positions := {}
# ffmpeg
var _pipe : FileAccess
var _pid := -1

func _init(project : Project, options := {}) -> void:
	_options = default_options()
	_options.merge(options, true)
	_folder = Timelapse.folder_of(project)
	_frame_count = Timelapse.frame_count(project)

## Stops the export as soon as it can (run() then returns ok: false).
func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()

func _is_cancelled() -> bool:
	_mutex.lock()
	var value := _cancelled
	_mutex.unlock()
	return value

## Which format "auto" gives here: MP4 where ffmpeg can make one, else AVI.
static func best_format() -> String:
	return FORMAT_MP4 if mp4_encoder() != "" else FORMAT_AVI

## What makes MP4s here: "mediacodec" (Android, through the My Touch Android plugin), ffmpeg's
## (in browsers) "webcodecs" (see WebVideo),
## encoder on computers (see ffmpeg_encoder), or "" (none: AVI only).
static func mp4_encoder() -> String:
	var plugin := MTShare.android()
	if plugin and plugin.canEncodeVideo():
		return "mediacodec"
	if WebVideo.supported():
		return "webcodecs"
	return ffmpeg_encoder()

static var _ffmpeg_encoder = null
## The H.264 (or at least MPEG-4) encoder the installed ffmpeg has, "" without ffmpeg (or not on a
## computer). Asked once.
static func ffmpeg_encoder() -> String:
	if _ffmpeg_encoder == null:
		_ffmpeg_encoder = ""
		if OS.has_feature("pc"):
			var output : Array = []
			if OS.execute("ffmpeg", ["-hide_banner", "-encoders"], output, true) == 0 and !output.is_empty():
				var text := str(output[0])
				for encoder in ["libx264", "libopenh264", "h264_mf", "mpeg4"]:
					if text.contains(" " + encoder + " "):
						_ffmpeg_encoder = encoder
						break
	return _ffmpeg_encoder

## The output frames: [[recorded frame index, count]], consecutive repeats folded.
static func plan(frame_count : int, fps : int, duration : float, hold_end : float, finished_first : float) -> Array:
	var result : Array = []
	if frame_count <= 0:
		return result
	var add := func(index : int, count : int):
		if count <= 0:
			return
		if !result.is_empty() and result.back()[0] == index:
			result.back()[1] += count
		else:
			result.append([index, count])
	add.call(frame_count, roundi(finished_first * fps))
	var main_frames := frame_count if duration <= 0.0 else maxi(1, roundi(duration * fps))
	for k in main_frames: # Sampled evenly: frames skipped when it's shorter, held when longer
		add.call(1 + int(float(k) * frame_count / main_frames), 1)
	add.call(frame_count, roundi(hold_end * fps))
	return result

## Exports. Returns {ok, error?, path, format, encoder, frames, seconds, width, height}.
func run() -> Dictionary:
	var fps := clampi(int(_options.fps), 1, 120)
	_options.fps = fps
	if _frame_count <= 0:
		return {"ok": false, "error": "This project has no timelapse frames yet: they're recorded as it's worked on"}
	_plan = plan(_frame_count, fps, float(_options.duration), maxf(0.0, float(_options.hold_end)), maxf(0.0, float(_options.finished_first)))
	_total_frames = 0
	for item in _plan:
		_total_frames += item[1]
	if _total_frames > MAX_OUTPUT_FRAMES:
		return {"ok": false, "error": "Too long: %d frames (at most %d)" % [_total_frames, MAX_OUTPUT_FRAMES]}
	_format = str(_options.format).to_lower()
	if _format == FORMAT_AUTO:
		_format = best_format()
	if _format == FORMAT_MP4:
		_encoder = mp4_encoder()
		if _encoder == "":
			return {"ok": false, "error": "MP4 needs ffmpeg on computers, or the app's Android plugin (export as AVI instead)"}
	elif _format == FORMAT_AVI:
		_encoder = "mjpeg"
	else:
		return {"ok": false, "error": "Unknown format \"%s\" (%s)" % [_format, ", ".join(FORMATS)]}
	# The size: the finished picture's proportions, its long side as asked
	var last := _load_frame(_frame_count)
	if last == null:
		return {"ok": false, "error": "Could not read the timelapse's last frame"}
	var long_side := int(_options.size) if int(_options.size) > 0 else maxi(last.get_width(), last.get_height())
	var factor := float(long_side) / maxf(last.get_width(), last.get_height())
	_size = Vector2i((Vector2(last.get_size()) * factor).round()).max(Vector2i(2, 2))
	if _format == FORMAT_MP4: # H.264 with 4:2:0 colors needs even sides
		@warning_ignore("integer_division")
		_size = (_size / 2) * 2
	_temp_path = OS.get_user_data_dir().path_join("timelapse_export." + _format)
	DirAccess.remove_absolute(_temp_path)
	if _encoder == "webcodecs":
		await _run_web()
	else:
		var error := _begin()
		if error != "":
			return {"ok": false, "error": error}
	if _encoder == "webcodecs":
		pass # Done above
	elif Thread.is_main_thread() and BackgroundSaver.available():
		_thread = Thread.new()
		_thread.start(_work)
		while !_thread_done():
			await Engine.get_main_loop().process_frame
		_thread.wait_to_finish()
	else: # No threads (Web): a frame of the video per frame of the app
		for item in _plan:
			_write_item(item)
			if _error != "" or _is_cancelled():
				break
			await Engine.get_main_loop().process_frame
		_finish()
	if _error == "" and _is_cancelled():
		_error = "Cancelled"
	if _error != "":
		DirAccess.remove_absolute(_temp_path)
		return {"ok": false, "error": _error}
	var path := str(_options.path)
	if path == "":
		path = _temp_path
	elif MTStorage.is_web() and !path.begins_with("user://"): # A file name: downloaded
		MTStorage.web_download(FileAccess.get_file_as_bytes(_temp_path), path.get_file())
		DirAccess.remove_absolute(_temp_path)
	else:
		if !MTStorage.copy_file(_temp_path, path):
			DirAccess.remove_absolute(_temp_path)
			return {"ok": false, "error": "Could not write %s" % MTStorage.display_path(path)}
		DirAccess.remove_absolute(_temp_path)
		MTStorage.sync_web_storage()
	return {"ok": true, "path": path, "format": _format, "encoder": _encoder, "frames": _total_frames,
		"seconds": float(_total_frames) / fps, "width": _size.x, "height": _size.y}

func _thread_done() -> bool:
	_mutex.lock()
	var value := _done
	_mutex.unlock()
	return value

func _work() -> void:
	for item in _plan:
		_write_item(item)
		if _error != "" or _is_cancelled():
			break
	_finish()
	_mutex.lock()
	_done = true
	_mutex.unlock()

var _written := 0
func _write_item(item : Array) -> void:
	var index : int = item[0]
	var bytes : PackedByteArray
	if index == _frame_count and !_last_bytes.is_empty():
		bytes = _last_bytes
	else:
		var image := _load_frame(index)
		if image == null:
			_error = "Could not read timelapse frame %d" % index
			return
		bytes = _encode(_fit(image))
		if index == _frame_count:
			_last_bytes = bytes
	if _encoder == "mediacodec": # Held frames: converted once, queued again in Java
		var error : String = MTShare.android().videoAddFrame(bytes, item[1])
		if error != "":
			_error = error
			return
		_written += item[1]
		_mutex.lock()
		_progress = float(_written) / _total_frames
		_mutex.unlock()
		return
	for i in item[1]:
		_write_frame(bytes)
		if _error != "":
			return
		_written += 1
		if _written % 30 == 0:
			_mutex.lock()
			_progress = float(_written) / _total_frames
			_mutex.unlock()
			if _is_cancelled():
				return

func _load_frame(index : int) -> Image:
	var path := _folder.path_join(str(index) + Timelapse.EXTENSION)
	BackgroundSaver.wait_for(path)
	var bytes := FileAccess.get_file_as_bytes(path)
	var image := Image.new()
	if bytes.is_empty() or image.load_webp_from_buffer(bytes) != OK:
		return null
	return image

## The frame over the background, scaled into the output size (centered, bars around a frame of
## other proportions), as RGB.
func _fit(image : Image) -> Image:
	image.convert(Image.FORMAT_RGBA8)
	var scale := minf(float(_size.x) / image.get_width(), float(_size.y) / image.get_height())
	var fitted := Vector2i((Vector2(image.get_size()) * scale).round()).clamp(Vector2i.ONE, _size)
	if fitted != image.get_size():
		image.resize(fitted.x, fitted.y, Image.INTERPOLATE_CUBIC)
	var result := Image.create_empty(_size.x, _size.y, false, Image.FORMAT_RGBA8)
	result.fill(Color(_options.background, 1.0))
	@warning_ignore("integer_division")
	result.blend_rect(image, Rect2i(Vector2i.ZERO, fitted), (_size - fitted) / 2)
	result.convert(Image.FORMAT_RGB8)
	return result

func _encode(image : Image) -> PackedByteArray:
	if _format == FORMAT_AVI:
		return image.save_jpg_to_buffer(JPEG_QUALITY)
	return image.get_data() # Raw RGB for ffmpeg

func _begin() -> String:
	if _encoder == "mediacodec":
		# About 0.15 bits a pixel, at least 2 Mbit/s: clean strokes, small files
		return MTShare.android().videoBegin(_temp_path, _size.x, _size.y, int(_options.fps), maxi(2000000, int(_size.x * _size.y * int(_options.fps) * 0.15)))
	if _format == FORMAT_MP4:
		return _ffmpeg_begin()
	return _avi_begin()

func _write_frame(bytes : PackedByteArray) -> void:
	if _format == FORMAT_MP4:
		_pipe.store_buffer(bytes)
		if _pipe.get_error() != OK:
			_error = "ffmpeg stopped taking frames"
	else:
		_avi_write(bytes)

func _finish() -> void:
	if _encoder == "mediacodec":
		if _error != "" or _is_cancelled():
			MTShare.android().videoRelease()
		else:
			_error = MTShare.android().videoFinish()
	elif _format == FORMAT_MP4:
		_ffmpeg_finish()
	else:
		_avi_finish()
	_mutex.lock()
	_progress = 1.0
	_mutex.unlock()

# -----------------------------------------------------------------------
#   MP4 in the browser (WebVideo): the frames' WebP files go to the browser as they are
# -----------------------------------------------------------------------

func _run_web() -> void:
	var web := WebVideo.api()
	var bitrate := maxi(2000000, int(_size.x * _size.y * int(_options.fps) * 0.15))
	web.begin(_size.x, _size.y, int(_options.fps), bitrate, "#" + Color(_options.background).to_html(false))
	var state := func() -> String: return str(JavaScriptBridge.eval("mtWebVideo.state", true))
	for item in _plan:
		var bytes := FileAccess.get_file_as_bytes(_folder.path_join(str(item[0]) + Timelapse.EXTENSION))
		if bytes.is_empty():
			_error = "Could not read timelapse frame %d" % item[0]
			break
		web.addFrame(Marshalls.raw_to_base64(bytes), item[1])
		# A few frames ahead at most (each waits in the browser's memory)
		while int(JavaScriptBridge.eval("mtWebVideo.pending", true)) > 2 and state.call() == "running" and !_is_cancelled():
			_progress = float(int(JavaScriptBridge.eval("mtWebVideo.done", true))) / _total_frames
			await Engine.get_main_loop().process_frame
		if _is_cancelled() or state.call() != "running":
			break
	if _error == "" and !_is_cancelled() and state.call() == "running":
		web.finish()
		while state.call() == "running" and !_is_cancelled():
			_progress = float(int(JavaScriptBridge.eval("mtWebVideo.done", true))) / _total_frames
			await Engine.get_main_loop().process_frame
	if _is_cancelled() or _error != "":
		web.cancel()
		return
	if state.call() != "done":
		_error = "The browser could not make the video: " + str(JavaScriptBridge.eval("mtWebVideo.error", true))
		return
	var file := FileAccess.open(_temp_path, FileAccess.WRITE)
	if file == null:
		_error = "Could not write %s" % _temp_path
		return
	file.store_buffer(Marshalls.base64_to_raw(str(JavaScriptBridge.eval("mtWebVideo.resultBase64", true))))
	file.close()
	JavaScriptBridge.eval("mtWebVideo.resultBase64 = ''", true)
	_progress = 1.0

# -----------------------------------------------------------------------
#   MP4: raw frames into ffmpeg
# -----------------------------------------------------------------------

func _ffmpeg_begin() -> String:
	var args := ["-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
		"-s", "%dx%d" % [_size.x, _size.y], "-r", str(_options.fps), "-i", "-", "-c:v", _encoder]
	match _encoder:
		"libx264": args.append_array(["-preset", "medium", "-crf", "20"])
		"mpeg4": args.append_array(["-q:v", "3"])
		_: args.append_array(["-b:v", "8M"])
	args.append_array(["-pix_fmt", "yuv420p", "-movflags", "+faststart", _temp_path])
	var process := OS.execute_with_pipe("ffmpeg", args, true) # Blocking: writes wait for ffmpeg
	if process.is_empty():
		return "Could not start ffmpeg"
	_pipe = process.stdio
	_pid = process.pid
	return ""

func _ffmpeg_finish() -> void:
	if _pipe == null:
		return
	_pipe.close()
	while OS.is_process_running(_pid):
		OS.delay_msec(20)
	if _error == "" and !_is_cancelled() and (OS.get_process_exit_code(_pid) != 0 or !FileAccess.file_exists(_temp_path)):
		_error = "ffmpeg could not make the video (exit code %d)" % OS.get_process_exit_code(_pid)

# -----------------------------------------------------------------------
#   AVI (RIFF, MJPEG frames, idx1 index)
# -----------------------------------------------------------------------

func _fourcc(text : String) -> void:
	_file.store_buffer(text.to_ascii_buffer())

## A size field to fill in later, under [param key].
func _size_field(key : String) -> void:
	_avi_positions[key] = _file.get_position()
	_file.store_32(0)

## Fills a size field with the bytes written after it.
func _close_size(key : String) -> void:
	var end := _file.get_position()
	_file.seek(_avi_positions[key])
	_file.store_32(end - _avi_positions[key] - 4)
	_file.seek(end)

func _patch_32(key : String, value : int) -> void:
	var end := _file.get_position()
	_file.seek(_avi_positions[key])
	_file.store_32(value)
	_file.seek(end)

func _avi_begin() -> String:
	_file = FileAccess.open(_temp_path, FileAccess.WRITE)
	if _file == null:
		return "Could not write %s" % _temp_path
	var fps : int = _options.fps
	_fourcc("RIFF")
	_size_field("riff")
	_fourcc("AVI ")
	_fourcc("LIST")
	_size_field("hdrl")
	_fourcc("hdrl")
	_fourcc("avih")
	_file.store_32(56)
	_file.store_32(roundi(1000000.0 / fps)) # Microseconds per frame
	_file.store_32(0) # Max bytes per second
	_file.store_32(0) # Padding granularity
	_file.store_32(0x10) # AVIF_HASINDEX
	_avi_positions["total_frames"] = _file.get_position()
	_file.store_32(0)
	_file.store_32(0) # Initial frames
	_file.store_32(1) # Streams
	_file.store_32(0) # Suggested buffer size
	_file.store_32(_size.x)
	_file.store_32(_size.y)
	for i in 4:
		_file.store_32(0)
	_fourcc("LIST")
	_size_field("strl")
	_fourcc("strl")
	_fourcc("strh")
	_file.store_32(56)
	_fourcc("vids")
	_fourcc("MJPG")
	_file.store_32(0) # Flags
	_file.store_16(0) # Priority
	_file.store_16(0) # Language
	_file.store_32(0) # Initial frames
	_file.store_32(1) # Scale
	_file.store_32(fps) # Rate: fps = rate / scale
	_file.store_32(0) # Start
	_avi_positions["length"] = _file.get_position()
	_file.store_32(0)
	_file.store_32(0) # Suggested buffer size
	_file.store_32(0xFFFFFFFF) # Quality: default
	_file.store_32(0) # Sample size: varies
	_file.store_16(0)
	_file.store_16(0)
	_file.store_16(_size.x)
	_file.store_16(_size.y)
	_fourcc("strf")
	_file.store_32(40) # BITMAPINFOHEADER
	_file.store_32(40)
	_file.store_32(_size.x)
	_file.store_32(_size.y)
	_file.store_16(1) # Planes
	_file.store_16(24) # Bits per pixel
	_fourcc("MJPG")
	_file.store_32(_size.x * _size.y * 3)
	for i in 4:
		_file.store_32(0)
	_close_size("strl")
	_close_size("hdrl")
	_fourcc("LIST")
	_size_field("movi")
	_avi_positions["movi_start"] = _file.get_position()
	_fourcc("movi")
	return ""

func _avi_write(bytes : PackedByteArray) -> void:
	_avi_index.append([_file.get_position() - _avi_positions.movi_start, bytes.size()])
	_fourcc("00dc")
	_file.store_32(bytes.size())
	_file.store_buffer(bytes)
	if bytes.size() % 2 == 1:
		_file.store_8(0) # Chunks start on even bytes
	if _file.get_position() > 0xFFFFFFFF - 0x1000000:
		_error = "The AVI would be over 4 GB: export a shorter or smaller video"

func _avi_finish() -> void:
	if _file == null:
		return
	_close_size("movi")
	_fourcc("idx1")
	_file.store_32(_avi_index.size() * 16)
	for entry in _avi_index:
		_fourcc("00dc")
		_file.store_32(0x10) # AVIIF_KEYFRAME
		_file.store_32(entry[0])
		_file.store_32(entry[1])
	_close_size("riff")
	_patch_32("total_frames", _avi_index.size())
	_patch_32("length", _avi_index.size())
	_file.close()
	_file = null
