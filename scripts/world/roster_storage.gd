class_name RosterStorage
extends RefCounted
## Сохранение/загрузка ростера ArmyRoster в JSON-файл в user://rosters.
##
## Формат файла: {"name", "limit", "alliance", "side", "core", "support", "player", "enemy"};
## alliance/side — альянс и сторона ростера; core/support — основа и усиление
## боевого состава (id батальонов из data/battalions.json);
## player/enemy — массивы записей стороны ({"base_id": String, "loadout": Dictionary}).
## Записи формирований — те же поля плюс "formation": true, "units": [String, ...]
## и "loadouts": [Dictionary, ...]: массив "loadouts" (закачка юнита каждой ячейки)
## хранится внутри записи формирования автоматически, как есть; пустой словарь или
## отсутствие записи — штатная закачка юнита (RosterLoadout.default_loadout).

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const DIR := "user://rosters"
const EXT := ".json"


## Создать каталог DIR, если его ещё нет.
static func ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))


## Безопасное имя файла: буквы, цифры, «-», «_», пробелы → «_»; пусто → "roster".
static func _safe_name(name: String) -> String:
	var safe := ""
	for ch in name:
		if ch == " ":
			safe += "_"
		elif (ch.to_lower() != ch.to_upper()) or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			safe += ch
	if safe.is_empty():
		return "roster"
	return safe


## Путь к файлу ростера по имени (имя санируется).
static func path_for(name: String) -> String:
	return DIR + "/" + _safe_name(name) + EXT


## Записать текущий ArmyRoster в файл. false — ошибка записи.
static func save(name: String) -> bool:
	ensure_dir()
	var data := {
		"name": name,
		"limit": ARMY_ROSTER.limit,
		"alliance": ARMY_ROSTER.roster_alliance,
		"side": ARMY_ROSTER.roster_side,
		"core": ARMY_ROSTER.roster_core,
		"support": ARMY_ROSTER.roster_support,
		"player": ARMY_ROSTER.player_entries,
		"enemy": ARMY_ROSTER.enemy_entries,
	}
	var file := FileAccess.open(path_for(name), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t"))
	var err := file.get_error()
	file.close()
	return err == OK


## Прочитать файл ростера и заполнить ArmyRoster. false — файла нет или он не
## читается как JSON-словарь. Записи стороны без "base_id" и "loadout" пропускаются.
## Поле "loadouts" записи формирования ("formation": true) переносится как есть.
## Старый файл с одним полем "kind" (без core/support): core и support —
## "motshutzen" / "motshutzen", значение kind не используется.
static func load_into(name: String) -> bool:
	var path := path_for(name)
	if not FileAccess.file_exists(path):
		return false
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = parsed
	var raw_limit: Variant = data.get("limit", null)
	var raw_alliance: Variant = data.get("alliance", null)
	var raw_side: Variant = data.get("side", null)
	var raw_core: Variant = data.get("core", null)
	var raw_support: Variant = data.get("support", null)
	# Старый файл: есть только "kind" — core/support получают "motshutzen",
	# значение kind не используется.
	var legacy_kind: bool = data.has("kind")
	var player: Array = _entries_of(data.get("player", []))
	var enemy: Array = _entries_of(data.get("enemy", []))
	ARMY_ROSTER.reset()
	if typeof(raw_limit) == TYPE_INT or typeof(raw_limit) == TYPE_FLOAT:
		ARMY_ROSTER.limit = int(raw_limit)
	# Нет поля — текущие значения ArmyRoster не меняются.
	if typeof(raw_alliance) == TYPE_STRING:
		ARMY_ROSTER.roster_alliance = str(raw_alliance)
	if typeof(raw_side) == TYPE_STRING:
		ARMY_ROSTER.roster_side = str(raw_side)
	if typeof(raw_core) == TYPE_STRING:
		ARMY_ROSTER.roster_core = str(raw_core)
	elif legacy_kind:
		ARMY_ROSTER.roster_core = "motshutzen"
	if typeof(raw_support) == TYPE_STRING:
		ARMY_ROSTER.roster_support = str(raw_support)
	elif legacy_kind:
		ARMY_ROSTER.roster_support = "motshutzen"
	for entry in player:
		ARMY_ROSTER.player_entries.append(entry)
	for entry in enemy:
		ARMY_ROSTER.enemy_entries.append(entry)
	return true


## Прочитать сводку файла ростера БЕЗ изменения текущего ArmyRoster:
## {"name": String (поле "name" файла), "alliance": String, "side": String
## (код стороны), "core": String, "support": String (основа и усиление —
## коды батальонов), "limit": int, "spent": int (сумма цен записей ОБЕИХ сторон:
## RosterLoadout.cost по закачке отряда, для формирования —
## ArmyRoster.formation_entry_cost по юнитам его ячеек)}. Нет полей alliance/side —
## значения по умолчанию "kasr" / "nsr_joint"; нет core/support — "motshutzen" /
## "motshutzen".
## Пусто — файла нет или он не читается как JSON-словарь.
static func read_summary(name: String) -> Dictionary:
	var path := path_for(name)
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	var weapons := DataLoader.load_weapons()
	var spent := 0
	for entry in _entries_of(data.get("player", [])):
		spent += _entry_cost(entry, weapons)
	for entry in _entries_of(data.get("enemy", [])):
		spent += _entry_cost(entry, weapons)
	var raw_limit: Variant = data.get("limit", 0)
	var limit := int(raw_limit) if (typeof(raw_limit) == TYPE_INT or typeof(raw_limit) == TYPE_FLOAT) else 0
	var raw_alliance: Variant = data.get("alliance", null)
	var raw_side: Variant = data.get("side", null)
	var raw_core: Variant = data.get("core", null)
	var raw_support: Variant = data.get("support", null)
	var alliance := str(raw_alliance) if typeof(raw_alliance) == TYPE_STRING else "kasr"
	var side_code := str(raw_side) if typeof(raw_side) == TYPE_STRING else "nsr_joint"
	var core := str(raw_core) if typeof(raw_core) == TYPE_STRING else "motshutzen"
	var support := str(raw_support) if typeof(raw_support) == TYPE_STRING else "motshutzen"
	return {
		"name": str(data.get("name", "")),
		"alliance": alliance,
		"side": side_code,
		"core": core,
		"support": support,
		"limit": limit,
		"spent": spent,
	}


## Цена одной записи отряда: RosterLoadout.cost(loadout, карточка отряда, weapons);
## для записи формирования — ArmyRoster.formation_entry_cost (сумма по юнитам
## его непустых ячеек).
static func _entry_cost(entry: Dictionary, weapons: Dictionary) -> int:
	if ARMY_ROSTER.is_formation_entry(entry):
		return ARMY_ROSTER.formation_entry_cost(entry, weapons)
	var base_id := str(entry.get("base_id", ""))
	var raw_loadout: Variant = entry.get("loadout", {})
	var loadout: Dictionary = raw_loadout if typeof(raw_loadout) == TYPE_DICTIONARY else {}
	return ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), weapons)


## Отфильтровать записи стороны: только словари с "base_id" и "loadout".
## Записи формирований ("formation": true) проходят так же; их "units" и "loadouts"
## копируются вместе с записью (глубокая копия).
static func _entries_of(raw: Variant) -> Array:
	var result: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return result
	for entry in raw:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if not entry.has("base_id") or not entry.has("loadout"):
			continue
		result.append(entry.duplicate(true))
	return result


## Имена сохранённых ростеров (без расширения), по алфавиту.
static func list_names() -> Array[String]:
	var names: Array[String] = []
	var dir := DirAccess.open(DIR)
	if dir == null:
		return names
	for file_name in dir.get_files():
		if file_name.get_extension().to_lower() != "json":
			continue
		names.append(file_name.get_basename())
	names.sort()
	return names


## Есть ли сохранённый ростер с таким именем.
static func exists(name: String) -> bool:
	return FileAccess.file_exists(path_for(name))


## Удалить сохранённый ростер. false — файла нет или удалить не удалось.
static func erase(name: String) -> bool:
	var path := path_for(name)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK
