class_name ArmyRoster
extends RefCounted
## Собранный ростер сторон (передаётся из меню сборки в бой).
##
## Статические переменные действуют одну сессию (между сценами): экран сборки
## наполняет стороны, бой (ReinforcementController) читает их и вызывает отряды.
## Один отряд стороны — словарь {"base_id": String, "loadout": Dictionary}:
## base_id — id карточки отряда в data/*.json, loadout — закачка слотов
## (см. RosterLoadout: primary / underbarrel / special).
## Запись формирования — {"base_id": String, "loadout": {}, "formation": true,
## "units": [String, ...], "loadouts": [Dictionary, ...], "callsigns": [String, ...],
## "transports": [String, ...]}: base_id — id формирования из
## data/formations.json, units — id юнитов ячеек ("" — пустая ячейка), loadouts —
## закачка юнита каждой ячейки той же длины (пустой словарь или отсутствие
## записи — штатная закачка юнита, RosterLoadout.default_loadout), callsigns —
## позывной юнита каждой ячейки ("" — позывной не задан), transports — id
## транспорта юнита каждой ячейки ("" — пеший, без транспорта; варианты —
## в data/formations.json, "transports"). Массивы "callsigns" и "transports"
## необязательны и той же длины, что "units".
##
## Цена отряда — одно поле "cost" его карточки (unit_price), от закачки
## ячеек/отряда не зависит. Взаимозаменяемые пресеты закачки — позже.
##
## Числа баланса — только в data/*.json: здесь лишь лимит очков стороны (по
## постановке задачи) и штатный состав по умолчанию.

const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
## RosterCost: цена отряда по карточке (поле "cost").
const ROSTER_COST := preload("res://scripts/data/roster_cost.gd")

## Лимит очков на сторону (общий на игрока и врага).
static var limit: int = 5000
## Альянс ростера: "kasr" (КАСР) или "allies" (Союзники).
static var roster_alliance: String = "kasr"
## Сторона ростера (код из окна создания; по умолчанию — объединённое
## подразделение НСР).
static var roster_side: String = "nsr_joint"
## Основа боевого состава: id батальона из data/battalions.json.
static var roster_core: String = "motshutzen"
## Усиление боевого состава: id батальона из data/battalions.json.
static var roster_support: String = "motshutzen"
## Отряды игрока: обычные записи и записи формирований (см. шапку).
static var player_entries: Array[Dictionary] = []
## Отряды врага: обычные записи и записи формирований (см. шапку).
static var enemy_entries: Array[Dictionary] = []
## Штатная армия (экран сборки не открывался): столько отрядов на сторону.
const DEFAULT_SQUADS := 4


# ==========================================================================
# СТОРОНЫ
# ==========================================================================

## Очистить обе стороны ростера. Лимит очков (limit), альянс, сторона, основа
## и усиление боевого состава не меняются.
static func reset() -> void:
	player_entries.clear()
	enemy_entries.clear()


## Записать альянс, сторону, основу и усиление боевого состава ростера
## (окно создания).
static func set_identity(alliance: String, side: String, core: String, support: String) -> void:
	roster_alliance = alliance
	roster_side = side
	roster_core = core
	roster_support = support


## Записать основу и усиление боевого состава ростера (id батальонов).
static func set_battalions(core: String, support: String) -> void:
	roster_core = core
	roster_support = support


## Записи стороны ростера. side — ReinforcementController.SIDE_PLAYER (0) —
## отряды игрока, любое другое значение — отряды врага (SIDE_ENEMY).
## Возвращается сам список стороны (не копия): вызывающий только читает его.
static func entries(side: int) -> Array[Dictionary]:
	if side == 0:
		return player_entries
	return enemy_entries


# ==========================================================================
# ФОРМИРОВАНИЯ
# ==========================================================================

## Запись ростера — формирование ("formation": true).
static func is_formation_entry(entry: Dictionary) -> bool:
	return bool(entry.get("formation", false))


## Закачка юнита ячейки формирования: entry["loadouts"][slot], если это словарь
## с ключом "primary"; иначе — штатная закачка юнита
## (RosterLoadout.default_loadout(entry["units"][slot])). Ячейки нет (slot вне
## "units") — {}.
static func formation_unit_loadout(entry: Dictionary, slot: int) -> Dictionary:
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) != TYPE_ARRAY:
		return {}
	var units: Array = raw_units
	if slot < 0 or slot >= units.size():
		return {}
	var raw_loadouts: Variant = entry.get("loadouts", [])
	if typeof(raw_loadouts) == TYPE_ARRAY and slot < (raw_loadouts as Array).size():
		var raw_loadout: Variant = (raw_loadouts as Array)[slot]
		if typeof(raw_loadout) == TYPE_DICTIONARY and (raw_loadout as Dictionary).has("primary"):
			var cell_loadout: Dictionary = raw_loadout
			return cell_loadout
	return ROSTER_LOADOUT.default_loadout(str(units[slot]))


## Записать закачку юнита ячейки формирования (глубокая копия loadout).
## "loadouts" дополняется пустыми словарями до длины "units" (и до slot+1).
## Отрицательный slot — ничего не меняется.
static func set_formation_unit_loadout(entry: Dictionary, slot: int, loadout: Dictionary) -> void:
	if slot < 0:
		return
	var units_len := 0
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) == TYPE_ARRAY:
		units_len = (raw_units as Array).size()
	var loadouts: Array = []
	var raw_loadouts: Variant = entry.get("loadouts", [])
	if typeof(raw_loadouts) == TYPE_ARRAY:
		for value in (raw_loadouts as Array):
			loadouts.append(value)
	var length := maxi(units_len, slot + 1)
	while loadouts.size() < length:
		loadouts.append({})
	loadouts[slot] = loadout.duplicate(true)
	entry["loadouts"] = loadouts


## Позывной юнита ячейки формирования: entry["callsigns"][slot], если это
## строка; иначе "" (позывной не задан).
static func formation_unit_callsign(entry: Dictionary, slot: int) -> String:
	var raw_callsigns: Variant = entry.get("callsigns", [])
	if typeof(raw_callsigns) != TYPE_ARRAY:
		return ""
	if slot < 0 or slot >= (raw_callsigns as Array).size():
		return ""
	var raw_callsign: Variant = (raw_callsigns as Array)[slot]
	if typeof(raw_callsign) == TYPE_STRING:
		return str(raw_callsign)
	return ""


## Записать позывной юнита ячейки формирования. "callsigns" дополняется пустыми
## строками до длины "units" (и до slot+1). Отрицательный slot — ничего не меняется.
static func set_formation_unit_callsign(entry: Dictionary, slot: int, callsign: String) -> void:
	if slot < 0:
		return
	var units_len := 0
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) == TYPE_ARRAY:
		units_len = (raw_units as Array).size()
	var callsigns: Array = []
	var raw_callsigns: Variant = entry.get("callsigns", [])
	if typeof(raw_callsigns) == TYPE_ARRAY:
		for value in (raw_callsigns as Array):
			callsigns.append(value)
	var length := maxi(units_len, slot + 1)
	while callsigns.size() < length:
		callsigns.append("")
	callsigns[slot] = callsign
	entry["callsigns"] = callsigns


## Транспорт юнита ячейки формирования: entry["transports"][slot], если это
## строка; иначе "" (пеший, без транспорта).
static func formation_unit_transport(entry: Dictionary, slot: int) -> String:
	var raw_transports: Variant = entry.get("transports", [])
	if typeof(raw_transports) != TYPE_ARRAY:
		return ""
	if slot < 0 or slot >= (raw_transports as Array).size():
		return ""
	var raw_transport: Variant = (raw_transports as Array)[slot]
	if typeof(raw_transport) == TYPE_STRING:
		return str(raw_transport)
	return ""


## Записать транспорт юнита ячейки формирования. "transports" дополняется пустыми
## строками до длины "units" (и до slot+1). Отрицательный slot — ничего не меняется.
static func set_formation_unit_transport(entry: Dictionary, slot: int, transport_id: String) -> void:
	if slot < 0:
		return
	var units_len := 0
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) == TYPE_ARRAY:
		units_len = (raw_units as Array).size()
	var transports: Array = []
	var raw_transports: Variant = entry.get("transports", [])
	if typeof(raw_transports) == TYPE_ARRAY:
		for value in (raw_transports as Array):
			transports.append(value)
	var length := maxi(units_len, slot + 1)
	while transports.size() < length:
		transports.append("")
	transports[slot] = transport_id
	entry["transports"] = transports


## Очистить ячейку формирования: units[slot] = "" и loadouts[slot] = {}.
## Индекс вне массива "units" — ничего не меняется.
static func clear_formation_unit(entry: Dictionary, slot: int) -> void:
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) != TYPE_ARRAY:
		return
	var units: Array = raw_units
	if slot < 0 or slot >= units.size():
		return
	units[slot] = ""
	var loadouts: Array = []
	var raw_loadouts: Variant = entry.get("loadouts", [])
	if typeof(raw_loadouts) == TYPE_ARRAY:
		for value in (raw_loadouts as Array):
			loadouts.append(value)
	while loadouts.size() < units.size():
		loadouts.append({})
	loadouts[slot] = {}
	entry["loadouts"] = loadouts


## Цена формирования: сумма ARMY_ROSTER.unit_price по непустым ячейкам "units".
## Закачка ячеек на цену не влияет.
static func formation_entry_cost(entry: Dictionary, _weapons: Dictionary) -> int:
	var total := 0
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) != TYPE_ARRAY:
		return total
	var units: Array = raw_units
	for index in range(units.size()):
		var unit_id := str(units[index])
		if unit_id.is_empty():
			continue
		total += unit_price(unit_id)
	return total


## Непустые id юнитов ячеек формирования (в порядке слотов). Нет массива "units"
## или он не массив — пусто.
static func formation_entry_units(entry: Dictionary) -> Array[String]:
	var result: Array[String] = []
	var raw_units: Variant = entry.get("units", [])
	if typeof(raw_units) != TYPE_ARRAY:
		return result
	for value in (raw_units as Array):
		var unit_id := str(value)
		if unit_id.is_empty():
			continue
		result.append(unit_id)
	return result


# ==========================================================================
# ЦЕНА
# ==========================================================================

## Цена отряда в очках ростера: поле "cost" его карточки (одно на карточку).
## Закачка на цену не влияет: цена юнита неизменна.
static func unit_price(base_id: String) -> int:
	return ROSTER_COST.squad_cost_by_card(_base_def(base_id))


## Сумма цен записей стороны: для обычной записи — unit_price(base_id), для
## формирования — formation_entry_cost(entry, _weapons). _weapons оставлен для
## совместимости вызовов: на цену закачка не влияет. Карточки читаются из тех
## же файлов, что и в бою.
static func total_cost(side: int, _weapons: Dictionary) -> int:
	var total := 0
	for entry in entries(side):
		if is_formation_entry(entry):
			total += formation_entry_cost(entry, _weapons)
			continue
		total += unit_price(str(entry.get("base_id", "")))
	return total


# ==========================================================================
# КАРТОЧКИ ОТРЯДОВ
# ==========================================================================

## Карточка отряда по base_id. У Пропатрии СВОЯ папка данных (как в бою —
## ReinforcementController.ENEMY_DATA_DIR), остальные отряды — общая папка НСР.
## Пусто — карточки с таким id нет.
static func _base_def(base_id: String) -> Dictionary:
	if base_id == "propatria_rifle_squad":
		return DataLoader.load_squads("res://data/propatria/infantry").get(base_id, {})
	return DataLoader.load_squads().get(base_id, {})


## Штатная армия без экрана сборки: если ОБЕ стороны пусты — по DEFAULT_SQUADS
## отрядов: игроку — squad_nsr_rifle, врагу — propatria_rifle_squad, у обоих
## штатная закачка (default_loadout). Ничего не стоит — это базовые карточки.
## Собрана хотя бы одна сторона — ростера не трогаем.
static func default_army() -> void:
	if not player_entries.is_empty() or not enemy_entries.is_empty():
		return
	for index in range(DEFAULT_SQUADS):
		player_entries.append({
			"base_id": "squad_nsr_rifle",
			"loadout": ROSTER_LOADOUT.default_loadout("squad_nsr_rifle"),
		})
		enemy_entries.append({
			"base_id": "propatria_rifle_squad",
			"loadout": ROSTER_LOADOUT.default_loadout("propatria_rifle_squad"),
		})
