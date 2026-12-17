class_name BackgroundSaver

## Writes PNG files on worker threads, so automatic saves (drafts, "Save every change") don't
## freeze the app: encoding a canvas-sized PNG takes 130-170 ms on a phone. The pixels are read
## on the main thread (the GPU readback has to be there); only the encoding and writing move.
## Each file is written next to its place (".part") and renamed over it when complete, so a
## half-written file never replaces a good one.
## Saves the user asks for (and saving when the app pauses or closes) stay synchronous: they call
## flush() first, as does anything moving or deleting a project's files.

const PART_SUFFIX := ".part"

static var _mutex := Mutex.new()
static var _tasks : Dictionary = {} # path -> WorkerThreadPool task id

## False where there are no threads (single-threaded Web builds): save synchronously there.
static func available() -> bool:
	return OS.get_name() != "Web" or OS.has_feature("threads")

## Encodes and writes the image to path on a worker thread. on_error(error) runs on the main
## thread if it fails; prepare(image), if given, runs on the worker first (e.g. a resize). The
## image must not change afterwards (pass a copy if it might).
static func save_png(image : Image, path : String, on_error := Callable(), prepare := Callable()) -> void:
	_save(image, path, func(part : String): return image.save_png(part), on_error, prepare, "Save PNG")

## The same as save_png, as a WebP file ([param quality] 0-1, lossy). Where there are no threads it
## writes now.
static func save_webp(image : Image, path : String, quality : float, on_error := Callable(), prepare := Callable()) -> void:
	var write := func(part : String): return image.save_webp(part, true, quality)
	if !available():
		if prepare.is_valid():
			prepare.call(image)
		var error : int = write.call(path)
		if error != OK and on_error.is_valid():
			on_error.call(error)
		return
	_save(image, path, write, on_error, prepare, "Save WebP")

static func _save(image : Image, path : String, write : Callable, on_error : Callable, prepare : Callable, task_name : String) -> void:
	wait_for(path) # Never two writers on one file
	var task := WorkerThreadPool.add_task(func():
		if prepare.is_valid():
			prepare.call(image)
		var part := path + PART_SUFFIX
		var error : int = write.call(part)
		if error == OK:
			error = DirAccess.rename_absolute(part, path)
		if error != OK:
			DirAccess.remove_absolute(part)
			if on_error.is_valid():
				on_error.call_deferred(error)
	, false, task_name)
	_mutex.lock()
	_tasks[path] = task
	_mutex.unlock()
	_forget_finished()

## Whether a write to path is still going (the file may not exist yet).
static func is_pending(path : String) -> bool:
	_mutex.lock()
	var task : int = _tasks.get(path, -1)
	_mutex.unlock()
	return task != -1 and !WorkerThreadPool.is_task_completed(task)

## Waits until the write to path (if any) is done.
static func wait_for(path : String) -> void:
	_mutex.lock()
	var task : int = _tasks.get(path, -1)
	_tasks.erase(path)
	_mutex.unlock()
	if task != -1:
		WorkerThreadPool.wait_for_task_completion(task)

## Waits until every write is done.
static func flush() -> void:
	_mutex.lock()
	var tasks := _tasks.values()
	_tasks.clear()
	_mutex.unlock()
	for task in tasks:
		WorkerThreadPool.wait_for_task_completion(task)

## Completed tasks still have to be waited for once (to free them): instant for finished ones.
static func _forget_finished() -> void:
	_mutex.lock()
	var finished : Array = []
	for path in _tasks:
		if WorkerThreadPool.is_task_completed(_tasks[path]):
			finished.append(path)
	var tasks : Array = []
	for path in finished:
		tasks.append(_tasks[path])
		_tasks.erase(path)
	_mutex.unlock()
	for task in tasks:
		WorkerThreadPool.wait_for_task_completion(task)
