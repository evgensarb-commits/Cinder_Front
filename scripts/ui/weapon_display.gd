class_name WeaponDisplay
extends RefCounted
## UI-3: тонкий whitelist-адаптер data/weapons.json для нижней полосы отряда.
##
## Читает ТОЛЬКО пер-выстрел-нейтральные поля:
##   id, name, type, enabled, belt_capacity, spare_belts,
##   default_fire_mode, fire_modes (только ключи режимов).
## R1-поля (damage_per_cycle, rounds_per_subpacket, suppression_per_subpacket,
## damage_per_packet, rifle_math) НЕ читаются — адаптер переживёт перезапись
## weapons.json под per-shot (имя/класс от модели огня не зависят).
##
## ЧИСТКА ДАННЫХ: ammo_pool винтовок в карточке оружия больше НЕТ — максимум БК
## винтовок приходит из карточки ОТРЯДА (sg71_ammo_pool) через get_ui_data().
##
## Класс оружия (kind): если в доке есть поле "type" — берём его ("rifle"/"mg").
## Если поля нет — выводим: есть belt_capacity/spare_belts/fire_modes → "mg";
## иначе есть ammo_pool → "rifle"; иначе "other".
## sg71 остаётся "rifle" по ветке "type": "rifle" (она срабатывает ПЕРВОЙ).
## Один MG = один блок: for_squad() схлопывает дубли id, режимы (long/short)
## переключаются в Б4, а не отдельными блоками оружия.

## Юнит-2: данные по фракциям — фракция → род войск → тип отделения.
const DATA_PATH := "res://data/nsr/infantry/rifle_squad/weapons.json"
const RIFLE_KIND := "rifle"
const MG_KIND := "mg"
const OTHER_KIND := "other"

static var _cache: Array = []


## Все записи оружия из дока (адаптированные, в порядке файла).
static func entries() -> Array:
	if _cache.is_empty():
		_cache = _read()
	return _cache


static func _read() -> Array:
	var out: Array = []
	if not FileAccess.file_exists(DATA_PATH):
		return out
	var raw = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not (raw is Dictionary):
		return out
	var list = raw.get("weapons", [])
	if not (list is Array):
		return out
	for w in list:
		if w is Dictionary:
			out.append(_adapt(w))
	return out


static func _adapt(w: Dictionary) -> Dictionary:
	var modes: Array = []
	if w.get("fire_modes") is Dictionary:
		for key in (w["fire_modes"] as Dictionary).keys():
			modes.append(String(key))
	return {
		"id": String(w.get("id", "")),
		"name": String(w.get("name", "?")),
		"kind": _kind_of(w),
		"enabled": bool(w.get("enabled", true)),
		"belt_capacity": int(w.get("belt_capacity", 0)),
		"spare_belts": int(w.get("spare_belts", 0)),
		"default_fire_mode": String(w.get("default_fire_mode", "")),
		"fire_modes": modes,
	}


## Правило вывода класса: type, иначе — по наличию ленты/режимов vs пула.
## type="rpg"/"ugl" и прочие — НЕ винтовка и НЕ пулемёт (kind "other"), иначе
## placeholder-РПГ с ammo_pool=0 ошибочно попадал в rifle-блоки.
static func _kind_of(w: Dictionary) -> String:
	var t := String(w.get("type", "")).to_lower()
	if t == RIFLE_KIND or t == MG_KIND:
		return t
	if t != "":
		return OTHER_KIND
	if w.has("belt_capacity") or w.has("spare_belts") or w.has("fire_modes"):
		return MG_KIND
	if w.has("ammo_pool"):
		return RIFLE_KIND
	return OTHER_KIND


static func by_id(id: String) -> Dictionary:
	for entry in entries():
		if String(entry["id"]) == id:
			return entry
	return {}


## Максимальный БК блока: MG — лента + запасные ленты
## (belt_capacity * (1 + spare_belts)). Для винтовки здесь 0: максимум БК
## винтовок приходит из карточки ОТРЯДА (sg71_ammo_pool) через get_ui_data(),
## потому что пул БК — свойство отряда, а не оружия.
static func capacity(entry: Dictionary) -> int:
	if String(entry.get("kind", "")) == MG_KIND:
		return int(entry.get("belt_capacity", 0)) * (1 + int(entry.get("spare_belts", 0)))
	return 0


## Блоки оружия для состава отряда (список id). Порядок: базовое (rifle) первым,
## затем MG; дубли id схлопываются. Неизвестные id пропускаются.
static func for_squad(ids: Array) -> Array:
	var rifles: Array = []
	var mgs: Array = []
	var others: Array = []
	var seen := {}
	for id in ids:
		var key := String(id)
		if seen.has(key):
			continue
		var entry := by_id(key)
		if entry.is_empty():
			continue
		# v8: бокс — только для реального оружия отряда. Выключенные
		# placeholder'ы (например rpg_placeholder, enabled=false) не занимают
		# бокс/рамку; настоящее оружие с ammo=0 остаётся (серое состояние).
		if String(entry["kind"]) == OTHER_KIND and not bool(entry.get("enabled", false)):
			continue
		seen[key] = true
		match String(entry["kind"]):
			RIFLE_KIND:
				rifles.append(entry)
			MG_KIND:
				mgs.append(entry)
			_:
				others.append(entry)
	return rifles + mgs + others


static func reset_cache() -> void:
	_cache.clear()
