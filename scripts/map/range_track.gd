class_name RangeTrack
extends Node3D

## POLY-1.1 — СТРЕЛКОВАЯ ДОРОЖКА: пять вражеских отделений по оси.
##
## Своё отделение стоит в (0, 0) лицом на +Z. Пять мишеней — зеркальные копии
## своего отделения (10 бойцов, броня 10, HP 50) — стоят по оси на дистанциях
## 40 / 300 / 450 / 580 / 650 м. Они не двигаются и не имеют ИИ.
##
## FirePolicy = RETURN_FIRE: отвечают, только когда их обстреляли.
##
## Разметка на земле: кольца на 50 / 350 / 550 / 600 м + подписи Sprite3D.
## Отладочный слой включается клавишей F6, по умолчанию выключен.

## Дистанции мишеней, м. Порядок важен: он же порядок полос.
const DISTANCES: Array[float] = [40.0, 300.0, 450.0, 580.0, 650.0]
## Границы полос SG-71 (дублируются в data/weapons.json — здесь для разметки).
const MARKER_DISTANCES: Array[float] = [50.0, 350.0, 550.0, 600.0]

## Точка, где стоит своё отделение.
@export var own_position: Vector3 = Vector3.ZERO

var grid: GridData
## Созданные мишени.
var targets: Array[Squad] = []
## Узлы разметки (включаются F6).
var _markers: Node3D
var markers_visible: bool = false


## Собрать мишени. squad_factory(node_name, team) должен создать отделение.
func build(squad_factory: Callable) -> void:
	targets.clear()
	for distance in DISTANCES:
		var node_name := "E_%03d" % int(distance)
		var squad: Squad = squad_factory.call(node_name, "enemy")
		if squad == null:
			continue
		# По оси +Z от своего отделения. Мишени стоят лицом к нам (на −Z).
		squad.relocate(own_position + Vector3(0.0, 0.0, distance))
		squad.fire_mode = FirePolicy.Mode.RETURN_FIRE
		squad.is_dummy = false
		squad.add_to_group("range_targets")
		targets.append(squad)
	_build_markers()


## Цель по дистанции (для тестов/инспектора).
func target_at(distance: float) -> Squad:
	var best: Squad
	var best_delta := INF
	for squad in targets:
		var actual := absf(own_position.z - squad.get_footprint_center().z) \
			if own_position.z != 0.0 else squad.get_footprint_center().length()
		var delta := absf(actual - distance)
		if delta < best_delta:
			best_delta = delta
			best = squad
	return best


## Мишень, ближайшая к точке.
func target_named(node_name: String) -> Squad:
	for squad in targets:
		if squad.name == node_name:
			return squad
	return null


func _build_markers() -> void:
	_markers = Node3D.new()
	_markers.name = "RangeMarkers"
	_markers.visible = false
	add_child(_markers)

	for distance in MARKER_DISTANCES:
		_add_ground_ring(distance)
		_add_marker_label(distance)


## Кольцо на земле на заданной дистанции (тонкий тор).
func _add_ground_ring(distance: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = distance - 0.6
	torus.outer_radius = distance + 0.6
	torus.rings = 96
	torus.ring_segments = 4
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.85, 0.92, 0.45, 0.35)
	material.no_depth_test = false
	torus.material = material

	var node := MeshInstance3D.new()
	node.name = "RangeRing%d" % int(distance)
	node.mesh = torus
	node.position = own_position + Vector3(0.0, 0.08, 0.0)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_markers.add_child(node)


## Подпись дистанции над кольцом.
func _add_marker_label(distance: float) -> void:
	var label := Label3D.new()
	label.text = _marker_text(distance)
	label.font_size = 40
	label.pixel_size = 0.06
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = Color(0.95, 0.98, 0.60)
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.85)
	# Сбоку от оси, чтобы не перекрывать мишени.
	label.position = own_position + Vector3(14.0, 2.5, distance)
	label.name = "RangeLabel%d" % int(distance)
	_markers.add_child(label)


func _marker_text(distance: float) -> String:
	match int(distance):
		50:
			return "50 м — граница фикс. кратности"
		350:
			return "350 м — конец короткой полосы"
		550:
			return "550 м — конец средней полосы"
		600:
			return "600 м — предел огня SG-71"
		_:
			return "%d м" % int(distance)


## Клавиша F6 — показать/скрыть разметку.
func toggle_markers() -> bool:
	markers_visible = not markers_visible
	if _markers != null:
		_markers.visible = markers_visible
	return markers_visible


## Сколько подписей создано (для самопроверки).
func marker_label_count() -> int:
	if _markers == null:
		return 0
	var count := 0
	for child in _markers.get_children():
		if child is Label3D:
			count += 1
	return count


func summary() -> String:
	return "дорожка: мишеней %d на дистанциях %s" % [
		targets.size(), str(DISTANCES)]