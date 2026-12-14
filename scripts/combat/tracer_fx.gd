class_name TracerFx
extends Node3D

## Косметика выстрелов (MECHANICS §3c: «визуал — трассеры/вспышки — косметика,
## не симуляция»). НИКАКОГО влияния на расчёт: только отрисовка уже посчитанной атаки.
##
## Реализация: ОДИН MultiMesh на все трассеры (CONCEPT §7 — толпы инстансами,
## не по ноде на выстрел).
##
## ВАЖНО (исправление бага «трассеры улетают в сторону»):
## 1) instance_count ФИКСИРОВАН (MAX_TRACERS) и задаётся ОДИН раз. Динамическое
##    изменение instance_count сбрасывало буфер трансформов, и трассеры
##    отрисовывались в начале координат (проверено отладкой).
## 2) Инстанс в мировых координатах (top_level), чтобы смещение узла-родителя
##    не сдвигало трассеры.
## 3) Разброс задаётся ПОПЕРЁК выстрела, а не по мировым осям.

const MAX_TRACERS := 64
const TRACER_LIFETIME := 0.12

@export var tracer_color: Color = Color(1.0, 0.86, 0.45, 0.9)
@export var tracer_width: float = 0.06
@export var tracer_lift: float = 0.0
## ВАЖНО: подъём задаёт ВЫЗЫВАЮЩИЙ код (центр модельки бойца).
## Собственный lift складывался с ним и уводил трассер над головой.

var _multimesh_instance: MultiMeshInstance3D
var _multimesh: MultiMesh
# Каждый трассер: {"from": Vector3, "to": Vector3, "spread": Vector2, "life": float}
var _tracers: Array[Dictionary] = []


func _ready() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(tracer_width, tracer_width, 1.0)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tracer_color
	material.disable_receive_shadows = true
	material.no_depth_test = true
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = mesh
	# ФИКСИРОВАННЫЙ размер пула — задаётся один раз и больше не меняется.
	_multimesh.instance_count = MAX_TRACERS

	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "Tracers"
	_multimesh_instance.multimesh = _multimesh
	_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Мировые координаты: не наследуем трансформ родителя.
	_multimesh_instance.top_level = true
	add_child(_multimesh_instance)

	# Пул скрывается через visible_instance_count = 0, а не нулевым масштабом
	# (нулевой масштаб давал «призрачный» инстанс в начале координат).
	_multimesh.visible_instance_count = 0


func _process(delta: float) -> void:
	if _tracers.is_empty():
		return
	for index in range(_tracers.size() - 1, -1, -1):
		var tracer: Dictionary = _tracers[index]
		tracer["life"] = float(tracer.get("life", 0.0)) - delta
		if float(tracer["life"]) <= 0.0:
			_tracers.remove_at(index)
	_push_transforms()


## Отрисовать ОДИН трассер (INF-1.5). Визуал отвязан от механики:
## каждый боец анимирует очереди в своём ритме, не 1:1 к подпакетам.
##
## spread — разброс ПОПЕРЁК выстрела: x = вбок, y = вверх.
func show_shot(from_point: Vector3, to_point: Vector3, spread: Vector2 = Vector2.ZERO) -> void:
	if _tracers.size() >= MAX_TRACERS:
		_tracers.remove_at(0)
	_tracers.append({
		"from": from_point + Vector3(0.0, tracer_lift, 0.0),
		"to": to_point + Vector3(0.0, tracer_lift, 0.0),
		"spread": spread,
		"life": TRACER_LIFETIME
	})
	_push_transforms()


## Отрисовать очередь (косметика). Вызывается ПОСЛЕ пакетного расчёта.
func show_burst(from_point: Vector3, to_point: Vector3, traces: int) -> void:
	var count := clampi(traces, 1, 6)
	for index in range(count):
		var spread := Vector2(
			float(index - count / 2) * 0.15,
			float((index % 3) - 1) * 0.08
		)
		show_shot(from_point, to_point, spread)


func active_count() -> int:
	return _tracers.size()


## Убрать все трассеры (тесты/смена сцены).
func clear_all() -> void:
	_tracers.clear()
	_push_transforms()


func _push_transforms() -> void:
	var count := _tracers.size()
	# Рендерим РОВНО столько инстансов, сколько активных трассеров.
	_multimesh.visible_instance_count = count
	for index in range(count):
		var tracer: Dictionary = _tracers[index]
		var from: Vector3 = tracer.get("from", Vector3.ZERO)
		var to: Vector3 = tracer.get("to", Vector3.ZERO)
		var spread: Vector2 = tracer.get("spread", Vector2.ZERO)
		var delta := to - from
		var length := delta.length()
		if length <= 0.001:
			continue
		var direction := delta / length
		# Базис строим ЯВНЫМИ осями, без Basis.scaled() и from_scale().
		#
		# Причина бага «трассеры уезжают в сторону»: в Godot 4 свойства
		# Basis.x/.y/.z — это СТРОКИ матрицы, а не столбцы. Поэтому и
		# .scaled(Vector3(1,1,len)), и (basis * Basis.from_scale(...)) на
		# диагональном выстреле давали неверный масштаб осей: куб растягивался
		# вбок (длина оси X доходила до 80 вместо 1).
		var right := direction.cross(Vector3.UP)
		if right.length() < 0.001:
			# Выстрел строго вертикально — берём произвольную перпендикулярную.
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(direction).normalized()
		# Разброс ПОПЕРЁК выстрела: вдоль right и up.
		var lateral := right * spread.x + up * spread.y
		var midpoint := from + delta * 0.5 + lateral
		# Меш-куб длиной 1 по локальной Z — растягиваем только её.
		var axis_basis := Basis(right, up, direction * length)
		_multimesh.set_instance_transform(index, Transform3D(axis_basis, midpoint))


## Начало и конец трассера в мировых координатах (для самопроверки).
func get_tracer_segment(index: int) -> Dictionary:
	if index < 0 or index >= _tracers.size():
		return {}
	var tracer: Dictionary = _tracers[index]
	return {"from": tracer.get("from", Vector3.ZERO), "to": tracer.get("to", Vector3.ZERO)}
