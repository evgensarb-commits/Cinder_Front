class_name RTSCamera
extends Camera3D
## Свободная RTS-камера: pan WASD/стрелки, обзор СКМ, зум колесом, высота Q/E.
## Не проваливается под рельеф и не уходит за границы карты.

@export var pan_speed := 90.0
@export var zoom_step := 1.12
@export var min_distance := 40.0
@export var max_distance := 1600.0
@export var start_pitch_deg := 18.0
@export var min_pitch_deg := 5.0
@export var max_pitch_deg := 85.0
@export var rotate_sensitivity := 0.25
@export var height_speed := 40.0
@export var min_target_height := 0.0
@export var max_target_height := 120.0

var target := Vector3.ZERO
var distance := 600.0
var yaw_deg := 0.0
var pitch_deg := 18.0
var map_size := 2000.0
var terrain: Node = null


func _ready() -> void:
	pitch_deg = start_pitch_deg
	apply_view()


func configure(target_point: Vector3, terrain_ref: Node, size_m: float) -> void:
	target = target_point
	terrain = terrain_ref
	map_size = size_m
	apply_view()


func apply_view() -> void:
	var pitch_rad := deg_to_rad(pitch_deg)
	var yaw_rad := deg_to_rad(yaw_deg)
	var horizontal := cos(pitch_rad) * distance
	var offset := Vector3(
		sin(yaw_rad) * horizontal,
		sin(pitch_rad) * distance,
		cos(yaw_rad) * horizontal
	)
	var cam_pos := target + offset
	# Не проваливаться под рельеф.
	if terrain != null and terrain.has_method("height_at"):
		var ground: float = terrain.height_at(cam_pos.x, cam_pos.z) + 2.0
		if cam_pos.y < ground:
			cam_pos.y = ground
	global_position = cam_pos
	look_at(target, Vector3.UP)


func _process(delta: float) -> void:
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if move != Vector2.ZERO:
		var yaw_rad := deg_to_rad(yaw_deg)
		var forward := Vector3(-sin(yaw_rad), 0.0, -cos(yaw_rad))
		var right := Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))
		var speed := pan_speed * (distance / 400.0)
		target += (forward * -move.y + right * move.x).normalized() * speed * delta
	if Input.is_key_pressed(KEY_E):
		target.y = minf(target.y + height_speed * delta, max_target_height)
	if Input.is_key_pressed(KEY_Q):
		target.y = maxf(target.y - height_speed * delta, min_target_height)
	target.x = clampf(target.x, 0.0, map_size)
	target.z = clampf(target.z, 0.0, map_size)
	apply_view()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom(1.0 / zoom_step)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom(zoom_step)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
		yaw_deg -= event.relative.x * rotate_sensitivity
		pitch_deg = clampf(
			pitch_deg + event.relative.y * rotate_sensitivity, min_pitch_deg, max_pitch_deg
		)
		apply_view()


func _zoom(factor: float) -> void:
	distance = clampf(distance * factor, min_distance, max_distance)
	apply_view()
