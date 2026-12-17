class_name MTShare

## Sharing files (exported videos) the way each platform does it:
## - Android: the system share sheet and the gallery, through the My Touch Android plugin
##   (addons/mytouch_android, Engine singleton "MyTouchAndroid"; Android export with Use Gradle Build).
## - Web: the browser's share sheet (navigator.share with a file) where it has one.
## - Computers: no share sheet, so the file is shown in the file manager and the sites' upload
##   pages open in the browser (UPLOAD_PAGES).

const ANDROID_SINGLETON := "MyTouchAndroid"

## Sites' upload pages (opened in the browser on computers, where there's no share sheet).
const UPLOAD_PAGES := [
	{"name": "YouTube", "url": "https://www.youtube.com/upload"},
	{"name": "TikTok", "url": "https://www.tiktok.com/upload"},
	{"name": "Instagram", "url": "https://www.instagram.com/"},
	{"name": "X", "url": "https://x.com/compose/post"},
	{"name": "Facebook", "url": "https://www.facebook.com/"},
	{"name": "Reddit", "url": "https://www.reddit.com/submit"},
	{"name": "Bluesky", "url": "https://bsky.app/"},
]

## The Android plugin, or null (not Android, or exported without it).
static func android() -> Object:
	if OS.get_name() == "Android" and Engine.has_singleton(ANDROID_SINGLETON):
		return Engine.get_singleton(ANDROID_SINGLETON)
	return null

static func is_computer() -> bool:
	return OS.has_feature("pc")

## Whether this platform has a share sheet for files.
static func can_share_files() -> bool:
	if android():
		return true
	if OS.get_name() == "Web":
		return bool(JavaScriptBridge.eval("!!(navigator.canShare && navigator.canShare({files: [new File([''], 'a.mp4', {type: 'video/mp4'})]}))", true))
	return false

## Opens the share sheet for the file at [param path] (a user:// or absolute path, or content://).
## Returns "" or the error.
static func share_file(path : String, mime : String, title : String, text := "") -> String:
	var plugin := android()
	if plugin:
		var local := path if path.begins_with("content://") else ProjectSettings.globalize_path(path)
		return plugin.shareFile(local, mime, title, text)
	if OS.get_name() == "Web":
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.is_empty():
			return "Could not read %s" % path
		_web_define_share()
		var window := JavaScriptBridge.get_interface("window")
		window.mtShareFile(Marshalls.raw_to_base64(bytes), path.get_file(), mime, title, text)
		return ""
	return "This platform has no share sheet"

## Copies a video into the phone's gallery (Movies/My Touch). Returns its content:// URI, or "".
static func save_video_to_gallery(path : String, file_name : String, mime := "video/mp4") -> String:
	var plugin := android()
	if plugin == null:
		return ""
	return plugin.saveVideoToGallery(ProjectSettings.globalize_path(path), file_name, mime)

## Shows the file in the computer's file manager.
static func show_in_file_manager(path : String) -> void:
	OS.shell_show_in_file_manager(ProjectSettings.globalize_path(path))

static var _web_share_defined := false
## window.mtShareFile(base64, name, mime, title, text): navigator.share with the file. The bytes go
## as text (the bridge takes strings); a click just before gives the user activation it needs.
static func _web_define_share() -> void:
	if _web_share_defined:
		return
	_web_share_defined = true
	JavaScriptBridge.eval("""
window.mtShareFile = function (base64, name, mime, title, text) {
	const raw = atob(base64);
	const bytes = new Uint8Array(raw.length);
	for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
	const file = new File([bytes], name, {type: mime});
	const data = {files: [file], title: title};
	if (text) data.text = text;
	navigator.share(data).catch(function (error) { console.log('Share: ' + error); });
};
""", true)
