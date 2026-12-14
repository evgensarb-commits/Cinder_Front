class_name DataLoader
extends RefCounted

## Загрузка data/*.json (CONCEPT.md §11 — «данные вместо кода»).
## Числа юнитов/оружия живут в JSON, код их только читает.


const GRID_PATH := "res://data/grid.json"
const SOLDIERS_PATH := "res://data/soldiers.json"
const SQUADS_PATH := "res://data/squads.json"
const WEAPONS_PATH := "res://data/weapons.json"
const STRUCTURES_PATH := "res://data/structures.json"
const TARGETS_PATH := "res://data/target_dummy.json"
const COVERS_PATH := "res://data/cover.json"


## Читает JSON-объект. При ошибке пишет в лог и возвращает пустой словарь.
static func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataLoader: файл не найден — %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("DataLoader: пустой файл — %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("DataLoader: ожидался JSON-объект — %s" % path)
		return {}
	return parsed


## Конфиг сетки (M2.0): width/height/cell_size/origin из data/grid.json.
static func load_grid_config(path: String = GRID_PATH) -> Dictionary:
	return load_json(path)


## id -> словарь. Ожидает массив под указанным ключом.
static func _load_indexed(path: String, root_key: String) -> Dictionary:
	var root := load_json(path)
	var result: Dictionary = {}
	var list: Variant = root.get(root_key, [])
	if typeof(list) != TYPE_ARRAY:
		return result
	for entry in list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = entry
		var id := str(item.get("id", ""))
		if id.is_empty():
			push_warning("DataLoader: запись без id пропущена в %s" % path)
			continue
		result[id] = item
	return result


## id бойца -> словарь бойца (MECHANICS.md §11 — Soldier).
static func load_soldiers(path: String = SOLDIERS_PATH) -> Dictionary:
	return _load_indexed(path, "soldiers")


## id отделения -> словарь отделения (MECHANICS.md §11 — Squad).
static func load_squads(path: String = SQUADS_PATH) -> Dictionary:
	return _load_indexed(path, "squads")


## id оружия -> словарь оружия (MECHANICS.md §11 — Weapon, M2.2/M2.3).
static func load_weapons(path: String = WEAPONS_PATH) -> Dictionary:
	return _load_indexed(path, "weapons")


## id строения -> словарь строения (пополнение БК, M2.3).
static func load_structures(path: String = STRUCTURES_PATH) -> Dictionary:
	return _load_indexed(path, "structures")


## POLY-1.0: id типа укрытия -> словарь (MECHANICS «Укрытия» §9).
static func load_covers(path: String = COVERS_PATH) -> Dictionary:
	return _load_indexed(path, "covers")


## Отряды-заглушки для обнаружения/атаки (M2.1): {squads: [...], soldiers: [...]}.
## Возвращает {"squads": Dictionary id->def, "soldiers": Dictionary id->def}.
static func load_targets(path: String = TARGETS_PATH) -> Dictionary:
	var root := load_json(path)
	var squads: Dictionary = {}
	var soldiers: Dictionary = {}
	var squad_list: Variant = root.get("targets", [])
	if typeof(squad_list) == TYPE_ARRAY:
		for entry in squad_list:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = entry
			var id := str(item.get("id", ""))
			if not id.is_empty():
				squads[id] = item
	var soldier_list: Variant = root.get("soldiers", [])
	if typeof(soldier_list) == TYPE_ARRAY:
		for entry in soldier_list:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = entry
			var id := str(item.get("id", ""))
			if not id.is_empty():
				soldiers[id] = item
	return {"squads": squads, "soldiers": soldiers}
