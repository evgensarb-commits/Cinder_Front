extends Control
## Боевой HUD: кнопка «В меню» (Escape) + координаты камеры.

@onready var menu_button: Button = $MenuButton
@onready var coords_label: Label = $CoordsLabel

var _camera: Camera3D = null


func _ready() -> void:
	menu_button.pressed.connect(_on_menu_pressed)
	# Найти RTSCamera в дереве сцены
	await get_tree().process_frame
	_camera = get_viewport().get_camera_3d()


func _process(_delta: float) -> void:
	if _camera != null:
		var p := _camera.global_position
		coords_label.text = "%.0f, %.0f, %.0f" % [p.x, p.y, p.z]


func _on_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
