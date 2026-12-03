extends PopupPanel

signal return_string(status)

var _answered : bool = false

func _ready() -> void:
	$VBoxContainer/HBoxContainer/OK.pressed.connect(_on_OK_pressed)
	$VBoxContainer/HBoxContainer/Cancel.pressed.connect(_on_Cancel_pressed)
	$VBoxContainer/LineEdit.text_submitted.connect(_on_LineEdit_text_entered)
	popup_hide.connect(func(): if !_answered: _on_Cancel_pressed()) # Clicked outside: cancel

func set_value(v) -> void:
	$VBoxContainer/LineEdit.text = v

## Fits the dialog to its content, centers it and focuses the text field.
func popup_fitted(p_size : Vector2i = Vector2i(0, 0)) -> void:
	_on_VBoxContainer_minimum_size_changed()
	popup_centered(p_size)
	$VBoxContainer/LineEdit.grab_focus()

func _on_OK_pressed() -> void:
	_on_LineEdit_text_entered($VBoxContainer/LineEdit.text)

func _on_LineEdit_text_entered(new_text) -> void:
	_answered = true
	emit_signal("return_string", { ok=true, text=new_text })
	queue_free()

func _on_Cancel_pressed():
	_answered = true
	emit_signal("return_string", { ok=false })
	queue_free()

func enter_text(p_title : String, label : String, value : String) -> Dictionary:
	title = p_title
	$VBoxContainer/Label.text = label
	$VBoxContainer/LineEdit.grab_focus()
	$VBoxContainer/LineEdit.grab_click_focus()
	set_value(value)
	$VBoxContainer/LineEdit.grab_focus()
	$VBoxContainer/LineEdit.grab_click_focus()
	popup_fitted()
	var result = await return_string
	queue_free()
	return result

func _on_VBoxContainer_minimum_size_changed():
	size = $VBoxContainer.get_minimum_size()+Vector2(20, 4)
