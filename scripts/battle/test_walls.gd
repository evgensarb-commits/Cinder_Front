class_name TestWalls
extends Node3D
## Стены испытательного полигона: скрипт только СТРОИТ их по описанию карты.
##
## Геометрия стен — данные карты (map.json в папке карты), а не константы кода:
## центр в мире, габарит X×Z в метрах и поворот вокруг Y. Общая для всех стен
## высота остаётся здесь (WALL_HEIGHT) — это свойство строителя, не карты.
##
## Каждая стена = узел GridObstacle (группа "grid_obstacles") с меш-боксом
## (MeshInstance3D), коллайдером (BoxShape3D) и разметкой сетки (stamp_grid).
## Стены блокируют движение и обзор, укрытий не дают.
##
## Путь к папке карты задаёт battle.gd свойством map_dir ДО build().
## Нет файла карты или нет поля "walls" — стен не ставим (одно предупреждение
## на недоступный файл).
##
## Имена узлов — по порядку записей: Wall_1, Wall_2, ... Числовые id объектов в
## сетке раздаются по порядку начиная с WALL_OBJECT_ID_BASE (11), чтобы соседние
## стены не сливались в сетке.

## Высота стен, м (все одинаковые — читаются как одна система).
const WALL_HEIGHT := 3.0
## Имя файла описания карты в папке карты.
const MAP_FILE := "map.json"
## Первый числовой id объектов в клетках сетки (дальше по порядку: 11, 12, 13...).
const WALL_OBJECT_ID_BASE := 11

## Папка загруженной карты (res://maps/<имя>). Ставит battle.gd перед build().
var map_dir: String = ""


func _ready() -> void:
	build()


## Построить стены по данным карты. Идемпотентно: повторный вызов ничего не
## добавляет. Вызывается из _ready и (для разметки сетки до первого кадра) из
## battle.gd.
func build() -> void:
	if not get_children().is_empty():
		return
	var walls := _load_walls()
	for index in range(walls.size()):
		_build_wall(index, walls[index])


## Список стен из map.json: каждая запись — {"center": Vector3, "size": Vector2,
## "rotation_deg": float}. Нет файла/поля/записей — пустой список.
func _load_walls() -> Array[Dictionary]:
	var walls: Array[Dictionary] = []
	if map_dir.is_empty():
		push_warning("TestWalls: не задана папка карты (map_dir) — стены не строятся")
		return walls
	var path := map_dir.path_join(MAP_FILE)
	if not FileAccess.file_exists(path):
		push_warning("TestWalls: нет описания карты '%s' — стены не строятся" % path)
		return walls
	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text) if text != "" else null
	if data == null or not (data is Dictionary):
		push_warning("TestWalls: описание карты '%s' не читается — стены не строятся" % path)
		return walls
	var raw = (data as Dictionary).get("walls", null)
	if not (raw is Array):
		return walls
	for entry in (raw as Array):
		if not (entry is Dictionary):
			continue
		var entry_dict: Dictionary = entry
		var center_raw = entry_dict.get("center", null)
		var size_raw = entry_dict.get("size", null)
		if not (center_raw is Array) or not (size_raw is Array):
			continue
		var c: Array = center_raw
		var s: Array = size_raw
		if c.size() < 3 or s.size() < 2:
			continue
		walls.append({
			"center": Vector3(float(c[0]), float(c[1]), float(c[2])),
			"size": Vector2(float(s[0]), float(s[1])),
			"rotation_deg": float(entry_dict.get("rotation_deg", 0.0)),
		})
	return walls


## Разметить сетку по СВОИМ стенам и вернуть число размеченных объектов.
## Основной путь разметки — по группе "grid_obstacles";
## этот метод — гарантия, что стены попали в сетку, даже если узел создан до
## входа в дерево и группа ещё не зарегистрирована.
func stamp_grid(grid: GridData) -> int:
	if grid == null:
		return 0
	var stamped := 0
	for child in get_children():
		var obstacle := child as GridObstacle
		if obstacle == null:
			continue
		obstacle.stamp_grid(grid)
		stamped += 1
	return stamped


func _build_wall(index: int, entry: Dictionary) -> void:
	_spawn_wall(
		"Wall_%d" % (index + 1),
		entry.get("center", Vector3.ZERO),
		entry.get("size", Vector2.ONE),
		deg_to_rad(float(entry.get("rotation_deg", 0.0))),
		WALL_OBJECT_ID_BASE + index)


func _spawn_wall(
		node_name: String, center: Vector3, size: Vector2,
		rotation: float, object_id: int) -> void:
	var wall := GridObstacle.new()
	wall.name = node_name
	wall.object_id = object_id
	wall.block_move = true
	wall.block_sight = true
	# Стены полигона укрытия не дают: укрытия — отдельная система.
	wall.cover_bonus = 0.0
	wall.cover_margin = 0.0
	wall.position = Vector3(center.x, WALL_HEIGHT * 0.5, center.z)
	wall.rotation.y = rotation
	add_child(wall)
	# Группа нужна разметке сетки (battle.gd идёт по узлам группы). Узел создан
	# кодом, но уже внутри дерева (стены добавляются в мир до разметки).
	wall.add_to_group("grid_obstacles")

	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, WALL_HEIGHT, size.y)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.40, 0.34, 1.0)
	material.roughness = 0.95
	mesh.material = material
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	mesh_instance.mesh = mesh
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wall.add_child(mesh_instance)

	# Коллайдер задаёт габарит разметки сетки (GridObstacle читает BoxShape3D).
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, WALL_HEIGHT, size.y)
	var collider := CollisionShape3D.new()
	collider.name = "Collider"
	collider.shape = shape
	wall.add_child(collider)
