class_name ShotFx
extends Node3D
## R1 — ВИЗУАЛ выстрела: полоса «стрелок → цель», БЕЗ вспышек.
##
## Косметика, как и TracerFx: расчёта боя не касается вообще. Симуляция
## испускает сигнал InfantrySquad.round_fired(from, to, hit), CombatDirector
## слушает и зовёт show_shot() — визуал от симуляции не зависит.
##
## Реализация: ОДИН MultiMesh на весь пул (CONCEPT §7 — толпы инстансами, не по
## ноде на выстрел):
##   • instance_count ФИКСИРОВАН (POOL_SIZE) и задаётся ОДИН раз: динамическое
##     изменение размера сбрасывало буфер трансформов (см. TracerFx);
##   • пул скрывается через visible_instance_count, а не нулевым масштабом;
##   • топ-левел (мировые координаты) — смещение узла-родителя полосы не двигает.

## Размер пула полос (число одновременных выстрелов на экране).
const POOL_SIZE := 96
## Время жизни одной полосы, с (быстрая вспышка-полоса).
const LIFETIME := 0.1
## Мировой подъём полосы над землёй, м (полоса идёт на уровне оружия).
const LIFT := 1.2
## Ширина полосы, м.
const WIDTH := 0.07
## Тёплый цвет трассера; попадание ярче промаха (визуальная разница без вспышек).
const COLOR_HIT := Color(1.0, 0.82, 0.42, 1.0)
const COLOR_MISS := Color(1.0, 0.62, 0.28, 0.62)

var _multimesh_instance: MultiMeshInstance3D
var _multimesh: MultiMesh
## Активные полосы: {"from": Vector3, "to": Vector3, "hit": bool, "life": float}
var _shots: Array[Dictionary] = []


func _ready() -> void:
	_ensure_built()


## Построить пул (идемпотентно). Вызывается из _ready И лениво из show_shot():
## узел мог быть добавлен не в готовое дерево (или в неготовый SubViewport), и
## тогда _ready ещё не выполнялся — без ленивой сборки выстрелы молча терялись.
func _ensure_built() -> void:
	if _multimesh != null:
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(WIDTH, WIDTH, 1.0)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	material.disable_receive_shadows = true
	material.no_depth_test = true
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	# ФИКСИРОВАННЫЙ размер пула — задаётся один раз и больше не меняется.
	_multimesh.instance_count = POOL_SIZE

	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "Shots"
	_multimesh_instance.multimesh = _multimesh
	_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Мировые координаты: не наследуем трансформ родителя.
	_multimesh_instance.top_level = true
	add_child(_multimesh_instance)
	_multimesh.visible_instance_count = 0


func _process(delta: float) -> void:
	if _shots.is_empty():
		return
	for index in range(_shots.size() - 1, -1, -1):
		var shot: Dictionary = _shots[index]
		shot["life"] = float(shot.get("life", 0.0)) - delta
		if float(shot["life"]) <= 0.0:
			_shots.remove_at(index)
	_push_transforms()


## Отрисовать ОДИН выстрел «стрелок → цель». hit — только цвет.
func show_shot(from_point: Vector3, to_point: Vector3, hit: bool) -> void:
	_ensure_built()
	if _multimesh == null:
		return
	while _shots.size() >= POOL_SIZE:
		_shots.remove_at(0)
	_shots.append({
		"from": from_point,
		"to": to_point,
		"hit": hit,
		"life": LIFETIME,
	})
	_push_transforms()


func active_count() -> int:
	return _shots.size()


## Убрать все полосы (тесты/смена сцены).
func clear_all() -> void:
	_shots.clear()
	_push_transforms()


## Сколько активных полос ещё не истекло (для самопроверки).
func pool_size() -> int:
	return POOL_SIZE


func _push_transforms() -> void:
	if _multimesh == null:
		return
	var count := _shots.size()
	_multimesh.visible_instance_count = count
	for index in range(count):
		var shot: Dictionary = _shots[index]
		var from: Vector3 = shot.get("from", Vector3.ZERO) + Vector3(0.0, LIFT, 0.0)
		var to: Vector3 = shot.get("to", Vector3.ZERO) + Vector3(0.0, LIFT, 0.0)
		var delta := to - from
		var length := delta.length()
		if length <= 0.001:
			continue
		var direction := delta / length
		# Базис строим явными осями (в Godot 4 Basis.x/.y/.z — СТРОКИ матрицы,
		# поэтому scaled()/from_scale() растягивали куб вбок, см. TracerFx).
		var right := direction.cross(Vector3.UP)
		if right.length() < 0.001:
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(direction).normalized()
		var midpoint := from + delta * 0.5
		_multimesh.set_instance_transform(
			index, Transform3D(Basis(right, up, direction * length), midpoint))
		var fade := clampf(float(shot.get("life", LIFETIME)) / LIFETIME, 0.0, 1.0)
		var colour: Color = COLOR_HIT if bool(shot.get("hit", false)) else COLOR_MISS
		colour.a *= fade
		_multimesh.set_instance_color(index, colour)
