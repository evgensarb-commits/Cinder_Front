class_name WeaponState
extends RefCounted

## Состояние оружия отделения: БК и режим огня (MECHANICS.md §3a/§3b).
##
## Одна «атака» = одна очередь = burstSize патронов (MECHANICS §3c: очередь = ОДНА атака).
## Никаких вычислений на каждую пулю: hits считаются пакетом.
##
## Данные приходят из data/weapons.json — здесь нет ни одного числа баланса.

var weapon_id: String = ""
var weapon_type: String = ""
var caliber: String = ""
## Теги оружия из данных: sidearm (пистолет), anti_tank, rifle, mg, ...
var tags: PackedStringArray = PackedStringArray()

var mag_capacity: int = 30
var reload_time: float = 2.5
var carried_mags: int = 6
var range_m: float = 45.0
var accuracy: float = 0.55
var damage: float = 22.0

## Режим огня: "burst" (стрелковка), "sustained"/"short" (пулемёт).
var fire_mode: String = "burst"
var available_modes: Array[String] = []

var burst_size: int = 4
var burst_pause: float = 0.9

# --- Состояние БК ---
## Патронов в текущем магазине.
var rounds_in_mag: int = 0
## Полных магазинов в запасе (без текущего).
var spare_mags: int = 0
## Идёт перезарядка: осталось секунд.
var reload_remaining: float = 0.0

# Статистика для лога (TESTS.md: лог патронов).
var shots_fired: int = 0
var reloads_done: int = 0
var ammo_restored: int = 0

## Сырые данные оружия — для параметров режимов МГ.
var _raw_def: Dictionary = {}
var _accuracy_multiplier: float = 1.0
var _damage_multiplier: float = 1.0


func setup(weapon_def: Dictionary) -> void:
	_raw_def = weapon_def
	weapon_id = str(weapon_def.get("id", "weapon"))
	weapon_type = str(weapon_def.get("type", "rifle"))
	caliber = str(weapon_def.get("caliber", ""))
	tags = PackedStringArray()
	var raw_tags: Variant = weapon_def.get("tags", [])
	if typeof(raw_tags) == TYPE_ARRAY:
		for tag in raw_tags:
			tags.append(str(tag))
	mag_capacity = maxi(int(weapon_def.get("magCapacity", mag_capacity)), 1)
	reload_time = maxf(float(weapon_def.get("reloadTime", reload_time)), 0.1)
	carried_mags = maxi(int(weapon_def.get("carriedMags", carried_mags)), 0)
	range_m = maxf(float(weapon_def.get("range", range_m)), 1.0)
	accuracy = clampf(float(weapon_def.get("accuracy", accuracy)), 0.0, 1.0)
	damage = maxf(float(weapon_def.get("damage", damage)), 0.0)
	fire_mode = str(weapon_def.get("fireMode", fire_mode))

	available_modes.clear()
	var modes: Variant = weapon_def.get("availableModes", [])
	if typeof(modes) == TYPE_ARRAY:
		for entry in modes:
			available_modes.append(str(entry))
	if available_modes.is_empty():
		available_modes.append(fire_mode)
	if not available_modes.has(fire_mode):
		fire_mode = available_modes[0]

	_apply_mode()
	rounds_in_mag = mag_capacity
	spare_mags = carried_mags
	reload_remaining = 0.0


## Переключить режим огня (кнопка G). Возвращает новый режим.
func toggle_fire_mode() -> String:
	if available_modes.size() <= 1:
		return fire_mode
	var index := available_modes.find(fire_mode)
	fire_mode = available_modes[(index + 1) % available_modes.size()]
	_apply_mode()
	return fire_mode


func set_fire_mode(mode: String) -> void:
	if not available_modes.has(mode):
		return
	fire_mode = mode
	_apply_mode()


## Применить параметры текущего режима к очереди/множителям.
func _apply_mode() -> void:
	if _raw_def.is_empty():
		return
	burst_size = maxi(int(_raw_def.get("burstSize", burst_size)), 1)
	burst_pause = maxf(float(_raw_def.get("burstPause", burst_pause)), 0.05)
	_accuracy_multiplier = 1.0
	_damage_multiplier = 1.0

	var modes: Variant = _raw_def.get("modes", {})
	if typeof(modes) != TYPE_DICTIONARY:
		return
	var mode_def: Variant = (modes as Dictionary).get(fire_mode, {})
	if typeof(mode_def) != TYPE_DICTIONARY:
		return
	var dict: Dictionary = mode_def
	burst_size = maxi(int(dict.get("burstSize", burst_size)), 1)
	burst_pause = maxf(float(dict.get("burstPause", burst_pause)), 0.05)
	_accuracy_multiplier = float(dict.get("accuracyMultiplier", 1.0))
	_damage_multiplier = float(dict.get("damageMultiplier", 1.0))


func effective_accuracy() -> float:
	return clampf(accuracy * _accuracy_multiplier, 0.0, 1.0)


func effective_damage() -> float:
	return damage * _damage_multiplier


## Можно ли открыть огонь прямо сейчас.
func can_fire() -> bool:
	if reload_remaining > 0.0:
		return false
	return rounds_in_mag > 0


## Есть ли вообще патроны (магазин или запас).
func has_ammo() -> bool:
	return rounds_in_mag > 0 or spare_mags > 0


## Сколько патронов уйдёт в следующей атаке (не больше, чем в магазине).
func next_burst_size() -> int:
	return mini(burst_size, rounds_in_mag)


## Потратить патроны за атаку. Возвращает реально потраченное количество.
func consume_rounds(count: int) -> int:
	var spent := mini(count, rounds_in_mag)
	rounds_in_mag -= spent
	shots_fired += spent
	return spent


## Начать перезарядку, если есть запас и магазин не полон.
func try_start_reload() -> bool:
	if reload_remaining > 0.0:
		return false
	if rounds_in_mag >= mag_capacity:
		return false
	if spare_mags <= 0:
		return false
	reload_remaining = reload_time
	return true


## Тик перезарядки. true — перезарядка завершилась в этот тик.
func tick_reload(delta: float) -> bool:
	if reload_remaining <= 0.0:
		return false
	reload_remaining -= delta
	if reload_remaining > 0.0:
		return false
	reload_remaining = 0.0
	if spare_mags > 0:
		spare_mags -= 1
		rounds_in_mag = mag_capacity
		reloads_done += 1
		return true
	return false


## Пополнение БК у строения (M2.3). Медики НЕ пополняют БК — это отдельный вызов.
## Сначала добивается текущий магазин, затем запас до carriedMags.
## Возвращает число восстановленных патронов (для лога).
func restore_ammo(rounds: int) -> int:
	if rounds <= 0:
		return 0
	var remaining := rounds
	var restored := 0

	if rounds_in_mag < mag_capacity:
		var to_mag := mini(remaining, mag_capacity - rounds_in_mag)
		rounds_in_mag += to_mag
		restored += to_mag
		remaining -= to_mag

	if remaining > 0 and spare_mags < carried_mags:
		var mags_room := carried_mags - spare_mags
		var full_mags := remaining / mag_capacity
		var to_add := mini(full_mags, mags_room)
		if to_add > 0:
			spare_mags += to_add
			restored += to_add * mag_capacity

	ammo_restored += restored
	return restored


## Текстовое состояние для HUD/лога.
func ammo_text() -> String:
	if reload_remaining > 0.0:
		return "%d/%d ↻%.1fс" % [rounds_in_mag, spare_mags, reload_remaining]
	return "%d/%d" % [rounds_in_mag, spare_mags]
