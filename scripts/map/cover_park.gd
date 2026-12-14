class_name CoverPark
extends Node3D

## POLY-1.2 — ПАРК УКРЫТИЙ. По одному объекту каждого типа в зоне ~250×250 м.
##
## Каждый объект:
##   · меш + коллайдер (визуал и физика — только для круга отряда);
##   · GridObstacle по ФАКТИЧЕСКОМУ габариту коллайдера (blockMove/blockSight);
##   · запись CoverPlace в CoverField (тип, facing, ёмкость).
##
## Направленные объекты (траншея, мешки) рисуют дуги защиты в debug-слое (F3):
## зелёная дуга — защищено, красная — простреливается.

## Центр парка. Задаётся из TestPolygon (+400 по X от дорожки).
@export var park_center: Vector3 = Vector3(400.0, 0.0, 0.0)

var grid: GridData
var cover_field: CoverField

## Созданные объекты: id типа -> массив CoverPlace (траншея — 6 сегментов).
var created: Dictionary = {}
## Узлы для debug-дуг.
var _arc_root: Node3D


func build(park_grid: GridData, field: CoverField) -> void:
	grid = park_grid
	cover_field = field
	created.clear()

	_arc_root = Node3D.new()
	_arc_root.name = "CoverArcs"
	_arc_root.visible = false
	add_child(_arc_root)

	_build_building(park_center + Vector3(-80.0, 0.0, -80.0))
	_build_trench(park_center + Vector3(0.0, 0.0, -70.0))
	_build_sandbag(park_center + Vector3(80.0, 0.0, -70.0))
	_build_ruins(park_center + Vector3(-80.0, 0.0, 20.0))
	_build_wreck(park_center + Vector3(0.0, 0.0, 20.0))
	_build_crater(park_center + Vector3(80.0, 0.0, 20.0))
	_build_debris(park_center + Vector3(-40.0, 0.0, 90.0))
	_build_bush(park_center + Vector3(60.0, 0.0, 90.0))


# ---------------------------------------------------------------- ЗДАНИЕ

func _build_building(position: Vector3) -> void:
	var size := Vector3(12.0, 8.0, 10.0)
	_make_body_position(position, size, Color(0.52, 0.48, 0.42), true, true, 42)
	var def := cover_field.get_def("building")
	if def == null:
		return
	var place := CoverPlace.new()
	place.setup(def, 42, position, 0.0, Vector2(size.x * 0.5, size.z * 0.5))
	cover_field.register(place)
	_register("building", place)
	_add_label(position + Vector3(0.0, size.y + 2.0, 0.0), "ЗДАНИЕ")


# ---------------------------------------------------------------- ТРАНШЕЯ

## 6 сегментов по 10 м зигзагом. Защита поперёк оси каждого сегмента.
func _build_trench(position: Vector3) -> void:
	var def := cover_field.get_def("trench")
	if def == null:
		return
	var segment_length := 10.0
	var width := 1.6
	var places: Array[CoverPlace] = []
	var cursor := position
	var heading := 0.0  # направление вдоль линии, градусы (0 = +X)
	for index in range(6):
		# Зигзаг: каждый следующий сегмент повёрнут на ±25°.
		heading += 25.0 if index % 2 == 0 else -50.0
		var direction := Vector3(cos(deg_to_rad(heading)), 0.0, sin(deg_to_rad(heading)))
		var center := cursor + direction * (segment_length * 0.5)
		_make_box(center, Vector3(segment_length, 0.9, width),
			heading, Color(0.44, 0.38, 0.28), false, false, 0, false)

		var place := CoverPlace.new()
		place.setup(def, 0, center, heading,
			Vector2(segment_length * 0.5, width * 0.5))
		place.capacity_slots = def.capacity_slots
		cover_field.register(place)
		places.append(place)
		_draw_protected_arc(center, heading, def)

		cursor = cursor + direction * segment_length
	created["trench"] = places
	_add_label(position + Vector3(0.0, 3.0, 0.0), "ТРАНШЕЯ (6 сегментов)")


# ---------------------------------------------------------------- МЕШКИ

func _build_sandbag(position: Vector3) -> void:
	var size := Vector3(6.0, 1.0, 0.8)
	var facing := 90.0  # фасад на север (+Z)
	_make_box(position, size, facing, Color(0.62, 0.58, 0.42), true, false, 0, false)
	var def := cover_field.get_def("sandbag")
	if def == null:
		return
	var place := CoverPlace.new()
	place.setup(def, 0, position, facing, Vector2(size.x * 0.5, size.z * 0.5))
	cover_field.register(place)
	_register("sandbag", place)
	_draw_protected_arc(position, facing, def)
	_add_label(position + Vector3(0.0, 3.0, 0.0), "МЕШКИ")


# ---------------------------------------------------------------- РУИНЫ

func _build_ruins(position: Vector3) -> void:
	var def := cover_field.get_def("ruins")
	if def == null:
		return
	# 3 бокса разной высоты — area terrain.
	var offsets := [
		Vector3(-4.0, 0.0, -3.0),
		Vector3(3.0, 0.0, 2.0),
		Vector3(-1.0, 0.0, 5.0),
	]
	var sizes := [
		Vector3(8.0, 5.0, 6.0),
		Vector3(6.0, 3.0, 5.0),
		Vector3(5.0, 2.0, 4.0),
	]
	for index in range(offsets.size()):
		_make_box(position + (offsets[index] as Vector3), sizes[index], 0.0,
			Color(0.50, 0.46, 0.40), true, true, 0, false)

	var place := CoverPlace.new()
	place.setup(def, 0, position, 0.0, Vector2(9.0, 7.0))
	cover_field.register(place)
	_register("ruins", place)
	_add_label(position + Vector3(0.0, 7.0, 0.0), "РУИНЫ")


# ---------------------------------------------------------------- ОСТОВ

func _build_wreck(position: Vector3) -> void:
	var size := Vector3(6.0, 2.0, 3.0)
	_make_box(position, size, 20.0, Color(0.32, 0.30, 0.26), true, true, 0, false)
	var def := cover_field.get_def("wreck")
	if def == null:
		return
	var place := CoverPlace.new()
	place.setup(def, 0, position, 20.0, Vector2(size.x * 0.5, size.z * 0.5))
	cover_field.register(place)
	_register("wreck", place)
	_add_label(position + Vector3(0.0, 4.0, 0.0), "ОСТОВ")


# ---------------------------------------------------------------- ВОРОНКА

func _build_crater(position: Vector3) -> void:
	var def := cover_field.get_def("crater")
	if def == null:
		return
	# Плоский диск-углубление r = 6.
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 6.0
	cylinder.bottom_radius = 5.0
	cylinder.height = 0.35
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.34, 0.29, 0.22)
	cylinder.material = material
	var node := MeshInstance3D.new()
	node.mesh = cylinder
	node.position = position + Vector3(0.0, -0.12, 0.0)
	add_child(node)

	var place := CoverPlace.new()
	place.setup(def, 0, position, 0.0, Vector2(6.0, 6.0))
	cover_field.register(place)
	_register("crater", place)
	_add_label(position + Vector3(0.0, 2.0, 0.0), "ВОРОНКА")


# ---------------------------------------------------------------- МУСОР

func _build_debris(position: Vector3) -> void:
	var def := cover_field.get_def("debris")
	if def == null:
		return
	# Россыпь мелких боксов.
	var seed_rng := RandomNumberGenerator.new()
	seed_rng.seed = 20261207
	for index in range(9):
		var offset := Vector3(
			seed_rng.randf_range(-9.0, 9.0), 0.0, seed_rng.randf_range(-9.0, 9.0))
		var size := Vector3(
			seed_rng.randf_range(0.6, 2.2), seed_rng.randf_range(0.3, 1.1),
			seed_rng.randf_range(0.6, 2.2))
		_make_box(position + offset, size, seed_rng.randf_range(0.0, 90.0),
			Color(0.40, 0.37, 0.32), false, false, 0, false)

	var place := CoverPlace.new()
	place.setup(def, 0, position, 0.0, Vector2(10.0, 10.0))
	cover_field.register(place)
	_register("debris", place)
	_add_label(position + Vector3(0.0, 2.5, 0.0), "МУСОР")


# ---------------------------------------------------------------- КУСТ

func _build_bush(position: Vector3) -> void:
	var def := cover_field.get_def("bush")
	if def == null:
		return
	var seed_rng := RandomNumberGenerator.new()
	seed_rng.seed = 771
	for index in range(7):
		var offset := Vector3(
			seed_rng.randf_range(-8.0, 8.0), 0.0, seed_rng.randf_range(-8.0, 8.0))
		var size := Vector3(
			seed_rng.randf_range(1.5, 3.5), seed_rng.randf_range(0.8, 1.6),
			seed_rng.randf_range(1.0, 2.0))
		_make_box(position + offset, size, seed_rng.randf_range(0.0, 180.0),
			Color(0.30, 0.40, 0.24), false, false, 0, false)

	var place := CoverPlace.new()
	place.setup(def, 0, position, 0.0, Vector2(9.0, 9.0))
	cover_field.register(place)
	_register("bush", place)
	_add_label(position + Vector3(0.0, 2.5, 0.0), "КУСТАРНИК")


# ---------------------------------------------------------------- helpers

## Поставить тело с коллайдером и разметить сетку по габариту коллайдера.
func _make_body_position(position: Vector3, size: Vector3, colour: Color,
		block_move: bool, block_sight: bool, object_id: int) -> StaticBody3D:
	return _make_box(position, size, 0.0, colour, block_move, block_sight,
		object_id, true)


func _make_box(position: Vector3, size: Vector3, facing_deg: float, colour: Color,
		block_move: bool, block_sight: bool, object_id: int,
		with_obstacle: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = position
	body.rotation.y = deg_to_rad(facing_deg)
	add_child(body)

	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	mesh.material = material
	var mesh_node := MeshInstance3D.new()
	mesh_node.mesh = mesh
	body.add_child(mesh_node)

	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)

	if with_obstacle and grid != null:
		var obstacle := GridObstacle.new()
		obstacle.name = "Obstacle"
		obstacle.block_move = block_move
		obstacle.block_sight = block_sight
		obstacle.cover_bonus = 0.0
		obstacle.cover_margin = 0.0
		obstacle.object_id = object_id
		# Коллайдер лежит у body, а не у узла разметки — передаём габарит явно.
		obstacle.explicit_size = size
		body.add_child(obstacle)
		obstacle.stamp_grid(grid)
	return body


## Дуга защиты в debug-слое: зелёная — защищено, красная — прострел.
func _draw_protected_arc(center: Vector3, facing_deg: float, def: CoverDef) -> void:
	if _arc_root == null or def == null:
		return
	for arc_relative in def.protected_arcs:
		var center_angle := facing_deg + arc_relative
		_add_arc_wedge(center, center_angle, def.arc_tolerance_deg, true)
	# Красная зона между дугами (простреливаемые направления).
	var gaps := _unprotected_centers(def)
	for gap_angle in gaps:
		_add_arc_wedge(center, facing_deg + gap_angle, 20.0, false)


func _unprotected_centers(def: CoverDef) -> Array[float]:
	var result: Array[float] = []
	if def.protected_arcs.is_empty():
		return result
	# Для траншеи (дуги ±90) прострел вдоль оси: углы 0 и 180.
	if def.protected_arcs.size() >= 2:
		result.append(0.0)
		result.append(180.0)
	else:
		result.append(180.0)
	return result


func _add_arc_wedge(center: Vector3, center_angle_deg: float, half_deg: float,
		protective: bool) -> void:
	var radius := 7.0
	var segments := 12
	var vertices := PackedVector3Array()
	var colour := Color(0.30, 0.95, 0.40, 0.55) if protective \
		else Color(0.95, 0.25, 0.20, 0.45)
	var colors := PackedColorArray()
	var origin := center + Vector3(0.0, 0.15, 0.0)
	for index in range(segments):
		var a0 := deg_to_rad(center_angle_deg - half_deg
			+ 2.0 * half_deg * float(index) / float(segments))
		var a1 := deg_to_rad(center_angle_deg - half_deg
			+ 2.0 * half_deg * float(index + 1) / float(segments))
		vertices.append(origin)
		vertices.append(origin + Vector3(cos(a0), 0.0, sin(a0)) * radius)
		vertices.append(origin + Vector3(cos(a1), 0.0, sin(a1)) * radius)
		for _i in range(3):
			colors.append(colour)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_root.add_child(node)


func _add_label(position: Vector3, text: String) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 40
	label.pixel_size = 0.05
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = Color(0.95, 0.95, 0.80)
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.position = position
	add_child(label)


func _register(key: String, place: CoverPlace) -> void:
	if not created.has(key):
		created[key] = []
	(created[key] as Array).append(place)


## Показать/скрыть дуги защиты (клавиша F3).
func toggle_arcs() -> bool:
	if _arc_root == null:
		return false
	_arc_root.visible = not _arc_root.visible
	return _arc_root.visible


func arcs_visible() -> bool:
	return _arc_root != null and _arc_root.visible


## Первый объект типа (для тестов).
func first_place(cover_id: String) -> CoverPlace:
	var list: Variant = created.get(cover_id)
	if typeof(list) != TYPE_ARRAY or (list as Array).is_empty():
		return null
	return (list as Array)[0]


## Сколько объектов каждого типа создано (для отчёта).
func summary() -> String:
	var parts: Array[String] = []
	for key in created.keys():
		var list: Array = created[key]
		parts.append("%s×%d" % [key, list.size()])
	return "парк: " + ", ".join(parts)