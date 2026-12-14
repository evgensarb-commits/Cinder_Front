class_name MuzzleFlashFx
extends Node3D

## INF-1.5 — ДУЛЬНЫЕ ВСПЫШКИ. Косметика, пул на MultiMesh.
##
## Требования автора:
## - пул на MultiMesh, БЕЗ создания нод на выстрел (CONCEPT §7);
## - визуал ОТВЯЗАН от механики: подпакет НЕ привязан к конкретному бойцу 1:1,
##   каждый боец анимирует очереди в своём ритме.
##
## Реализация: один MultiMesh из MAX_FLASHES квадов-вспышек. Каждая живёт
## короткое время, затем гаснет (масштаб и альфа уменьшаются). При заполнении
## пула самая старая вспышка перезаписывается — аллокаций нет.

const MAX_FLASHES := 96
const FLASH_LIFETIME := 0.07

@export var flash_color: Color = Color(1.0, 0.92, 0.55, 0.95)
@export var flash_size: float = 0.35

var _multimesh_instance: MultiMeshInstance3D
var _multimesh: MultiMesh
# Каждая вспышка: {"pos": Vector3, "life": float, "size": float}
var _flashes: Array[Dictionary] = []
var _write_index: int = 0


func _ready() -> void:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(flash_size, flash_size)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = flash_color
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.no_depth_test = true
	material.disable_receive_shadows = true
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = MAX_FLASHES

	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "MuzzleFlashes"
	_multimesh_instance.multimesh = _multimesh
	_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Мировые координаты: не наследуем трансформ родителя (см. TracerFx).
	_multimesh_instance.top_level = true
	add_child(_multimesh_instance)

	# ВАЖНО: пул скрывается через visible_instance_count = 0, а НЕ через нулевой
	# масштаб. Нулевой масштаб + BILLBOARD давал «призрачный квадрат» в начале
	# координат (баг «зелёный квадрат в центре карты»).
	_multimesh.visible_instance_count = 0


func _process(delta: float) -> void:
	if _flashes.is_empty():
		return
	var alive: Array[Dictionary] = []
	for flash in _flashes:
		flash["life"] = float(flash.get("life", 0.0)) - delta
		if float(flash["life"]) > 0.0:
			alive.append(flash)
	_flashes = alive
	_push_transforms()


## Показать вспышку в точке (позиция ствола). Пул фиксированного размера.
func show_flash(position_world: Vector3, size_multiplier: float = 1.0) -> void:
	if _flashes.size() >= MAX_FLASHES:
		_flashes.remove_at(0)
	_flashes.append({
		"pos": position_world,
		"life": FLASH_LIFETIME,
		"size": size_multiplier
	})
	_push_transforms()


func active_count() -> int:
	return _flashes.size()


## Убрать все вспышки (тесты/смена сцены).
func clear_all() -> void:
	_flashes.clear()
	_push_transforms()


func _push_transforms() -> void:
	var count := _flashes.size()
	# Рендерим РОВНО столько инстансов, сколько вспышек. Пустые не рисуются
	# вообще — никаких «призраков» в начале координат.
	_multimesh.visible_instance_count = count
	for index in range(count):
		var flash: Dictionary = _flashes[index]
		var life: float = float(flash.get("life", 0.0))
		var ratio := clampf(life / FLASH_LIFETIME, 0.0, 1.0)
		var size := flash_size * float(flash.get("size", 1.0)) * (0.6 + 0.4 * ratio)
		var pos: Vector3 = flash.get("pos", Vector3.ZERO)
		# Масштаб одинаковый по всем осям, поэтому Basis.from_scale корректен
		# (для неравномерного масштаба .scaled() дал бы искажение — см. TracerFx).
		_multimesh.set_instance_transform(
			index, Transform3D(Basis.from_scale(Vector3(size, size, size)), pos))
		var colour := flash_color
		colour.a = flash_color.a * ratio
		_multimesh.set_instance_color(index, colour)
