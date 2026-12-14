class_name SupplyPoint
extends Node3D

## M2.3 — точка пополнения БК (MECHANICS §3b). Placeholder-строение снабжения.
## Медики НЕ пополняют БК; это именно строение.
##
## Числа (радиус, скорость выдачи) задаются из data/structures.json.

## Радиус выдачи, м.
@export var supply_radius: float = 8.0
## Патронов в секунду.
@export var ammo_per_second: float = 40.0
@export var structure_id: String = "supply_depot"


func apply_config(config: Dictionary) -> void:
	structure_id = str(config.get("id", structure_id))
	supply_radius = maxf(float(config.get("supply_radius", supply_radius)), 0.1)
	ammo_per_second = maxf(float(config.get("ammoPerSecond", ammo_per_second)), 0.0)


func is_in_range(point: Vector3) -> bool:
	var delta := Vector2(point.x - global_position.x, point.z - global_position.z)
	return delta.length() <= supply_radius
