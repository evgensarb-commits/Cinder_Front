class_name MapEdges
extends Node3D
## КРАЯ КАРТЫ (свой и вражеский): тонкая плоская полоса вдоль края карты на
## уровне земли, по всей ширине этой стороны.
##
## СТОРОНЫ — ДАННЫЕ карты (map.json в папке карты), НЕ константы кода:
##   • own_edge_side   — сторона СВОЕГО края;
##   • enemy_edge_side — сторона ВРАЖЕСКОГО края.
## Сторона хранится строкой: "south" / "north" / "west" / "east" (в данных карт
## полигона — "south" и "north"). Имён краёв (топонимов) здесь нет — только
## сторона, как и в данных.
##
## РИСУНОК: свой край — чередующиеся КРАСНЫЙ и ЧЁРНЫЙ отрезки, вражеский —
## чередующиеся СИНИЙ и БЕЛЫЙ. Отрезки одинаковой длины, идут вдоль края по всей
## его ширине. Новых текстур нет: цвет задаётся вершинами (vertex colors), меш
## собирается кодом. Физики и рейкастов нет: полоса — только визуал, сетку
## GridData не размечает и ничего не блокирует.
##
## Размер полосы и длина отрезков — КОНСТАНТЫ ЭТОГО ФАЙЛА (структурные числа
## рисунка, не баланс юнитов). Полоса лежит на земле: смещение GROUND_OFFSET_M
## вверх от плоскости y=0, чтобы не мерцать с рельефом.

## Ширина полосы вдоль края, м (поперёк — от края карты внутрь).
const STRIP_WIDTH_M := 4.0
## Длина одного отрезка вдоль края, м (отрезки чередуют два цвета).
const SEGMENT_LENGTH_M := 20.0
## Подъём полосы над землёй, м: рельеф — плоскость на y=0, полоса чуть выше,
## иначе на дальнем зуме цвета мерцают (z-fighting).
const GROUND_OFFSET_M := 0.02
## Цвета СВОЕГО края: чередуются красный и чёрный.
const OWN_EDGE_COLORS: Array[Color] = [
	Color(0.75, 0.10, 0.08, 1.0),
	Color(0.05, 0.05, 0.05, 1.0),
]
## Цвета ВРАЖЕСКОГО края: чередуются синий и белый.
const ENEMY_EDGE_COLORS: Array[Color] = [
	Color(0.12, 0.30, 0.78, 1.0),
	Color(0.92, 0.94, 0.96, 1.0),
]
## Стороны карты (те же строки, что в map.json).
const SIDE_SOUTH := "south"
const SIDE_NORTH := "north"
const SIDE_WEST := "west"
const SIDE_EAST := "east"
## Поля карты со сторонами краёв.
const OWN_SIDE_FIELD := "own_edge_side"
const ENEMY_SIDE_FIELD := "enemy_edge_side"
## Имя файла описания карты в папке карты (как у TestWalls).
const MAP_FILE := "map.json"

## Папка загруженной карты (res://maps/<имя>). Ставит battle.gd перед build().
var map_dir: String = ""
## Сторона карты, м (квадрат). Ставит battle.gd перед build().
var map_size: float = 0.0
## Кэш сторон из map.json: файл читается ОДИН раз, а не на каждый запрос кромки.
## nearest_edge_point зовётся из шага эвакуации каждый кадр — чтение файла в
## кадре было бы лишней работой. Кэшируется и пустой результат (предупреждение
## печатается один раз, а не в каждом кадре).
var _sides_cache: Dictionary = {}
var _sides_cached := false


func _ready() -> void:
	# Поиск узла по дереву — только по группе (её спрашивает контроллер отрядов,
	# см. ReinforcementController.own_edge_point).
	add_to_group("map_edges")
	build()


## Построить полосы краёв по данным карты. Идемпотентно: повторный вызов ничего
## не добавляет. Вызывается из _ready и из battle.gd (полоса появляется сразу,
## не дожидаясь первого кадра узла).
func build() -> void:
	if not get_children().is_empty():
		return
	var sides := _load_sides()
	if sides.is_empty():
		return
	var own := String(sides.get(OWN_SIDE_FIELD, ""))
	var enemy := String(sides.get(ENEMY_SIDE_FIELD, ""))
	if own != "":
		_add_strip("OwnEdge", own, OWN_EDGE_COLORS)
	if enemy != "":
		_add_strip("EnemyEdge", enemy, ENEMY_EDGE_COLORS)


## Мировая точка СЕРЕДИНЫ СВОЕГО края карты (y = 0) — та же сторона, что рисуется
## полосой своего края (OWN_EDGE_COLORS). Сторона — из данных карты
## (own_edge_side), координата строится ТОЙ ЖЕ логикой, что и полоса в _add_strip
## (начало края base плюс половина длины вдоль стороны), поэтому точка лежит ровно
## на линии нарисованной полосы. Карта не задана или сторона не распознана —
## Vector3.INF (вызывающий берёт запасной вариант).
func own_edge_point() -> Vector3:
	if map_dir.is_empty() or map_size <= 0.0:
		return Vector3.INF
	var sides := _load_sides()
	var side := String(sides.get(OWN_SIDE_FIELD, ""))
	var side_dir := _side_vector(side)
	if side_dir == Vector3.ZERO:
		return Vector3.INF
	var size := maxf(map_size, 0.0)
	# Та же геометрия, что у полосы: направление вдоль края и начало края в мире.
	var along := Vector3(1.0, 0.0, 0.0) if side_dir.z != 0.0 else Vector3(0.0, 0.0, 1.0)
	var base := Vector3.ZERO
	if side_dir.z < 0.0:
		base.z = size
	if side_dir.x > 0.0:
		base.x = size
	var point := base + along * (size * 0.5)
	point.y = 0.0
	return point


## БЛИЖАЙШАЯ к точке point точка КРОМКИ одной из сторон карты (y = 0) — та же
## линия, что у нарисованной полосы края: "south" — та же X и Z = 0, "north" —
## Z = map_size, "west" — X = 0, "east" — X = map_size. Вдоль кромки координата
## берётся у самой точки, координата поперёк — у кромки, поэтому отряд подходит к
## БЛИЖАЙШЕЙ к нему части кромки, а не к её середине. enemy = false — СВОЙ край
## (own_edge_side карты), true — ВРАЖЕСКИЙ (enemy_edge_side).
## inset — отступ от кромки ВНУТРЬ карты, м (0 — точка ровно на линии полосы):
## сторону карты знает только этот файл, поэтому и сдвиг внутрь считает он.
## Карта не задана или сторона не распознана — Vector3.INF (вызывающий берёт
## запасной вариант).
func nearest_edge_point(point: Vector3, enemy: bool = false, inset: float = 0.0) -> Vector3:
	if map_dir.is_empty() or map_size <= 0.0:
		return Vector3.INF
	var sides := _load_sides()
	var field := ENEMY_SIDE_FIELD if enemy else OWN_SIDE_FIELD
	var side := String(sides.get(field, ""))
	var size := maxf(map_size, 0.0)
	var depth := clampf(inset, 0.0, size)
	var result := Vector3(point.x, 0.0, point.z)
	match side:
		SIDE_SOUTH:
			result.z = depth
		SIDE_NORTH:
			result.z = size - depth
		SIDE_WEST:
			result.x = depth
		SIDE_EAST:
			result.x = size - depth
		_:
			return Vector3.INF
	return result


## Стороны краёв из map.json: {"own_edge_side": ..., "enemy_edge_side": ...}.
## Нет файла/полей — пустой словарь (полосы не рисуем, одно предупреждение).
## Результат КЭШИРУЕТСЯ (в т.ч. пустой): файл читается один раз, дальше запросы
## кромки (nearest_edge_point зовётся из шага эвакуации каждый кадр) берут стороны
## из памяти, и предупреждение печатается один раз, а не в каждом кадре.
func _load_sides() -> Dictionary:
	if _sides_cached:
		return _sides_cache
	_sides_cached = true
	if map_dir.is_empty():
		push_warning("MapEdges: не задана папка карты (map_dir) — края не рисуются")
		return {}
	var path := map_dir.path_join(MAP_FILE)
	if not FileAccess.file_exists(path):
		push_warning("MapEdges: нет описания карты '%s' — края не рисуются" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text) if text != "" else null
	if data == null or not (data is Dictionary):
		push_warning("MapEdges: описание карты '%s' не читается — края не рисуются" % path)
		return {}
	var dict: Dictionary = data
	var result := {}
	for field in [OWN_SIDE_FIELD, ENEMY_SIDE_FIELD]:
		var side := String(dict.get(field, "")).to_lower()
		if _side_vector(side) == Vector3.ZERO:
			push_warning("MapEdges: сторона '%s' в '%s' не распознана — полоса не рисуется" % [
				side, field])
			continue
		result[field] = side
	_sides_cache = result
	return result


## Единичный вектор стороны карты: "south" → +Z, "north" → −Z, "west" → −X,
## "east" → +X. Vector3.ZERO — сторона не распознана.
static func _side_vector(side: String) -> Vector3:
	match side:
		SIDE_SOUTH:
			return Vector3(0.0, 0.0, 1.0)
		SIDE_NORTH:
			return Vector3(0.0, 0.0, -1.0)
		SIDE_WEST:
			return Vector3(-1.0, 0.0, 0.0)
		SIDE_EAST:
			return Vector3(1.0, 0.0, 0.0)
	return Vector3.ZERO


## Полоса вдоль ОДНОЙ стороны: отрезки чередующихся цветов по всей ширине края.
## side — "south"/"north"/"west"/"east", colors — пара цветов (чётный/нечётный).
func _add_strip(node_name: String, side: String, colors: Array[Color]) -> void:
	var side_dir := _side_vector(side)
	if side_dir == Vector3.ZERO or colors.is_empty():
		return
	var size := maxf(map_size, 0.0)
	if size <= 0.0:
		push_warning("MapEdges: размер карты не задан — полоса '%s' не рисуется" % side)
		return
	# Полоса идёт ПОПЕРЁК оси края: у южного/северного края — вдоль X, у
	# западного/восточного — вдоль Z. Начало — угол карты (0,0).
	var along := Vector3(1.0, 0.0, 0.0) if side_dir.z != 0.0 else Vector3(0.0, 0.0, 1.0)
	# Край карты в мире: юг/запад — от 0, север/восток — от size.
	var base := Vector3.ZERO
	if side_dir.z < 0.0:
		base.z = size
	if side_dir.x > 0.0:
		base.x = size
	# Поперёк — внутрь карты (против направления стороны).
	var inward := -side_dir
	var segment := maxf(SEGMENT_LENGTH_M, 0.001)
	var width := maxf(STRIP_WIDTH_M, 0.001)

	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var travelled := 0.0
	var index := 0
	while travelled < size:
		var length := minf(segment, size - travelled)
		var color: Color = colors[index % colors.size()]
		var near_a := base + along * travelled
		var near_b := base + along * (travelled + length)
		var far_a := near_a + inward * width
		var far_b := near_b + inward * width
		_add_quad(tool, near_a, near_b, far_b, far_a, color)
		travelled += length
		index += 1

	var mesh := tool.commit()
	var material := StandardMaterial3D.new()
	# Плоская полоса на земле: без освещения, цвет — из вершин, видна с двух сторон.
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, material)

	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = Vector3(0.0, GROUND_OFFSET_M, 0.0)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


## Четырёхугольник (два треугольника) с ОДНИМ цветом на все вершины. Точки —
## мировые координаты плоскости XZ (y = 0).
static func _add_quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, color: Color) -> void:
	for point in [a, b, c, a, c, d]:
		tool.set_color(color)
		tool.add_vertex(Vector3(point.x, 0.0, point.z))
