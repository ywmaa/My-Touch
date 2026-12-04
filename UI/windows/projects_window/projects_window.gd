extends PopupPanel

## File > Projects: the projects browser in a popup.

func _ready():
	var browser := ProjectsBrowser.new()
	add_child(browser)
	browser.done.connect(hide)
	popup_hide.connect(queue_free)
