class_name DataLoader
extends RefCounted

## Загрузка data/*.json (CONCEPT.md §11 — «данные вместо кода»).
## Числа юнитов/оружия живут в JSON, код их только читает.


const GRID_PATH := "res://data/grid.json"
## Юнит-2: данные отделения живут по фракциям: фракция → род войск → тип отделения.
## В папке только числа; код механики — в scripts/.
## ЧИСТКА ДАННЫХ: один отряд = один файл. Карточка отряда (со встроенным
## ростером "soldiers") лежит рядом с weapons.json и читается load_squads(папка).
const SQUAD_DATA_DIR := "res://data/nsr/infantry/rifle_squad"
## ОБЩИЕ КАРТОЧКИ ОРУЖИЯ: одна папка на все фракции, один файл = один ствол.
## Файлы-справки (имя начинается с "_", например _meta.json) код не читает.
const WEAPONS_DIR := "res://data/weapons"
const STRUCTURES_PATH := "res://data/structures.json"
const COVERS_PATH := "res://data/cover.json"
## Общие правила боя (пробитие брони): шаг/пол/кап множителя урона.
const COMBAT_PATH := "res://data/combat.json"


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


## Общие правила боя (пробитие брони) из data/combat.json:
## armor_step / armor_min_floor / armor_max_cap. Числа — только здесь.
static func load_combat_config(path: String = COMBAT_PATH) -> Dictionary:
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


## id отделения -> словарь отделения (MECHANICS.md §11 — Squad).
## ЧИСТКА ДАННЫХ: path — ПАПКА фракции. Один отряд = один файл: читаются все
## *.json в папке, КРОМЕ weapons.json (это карточки оружия, не отряды).
## Файл без "id" — push_warning и пропуск; пустой/битый JSON — через load_json.
static func load_squads(path: String = SQUAD_DATA_DIR) -> Dictionary:
	var result: Dictionary = {}
	var dir := DirAccess.open(path)
	if dir == null:
		push_warning("DataLoader: папка отрядов не найдена — %s" % path)
		return result
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		if file_name == "weapons.json":
			continue
		var file_path := path.path_join(file_name)
		var item := load_json(file_path)
		if item.is_empty():
			continue
		var id := str(item.get("id", ""))
		if id.is_empty():
			push_warning("DataLoader: карточка отряда без id пропущена в %s" % file_path)
			continue
		result[id] = item
	return result


## id оружия -> словарь оружия (MECHANICS.md §11 — Weapon, M2.2/M2.3).
## ЧИТАЕТ ВСЮ папку data/weapons/: один файл = один ствол (один объект оружия,
## не массив). Файлы-справки "_*.json" (_meta.json) пропускаются. Файл без "id" —
## push_warning и пропуск; пустой/битый JSON — через load_json.
static func load_weapons() -> Dictionary:
	var result: Dictionary = {}
	var dir := DirAccess.open(WEAPONS_DIR)
	if dir == null:
		push_warning("DataLoader: папка оружия не найдена — %s" % WEAPONS_DIR)
		return result
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		if file_name.begins_with("_"):
			continue
		var file_path := WEAPONS_DIR.path_join(file_name)
		var item := load_json(file_path)
		if item.is_empty():
			continue
		var id := str(item.get("id", ""))
		if id.is_empty():
			push_warning("DataLoader: карточка оружия без id пропущена в %s" % file_path)
			continue
		result[id] = item
	return result


## id строения -> словарь строения (пополнение БК, M2.3).
static func load_structures(path: String = STRUCTURES_PATH) -> Dictionary:
	return _load_indexed(path, "structures")


## POLY-1.0: id типа укрытия -> словарь (MECHANICS «Укрытия» §9).
static func load_covers(path: String = COVERS_PATH) -> Dictionary:
	return _load_indexed(path, "covers")


## Отряды-заглушки для обнаружения/атаки (M2.1) убраны: файл-мишень
## data/target_dummy.json удалён вместе с тестовым полигоном (Юнит-2).
