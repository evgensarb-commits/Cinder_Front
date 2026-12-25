extends RefCounted

## Слоты разведки ростера (данные + правила, БЕЗ интерфейса).
##
## Читает data/battalions.json (слоты батальонов и порядок разделов) и
## data/formations.json (условия блокировки формирований). Оба файла — через
## FileAccess + JSON.parse_string, кэш на процесс. Числа и тексты — только в
## data/*.json; здесь лишь чтение и сложение слотов.
##
## Подключается по пути (preload), а не по class_name: новый файл не требует
## обновления глобального кэша классов Godot. Все функции — static.

const BATTALIONS_PATH := "res://data/battalions.json"
const FORMATIONS_PATH := "res://data/formations.json"

static var _battalions_cache: Dictionary = {}
static var _battalions_loaded: bool = false
static var _formations_cache: Dictionary = {}
static var _formations_loaded: bool = false


# ==========================================================================
# ДАННЫЕ
# ==========================================================================

## Корневой словарь data/battalions.json (кэш на процесс; пусто — файла нет или ошибка).
static func _load_battalions() -> Dictionary:
	if _battalions_loaded == true:
		return _battalions_cache
	_battalions_loaded = true
	_battalions_cache = _read_json(BATTALIONS_PATH)
	return _battalions_cache


## Корневой словарь data/formations.json (кэш на процесс; пусто — файла нет или ошибка).
static func _load_formations() -> Dictionary:
	if _formations_loaded == true:
		return _formations_cache
	_formations_loaded = true
	_formations_cache = _read_json(FORMATIONS_PATH)
	return _formations_cache


## JSON-словарь файла по пути (пусто — файла нет, пуст или ошибка разбора).
static func _read_json(path: String) -> Dictionary:
	if FileAccess.file_exists(path) == false:
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	if text == "":
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	return data


## Запись батальона по id (пусто — записи нет).
static func _battalion_by_id(id: String) -> Dictionary:
	var data: Dictionary = _load_battalions()
	if "battalions" in data:
		var raw: Variant = data["battalions"]
		if typeof(raw) == TYPE_ARRAY:
			for entry in raw:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var battalion: Dictionary = entry
				if "id" in battalion:
					if str(battalion["id"]) == id:
						return battalion
	return {}


## Запись формирования по id (пусто — записи нет).
static func _formation_by_id(formation_id: String) -> Dictionary:
	var data: Dictionary = _load_formations()
	if "formations" in data:
		var raw: Variant = data["formations"]
		if typeof(raw) == TYPE_ARRAY:
			for entry in raw:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var formation: Dictionary = entry
				if "id" in formation:
					if str(formation["id"]) == formation_id:
						return formation
	return {}


## Неотрицательное целое из значения JSON (мусор и отрицательные — 0).
static func _non_negative_int(value: Variant) -> int:
	var number: int = int(value)
	if number < 0:
		return 0
	return number


## Строковое поле записи (нет поля — fallback).
static func _string_field(source: Dictionary, key: String, fallback: String) -> String:
	if key in source:
		return str(source[key])
	return fallback


# ==========================================================================
# СЛОТЫ
# ==========================================================================

## Порядок разделов в записи слотов через «/» (поле "slot_sections" файла).
static func slot_sections() -> Array[String]:
	var result: Array[String] = []
	var data: Dictionary = _load_battalions()
	var raw: Variant = data.get("slot_sections", [])
	if typeof(raw) == TYPE_ARRAY:
		var sections: Array = raw
		for entry in sections:
			var section: String = str(entry)
			if section != "":
				result.append(section)
	return result


## Раздел сейчас ограничен слотами (поле "slotted_sections" файла).
static func is_slotted(section: String) -> bool:
	if section == "":
		return false
	var data: Dictionary = _load_battalions()
	var raw: Variant = data.get("slotted_sections", [])
	if typeof(raw) == TYPE_ARRAY:
		var sections: Array = raw
		for entry in sections:
			if str(entry) == section:
				return true
	return false


## Слоты батальона: {код раздела: число} для роли "core" или "support".
## Для "support" прибавляется support_if_core[core_id]. Неизвестный id — пусто.
static func battalion_slots(id: String, role: String, core_id: String = "") -> Dictionary:
	var result: Dictionary = {}
	var battalion: Dictionary = _battalion_by_id(id)
	if battalion.size() == 0:
		return result
	if role != "core" and role != "support":
		return result
	var slots: Variant = battalion.get("slots", {})
	if typeof(slots) == TYPE_DICTIONARY:
		var slots_map: Dictionary = slots
		var role_slots: Variant = slots_map.get(role, {})
		if typeof(role_slots) == TYPE_DICTIONARY:
			var role_map: Dictionary = role_slots
			for key in role_map:
				var section: String = str(key)
				if section == "":
					continue
				result[section] = _non_negative_int(role_map[key])
	if role == "support" and core_id != "":
		var raw_if: Variant = battalion.get("support_if_core", {})
		if typeof(raw_if) == TYPE_DICTIONARY:
			var if_map: Dictionary = raw_if
			if if_map.has(core_id):
				var extra: Variant = if_map[core_id]
				if typeof(extra) == TYPE_DICTIONARY:
					var extra_map: Dictionary = extra
					for key in extra_map:
						var section: String = str(key)
						if section == "":
							continue
						var current: int = int(result.get(section, 0))
						result[section] = current + _non_negative_int(extra_map[key])
	return result


## Слоты батальона строкой через «/» по slot_sections; нет раздела в слотах — 0.
static func slots_text(id: String, role: String, core_id: String = "") -> String:
	return _slots_join(battalion_slots(id, role, core_id))


## Слоты ростера строкой через «/»: сумма основы и усиления (усиление — при основе).
static func roster_slots_text(core_id: String, support_id: String) -> String:
	return _slots_join(_roster_slots(core_id, support_id))


## Число слотов раздела в ростере: основа + усиление (усиление — при основе).
static func section_capacity(core_id: String, support_id: String, section: String) -> int:
	return int(_roster_slots(core_id, support_id).get(section, 0))


## Суммарные слоты ростера: {код раздела: число}.
static func _roster_slots(core_id: String, support_id: String) -> Dictionary:
	var result: Dictionary = {}
	var core_slots: Dictionary = battalion_slots(core_id, "core")
	for section in core_slots:
		result[section] = _non_negative_int(core_slots[section])
	if support_id != "":
		var support_slots: Dictionary = battalion_slots(support_id, "support", core_id)
		for section in support_slots:
			var current: int = int(result.get(section, 0))
			result[section] = current + _non_negative_int(support_slots[section])
	return result


## Строка слотов через «/» по slot_sections; нет раздела — 0.
static func _slots_join(slots: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for section in slot_sections():
		parts.append(str(_non_negative_int(slots.get(section, 0))))
	return "/".join(parts)


# ==========================================================================
# БЛОКИРОВКА ФОРМИРОВАНИЙ
# ==========================================================================

## Причина блокировки формирования в текущем ростере ("" — не заблокировано).
## entries — записи ростера вида {"base_id": ..., "formation": true, ...}.
## Порядок: (1) requires_battalions не пуст и среди основы/усиления нет ни одного
## из списка -> requires_locked_text; (2) max_per_roster > 0 и таких формирований
## в ростере не меньше предела -> max_locked_text.
static func formation_lock_reason(formation_id: String, core_id: String, support_id: String, entries: Array) -> String:
	var formation: Dictionary = _formation_by_id(formation_id)
	if formation.size() == 0:
		return ""
	var raw_requires: Variant = formation.get("requires_battalions", [])
	if typeof(raw_requires) == TYPE_ARRAY:
		var requires: Array = raw_requires
		if requires.size() > 0:
			var allowed: bool = false
			for entry in requires:
				var required_id: String = str(entry)
				if required_id == "":
					continue
				if required_id == core_id or required_id == support_id:
					allowed = true
					break
			if allowed == false:
				return _string_field(formation, "requires_locked_text", "")
	var max_per_roster: int = _non_negative_int(formation.get("max_per_roster", 0))
	if max_per_roster > 0:
		var count: int = 0
		for raw_entry in entries:
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var roster_entry: Dictionary = raw_entry
			if str(roster_entry.get("base_id", "")) != formation_id:
				continue
			if bool(roster_entry.get("formation", false)) == false:
				continue
			count += 1
		if count >= max_per_roster:
			return _string_field(formation, "max_locked_text", "")
	return ""
