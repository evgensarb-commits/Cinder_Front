class_name InfantryVisual
extends RefCounted
## МЕХАНИКА ВИЗУАЛА ОТРЯДА (Стадия 1) — вынесена из infantry_squad.gd.
##
## Здесь: MultiMesh бойцов (создание, трансформы, цвета, выделение) и маркер
## точки приказа с его анимацией. 2D-рамку-уголки и тактический знак рисует
## ReinforcementMarkers — здесь они не дублируются.
##
## Механика НЕ создаёт дерева сцены: узлы MultiMeshInstance3D/MeshInstance3D
## вешаются на САМ отряд (squad.add_child), поэтому headless-тест без дерева
## работает так же, как игра.
##
## Параметр squad — БЕЗ аннотации типа: InfantrySquad держит InfantryVisual как
## тип поля, поэтому типизированный параметр замкнул бы разбор классов.

const SOLDIER_SIZE := Vector3(0.6, 1.75, 0.45)
const SOLDIER_ROUGHNESS := 0.95
const DEFAULT_ACCENT := Color(0.36, 0.42, 0.28, 1.0)
const MARKER_TINT := Color(0.98, 0.8, 0.25, 0.65)
const MARKER_RADIUS := 1.1
const MARKER_LIFETIME := 1.0

var _multimesh_instance: MultiMeshInstance3D = null
var _multimesh: MultiMesh = null
var _marker: MeshInstance3D = null
## Остаток времени жизни маркера точки приказа и фаза его волны.
var _marker_time_left: float = 0.0
var _marker_wave: float = 0.0


# ==========================================================================
# СОЗДАНИЕ
# ==========================================================================

func build_visuals(squad) -> void:
	if _multimesh_instance != null:
		return

	var mesh := BoxMesh.new()
	mesh.size = SOLDIER_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.roughness = SOLDIER_ROUGHNESS
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = squad.get_soldier_count()

	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "Soldiers"
	_multimesh_instance.multimesh = _multimesh
	_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	squad.add_child(_multimesh_instance)

	_build_marker(squad)


## Пинг точки приказа: пульсирующее кольцо (как в legacy Squad._build_marker).
func _build_marker(squad) -> void:
	var marker_mesh := TorusMesh.new()
	marker_mesh.inner_radius = MARKER_RADIUS * 0.72
	marker_mesh.outer_radius = MARKER_RADIUS
	marker_mesh.rings = 24
	marker_mesh.ring_segments = 8
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = MARKER_TINT
	material.no_depth_test = true
	marker_mesh.material = material

	_marker = MeshInstance3D.new()
	_marker.name = "MoveMarker"
	_marker.mesh = marker_mesh
	_marker.material_override = material
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	squad.add_child(_marker)


# ==========================================================================
# МАРКЕР ТОЧКИ ПРИКАЗА
# ==========================================================================

func show_marker(point: Vector3) -> void:
	if _marker == null:
		return
	_marker.position = Vector3(point.x, 0.08, point.z)
	_marker.visible = true
	_marker_time_left = MARKER_LIFETIME
	_marker_wave = 0.0


func hide_marker() -> void:
	if _marker != null:
		_marker.visible = false
	_marker_time_left = 0.0
	_marker_wave = 0.0


## Тик анимации маркера: расходящиеся кольца + затухание.
func tick_marker(delta: float) -> void:
	if _marker_time_left <= 0.0:
		return
	_marker_time_left -= delta
	if _marker_time_left <= 0.0:
		if _marker != null:
			_marker.visible = false
		_marker_wave = 0.0
		return
	if _marker == null:
		return

	var elapsed := MARKER_LIFETIME - _marker_time_left
	var progress := clampf(elapsed / maxf(MARKER_LIFETIME, 0.001), 0.0, 1.0)
	_marker_wave = progress
	var wave_phase := fmod(progress * 2.0, 1.0)
	var wave_scale := lerpf(0.45, 1.35, wave_phase)
	var fade := (1.0 - wave_phase) * (1.0 - progress * 0.35)
	_marker.scale = Vector3(wave_scale, 1.0, wave_scale)
	var material := _marker.material_override as StandardMaterial3D
	if material != null:
		var colour := MARKER_TINT
		colour.a = clampf(MARKER_TINT.a * fade, 0.0, 1.0)
		material.albedo_color = colour


# ==========================================================================
# ТРАНСФОРМЫ И ЦВЕТА БОЙЦОВ
# ==========================================================================

## Трансформы бойцов: живой — на своей точке, погибший — схлопнут в ноль
## (дёшево, без пересоздания MultiMesh).
func push_transforms(squad) -> void:
	if _multimesh == null:
		return
	var positions: PackedVector3Array = squad.squad_positions()
	var facings: PackedFloat32Array = squad.squad_facings()
	var lift := Vector3(0.0, SOLDIER_SIZE.y * 0.5, 0.0)
	for index in range(positions.size()):
		var scale_factor := 1.0 if squad.soldier_alive(index) else 0.001
		_multimesh.set_instance_transform(
			index,
			Transform3D(
				Basis(Vector3.UP, facings[index])
					* Basis.from_scale(Vector3.ONE * scale_factor),
				positions[index] + lift
			)
		)


## Цвета бойцов: ВСЕГДА accent_color из данных отряда (выделение тела НЕ
## перекрашивает — оно видно только по 2D-рамке ReinforcementMarkers).
func refresh_colors(squad) -> void:
	if _multimesh == null:
		return
	var tint: Color = squad.get_accent_color().lightened(0.08)
	for index in range(squad.get_soldier_count()):
		# Небольшой детерминированный разброс яркости: толпа читаемее.
		var shade := 0.92 + 0.04 * float(index % 3)
		_multimesh.set_instance_color(
			index,
			Color(tint.r * shade, tint.g * shade, tint.b * shade, 1.0)
		)
