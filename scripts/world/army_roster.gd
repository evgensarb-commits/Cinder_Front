class_name ArmyRoster
extends RefCounted
## Собранный ростер сторон (передаётся из меню сборки в бой).
##
## Статические переменные действуют одну сессию (между сценами): экран сборки
## наполняет стороны, бой (ReinforcementController) читает их и вызывает отряды.
## Один отряд стороны — словарь {"base_id": String, "loadout": Dictionary}:
## base_id — id карточки отряда в data/*.json, loadout — закачка слотов
## (см. RosterLoadout: primary / underbarrel / special).
##
## Числа баланса — только в data/*.json: здесь лишь лимит очков стороны (по
## постановке задачи) и штатный состав по умолчанию.

const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")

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
## Отряды игрока: [{"base_id": String, "loadout": Dictionary}].
static var player_entries: Array[Dictionary] = []
## Отряды врага: [{"base_id": String, "loadout": Dictionary}].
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
# ЦЕНА
# ==========================================================================

## Сумма цен отрядов стороны по закачкам: для каждой записи —
## RosterLoadout.cost(loadout, карточка отряда, weapons). weapons — результат
## DataLoader.load_weapons(). Карточки читаются из тех же файлов, что и в бою.
static func total_cost(side: int, weapons: Dictionary) -> int:
	var total := 0
	for entry in entries(side):
		var base_id := str(entry.get("base_id", ""))
		var raw_loadout: Variant = entry.get("loadout", {})
		var loadout: Dictionary = raw_loadout if typeof(raw_loadout) == TYPE_DICTIONARY else {}
		total += ROSTER_LOADOUT.cost(loadout, _base_def(base_id), weapons)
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
