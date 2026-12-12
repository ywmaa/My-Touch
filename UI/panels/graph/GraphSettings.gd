extends VBoxContainer

var project
var has_focus

func _ready():
	%CanvasX.connect("value_changed",value_changed)
	%CanvasY.connect("value_changed",value_changed)
	%AntiAliasing.connect("item_selected",value_changed)
	self.connect("mouse_entered",_on_mouse_entered)
	self.connect("mouse_exited",_on_mouse_exited)
func _process(_delta):
	if !ProjectsManager.current_project:
		return
	if !project or project != ProjectsManager.current_project:
		project = ProjectsManager.current_project
		if project:
			var canvas_size : Vector2 = project.canvas_size
			%CanvasX.set_value_no_signal(canvas_size.x)
			%CanvasY.set_value_no_signal(canvas_size.y)
		return
	# Without signals: copying the size back (e.g. after undo) isn't a change to record
	if project.canvas_size.x != %CanvasX.value:
		%CanvasX.set_value_no_signal(project.canvas_size.x)
	if project.canvas_size.y != %CanvasY.value:
		%CanvasY.set_value_no_signal(project.canvas_size.y)
		
	if get_viewport().msaa_2d != %AntiAliasing.selected:
		%AntiAliasing.selected = get_viewport().msaa_2d


func value_changed(value):
	project.set_canvas_size_with_undo(Vector2(%CanvasX.value, %CanvasY.value), %CanvasAnchor.selected)

	if get_viewport().msaa_2d != %AntiAliasing.selected:
		get_viewport().msaa_2d = %AntiAliasing.selected

func _on_mouse_entered():
	has_focus = true


func _on_mouse_exited():
	has_focus = false
