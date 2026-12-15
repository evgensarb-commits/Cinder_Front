class_name FreeCameraRig
extends Camera3D

## Свободная камера RTS (docs/CAMERA.md, «Свободный режим»). Магнитизм — НЕ в этой задаче.
##
## Модель: точка фокуса на земле + сферический offset (yaw/pitch/distance).
## - WASD        — pan по плоскости XZ относительно yaw
## - СКМ + мышь  — вращение (yaw/pitch). ПКМ НЕ трогаем: она под приказ
## - колесо      — zoom (дистанция, с плавным подлётом)
## - Q/E         — высота фокуса (вся рига поднимается/опускается)
## - границы карты — clamp
## - коллизия    — служебный raycast (MECHANICS §2e): не проваливаемся под рельеф
##                 и не проходим сквозь строения
##
## Физические запросы делаются в _physics_process (там space state гарантированно доступен),
## трансформа — в _process, чтобы камера не «дёргалась» при рендере выше 60 FPS.

@export_group("Старт")
@export var start_focus: Vector3 = Vector3(0.0, 0.0, 6.0)
@export var start_distance: float = 900.0
@export var start_yaw_deg: float = 0.0
@export var start_pitch_deg: float = 50.0

@export_group("Pan (WASD)")
## Было 156; по просьбе автора скорость WASD утроена (база 468, шифт ×3 = 1404).
@export var pan_speed: float = 468.0
## Shift + WASD — ускоренная панорама (множитель к pan_speed).
## Автор: «базовую сделай как сейчас при зажатом шифте, с шифтом — утроенную».
## История: база 52 → 156 → 468 (шифт ×3 = 468 → 1404).
@export var pan_shift_multiplier: float = 3.0
@export var pan_reference_distance: float = 900.0
@export var pan_smoothing: float = 16.0
@export var pan_min_scale: float = 0.25
@export var pan_max_scale: float = 14.0

@export_group("Zoom (колесо)")
@export var zoom_min_distance: float = 12.0
@export var zoom_max_distance: float = 9000.0
@export var zoom_step: float = 1.12
@export var zoom_smoothing: float = 12.0

@export_group("Стартовый вид (базовый зум)")
## Масштаб стартовой дистанции из place_focus: базовый вид ближе к земле и
## отряду, без ощущения «камера в космосе». 700 м × 0.20 ≈ 140 м: бойцы
## (~1.75 м) читаются как фигуры, а не 2–3 px; колесо по-прежнему приближает.
@export_range(0.05, 1.0, 0.01) var startup_distance_scale: float = 0.20

@export_group("Rotate (СКМ)")
@export var rotate_sensitivity: float = 0.006
@export var pitch_min_deg: float = 10.0
@export var pitch_max_deg: float = 84.0

@export_group("Height (Q/E)")
@export var height_speed: float = 18.0
@export var height_min: float = 0.0
@export var height_max: float = 3000.0

@export_group("Границы карты")
@export var map_rect: Rect2 = Rect2(-4950.0, -4950.0, 9900.0, 9900.0)

@export_group("Коллизия")
@export var collision_mask: int = 1
@export var collision_margin: float = 0.6
@export var ground_clearance: float = 1.0
@export var probe_from_height: float = 4000.0
## Включена ли коллизия «штанги» со строениями.
## ВАЖНО: при выключении камера НЕ проходит сквозь крупные строения, но
## перестаёт дёргаться от мелких объектов рядом с точкой фокуса.
@export var collision_enabled: bool = true
## Минимальное расстояние от фокуса, ближе которого препятствие ИГНОРИРУЕТСЯ.
## Причина: на RTS-отдалении руина высотой 3 м рядом с точкой фокуса давала
## штангу 0.5 м и камера «телепортировалась» на землю (скачок ~900 м).
@export var collision_min_distance: float = 40.0
## Скорость сглаживания штанги: 0 — мгновенно (как было), 8–15 — плавно.
@export var boom_smoothing: float = 10.0

var _focus: Vector3 = Vector3.ZERO
var _yaw: float = 0.0
var _pitch: float = 0.0
var _distance: float = 0.0
var _target_distance: float = 0.0
var _pan_velocity: Vector3 = Vector3.ZERO
var _rotating: bool = false
## PERF-60-AUDIT: сигнал «вид изменился» — используется прототипом WORLD_THROTTLE
## (battle.gd перерисовывает WorldViewport только при движении камеры).
## Логика камеры не меняется: сигнал лишь уведомляет подписчика.
signal view_changed

# Кэш физики (обновляется в _physics_process).
var _max_boom_length: float = 0.0
var _ground_height_under_camera: float = 0.0
## Сглаженная длина штанги (устраняет телепорты камеры).
var _smoothed_boom: float = 0.0


func _ready() -> void:
	_focus = start_focus
	_yaw = deg_to_rad(start_yaw_deg)
	_pitch = deg_to_rad(start_pitch_deg)
	_distance = start_distance
	_target_distance = start_distance
	_max_boom_length = start_distance
	# Стартовое значение сглаженной штанги = стартовая дистанция, иначе первый
	# кадр даст рывок от 0 к start_distance.
	_smoothed_boom = start_distance
	_clamp_focus()
	apply_transform()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_MIDDLE:
			_rotating = button.pressed
			get_viewport().set_input_as_handled()
			return
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(1.0 / zoom_step)
			get_viewport().set_input_as_handled()
			return
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(zoom_step)
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventMouseMotion and _rotating:
		var motion := event as InputEventMouseMotion
		# Горизонталь — как было изначально (мышь вправо — камера влево по yaw).
		_yaw -= motion.relative.x * rotate_sensitivity
		# Вертикаль инвертирована по просьбе автора: мышь вниз — камера поднимается.
		_pitch = clampf(
			_pitch + motion.relative.y * rotate_sensitivity,
			deg_to_rad(pitch_min_deg),
			deg_to_rad(pitch_max_deg)
		)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# CPU-GPU-SPLIT: dev no-op per-frame логики (CINDER_NO_LOGIC / CINDER_NO_CAM_LOGIC).
	# Камера остаётся на стартовой позиции (place_focus вызван из battle.gd в _ready).
	if DevFlags.no_logic() or DevFlags.no_cam_logic():
		return
	# PERF-4: отслеживаем фактическое изменение вида (порог 2 см / 0.03°),
	# чтобы WORLD_THROTTLE (дефолт ON) не перерисовывал мир в покое и не терял
	# хвост сглаживания при движении. При выключенном throttle (настройка/флаг)
	# трансформ не читается вовсе — путь идентичен c08900d.
	var throttled := _throttle_active()
	var before_transform := global_transform if throttled else Transform3D.IDENTITY
	_update_pan(delta)
	_update_height(delta)
	if not is_equal_approx(_distance, _target_distance):
		_distance = lerpf(_distance, _target_distance, 1.0 - exp(-zoom_smoothing * delta))
	_clamp_focus()
	apply_transform()
	if throttled:
		var moved := before_transform.origin.distance_to(global_transform.origin) > 0.02
		var turned := before_transform.basis.z.dot(global_transform.basis.z) < 0.999999
		if moved or turned:
			# TODO(world-animation): throttle триггерится ТОЛЬКО движением камеры. При появлении world-animation (дым/огонь/юниты/частицы/анимированные текстуры) расширить триггер — перерисовывать WorldViewport и при активности анимации, иначе анимация замрёт в покое камеры. Сейчас world-animation нет (юнитов нет), дефолт-ON безопасен.
			view_changed.emit()


## PERF-4: throttle активен, если Settings.world_throttle (дефолт true) и не
## задан force-off dev-флаг CINDER_NO_THROTTLE / --no-throttle.
func _throttle_active() -> bool:
	if DevFlags.no_throttle():
		return false
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		return bool(settings.world_throttle)
	return true


func _physics_process(_delta: float) -> void:
	# CPU-GPU-SPLIT: dev no-op физики камеры (CINDER_NO_LOGIC / CINDER_NO_CAM_LOGIC).
	if DevFlags.no_logic() or DevFlags.no_cam_logic():
		return
	_update_collision_cache()


func _update_pan(delta: float) -> void:
	var input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		input.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		input.x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		input.x -= 1.0

	var desired := Vector3.ZERO
	if input != Vector2.ZERO:
		input = input.normalized()
		var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		var pan_scale := clampf(
			_distance / maxf(pan_reference_distance, 0.001),
			pan_min_scale,
			pan_max_scale
		)
		var speed := pan_speed
		if Input.is_physical_key_pressed(KEY_SHIFT):
			speed *= pan_shift_multiplier
		desired = (forward * input.y + right * input.x) * speed * pan_scale

	_pan_velocity = _pan_velocity.lerp(desired, 1.0 - exp(-pan_smoothing * delta))
	_focus += _pan_velocity * delta


func _update_height(delta: float) -> void:
	# По просьбе автора: ручное управление высотой (Q/E) УБРАНО — высота фокуса
	# решается зумом. Функция оставлена как площадка, но клавиш не слушает.
	# Единственное, что делаем — не даём фокусу уехать по Y.
	_focus.y = clampf(_focus.y, height_min, height_max)


func _zoom_by(factor: float) -> void:
	_target_distance = clampf(_target_distance * factor, zoom_min_distance, zoom_max_distance)


func _clamp_focus() -> void:
	_focus.x = clampf(_focus.x, map_rect.position.x, map_rect.end.x)
	_focus.z = clampf(_focus.z, map_rect.position.y, map_rect.end.y)
	_focus.y = clampf(_focus.y, height_min, height_max)


func _boom_direction() -> Vector3:
	return Vector3(
		sin(_yaw) * cos(_pitch),
		sin(_pitch),
		cos(_yaw) * cos(_pitch)
	)


func apply_transform() -> void:
	var direction := _boom_direction()
	# Плавное сглаживание штанги: резкое укорачивание от случайного препятствия
	# выглядело как телепорт камеры. Сглаживаем в _process (по delta рендера).
	var target_boom := minf(_distance, maxf(_max_boom_length, 1.0))
	if boom_smoothing > 0.0:
		var smoothing := 1.0 - exp(-boom_smoothing * get_process_delta_time())
		_smoothed_boom = lerpf(_smoothed_boom, target_boom, smoothing)
	else:
		_smoothed_boom = target_boom
	# Не даём сглаживанию «проскочить» сквозь стену: если цель резко короче,
	# ограничиваем сверху мгновенным значением.
	_smoothed_boom = minf(_smoothed_boom, target_boom + 0.5)

	var boom := maxf(_smoothed_boom, 0.5)
	var desired := _focus + direction * boom
	desired.y = maxf(desired.y, _ground_height_under_camera + ground_clearance)

	var look_direction := _focus - desired
	if look_direction.length_squared() < 0.0001:
		return
	global_transform = Transform3D(
		Basis.looking_at(look_direction.normalized(), Vector3.UP),
		desired
	)


## Публичная инициализация позиции риги (CLEAN-1): фокус, дистанция, yaw/pitch.
## Заменяет внешнюю запись приватных полей и вызов _apply_transform().
## После установки сразу применяет трансформ, чтобы камера не «дёрнулась»
## на первом кадре.
## Базовый зум: стартовая дистанция масштабируется startup_distance_scale,
## чтобы камера начинала ближе к земле и отряду, а не в «космосе».
func place_focus(focus: Vector3, distance: float, yaw_deg: float = 0.0, pitch_deg: float = 50.0) -> void:
	var start_distance := clampf(
		distance * startup_distance_scale, zoom_min_distance, zoom_max_distance
	)
	_focus = focus
	_distance = start_distance
	_target_distance = start_distance
	_yaw = deg_to_rad(yaw_deg)
	_pitch = deg_to_rad(pitch_deg)
	_max_boom_length = start_distance
	_smoothed_boom = start_distance
	_clamp_focus()
	apply_transform()


## Служебный raycast камеры (MECHANICS §2e): если геометрия между фокусом и камерой
## ближе желаемой дистанции — укорачиваем «штангу», чтобы не пройти сквозь строение.
##
## ВАЖНО (фикс «телепорта» камеры): препятствия БЛИЖЕ collision_min_distance от
## точки фокуса игнорируются. Раньше руина высотой 3 м рядом с фокусом давала
## штангу 0.5 м, и камера прыгала на землю с высоты 900 м. Такие объекты всё равно
## не закрывают обзор — они под камерой.
func _update_collision_cache() -> void:
	_ground_height_under_camera = 0.0
	if not collision_enabled:
		_max_boom_length = maxf(_target_distance, zoom_min_distance)
		return
	var world := get_world_3d()
	if world == null:
		_max_boom_length = _distance
		return
	var space := world.direct_space_state
	if space == null:
		_max_boom_length = _distance
		return

	var direction := _boom_direction()
	var length := maxf(_target_distance, zoom_min_distance)
	# Луч стартует чуть выше фокуса: фокус лежит ровно на земле, иначе луч
	# сразу цепляет поверхность и «приклеивает» камеру к точке фокуса.
	var ray_from := _focus + Vector3.UP * 0.4
	var ray_to := _focus + direction * length
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, collision_mask)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		_max_boom_length = length
	else:
		var hit_position: Vector3 = hit["position"]
		var allowed := ray_from.distance_to(hit_position) - collision_margin
		if allowed < collision_min_distance:
			# Слишком близко к фокусу — не считаем это укрытием камеры.
			_max_boom_length = length
		else:
			_max_boom_length = clampf(allowed, collision_min_distance, length)

	# Высота рельефа под камерой (дюны/земля): не проваливаться.
	var camera_point := _focus + direction * _max_boom_length
	var probe_from := Vector3(camera_point.x, probe_from_height, camera_point.z)
	var probe_to := Vector3(camera_point.x, -probe_from_height, camera_point.z)
	var probe := PhysicsRayQueryParameters3D.create(probe_from, probe_to, collision_mask)
	probe.collide_with_areas = false
	probe.collide_with_bodies = true
	var ground_hit := space.intersect_ray(probe)
	if not ground_hit.is_empty():
		_ground_height_under_camera = (ground_hit["position"] as Vector3).y


# --- служебные аксессоры (пригодятся магнитизму/боевой части) ---

func get_focus_position() -> Vector3:
	return _focus


func get_distance() -> float:
	return _distance
