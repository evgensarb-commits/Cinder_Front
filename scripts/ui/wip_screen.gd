extends Control
## Экран-заглушка WIP для разделов, которые ещё не реализованы.

@onready var title_label: Label = %TitleLabel
@onready var back_button: Button = %BackButton

var _pending_title := ""


func _ready() -> void:
	UISkin.decorate(self)
	if _pending_title != "":
		title_label.text = _pending_title
	back_button.pressed.connect(_on_back_pressed)
	back_button.grab_focus()


func set_title(title: String) -> void:
	_pending_title = title
	if is_node_ready() and title_label != null:
		title_label.text = title


func _on_back_pressed() -> void:
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
