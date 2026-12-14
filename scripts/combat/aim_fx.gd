class_name AimFx
extends Node3D

## Анимация прицела вокруг круга вражеского отряда (M2.6, просьба автора).
##
## «Прицел — это перекрестие вокруг кружка вражеского отряда, которое два раза
## разъезжается-съезжается», длительность 1 секунда.
##
## Реализация: 4 «уголка» (внешние дуги), которые разъезжаются от центра цели и
## съезжаются обратно; за секунду проходят ДВА цикла. Живёт независимо от отряда:
## у каждого приказа атаки своя анимация.
##
## Косметика: на симуляцию не влияет.

const DURATION: float = 1.0
const CYCLES: int = 2

@export var color: Color = Color(1.0, 0.16, 0.10, 1.0)
## Длина плеча уголка в долях радиуса круга цели.
@export var arm_fraction: float = 0.55
## Толщина линии в долях радиуса.
@export var width_fraction: float = 0.10
@export var inner_scale: float = 0.85
@export var outer_scale: float = 1.55
@export var height: float = 0.25

var _segments: Array[MeshInstance3D] = []
var _elapsed: float = 0.0
var _radius: float = 1.0


func _ready() -> void:
	visible = false
	# Четыре уголка по углам: каждый — дуга под 90° (две линии под прямым углом).
	for index in range(4):
		var segment := MeshInstance3D.new()
		segment.name = "AimSegment%d" % index
		segment.mesh = _make_corner_mesh()
		segment.material_override = _make_material()
		segment.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(segment)
		_segments.append(segment)


## Запустить анимацию прицела вокруг цели с радиусом круга.
func play(center: Vector3, radius: float) -> void:
	position = Vector3(center.x, center.y + height, center.z)
	_radius = maxf(radius, 0.5)
	_elapsed = 0.0
	visible = true
	_update_pose(0.0)


## Тик анимации. По истечении DURATION — гаснет.
func _process(delta: float) -> void:
	if not visible:
		return
	_elapsed += delta
	if _elapsed >= DURATION:
		visible = false
		return
	_update_pose(_elapsed / DURATION)


func _update_pose(progress: float) -> void:
	# Два цикла «разъехался — съехался».
	var phase := fmod(progress * float(CYCLES), 1.0)
	# Треугольная волна 0 → 1 → 0 для плавного разъезда-съезда.
	var wave := 1.0 - absf(phase * 2.0 - 1.0)
	var scale := lerpf(inner_scale, outer_scale, wave)
	var fade := 1.0 - progress * 0.25

	# Размер уголка привязан к радиусу круга цели, иначе на большом отряде
	# перекрестие было бы точкой, а на маленьком — гигантским.
	var arm := maxf(_radius * arm_fraction, 0.5)
	var thickness := maxf(_radius * width_fraction, 0.12)
	# Меш-уголок единичный (плечо 1.0): масштабируем под радиус.
	var arm_scale := arm * (0.85 + 0.15 * wave)

	for index in range(_segments.size()):
		var segment := _segments[index]
		# Позиция уголка: по диагонали от центра.
		var angle := TAU * float(index) / 4.0 + PI / 4.0
		var distance := _radius * scale
		segment.position = Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
		segment.rotation = Vector3(0.0, -angle, 0.0)
		segment.scale = Vector3(arm_scale, 1.0, thickness / 0.22)
		var material := segment.material_override as StandardMaterial3D
		if material != null:
			var colour := color
			colour.a = color.a * fade
			material.albedo_color = colour


## Меш «уголка»: две линии под прямым углом (L-образная скоба), смотрит в +X/+Z.
## Единичный размер: плечо = 1.0, толщина = 0.22. Масштабируется под радиус цели.
func _make_corner_mesh() -> ArrayMesh:
	var arm := 1.0
	var w := 0.22
	var vertices := PackedVector3Array()
	# Горизонтальное плечо.
	_append_box(vertices, Vector3(0.0, 0.0, 0.0), Vector3(arm, 0.0, w))
	# Вертикальное плечо.
	_append_box(vertices, Vector3(0.0, 0.0, 0.0), Vector3(w, 0.0, arm))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Плоский прямоугольник на земле от `origin` с размером `size` (по X/Z).
func _append_box(vertices: PackedVector3Array, origin: Vector3, size: Vector3) -> void:
	var half_x := size.x * 0.5
	var half_z := size.z * 0.5
	# Смещение так, чтобы одна грань начиналась в origin (уголок).
	var cx := origin.x + half_x
	var cz := origin.z + half_z
	var y := origin.y
	var a := Vector3(cx - half_x, y, cz - half_z)
	var b := Vector3(cx + half_x, y, cz - half_z)
	var c := Vector3(cx + half_x, y, cz + half_z)
	var d := Vector3(cx - half_x, y, cz + half_z)
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	vertices.append(a)
	vertices.append(c)
	vertices.append(d)


func _make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.disable_receive_shadows = true
	return material
