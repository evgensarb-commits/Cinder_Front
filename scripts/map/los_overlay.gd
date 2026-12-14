class_name LosOverlay
extends Node3D

## Debug-оверлей видимости отделения (MECHANICS §2, патч 1: §2b п.1).
##
## ВАЖНО ПО ПЕРФУ (гейт M2.0): полный пересчёт всех клеток радиуса — ДОРОГО и
## используется ТОЛЬКО как отладка, не в бою. Поэтому пересчёт ТРОТТЛИРОВАН:
## за один тик обрабатывается ограниченный бюджет клеток, и меш достраивается
## кусками. Амортизированная стоимость ≤ overlay_budget_ms на кадр.
##
## Боевая симуляция видимость тут НЕ берёт: обнаружение идёт по кандидатам
## (CombatDirector), а не по этому оверлею.

@export var grid: GridData
@export var visible_color: Color = Color(0.30, 0.86, 0.40, 0.30)
@export var blocked_color: Color = Color(0.62, 0.14, 0.14, 0.22)
@export var fill_height: float = 0.06
## Бюджет пересчёта на кадр, мс (гейт M2.0: амортизированно ≤2 мс/кадр).
@export var overlay_budget_ms: float = 2.0
## Сколько клеток максимум обрабатывать за кадр (страховка поверх бюджета).
@export var cells_per_frame: int = 160

## Отделение, для которого считаем обзор. Ставится из TestPolygon.
var squad: Squad

var _mesh_instance: MeshInstance3D
# Очередь клеток, ещё не обработанных в текущем проходе.
var _pending: Array[Vector2i] = []
var _vertices: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()
var _from_cell: Vector2i = Vector2i.ZERO
var _radius: float = 0.0
var _building: bool = false
# Замеры для отчёта.
var last_frame_ms: float = 0.0
var total_ms: float = 0.0
var total_frames: int = 0


func _ready() -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "LosMesh"
	_mesh_instance.material_override = _make_material()
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)
	visible = false


func _process(_delta: float) -> void:
	# Инкрементальная достройка меша — только пока оверлей включён.
	if not visible or not _building:
		return
	_step_build()


func set_enabled(enabled: bool) -> void:
	if enabled:
		begin_rebuild()
	else:
		_building = false
	visible = enabled


func toggle() -> bool:
	set_enabled(not visible)
	return visible


## Начать (пере)построение оверлея. Дешёвая операция: только ставит очередь клеток.
func begin_rebuild() -> void:
	if grid == null or squad == null:
		return
	_from_cell = grid.world_to_cell(squad.get_footprint_center())
	_radius = squad.view_radius
	_pending = grid.cells_in_radius(squad.get_footprint_center(), _radius)
	_vertices.clear()
	_colors.clear()
	_building = true
	_mesh_instance.mesh = ArrayMesh.new()


## Совместимость с M1-интерфейсом: «пересчитать сейчас» → начать пересборку.
func refresh() -> void:
	begin_rebuild()


## Достроить оверлей полностью (для тестов и самопроверки).
func rebuild_blocking() -> void:
	begin_rebuild()
	var guard := 0
	while _building and guard < 10000:
		_step_build(false)
		guard += 1


## Сколько клеток видно (по текущему состоянию сетки) — для лога/тестов.
func count_visible() -> int:
	if grid == null or squad == null:
		return 0
	var from_cell := grid.world_to_cell(squad.get_footprint_center())
	var visible_count := 0
	for cell in grid.cells_in_radius(squad.get_footprint_center(), squad.view_radius):
		if grid.line_clear(from_cell, cell):
			visible_count += 1
	return visible_count


## Обработать порцию клеток в пределах бюджета. true — проход завершён.
func _step_build(budgeted: bool = true) -> bool:
	if not _building:
		return true
	var started := Time.get_ticks_usec()
	var processed := 0
	while not _pending.is_empty():
		# Бюджет проверяем ДО добавления клетки (каждая клетка = ~24 вершины + LOS-проход),
		# иначе последняя клетка в пачке может выйти за бюджет.
		if budgeted and processed > 0:
			var spent_ms := (Time.get_ticks_usec() - started) / 1000.0
			if spent_ms >= overlay_budget_ms or processed >= cells_per_frame:
				break
		var cell: Vector2i = _pending.pop_back()
		_append_cell(cell)
		processed += 1
	if _pending.is_empty():
		_building = false
		_finish_mesh()
	var frame_ms := (Time.get_ticks_usec() - started) / 1000.0
	last_frame_ms = frame_ms
	total_ms += frame_ms
	total_frames += 1
	return not _building


func _append_cell(cell: Vector2i) -> void:
	var is_visible := grid.line_clear(_from_cell, cell)
	var color := visible_color if is_visible else blocked_color
	var half := grid.cell_size * 0.5
	var y := grid.origin.y + fill_height
	var center := grid.cell_center(cell)
	var a := Vector3(center.x - half, y, center.z - half)
	var b := Vector3(center.x + half, y, center.z - half)
	var c := Vector3(center.x + half, y, center.z + half)
	var d := Vector3(center.x - half, y, center.z + half)
	_append_quad(_vertices, _colors, a, b, c, d, color)


func _finish_mesh() -> void:
	var mesh := ArrayMesh.new()
	if not _vertices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices
		arrays[Mesh.ARRAY_COLOR] = _colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_instance.mesh = mesh


## Идёт ли сейчас инкрементальная достройка меша.
func is_building() -> bool:
	return _building


## Средняя стоимость кадра сборки, мс.
func average_frame_ms() -> float:
	if total_frames <= 0:
		return 0.0
	return total_ms / float(total_frames)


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


func _make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	return material
