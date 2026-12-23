class_name RosterLoadout
extends RefCounted

## Сборка карточки отряда из слотов закачки (данные + код, БЕЗ интерфейса).
##
## Слоты — data/roster_slots.json (id карточки отряда -> запись слотов). Закачка —
## словарь {"primary": String, "underbarrel": String, "special": Array[String]}:
## primary — основное оружие, underbarrel — суб-слот основной винтовки ("" — пусто),
## special — слоты спецоружия длиной special_count ("" — пустой слот).
##
## Числа баланса — только в data/*.json; здесь лишь выбор из слотов и распределение
## оружия по бойцам. Роли (role) и общие роли (key_role) бойцов НЕ меняются.
##
## RosterCost подключается по пути (preload), а не по class_name: новый файл не
## требует обновления глобального кэша классов Godot.

const SLOTS_PATH := "res://data/roster_slots.json"
## RosterCost: цена ствола по id (поле "cost" карточки оружия).
const ROSTER_COST := preload("res://scripts/data/roster_cost.gd")
## LAW: один слот спецоружия выдаёт столько бойцов-носителей (каждому — свой LAW).
const LAW_WEAPON := "propatria_law"
const LAW_CARRIERS := 3
## Сержант (index 0) спецоружие не получает: у него суб-слот подствольника.
const SERGEANT_INDEX := 0

static var _slots_cache: Dictionary = {}
static var _slots_loaded := false


# ==========================================================================
# СЛОТЫ
# ==========================================================================

## Запись слотов отряда из data/roster_slots.json (кэш на процесс).
## Пусто — карточки в файле нет.
static func slots_for(squad_id: String) -> Dictionary:
	_load_slots()
	var entry: Variant = _slots_cache.get(squad_id, {})
	if typeof(entry) != TYPE_DICTIONARY:
		return {}
	return entry


## Читает data/roster_slots.json один раз за процесс (FileAccess + JSON.parse_string).
## Записи с ключом "_meta" и не-словари в кэш не попадают.
static func _load_slots() -> void:
	if _slots_loaded:
		return
	_slots_loaded = true
	if not FileAccess.file_exists(SLOTS_PATH):
		push_warning("RosterLoadout: файл слотов не найден — %s" % SLOTS_PATH)
		return
	var text := FileAccess.get_file_as_string(SLOTS_PATH)
	if text.is_empty():
		push_warning("RosterLoadout: пустой файл слотов — %s" % SLOTS_PATH)
		return
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("RosterLoadout: ожидался JSON-объект — %s" % SLOTS_PATH)
		return
	var root: Dictionary = parsed
	for key in root.keys():
		if String(key).begins_with("_"):
			continue
		var entry: Variant = root.get(key, {})
		if typeof(entry) == TYPE_DICTIONARY:
			_slots_cache[String(key)] = entry


# ==========================================================================
# ЗАКАЧКА
# ==========================================================================

## Штатная закачка отряда из поля "default" записи слотов (после sanitize).
static func default_loadout(squad_id: String) -> Dictionary:
	var slots := slots_for(squad_id)
	return sanitize(_default_entry(slots), squad_id)


## Приводит закачку к допустимой для отряда:
##   • primary обязан быть из primary_pool (иначе — default, затем первый пула);
##   • underbarrel обязан входить в underbarrel_by_primary[primary] (иначе "");
##   • special обрезается/дополняется "" до special_count, каждый id — из special_pool
##     (иначе ""); ДУБЛИКАТЫ в спецслотах разрешены.
static func sanitize(loadout: Dictionary, squad_id: String) -> Dictionary:
	var slots := slots_for(squad_id)
	var fallback := _default_entry(slots)
	var primary_pool := _string_list(slots.get("primary_pool", []))
	var primary := str(loadout.get("primary", ""))
	if not primary_pool.has(primary):
		primary = str(fallback.get("primary", ""))
	if not primary_pool.has(primary):
		primary = primary_pool[0] if not primary_pool.is_empty() else ""

	var underbarrel := str(loadout.get("underbarrel", ""))
	if not underbarrel.is_empty() and not _underbarrel_allowed(slots, primary, underbarrel):
		underbarrel = ""

	var special_count := maxi(int(slots.get("special_count", 0)), 0)
	var special_pool := _string_list(slots.get("special_pool", []))
	var raw_special: Variant = loadout.get("special", [])
	var special: Array[String] = []
	for index in range(special_count):
		var id := ""
		if typeof(raw_special) == TYPE_ARRAY and index < (raw_special as Array).size():
			id = str((raw_special as Array)[index])
		if not id.is_empty() and not special_pool.has(id):
			id = ""
		special.append(id)

	return {"primary": primary, "underbarrel": underbarrel, "special": special}


## Сменить основное оружие. Подствольник ПЕРЕСЧИТЫВАЕТСЯ под новую винтовку
## (очищается в ""): он зависит от primary, и допустимый для старой винтовки
## суб-слот у новой может быть недопустим. Возвращает sanitize(...).
static func set_primary(loadout: Dictionary, squad_id: String, primary_id: String) -> Dictionary:
	var next: Dictionary = loadout.duplicate(true)
	next["primary"] = primary_id
	next["underbarrel"] = ""
	return sanitize(next, squad_id)


## Сменить суб-слот основной винтовки (id недопустим — станет ""). Возвращает sanitize(...).
static func set_underbarrel(loadout: Dictionary, squad_id: String, id: String) -> Dictionary:
	var next: Dictionary = loadout.duplicate(true)
	next["underbarrel"] = id
	return sanitize(next, squad_id)


## Сменить спецоружие в слоте index (вне диапазона — закачка не меняется).
## Возвращает sanitize(...).
static func set_special(loadout: Dictionary, squad_id: String, index: int, id: String) -> Dictionary:
	var next := sanitize(loadout, squad_id)
	var special: Array = next.get("special", [])
	if index >= 0 and index < special.size():
		special[index] = id
	next["special"] = special
	return sanitize(next, squad_id)


# ==========================================================================
# СБОРКА КАРТОЧКИ ОТРЯДА
# ==========================================================================

## Новая карточка отряда (глубокая копия base_def; исходная не меняется), у которой
## списки "weapons" бойцов соответствуют закачке:
##   1. primary — ВСЕМ бойцам, кроме получивших спецоружие как единственное;
##      первым элементом weapons стоит primary;
##   2. underbarrel (если не "") — ВТОРЫМ элементом weapons ПЕРВОГО бойца (сержант);
##   3. special: каждый непустой слот выдаётся отдельному бойцу, начиная с
##      ПОСЛЕДНЕГО бойца в обратном порядке (сержант спецоружие не получает).
##      Пулемёт (type "mg") — единственное оружие бойца [спецоружие]; остальное —
##      [primary, спецоружие]. LAW — исключение: один слот выдаёт LAW_CARRIERS
##      бойцов, каждому [primary, "propatria_law"].
## Лишнее спецоружие, не поместившееся на свободных бойцов, молча не выдаётся.
## role и key_role бойцов НЕ меняются (правило потерь Пропатрии опирается на key_role).
static func build_definition(base_id: String, loadout: Dictionary, base_def: Dictionary,
		weapons: Dictionary) -> Dictionary:
	var card: Dictionary = base_def.duplicate(true)
	var prepared := sanitize(loadout, base_id)
	var raw_soldiers: Variant = card.get("soldiers", [])
	if typeof(raw_soldiers) != TYPE_ARRAY:
		return card
	var soldiers: Array = raw_soldiers
	var count := soldiers.size()
	if count <= 0:
		return card

	var primary := str(prepared.get("primary", ""))
	var underbarrel := str(prepared.get("underbarrel", ""))
	var special: Array = prepared.get("special", [])

	# 1) Основное оружие — всем; 2) суб-слот — сержанту (первому бойцу), вторым.
	var weapons_by_soldier: Array = []
	for index in range(count):
		var list: Array = [primary]
		if index == SERGEANT_INDEX and not underbarrel.is_empty():
			list.append(underbarrel)
		weapons_by_soldier.append(list)

	# 3) Спецоружие — с последнего бойца назад, сержанта не трогаем.
	var cursor := count - 1
	for value in special:
		var special_id := str(value)
		if special_id.is_empty():
			continue
		var carriers := LAW_CARRIERS if special_id == LAW_WEAPON else 1
		var only_weapon := _weapon_type(special_id, weapons) == "mg"
		for _carrier in range(carriers):
			if cursor <= SERGEANT_INDEX:
				break
			var list: Array = []
			if only_weapon:
				list = [special_id]
			else:
				list = [primary, special_id]
			weapons_by_soldier[cursor] = list
			cursor -= 1

	for index in range(count):
		var entry: Variant = soldiers[index]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		(entry as Dictionary)["weapons"] = weapons_by_soldier[index]
	return card


## Цена отряда по закачке: cost_base карточки + cost(primary) + cost(underbarrel,
## если не "") + сумма cost непустых слотов special (дубли считаются каждый раз).
static func cost(loadout: Dictionary, base_def: Dictionary, weapons: Dictionary) -> int:
	var total := float(base_def.get("cost_base", 0))
	total += float(ROSTER_COST.weapon_cost(str(loadout.get("primary", "")), weapons))
	var underbarrel := str(loadout.get("underbarrel", ""))
	if not underbarrel.is_empty():
		total += float(ROSTER_COST.weapon_cost(underbarrel, weapons))
	var special: Variant = loadout.get("special", [])
	if typeof(special) == TYPE_ARRAY:
		for value in special:
			var weapon_id := str(value)
			if weapon_id.is_empty():
				continue
			total += float(ROSTER_COST.weapon_cost(weapon_id, weapons))
	return int(round(total))


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

## Поле "default" записи слотов (словарь; нет — пустой).
static func _default_entry(slots: Dictionary) -> Dictionary:
	var raw: Variant = slots.get("default", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	return raw


## Входит ли id в underbarrel_by_primary[primary] записи слотов.
static func _underbarrel_allowed(slots: Dictionary, primary: String, weapon_id: String) -> bool:
	if primary.is_empty() or weapon_id.is_empty():
		return false
	var by_primary: Variant = slots.get("underbarrel_by_primary", {})
	if typeof(by_primary) != TYPE_DICTIONARY:
		return false
	var allowed: Variant = (by_primary as Dictionary).get(primary, [])
	return typeof(allowed) == TYPE_ARRAY and (allowed as Array).has(weapon_id)


## Список строк из значения JSON (не-массив — пустой).
static func _string_list(raw: Variant) -> Array[String]:
	var result: Array[String] = []
	if typeof(raw) != TYPE_ARRAY:
		return result
	for value in raw:
		result.append(str(value))
	return result


## type карточки оружия ("" — карточки нет).
static func _weapon_type(weapon_id: String, weapons: Dictionary) -> String:
	var card: Variant = weapons.get(weapon_id, {})
	if typeof(card) != TYPE_DICTIONARY:
		return ""
	return str((card as Dictionary).get("type", ""))
