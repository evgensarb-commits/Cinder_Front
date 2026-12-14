class_name SquadMarker3D
extends Node3D

## INF-3 UI — МАРКЕР ОТРЯДА НА ЗЕМЛЕ.
##
## Стилистика PS2 / System Shock / Peripeteia (просьба автора):
##   · НЕ сплошной круг, а КОНТУР (кольцо) с внутренним пунктирным кольцом;
##   · вокруг отряда — РАМКА ИЗ УГЛОВЫХ СКОБОК, как выделение предмета
##     в System Shock: четыре L-образных уголка по углам габарита;
##   · всё собрано из плоских мешей, без текстур и шейдеров.
##
## Узел не содержит логики: squad.gd создаёт его, кормит радиусом и цветом.

## Толщина кольца как доля радиуса.
@export var ring_thickness_ratio: float = 0.055
## Длина плеча угловой скобки как доля радиуса.
@export var bracket_arm_ratio: float = 0.42
## Толщина линии скобки как доля радиуса.
@export var bracket_thickness_ratio: float = 0.05
## Высота над землёй, м (чтобы не мерцало с землёй).
@export var lift: float = 0.06
## Смещение скобок наружу от кольца, м.
@export var bracket_outset: float = 0.35
## Цвет контура.
@export var color: Color = Color(0.62, 0.85, 0.45, 0.85)
## Цвет скобок (обычно ярче кольца).
@export var bracket_color: Color = Color(0.78, 0.95, 0.55, 0.95)
## Радиус, м. Задаётся из squad.gd.
@export var radius: float = 3.0

var _ring: MeshInstance3D
var _inner_ring: MeshInstance3D
var _brackets: MeshInstance3D
## Текущая «пульсация» 0…1 для анимации скобок.
var _pulse: float = 0.0


func _ready() -> void:
	_build()


## Перестроить геометрию под текущий радиус.
func rebuild() -> void:
	_build()


func _build() -> void:
	for child in get_children():
		child.queue_free()
	_ring = _make_mesh_node("Ring", _build_ring_mesh(radius,
		radius * ring_thickness_ratio), color)
	_inner_ring = _make_mesh_node("InnerRing", _build_ring_mesh(
		radius * 0.52, radius * ring_thickness_ratio * 0.55), color)
	_brackets = _make_mesh_node("Brackets",
		_build_brackets_mesh(radius + bracket_outset), bracket_color)


func _make_mesh_node(node_name: String, mesh: ArrayMesh, tint: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tint
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Маркер — элемент управления: не прячется за геометрией.
	material.no_depth_test = true
	node.material_override = material
	add_child(node)
	return node


## Перекрасить контур и скобки (по состоянию отряда).
## Цвет живёт в МАТЕРИАЛЕ: у каждого меша свой material_override.
func set_colors(ring_color: Color, corners_color: Color) -> void:
	color = ring_color
	bracket_color = corners_color
	_apply_color(_ring, ring_color)
	_apply_color(_inner_ring, Color(ring_color.r, ring_color.g, ring_color.b,
		ring_color.a * 0.6))
	_apply_color(_brackets, corners_color)


func _apply_color(node: MeshInstance3D, tint: Color) -> void:
	if node == null:
		return
	var material := node.material_override as StandardMaterial3D
	if material != null:
		material.albedo_color = tint


## Плоское кольцо (аннулус) в плоскости XZ.
func _build_ring_mesh(outer: float, thickness: float) -> ArrayMesh:
	var segments := 72
	var inner := maxf(outer - thickness, outer * 0.5)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for index in range(segments):
		var a0 := TAU * float(index) / float(segments)
		var a1 := TAU * float(index + 1) / float(segments)
		var o0 := Vector3(cos(a0) * outer, 0.0, sin(a0) * outer)
		var o1 := Vector3(cos(a1) * outer, 0.0, sin(a1) * outer)
		var i0 := Vector3(cos(a0) * inner, 0.0, sin(a0) * inner)
		var i1 := Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		# Два треугольника на сегмент.
		vertices.append(i0)
		vertices.append(o0)
		vertices.append(o1)
		vertices.append(i0)
		vertices.append(o1)
		vertices.append(i1)
	colors.resize(vertices.size())
	colors.fill(color)
	return _mesh_from(vertices, colors)


## Четыре угловые скобки вокруг отряда (System Shock / Peripeteia).
## Каждая скобка — два отрезка (L), на углах квадрата со стороной 2*half.
func _build_brackets_mesh(half: float) -> ArrayMesh:
	var arm := half * bracket_arm_ratio
	var thickness := maxf(half * bracket_thickness_ratio, 0.06)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()

	# Углы: (знак X, знак Z).
	var corners := [
		Vector2(-1.0, -1.0),
		Vector2(1.0, -1.0),
		Vector2(1.0, 1.0),
		Vector2(-1.0, 1.0),
	]
	for corner in corners:
		var sign_x: float = corner.x
		var sign_z: float = corner.y
		var corner_x := sign_x * half
		var corner_z := sign_z * half
		# Плечо вдоль X.
		_add_quad(vertices,
			Vector3(corner_x, 0.0, corner_z),
			Vector3(corner_x - sign_x * arm, 0.0, corner_z),
			thickness)
		# Плечо вдоль Z.
		_add_quad(vertices,
			Vector3(corner_x, 0.0, corner_z),
			Vector3(corner_x, 0.0, corner_z - sign_z * arm),
			thickness)
	colors.resize(vertices.size())
	colors.fill(bracket_color)
	return _mesh_from(vertices, colors)


## Плоский прямоугольник (отрезок толщиной thickness) между точками a и b.
func _add_quad(vertices: PackedVector3Array, a: Vector3, b: Vector3,
		thickness: float) -> void:
	var direction := b - a
	if direction.length() <= 0.0001:
		return
	var side := Vector3(-direction.z, 0.0, direction.x).normalized() * (thickness * 0.5)
	var a0 := a - side
	var a1 := a + side
	var b0 := b - side
	var b1 := b + side
	vertices.append(a0)
	vertices.append(a1)
	vertices.append(b1)
	vertices.append(a0)
	vertices.append(b1)
	vertices.append(b0)


func _mesh_from(vertices: PackedVector3Array,
		colors: PackedColorArray) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Пульсация скобок: 0 — покой, 1 — максимум. Визуальный «прикол» PS2.
func _process(delta: float) -> void:
	if _brackets == null:
		return
	_pulse = fmod(_pulse + delta * 1.6, TAU)
	var scale_factor := 1.0 + sin(_pulse) * 0.012
	_brackets.scale = Vector3(scale_factor, 1.0, scale_factor)