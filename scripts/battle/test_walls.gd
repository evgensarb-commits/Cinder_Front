class_name TestWalls
extends Node3D
## Юнит-1 — три стены-заглушки на боевой карте (уровень, не баланс).
##
## Каждая стена = узел GridObstacle (группа "grid_obstacles") с меш-боксом
## (MeshInstance3D), коллайдером (BoxShape3D) и разметкой сетки (stamp_grid).
## Координаты и размеры — константы ЭТОГО файла: это геометрия уровня, а не
## числа юнитов/оружия (те живут в данных по фракциям).
##
## Стены стоят на открытых местах недалеко от центра карты: стартовая камера
## фокусируется на центре карты (дистанция 700 м), поэтому стены видны сразу.
##
## Юнит-2 — проверочные препятствия для обхода: стена длиной 200 м и простой
## лабиринт из трёх поворотов (зигзаг из четырёх отрезков). Три прежние стены
## оставлены как были.

## Высота стен, м (все одинаковые — читаются как одна система).
const WALL_HEIGHT := 3.0
## Числовой id объектов в клетках сетки (разный, чтобы не сливались).
const WALL_OBJECT_IDS: Array[int] = [11, 12, 13]
## Центры стен в мировых координатах (карта 2×2 км, центр — 1000, 1000).
const WALL_CENTERS: Array[Vector3] = [
	Vector3(970.0, 0.0, 992.0),
	Vector3(1030.0, 0.0, 992.0),
	Vector3(1000.0, 0.0, 1032.0),
]
## Габариты стен (X, Z), м.
## Юнит-2: ограничение «не длиннее ~24 м» снято — окно поиска в GridData теперь
## растягивается по габаритам задетых препятствий, поэтому обходится стена
## любой длины (см. EXTRA_WALLS: стена 200 м).
const WALL_SIZES: Array[Vector2] = [
	Vector2(12.0, 3.0),
	Vector2(12.0, 3.0),
	Vector2(3.0, 12.0),
]
## Поворот вокруг Y, градусы.
const WALL_ROTATIONS_DEG: Array[float] = [0.0, 0.0, 0.0]

## Юнит-2: проверочные препятствия (центр в мире, габарит X×Z в метрах,
## поворот вокруг Y в градусах). Стена 200 м — по оси X южнее прежних стен;
## лабиринт — зигзаг с тремя поворотами восточнее.
const EXTRA_WALLS: Array[Dictionary] = [
	# Стена длиной 200 м.
	{"center": Vector3(1000.0, 0.0, 1090.0), "size": Vector2(200.0, 4.0), "rotation_deg": 0.0,
		"object_id": 21},
	# Лабиринт из трёх поворотов (зигзаг): 4 отрезка, 3 поворота.
	{"center": Vector3(1180.0, 0.0, 980.0), "size": Vector2(80.0, 4.0), "rotation_deg": 0.0,
		"object_id": 22},
	{"center": Vector3(1218.0, 0.0, 1000.0), "size": Vector2(4.0, 44.0), "rotation_deg": 0.0,
		"object_id": 23},
	{"center": Vector3(1258.0, 0.0, 1020.0), "size": Vector2(80.0, 4.0), "rotation_deg": 0.0,
		"object_id": 24},
	{"center": Vector3(1296.0, 0.0, 1040.0), "size": Vector2(4.0, 44.0), "rotation_deg": 0.0,
		"object_id": 25},
]


func _ready() -> void:
	build()


## Построить стены. Идемпотентно: повторный вызов ничего не добавляет.
## Вызывается из _ready и (для разметки сетки до первого кадра) из battle.gd.
func build() -> void:
	if not get_children().is_empty():
		return
	for index in range(WALL_CENTERS.size()):
		_build_wall(index)
	for index in range(EXTRA_WALLS.size()):
		_build_extra_wall(index)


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


func _build_wall(index: int) -> void:
	var size := WALL_SIZES[index]
	var center := WALL_CENTERS[index]
	var rotation := deg_to_rad(WALL_ROTATIONS_DEG[index])
	_spawn_wall("TestWall_%d" % (index + 1), center, size,
		rotation, WALL_OBJECT_IDS[index])


## Юнит-2: проверочная стена (стена 200 м / отрезки лабиринта).
func _build_extra_wall(index: int) -> void:
	var entry: Dictionary = EXTRA_WALLS[index]
	var name_prefix := "LongWall" if index == 0 else "Maze_%d" % index
	_spawn_wall(
		name_prefix,
		entry.get("center", Vector3.ZERO),
		entry.get("size", Vector2.ONE),
		deg_to_rad(float(entry.get("rotation_deg", 0.0))),
		int(entry.get("object_id", 0)))


func _spawn_wall(
		node_name: String, center: Vector3, size: Vector2,
		rotation: float, object_id: int) -> void:
	var wall := GridObstacle.new()
	wall.name = node_name
	wall.object_id = object_id
	wall.block_move = true
	wall.block_sight = true
	# Стены-заглушки укрытия не дают: укрытия — отдельная система.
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
