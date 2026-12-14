class_name WeaponSet
extends RefCounted

## Вооружение ОТДЕЛЕНИЯ (MECHANICS §3a): у бойцов может быть разное оружие.
##
## Задача, которую задал автор: «эффективная дистанция считается по оружию с
## наименьшей дальностью стрельбы в отряде, НО пистолеты игнорируются; против
## танка считается только противотанковое оружие — винтовками танк не коррозируется».
##
## Поэтому здесь две независимые «дальности»:
## - effective_range_vs_infantry  — минимум по всем НЕ пистолетам;
## - effective_range_vs_vehicle   — минимум/максимум только по ОРУЖИЮ, способному
##   бить технику (tag anti_tank); если такого нет — отряд не может вести бой с танком.
##
## Все числа оружия — из data/weapons.json.

## Дальности по типам целей.
var range_vs_infantry: float = 0.0
var range_vs_vehicle: float = 0.0
## Есть ли оружие, способное бить технику.
var can_engage_vehicles: bool = false
## Оружие, участвующее в расчёте по пехоте (для логов/панели).
var infantry_weapon_ids: PackedStringArray = PackedStringArray()
var vehicle_weapon_ids: PackedStringArray = PackedStringArray()

## Отряды-заглушки: одно оружие = оружие отряда.
var primary: WeaponState


func setup_primary(weapon_def: Dictionary) -> void:
	primary = WeaponState.new()
	primary.setup(weapon_def)
	_recompute()


## Пересчитать дальности по набору оружия отряда.
## weapon_defs — массив словарей из data/weapons.json (по одному на оружие отряда).
func setup_from_list(weapon_defs: Array) -> void:
	infantry_weapon_ids.clear()
	vehicle_weapon_ids.clear()
	var min_infantry := INF
	var max_vehicle := 0.0
	var has_vehicle_weapon := false
	for entry in weapon_defs:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var definition: Dictionary = entry
		var tags: Array = _tags_of(definition)
		var range_m := float(definition.get("range", 0.0))
		var is_sidearm := tags.has("sidearm")
		var is_at := tags.has("anti_tank")
		if is_at:
			has_vehicle_weapon = true
			vehicle_weapon_ids.append(str(definition.get("id", "")))
			max_vehicle = maxf(max_vehicle, range_m)
		if not is_sidearm:
			min_infantry = minf(min_infantry, range_m)
			infantry_weapon_ids.append(str(definition.get("id", "")))
		if primary == null and not is_sidearm:
			primary = WeaponState.new()
			primary.setup(definition)

	range_vs_infantry = 0.0 if infantry_weapon_ids.is_empty() else min_infantry
	can_engage_vehicles = has_vehicle_weapon
	range_vs_vehicle = max_vehicle


func _recompute() -> void:
	if primary == null:
		return
	var tags := primary.tags
	infantry_weapon_ids = PackedStringArray()
	vehicle_weapon_ids = PackedStringArray()
	var is_sidearm := tags.has("sidearm")
	var is_at := tags.has("anti_tank")
	if not is_sidearm:
		range_vs_infantry = primary.range_m
		infantry_weapon_ids.append(primary.weapon_id)
	else:
		range_vs_infantry = 0.0
	can_engage_vehicles = is_at
	range_vs_vehicle = primary.range_m if is_at else 0.0
	if is_at:
		vehicle_weapon_ids.append(primary.weapon_id)


## Эффективная дистанция отряда против конкретного типа цели.
## target_kind: "infantry" | "vehicle"
func effective_range(target_kind: String) -> float:
	if target_kind == "vehicle":
		return range_vs_vehicle if can_engage_vehicles else 0.0
	return range_vs_infantry


## Может ли отряд вообще вести бой с целью этого типа.
func can_engage(target_kind: String) -> bool:
	if target_kind == "vehicle":
		return can_engage_vehicles
	return range_vs_infantry > 0.0


## Расстояние, на которое отряду стоит подойти, атакуя цель (двойной ПКМ).
## Берётся 90% эффективной дальности — чтобы отряд точно был в пределах огня,
## но не вплотную.
func approach_distance(target_kind: String) -> float:
	var limit := effective_range(target_kind)
	if limit <= 0.0:
		return 0.0
	return limit * 0.9


static func _tags_of(definition: Dictionary) -> Array:
	var tags: Variant = definition.get("tags", [])
	if typeof(tags) == TYPE_ARRAY:
		return tags
	return []
