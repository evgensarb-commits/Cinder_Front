class_name GridObstacle
extends StaticBody3D

## Авторский объект, который размечает сетку карты (MECHANICS.md §2a, §6, §7).
##
## Геометрия и коллизия задаются в сцене (MeshInstance3D + CollisionShape3D).
## Разметка берётся по фактическому размеру BoxShape3D — размер меша и коллайдера
## не могут разъехаться с сеткой.
## Узел должен быть в группе "grid_obstacles" (TestPolygon размечает по группе).

## Числовой id объекта в клетках сетки (0 — не писать).
@export var object_id: int = 0
@export var block_move: bool = true
@export var block_sight: bool = true
## Бонус укрытия в клетках вокруг объекта (0 — укрытия нет).
@export var cover_bonus: float = 0.5
## Ширина cover-зоны за габаритом объекта, м.
@export var cover_margin: float = 2.0
## Явный габарит (XZ), м. Если задан (не нулевой) — берётся вместо поиска
## BoxShape3D среди детей. Нужно, когда узел разметки создаётся кодом и
## коллайдер лежит не у него, а у родителя (POLY-1: CoverPark).
@export var explicit_size: Vector3 = Vector3.ZERO


func stamp_grid(grid: GridData) -> void:
	if grid == null:
		push_warning("GridObstacle '%s': не передан GridData" % name)
		return
	var box := explicit_size if explicit_size.x > 0.0 and explicit_size.z > 0.0 \
		else collision_box_size()
	if box.x <= 0.0 or box.z <= 0.0:
		push_warning("GridObstacle '%s': нет габарита (ни explicit_size, ни BoxShape3D)" % name)
		return
	grid.mark_oriented_box(
		global_position,
		Vector2(box.x, box.z) * 0.5,
		global_rotation.y,
		block_move,
		block_sight,
		cover_bonus,
		cover_margin,
		object_id
	)


## Габарит коллайдера. Считаем, что CollisionShape3D не масштабируется (масштаб — на меше).
func collision_box_size() -> Vector3:
	for child in get_children():
		var shape_node := child as CollisionShape3D
		if shape_node == null:
			continue
		var box_shape := shape_node.shape as BoxShape3D
		if box_shape != null:
			return box_shape.size
	return Vector3.ZERO
