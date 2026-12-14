class_name GridOverlay
extends Node3D

## Debug-оверлей сетки (TESTS.md — «Debug-оверлей сетки: показать blockSight/coverBonus/
## smokeDensity по клеткам»).
##
## Рисует ОДИН ArrayMesh (2 поверхности: заливка клеток + линии сетки) —
## не по ноде на клетку. Пересборка только при включении/refresh, не каждый кадр.

## Цвета состояний клетки (по приоритету: blockMove > blockSight > cover > smoke).
@export var block_move_color: Color = Color(0.85, 0.13, 0.13)
@export var block_sight_color: Color = Color(0.95, 0.55, 0.10)
@export var cover_color: Color = Color(0.20, 0.80, 0.32)
@export var smoke_color: Color = Color(0.72, 0.74, 0.80)
@export var line_color: Color = Color(0.08, 0.08, 0.08, 0.30)
@export var fill_alpha: float = 0.45
@export var fill_height: float = 0.05
@export var line_height: float = 0.07
@export var grid: GridData

var _mesh_instance: MeshInstance3D
var _built := false


func _ready() -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "OverlayMesh"
	_mesh_instance.material_override = _make_material()
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)
	visible = false


func set_enabled(enabled: bool) -> void:
	if enabled and not _built:
		rebuild()
	visible = enabled


func toggle() -> bool:
	set_enabled(not visible)
	return visible


## Пересобрать меш из текущего состояния сетки.
func rebuild() -> void:
	if _mesh_instance == null:
		return
	if grid == null:
		push_warning("GridOverlay: grid не назначен")
		return
	_mesh_instance.mesh = _build_mesh()
	_built = true


func _build_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var fill := _build_fill_arrays()
	if fill[Mesh.ARRAY_VERTEX] != null and not (fill[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fill)
	var lines := _build_line_arrays()
	if lines[Mesh.ARRAY_VERTEX] != null and not (lines[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, lines)
	return mesh


func _build_fill_arrays() -> Array:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var half := grid.cell_size * 0.5
	var y := grid.origin.y + fill_height

	# Обходим ТОЛЬКО размеченные клетки (через чанки). На карте 10×10 км
	# полный перебор 400 млн клеток невозможен, а размечено ~0.002% площади.
	for cell in grid.iter_marked_cells():
		var color := _cell_color(cell)
		var center := grid.cell_center(cell)
		var a := Vector3(center.x - half, y, center.z - half)
		var b := Vector3(center.x + half, y, center.z - half)
		var c := Vector3(center.x + half, y, center.z + half)
		var d := Vector3(center.x - half, y, center.z + half)
		_append_quad(vertices, colors, a, b, c, d, color)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	return arrays


## Сетка линий рисуется ТОЛЬКО вокруг размеченных областей, с шагом,
## иначе 20 000 линий на 10 км карте — это неподъёмно и нечитаемо.
func _build_line_arrays() -> Array:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var y := grid.origin.y + line_height
	var size := grid.cell_size
	var marked := grid.iter_marked_cells()
	if marked.is_empty():
		var arrays_empty := []
		arrays_empty.resize(Mesh.ARRAY_MAX)
		arrays_empty[Mesh.ARRAY_VERTEX] = vertices
		arrays_empty[Mesh.ARRAY_COLOR] = colors
		return arrays_empty

	# Границы размеченной области.
	var min_x := marked[0].x
	var max_x := marked[0].x
	var min_z := marked[0].y
	var max_z := marked[0].y
	for cell in marked:
		min_x = mini(min_x, cell.x)
		max_x = maxi(max_x, cell.x)
		min_z = mini(min_z, cell.y)
		max_z = maxi(max_z, cell.y)
	# Запас в 2 клетки и шаг линии, чтобы линий было не больше ~200 на ось.
	var pad := 2
	min_x -= pad
	min_z -= pad
	max_x += pad
	max_z += pad
	var span_x := max_x - min_x
	var span_z := max_z - min_z
	var step := maxi(1, ceili(float(maxi(span_x, span_z)) / 200.0))

	var x_start := grid.origin.x + float(min_x) * size
	var x_end := grid.origin.x + float(max_x + 1) * size
	var z_start := grid.origin.z + float(min_z) * size
	var z_end := grid.origin.z + float(max_z + 1) * size

	var cx := min_x
	while cx <= max_x + 1:
		var x := grid.origin.x + float(cx) * size
		_append_line(vertices, colors, Vector3(x, y, z_start), Vector3(x, y, z_end), line_color)
		cx += step
	var cz := min_z
	while cz <= max_z + 1:
		var z := grid.origin.z + float(cz) * size
		_append_line(vertices, colors, Vector3(x_start, y, z), Vector3(x_end, y, z), line_color)
		cz += step

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	return arrays


func _cell_color(cell: Vector2i) -> Color:
	if grid.is_block_move(cell):
		return Color(block_move_color.r, block_move_color.g, block_move_color.b, fill_alpha)
	if grid.is_block_sight(cell):
		return Color(block_sight_color.r, block_sight_color.g, block_sight_color.b, fill_alpha)
	if grid.get_cover_bonus(cell) > 0.0:
		return Color(cover_color.r, cover_color.g, cover_color.b, fill_alpha * 0.85)
	return Color(smoke_color.r, smoke_color.g, smoke_color.b, fill_alpha)


func _append_quad(
		vertices: PackedVector3Array,
		colors: PackedColorArray,
		a: Vector3,
		b: Vector3,
		c: Vector3,
		d: Vector3,
		color: Color
) -> void:
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	vertices.append(a)
	vertices.append(c)
	vertices.append(d)
	for _i in range(6):
		colors.append(color)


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


func _make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	# ПОЧЕМУ ОВЕРЛЕЙ РИСУЕТСЯ ПОВЕРХ ВСЕГО (no_depth_test = true):
	# заливка клетки лежит на земле (y=0), но клетки blockMove/blockSight — это ровно те
	# клетки, ВНУТРИ которых стоит геометрия руины/базы. С проверкой глубины заливка
	# оказывается внутри бокса и её не видно — то есть отладочная разметка «пропадает»
	# именно на препятствиях, ради которых её и включают.
	# Поэтому слой намеренно игнорирует глубину и рисуется как схема поверх мира:
	# красные/оранжевые клетки читаются насквозь через руины. Это debug-слой (F3),
	# не игровой рендер; объекты не «под сеткой» — сетка просто не скрывается ими.
	material.no_depth_test = true
	material.render_priority = 1
	return material
