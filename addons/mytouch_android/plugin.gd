@tool
extends EditorPlugin

## Adds the My Touch Android plugin (bin/mytouch-android.aar, built from android/mytouch_plugin) to
## Android exports. In the app it's Engine.get_singleton("MyTouchAndroid") (see MTAndroid).

var _export_plugin : MyTouchAndroidExport

func _enter_tree() -> void:
	_export_plugin = MyTouchAndroidExport.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class MyTouchAndroidExport extends EditorExportPlugin:
	## Relative to res://addons/ (as Godot expects)
	const AAR := "mytouch_android/bin/mytouch-android.aar"

	func _get_name() -> String:
		return "MyTouchAndroid"

	func _supports_platform(platform : EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform : EditorExportPlatform, _debug : bool) -> PackedStringArray:
		return PackedStringArray([AAR])

	func _get_android_dependencies(_platform : EditorExportPlatform, _debug : bool) -> PackedStringArray:
		return PackedStringArray(["androidx.core:core:1.13.1"]) # FileProvider (the share sheet)
