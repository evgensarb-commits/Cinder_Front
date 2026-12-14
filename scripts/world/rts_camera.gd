class_name RTSCamera
extends Camera3D
## Минимальная свободная RTS-камера: pan (WASD/стрелки) + zoom колесом.
## Не завязана на боевую сетку.

@export var pan_speed := 60.0
@export var zoom_step := 1.12
@export var min_distance := 40.0
@export var max_distance := 1500.0
@export var pitch_deg := -55.0

var target := Vector3.ZERO
var distance := 420.0
var _forward := Vector3(0.0, -0.819, -0.574)


func _ready() -> void:
	rotation_degrees = Vector3(pitch_deg, 0.0, 0.0)
	_forward = -global_transform.basis.z
	apply_view()


func apply_view() -> void:
	position = target - _forward * distance


func _process(delta: float) -> void:
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.z -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.z += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if move != Vector3.ZERO:
		target += move.normalized() * pan_speed * delta * (distance / 300.0)
	apply_view()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.0 / zoom_step)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(zoom_step)


func _zoom(factor: float) -> void:
	distance = clampf(distance * factor, min_distance, max_distance)
	apply_view()
