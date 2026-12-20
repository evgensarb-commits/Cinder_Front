class_name WeaponBlockModel
extends RefCounted
## Б3 «Блок оружия» нижней панели отряда — только модель состояния.
##
## Источник чисел — карточки оружия в res://data/weapons/ (одна папка на все
## фракции, один файл = один ствол; только чтение, кэш на процесс,
## reset_cache() сбрасывает его). Бой модель НЕ считает: расход очередей,
## списание запасных лент, интервалы и таймеры — вне Б3. Здесь лишь снимок
## для вида и минимальная симуляция для самопроверки:
## consume_ammo / start_reload / advance_reload / reload_finished /
## set_fire_mode / set_enabled.
##
## Правила состава: rifle первым, затем mg; дубли id схлопываются;
## неизвестные id и оружие с enabled=false из данных бокс не занимают.
## MG — один блок, fire_mode из default_fire_mode.
## БК MG: «в ленте / в запасе» — belt_capacity / belt_capacity*spare_belts.
## Заливка §5.3 «250 из 500 = 50%»: ammo_now = лента, ammo_max = запас
## (та же семантика, что у WeaponsStrip в battle_hud.gd).
## Сцены/ноды не нужны: класс RefCounted и покрывается headless-тестом.

## ОБЩИЕ карточки оружия: одна папка на все фракции (один файл = один ствол).
const DATA_DIR := "res://data/weapons"
const KIND_RIFLE := "rifle"
const KIND_MG := "mg"
const KIND_OTHER := "other"

static var _cache: Array = []
static var _cache_ready := false

var _blocks: Array = []
var _index_by_id: Dictionary = {}


# ============================================================================
# ДАННЫЕ (только чтение)
# ============================================================================

## Сбросить кэш карточек оружия (например, после правки файлов в тестах).
static func reset_cache() -> void:
	_cache.clear()
	_cache_ready = false


static func _entries() -> Array:
	if not _cache_ready:
		_cache = _read_data()
		_cache_ready = true
	return _cache


static func _read_data() -> Array:
	var out: Array = []
	var dir := DirAccess.open(DATA_DIR)
	if dir == null:
		return out
	var names := dir.get_files()
	names.sort()
	for file_name in names:
		if not file_name.ends_with(".json") or file_name.begins_with("_"):
			continue
		var path := DATA_DIR.path_join(file_name)
		if not FileAccess.file_exists(path):
			continue
		var item: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if item is Dictionary:
			out.append(_adapt(item))
	return out


## Только пер-выстрел-нейтральные поля (как UI-3): id/name/type/enabled/
## ammo_pool/ammo_per_soldier/belt_capacity/spare_belts/reload_time/
## default_fire_mode/fire_modes.
static func _adapt(item: Dictionary) -> Dictionary:
	var modes: Array = []
	if item.get("fire_modes") is Dictionary:
		for key in (item["fire_modes"] as Dictionary).keys():
			modes.append(String(key))
	return {
		"id": String(item.get("id", "")),
		"name": String(item.get("name", "")),
		"kind": _kind_of(item),
		"enabled": bool(item.get("enabled", true)),
		"ammo_pool": maxi(int(item.get("ammo_pool", 0)), 0),
		"ammo_per_soldier": maxi(int(item.get("ammo_per_soldier", 0)), 0),
		"belt_capacity": maxi(int(item.get("belt_capacity", 0)), 0),
		"spare_belts": maxi(int(item.get("spare_belts", 0)), 0),
		"reload_time": maxf(float(item.get("reload_time", 0.0)), 0.0),
		"default_fire_mode": String(item.get("default_fire_mode", "")),
		"fire_modes": modes,
	}


## kind: type из дока, если rifle/mg; иначе other. Без поля type — по
## наличию ленты/режимов (mg) или пула (rifle), как в UI-3.
static func _kind_of(item: Dictionary) -> String:
	var t := String(item.get("type", "")).to_lower()
	if t == KIND_RIFLE or t == KIND_MG:
		return t
	if t != "":
		return KIND_OTHER
	if item.has("belt_capacity") or item.has("spare_belts") or item.has("fire_modes"):
		return KIND_MG
	if item.has("ammo_pool"):
		return KIND_RIFLE
	return KIND_OTHER


static func _entry_by_id(id: String) -> Dictionary:
	for entry in _entries():
		if String(entry["id"]) == id:
			return entry
	return {}


# ============================================================================
# СОСТАВ ОТРЯДА
# ============================================================================

## Построить блоки по списку id оружия отряда. Повторные вызовы начинают
## состав заново (БК — из данных, состояния симуляции сбрасываются).
func set_squad_weapons(ids: Array = []) -> void:
	_blocks.clear()
	_index_by_id.clear()
	var seen := {}
	var buckets := {KIND_RIFLE: [], KIND_MG: [], KIND_OTHER: []}
	for raw_id in ids:
		var id := String(raw_id)
		if id.is_empty() or seen.has(id):
			continue
		var entry := _entry_by_id(id)
		if entry.is_empty():
			continue
		seen[id] = true
		if not bool(entry["enabled"]):
			continue
		var kind := String(entry["kind"])
		if not buckets.has(kind):
			kind = KIND_OTHER
		(buckets[kind] as Array).append(entry)
	# Порядок блоков: базовое оружие (rifle), затем пулемёты, затем прочее.
	var ordered: Array = []
	ordered.append_array(buckets[KIND_RIFLE])
	ordered.append_array(buckets[KIND_MG])
	ordered.append_array(buckets[KIND_OTHER])
	for entry in ordered:
		var block := _make_block(entry)
		_index_by_id[String(block["id"])] = _blocks.size()
		_blocks.append(block)


## Снимок состояния для вида (Б3). Порядок — rifle, затем mg.
func blocks() -> Array:
	var out: Array = []
	for block in _blocks:
		out.append({
			"id": String(block["id"]),
			"name": String(block["name"]),
			"kind": String(block["kind"]),
			"enabled": bool(block["enabled"]),
			"ammo_now": int(block["ammo_now"]),
			"ammo_max": int(block["ammo_max"]),
			"is_reloading": bool(block["is_reloading"]),
			"reload_t": float(block["reload_t"]),
			"fire_mode": String(block["fire_mode"]),
			"ammo_text": _ammo_text(block),
		})
	return out


func _make_block(entry: Dictionary) -> Dictionary:
	var kind := String(entry["kind"])
	var block := {
		"id": String(entry["id"]),
		"name": String(entry["name"]),
		"kind": kind,
		"enabled": bool(entry["enabled"]),
		"ammo_now": 0,
		"ammo_max": 0,
		"spare": 0,
		"belt_capacity": int(entry["belt_capacity"]),
		"reload_time": float(entry["reload_time"]),
		"fire_modes": (entry["fire_modes"] as Array).duplicate(),
		"fire_mode": "",
		"is_reloading": false,
		"reload_t": 0.0,
	}
	if kind == KIND_MG:
		var belt := int(entry["belt_capacity"])
		var spare := belt * int(entry["spare_belts"])
		block["ammo_now"] = belt
		block["spare"] = spare
		# §5.3: «250 из 500 = 50%» — знаменатель заливки = запас (как в HUD).
		block["ammo_max"] = spare if spare > 0 else belt
		block["fire_mode"] = _default_fire_mode(entry)
	else:
		# Максимум БК винтовок — расчёт ОТРЯДА (ammo_per_soldier × число бойцов с
		# этим оружием основным); модель отряда не знает, поэтому показывает норму
		# на бойца (ammo_pool остался только у плейсхолдеров с enabled: false).
		var pool := int(entry["ammo_pool"])
		if pool <= 0:
			pool = int(entry["ammo_per_soldier"])
		block["ammo_now"] = pool
		block["ammo_max"] = pool
	return block


static func _default_fire_mode(entry: Dictionary) -> String:
	var modes: Array = entry["fire_modes"]
	var preferred := String(entry["default_fire_mode"])
	if modes.has(preferred):
		return preferred
	if not modes.is_empty():
		return String(modes[0])
	return ""


## Счётчик БК: rifle — одно число пула, mg — «в ленте / в запасе».
static func _ammo_text(block: Dictionary) -> String:
	if String(block["kind"]) == KIND_MG:
		return "%d/%d" % [int(block["ammo_now"]), int(block["spare"])]
	return "%d" % int(block["ammo_now"])


# ============================================================================
# СИМУЛЯЦИЯ ДЛЯ САМОПРОВЕРКИ (боевая логика — вне Б3)
# ============================================================================

## Израсходовать n патронов текущей ленты/пула. Запасные ленты не
## расходуются: их списание — боевая логика, а не задача вида.
func consume_ammo(id: String, n: int) -> bool:
	var block := _block_by_id(id)
	if block.is_empty() or n <= 0 or not bool(block["enabled"]):
		return false
	block["ammo_now"] = maxi(int(block["ammo_now"]) - n, 0)
	return true


## Начать перезарядку MG (прогресс 0). reload_time берётся из данных.
func start_reload(id: String) -> bool:
	var block := _block_by_id(id)
	if block.is_empty() or String(block["kind"]) != KIND_MG:
		return false
	if not bool(block["enabled"]) or bool(block["is_reloading"]):
		return false
	var reload_time := float(block["reload_time"])
	if reload_time <= 0.0:
		return false
	if int(block["ammo_now"]) >= int(block["belt_capacity"]):
		return false
	block["is_reloading"] = true
	block["reload_t"] = 0.0
	return true


## Продвинуть прогресс перезарядки на delta секунд (0..1). По достижении
## 1.0 перезарядка сразу завершается (reload_finished), как в бою.
func advance_reload(id: String, delta: float) -> bool:
	var block := _block_by_id(id)
	if block.is_empty() or not bool(block["is_reloading"]) or delta <= 0.0:
		return false
	var reload_time := float(block["reload_time"])
	if reload_time <= 0.0:
		return false
	block["reload_t"] = clampf(float(block["reload_t"]) + delta / reload_time, 0.0, 1.0)
	if float(block["reload_t"]) >= 1.0:
		reload_finished(id)
	return true


## Завершить перезарядку: полная лента, прогресс 1.0. Запас не уменьшается —
## его расход учитывает боевая система, а не Б3; поэтому текст остаётся
## «250/500» (критерий самопроверки).
func reload_finished(id: String) -> bool:
	var block := _block_by_id(id)
	if block.is_empty() or String(block["kind"]) != KIND_MG:
		return false
	var filled := int(block["spare"]) > 0
	if filled:
		block["ammo_now"] = int(block["belt_capacity"])
	block["is_reloading"] = false
	block["reload_t"] = 1.0 if filled else 0.0
	return filled


## Сменить режим огня MG; допустимы только режимы из fire_modes данных.
func set_fire_mode(id: String, mode: String) -> bool:
	var block := _block_by_id(id)
	if block.is_empty() or String(block["kind"]) != KIND_MG:
		return false
	var modes: Array = block["fire_modes"]
	if not modes.has(mode):
		return false
	block["fire_mode"] = mode
	return true


## Ручное выключение/включение блока (состояние off для вида; клик — Б4).
func set_enabled(id: String, on: bool) -> bool:
	var block := _block_by_id(id)
	if block.is_empty():
		return false
	block["enabled"] = on
	return true


func _block_by_id(id: String) -> Dictionary:
	if not _index_by_id.has(id):
		return {}
	return _blocks[int(_index_by_id[id])]