class_name AltOverlay
extends Node3D

## Alt-режим разведки (замена F2).
##
## Показывает:
## 1) КРУГ РАДИУСОМ 2 КМ вокруг выбранного отряда (или точки, где был курсор
##    в момент нажатия Alt, если отряд не выбран) — настоящий круг, не клетки.
## 2) ВИДИМУЮ ОБЛАСТЬ внутри круга — тоже КРУГЛАЯ: считается лучами
##    (visibility polygon), рисуется веером треугольников. Никаких квадратов.
## 3) МАРШРУТЫ своих юнитов: синяя линия движения, красная — атаки,
##    жёлтая ломаная — очередь приказов (Shift).
##
## Рисуется ПРИМИТИВАМИ (TorusMesh для кольца, CylinderMesh для диска),
## потому что они гарантированно видны в Forward+ при любых настройках —
## это проверено на круге отряда из M1. Лучи считаются порциями по кадрам.

## Радиус круга разведки, м (по просьбе автора — 2 км).
@export var recon_radius: float = 2000.0
## Толщина кольца, м.
@export var ring_thickness: float = 18.0
## Сколько лучей в видимостном многоугольнике.
@export var ray_count: int = 256
## Сколько лучей считать за кадр (амортизация стоимости).
@export var rays_per_frame: int = 64
## Сколько колец масштаба рисовать внутри круга.
@export var scale_rings: int = 3
## Мировая высота строки подписи на линейке, м. ЕДИНСТВЕННЫЙ регулятор
## видимого размера цифр: font_size задаёт только чёткость глифов.
## Было ≈179 м (56 × 3.2) — автор просил втрое меньше.
@export var ruler_label_world_height: float = 55.0

@export var grid: GridData
@export var squads_group: StringName = &"squads"
@export var player_team: String = "player"

@export var visible_color: Color = Color(0.30, 0.86, 0.40, 0.28)
@export var blocked_color: Color = Color(0.80, 0.25, 0.18, 0.20)
@export var ring_color: Color = Color(0.45, 0.98, 0.55, 0.95)
@export var move_color: Color = Color(0.55, 0.85, 1.0, 0.85)
@export var attack_color: Color = Color(1.0, 0.30, 0.25, 0.95)
@export var queue_color: Color = Color(0.95, 0.80, 0.35, 0.75)

# --- Линейка дистанций (по просьбе автора) ---
## Шаг отсечек и вложенных кругов, м.
@export var ruler_step: float = 100.0
## Каждая N-я отсечка — «главная» (длиннее и ярче).
@export var ruler_major_every: int = 5
## Цвет линий линейки.
@export var ruler_color: Color = Color(0.62, 0.92, 0.70, 0.55)
## Цвет главных отсечек.
@export var ruler_major_color: Color = Color(0.80, 1.0, 0.85, 0.85)
## Подписывать каждые столько метров (0 — не подписывать).
@export var ruler_label_step: float = 500.0

var _root: Node3D
var _ring_nodes: Array[MeshInstance3D] = []
var _fill_node: MeshInstance3D
var _line_node: MeshInstance3D
## Линейка: все круги + отсечки + ось в одном меше (один draw call).
var _ruler_node: MeshInstance3D
## Подписи дистанций.
var _ruler_labels: Array[Label3D] = []
var _ruler_built: bool = false
var _active: bool = false
var anchor_squad: Squad
var _frozen_anchor: Vector3 = Vector3.ZERO
var _frozen_anchor_valid: bool = false
var _cursor_world: Vector3 = Vector3.ZERO
var _center: Vector3 = Vector3.ZERO

var _ray_dist: PackedFloat32Array = PackedFloat32Array()
var _next_ray: int = 0
var _building: bool = false

var last_frame_ms: float = 0.0
var total_ms: float = 0.0
var total_frames: int = 0


func _ready() -> void:
	# Все элементы живут под одним Node3D, чтобы их можно было двигать вместе.
	_root = Node3D.new()
	_root.name = "AltRoot"
	add_child(_root)

	_build_ring_nodes()
	_build_ruler()

	_fill_node = MeshInstance3D.new()
	_fill_node.name = "AltVisibility"
	_fill_node.material_override = _make_fill_material()
	_fill_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(_fill_node)

	_line_node = MeshInstance3D.new()
	_line_node.name = "AltRoutes"
	_line_node.material_override = _make_line_material()
	_line_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# ВАЖНО: маршруты задаются в МИРОВЫХ координатах, поэтому узел НЕ должен
	# быть ребёнком _root — тот сдвинут в центр круга, и линии улетали в сторону
	# ровно на величину этого сдвига.
	add_child(_line_node)

	visible = false


## Кольцо рисуется TorusMesh — примитив, который точно виден.
func _build_ring_nodes() -> void:
	var radii: Array[float] = [recon_radius]
	for index in range(1, scale_rings + 1):
		radii.append(recon_radius * float(index) / float(scale_rings + 1))

	for radius in radii:
		var torus := TorusMesh.new()
		torus.inner_radius = maxf(radius - ring_thickness * 0.5, 0.5)
		torus.outer_radius = radius + ring_thickness * 0.5
		torus.rings = 192
		torus.ring_segments = 6
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = ring_color
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.no_depth_test = true
		material.disable_receive_shadows = true
		torus.material = material

		var instance := MeshInstance3D.new()
		instance.name = "AltRing%.0f" % radius
		instance.mesh = torus
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_root.add_child(instance)
		_ring_nodes.append(instance)


func _process(_delta: float) -> void:
	if not _active:
		return
	_rebuild_routes()
	if _building:
		_step_rays()


## ЛИНЕЙКА ДИСТАНЦИЙ (просьба автора).
## Через центр круга идёт ось с отсечками по ruler_step (100 м), а от каждой
## отсечки внутрь круга идут концентрические кольца — по ним считается дистанция
## до цели. Всё это один меш (PRIMITIVE_LINES), поэтому один draw call.
func _build_ruler() -> void:
	if _ruler_built or grid == null:
		return
	_ruler_built = true

	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var step := maxf(ruler_step, 1.0)
	var outer := recon_radius
	var rings_count := int(floor(outer / step))
	if rings_count <= 0:
		return

	# 1) Концентрические кольца каждые ruler_step.
	var segments := 128
	for ring_index in range(1, rings_count + 1):
		var radius := step * float(ring_index)
		var is_major := (ring_index % maxi(ruler_major_every, 1)) == 0
		var colour := ruler_major_color if is_major else ruler_color
		for segment in range(segments):
			var a0 := TAU * float(segment) / float(segments)
			var a1 := TAU * float(segment + 1) / float(segments)
			vertices.append(Vector3(cos(a0) * radius, 0.0, sin(a0) * radius))
			vertices.append(Vector3(cos(a1) * radius, 0.0, sin(a1) * radius))
			colors.append(colour)
			colors.append(colour)

	# 2) ЧЕТЫРЕ ЛИНЕЙКИ — по одной на каждую сторону света (просьба автора:
	#    «отсечки на каждой из сторон, не на одной линии, а на 4»).
	#    Каждая линейка — отдельный луч от центра наружу со своими отсечками
	#    и своими подписями, чтобы дистанцию можно было отсчитать с любой стороны.
	var arms: Array[Vector3] = [
		Vector3(1.0, 0.0, 0.0),    # восток
		Vector3(-1.0, 0.0, 0.0),   # запад
		Vector3(0.0, 0.0, 1.0),    # юг
		Vector3(0.0, 0.0, -1.0),   # север
	]
	var tick_half := maxf(step * 0.16, 6.0)
	var major_half := maxf(step * 0.30, 12.0)

	for arm_direction: Vector3 in arms:
		# Ось луча от центра до края круга.
		_append_line(vertices, colors,
			arm_direction * 0.0, arm_direction * outer, ruler_major_color)
		# Поперечное направление для отсечек.
		var across: Vector3 = Vector3(-arm_direction.z, 0.0, arm_direction.x)
		for tick_index in range(1, rings_count + 1):
			var distance := step * float(tick_index)
			var is_major := (tick_index % maxi(ruler_major_every, 1)) == 0
			var half := major_half if is_major else tick_half
			var colour := ruler_major_color if is_major else ruler_color
			var point: Vector3 = arm_direction * distance
			_append_line(vertices, colors,
				point - across * half, point + across * half, colour)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	material.disable_receive_shadows = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var instance := MeshInstance3D.new()
	instance.name = "AltRuler"
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(instance)
	_ruler_node = instance

	# 3) Подписи дистанций на КАЖДОЙ из четырёх сторон.
	if ruler_label_step > 0.0:
		var label_step := maxf(ruler_label_step, step)
		var arm_directions: Array[Vector3] = [
			Vector3(1.0, 0.0, 0.0),
			Vector3(-1.0, 0.0, 0.0),
			Vector3(0.0, 0.0, 1.0),
			Vector3(0.0, 0.0, -1.0),
		]
		for arm_direction: Vector3 in arm_directions:
			var label_distance := label_step
			while label_distance <= outer + 0.1:
				var label := Label3D.new()
				label.text = "%d" % int(label_distance)
				label.font_size = 48
				# ВАЖНО: видимый размер подписи задаёт ПРОИЗВЕДЕНИЕ font_size ×
				# pixel_size (мировая высота строки), а не font_size сам по себе.
				# Раньше pixel_size был до 3.2, и уменьшение font_size визуально
				# почти не помогало. Теперь высота строки задаётся напрямую:
				# было 56 × 3.2 ≈ 179 м, стало 55 м — втрое меньше.
				label.pixel_size = ruler_label_world_height / float(label.font_size)
				label.modulate = ruler_major_color
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				label.no_depth_test = true
				var point: Vector3 = arm_direction * label_distance
				# Чуть сдвигаем подпись вбок, чтобы она не лежала на линии.
				var across: Vector3 = Vector3(-arm_direction.z, 0.0, arm_direction.x)
				label.position = point + across * 14.0 + Vector3(0.0, 2.0, 0.0)
				label.name = "RulerLabel%d_%d" % [int(label_distance),
					_ruler_labels.size()]
				_root.add_child(label)
				_ruler_labels.append(label)
				label_distance += label_step


## Сколько отсечек на линейке (для самопроверки).
func get_ruler_tick_count() -> int:
	return int(floor(recon_radius / maxf(ruler_step, 1.0)))


## Подписи дистанций (для самопроверки).
func get_ruler_labels() -> Array[Label3D]:
	return _ruler_labels


## Идемпотентно: повтор не перезапускает пересчёт (echo зажатого Alt).
func set_active(active: bool) -> void:
	if active == _active:
		return
	_active = active
	visible = active
	if active:
		_frozen_anchor_valid = false
		_begin_recon()
	else:
		_building = false
		if _fill_node != null:
			_fill_node.mesh = null
		if _line_node != null:
			_line_node.mesh = null


func is_active() -> bool:
	return _active


func set_anchor_squad(squad: Squad) -> void:
	if squad == anchor_squad:
		return
	anchor_squad = squad
	_frozen_anchor_valid = false
	if _active:
		_begin_recon()


func set_cursor(world: Vector3) -> void:
	_cursor_world = world
	if not _active:
		return
	if anchor_squad == null and not _frozen_anchor_valid:
		_begin_recon()


func set_cursor_world(world: Vector3) -> void:
	set_cursor(world)


## Начать пересчёт: центр, кольца, лучи.
func _begin_recon() -> void:
	if grid == null:
		return
	if anchor_squad != null and is_instance_valid(anchor_squad):
		_center = anchor_squad.get_footprint_center()
	else:
		if not _frozen_anchor_valid:
			_frozen_anchor = _cursor_world
			_frozen_anchor_valid = true
		_center = _frozen_anchor

	# Кольца двигаем к центру (сами меши уже созданы).
	var y := grid.origin.y + 0.4
	_root.position = Vector3(_center.x, y, _center.z)

	_ray_dist.resize(ray_count)
	_ray_dist.fill(-1.0)
	_next_ray = 0
	_building = true
	total_ms = 0.0
	total_frames = 0


func _step_rays() -> void:
	var started := Time.get_ticks_usec()
	var processed := 0
	while _next_ray < ray_count and processed < rays_per_frame:
		var index := _next_ray
		var angle := TAU * float(index) / float(ray_count)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		_ray_dist[index] = grid.ray_clear_distance(_center, dir, recon_radius)
		_next_ray += 1
		processed += 1
	if _next_ray >= ray_count:
		_building = false
		_build_visibility_mesh()
	var frame_ms := (Time.get_ticks_usec() - started) / 1000.0
	last_frame_ms = frame_ms
	total_ms += frame_ms
	total_frames += 1


## Веер треугольников от центра к точкам лучей. Координаты ЛОКАЛЬНЫЕ
## (относительно _root, который стоит в центре круга).
func _build_visibility_mesh() -> void:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var center_local := Vector3.ZERO

	for index in range(ray_count):
		var angle_a := TAU * float(index) / float(ray_count)
		var angle_b := TAU * float(index + 1) / float(ray_count)
		var dist_a := _ray_dist[index]
		var dist_b := _ray_dist[(index + 1) % ray_count]
		if dist_a < 0.0:
			dist_a = recon_radius
		if dist_b < 0.0:
			dist_b = recon_radius
		var point_a := Vector3(cos(angle_a) * dist_a, 0.0, sin(angle_a) * dist_a)
		var point_b := Vector3(cos(angle_b) * dist_b, 0.0, sin(angle_b) * dist_b)

		var visible_ratio := clampf((dist_a + dist_b) * 0.5 / maxf(recon_radius, 0.001), 0.0, 1.0)
		var color := blocked_color.lerp(visible_color, smoothstep(0.15, 0.85, visible_ratio))

		vertices.append(center_local)
		vertices.append(point_a)
		vertices.append(point_b)
		colors.append(color)
		colors.append(color)
		colors.append(color)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_fill_node.mesh = mesh


## Маршруты: координаты мировые, поэтому узел линий не под _root.
func _rebuild_routes() -> void:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var lift := Vector3(0.0, 0.6, 0.0)
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if squad == null or squad.team != player_team:
			continue
		var origin := squad.get_footprint_center() + lift
		var attack_target := squad.get_current_attack_target()
		if attack_target != null and is_instance_valid(attack_target):
			_append_line(vertices, colors, origin,
				attack_target.get_footprint_center() + lift, attack_color)
		elif squad.is_moving():
			# Рисуем РЕАЛЬНЫЙ путь по точкам маршрута, а не прямую до финиша:
			# прямая «резала» руины и не соответствовала движению отряда.
			var path: Array[Vector3] = squad.get_remaining_path_points()
			if not path.is_empty():
				var previous := origin
				for point in path:
					var next := point + lift
					_append_line(vertices, colors, previous, next, move_color)
					previous = next
		var queue: Array[Dictionary] = squad.get_order_queue()
		if not queue.is_empty():
			var previous := origin
			for order in queue:
				var point: Vector3 = _order_point(order)
				if point == Vector3.INF:
					continue
				_append_line(vertices, colors, previous, point + lift, queue_color)
				previous = point + lift

	var mesh := ArrayMesh.new()
	if not vertices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_line_node.mesh = mesh


func _order_point(order: Dictionary) -> Vector3:
	var kind := str(order.get("kind", "move"))
	if kind == "move":
		return order.get("point", Vector3.INF)
	var target = order.get("target")
	if target != null and is_instance_valid(target):
		return target.get_footprint_center()
	return Vector3.INF


func _append_line(
		vertices: PackedVector3Array,
		colors: PackedColorArray,
		from: Vector3,
		to: Vector3,
		color: Color
) -> void:
	vertices.append(from)
	vertices.append(to)
	colors.append(color)
	colors.append(color)


## Сколько лучей ещё не посчитано (для тестов).
func pending_count() -> int:
	if not _building:
		return 0
	return maxi(ray_count - _next_ray, 0)


func rebuild_blocking() -> void:
	if grid == null:
		return
	if not _active:
		set_active(true)
		return
	_begin_recon()
	var guard := 0
	while _building and guard < 10000:
		_step_rays()
		guard += 1


func average_frame_ms() -> float:
	if total_frames <= 0:
		return 0.0
	return total_ms / float(total_frames)


func get_recon_center() -> Vector3:
	return _center


func get_ray_distances() -> PackedFloat32Array:
	return _ray_dist


## Вершины внешнего кольца (для проверки круглости в тестах).
func get_ring_vertices() -> PackedVector3Array:
	if _ring_nodes.is_empty():
		return PackedVector3Array()
	var mesh: Mesh = _ring_nodes[0].mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var arrays := mesh.surface_get_arrays(0)
	return arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array


## Число вершин в меше видимости (для тестов).
func get_visibility_vertex_count() -> int:
	if _fill_node == null or _fill_node.mesh == null:
		return 0
	if _fill_node.mesh.get_surface_count() == 0:
		return 0
	var arrays := _fill_node.mesh.surface_get_arrays(0)
	return (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()


## Сколько колец нарисовано (внешнее + кольца масштаба).
func get_ring_count() -> int:
	return _ring_nodes.size()


func _make_line_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.disable_receive_shadows = true
	material.no_depth_test = true
	return material


func _make_fill_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	material.no_depth_test = true
	return material
