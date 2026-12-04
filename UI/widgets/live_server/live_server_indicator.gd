extends Button
class_name LiveServerIndicator

## In the top bar: a light showing the live server's state (off, online, in use, working, can't
## start). Click it for the details and settings.

var _dot : LiveServerStatus.LiveServerDot
var _popup : PopupPanel

func _ready():
	flat = true
	focus_mode = Control.FOCUS_NONE
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	_dot = LiveServerStatus.LiveServerDot.new()
	_dot.custom_minimum_size = Vector2(10, 10)
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dot)
	pressed.connect(_toggle_popup)
	resized.connect(_place_dot)
	var server : MCPServer = Commands.mcp_server
	server.status_changed.connect(_refresh)
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_refresh)
	add_child(timer)
	_refresh()

func _place_dot():
	_dot.size = Vector2(10, 10)
	_dot.position = Vector2(6, (size.y - 10) * 0.5)

func _refresh():
	var status : Dictionary = Commands.mcp_server.get_status()
	_dot.color = LiveServerStatus.STATE_COLORS[status.state]
	_dot.pulsing = status.state == "working"
	text = "    Live server: " + {"off": "off", "online": "online", "in_use": "in use",
		"working": "working", "error": "error"}[status.state]
	tooltip_text = LiveServerStatus.describe(status) + "\nClick for details and settings."
	_place_dot()

func _toggle_popup():
	if _popup and _popup.visible:
		_popup.hide()
		return
	if _popup == null:
		_popup = PopupPanel.new()
		_popup.add_child(preload("res://UI/widgets/live_server/live_server_status.tscn").instantiate())
		add_child(_popup)
	var popup_size := Vector2i(420, 560)
	var at := Vector2i(global_position + Vector2(size.x - popup_size.x, size.y)) # Subwindows are embedded: canvas coordinates
	_popup.popup(Rect2i(Vector2i(maxi(at.x, 0), at.y), popup_size))
