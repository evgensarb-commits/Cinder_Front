class_name CombatDirector
extends Node

## M2 — конвейер боя по MECHANICS.md §2b: обнаружение → дистанция → атака.
##
## Ключевые правила (патч 1, §2b п.1):
## - ОБНАРУЖЕНИЕ = кандидаты (вражеские отделения в радиусе обзора) + line_clear к каждому.
##   НЕ полный пересчёт клеток радиуса. Полный оверлей — только debug (F2).
## - Кэш цели живёт 0.3–0.5 с.
## - ПЕРЕД атакой — ОДНА повторная проверка линии по сетке (цель могла уйти за стену).
## - Очередь = ОДНА атака (пакетный расчёт), без лучей на пулю.
##
## Числа (интервал обнаружения, урон, дальности) — из data/*.json и CombatMath.

## Интервал обнаружения, с (MECHANICS §2b: [ЧЕРНОВИК] 0.3–0.5 с).
@export var detection_interval: float = 0.4
## Группа, в которой лежат отделения.
@export var squads_group: StringName = &"squads"
## Строения пополнения БК (M2.3): узлы в этой группе.
@export var supply_group: StringName = &"supply_points"
@export var grid: GridData
## Включена ли авто-стрельба игрока (тест-тумблер).
## С M2.5 огонь открывается ПРИКАЗОМ (ПКМ по врагу) и режимом огня отряда,
## а не безусловно: автострельба по умолчанию выключена.
@export var auto_fire_enabled: bool = false
## Детерминированный seed боя (MECHANICS §1).
@export var combat_seed: int = 1337

## Замеры для отчёта/самопроверки.
var last_detection_ms: float = 0.0
var last_attack_ms: float = 0.0
var detection_ticks: int = 0

var _detection_timer: float = 0.0
var _rng := RandomNumberGenerator.new()
var _squads: Array[Squad] = []
# squad -> {target: Squad, expires: float}
var _target_cache: Dictionary = {}


func _ready() -> void:
	_rng.seed = combat_seed


func register_squad(squad: Squad) -> void:
	if squad == null or _squads.has(squad):
		return
	_squads.append(squad)


func unregister_squad(squad: Squad) -> void:
	_squads.erase(squad)
	_target_cache.erase(squad)


func _process(delta: float) -> void:
	_detection_timer += delta
	var run_detection := _detection_timer >= detection_interval
	if run_detection:
		_detection_timer = 0.0

	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		# Обнаружение (M2.1) + передача автоцели отряду (режимы огня).
		if run_detection:
			_detect_for(squad)
		# Стрельба только для игрока и только если есть оружие.
		if auto_fire_enabled and squad.team == "player":
			_try_fire(squad)
	# Пополнение БК у строений (M2.3)
	_tick_supply(delta)


## ОБНАРУЖЕНИЕ по кандидатам (патч 1, MECHANICS §2b п.1).
## Кандидаты = вражеские отделения в радиусе обзора; к каждому — line_clear по сетке.
## Никакого пересчёта всех клеток радиуса.
func _detect_for(squad: Squad) -> void:
	if squad.is_dummy or squad.effective_view_radius() <= 0.0:
		# Заглушка/отряд без обзора не обнаруживает — сбрасываем автоцель.
		squad.set_detected_target(null)
		return
	var started := Time.get_ticks_usec()
	var center := squad.get_footprint_center()
	var best: Squad
	var best_distance := INF
	var candidates := 0

	for other in _squads:
		if other == squad or other == null or not is_instance_valid(other):
			continue
		if other.team == squad.team:
			continue
		if other.alive_count() <= 0:
			continue
		var distance := center.distance_to(other.get_footprint_center())
		# Кандидат по радиусу, а не по клеткам.
		# POLY-1.6: буря режет обзор наружу (×0.50), а цель в буре труднее
		# заметить (×0.30) — оба множителя из data/cover.json.
		if distance > squad.effective_view_radius():
			continue
		if distance > squad.view_radius * other.detection_multiplier():
			continue
		candidates += 1
		if distance >= best_distance:
			continue
		# Линия по сетке — только для кандидатов (≤10 целей, патч TESTS 22).
		if squad.has_line_to(other):
			best_distance = distance
			best = other

	_target_cache[squad] = {
		"target": best,
		"expires": Time.get_ticks_msec() / 1000.0 + detection_interval
	}
	# Передаём автоцель отряду: режимы «огонь без приказа» и «ответный огонь»
	# стреляют сами по обнаруженному врагу (M2.5 / INF-1).
	squad.set_detected_target(best)
	last_detection_ms = (Time.get_ticks_usec() - started) / 1000.0
	detection_ticks += 1
	if best == null and candidates > 0:
		print("[ОБНАРУЖЕНИЕ] '%s': %d кандидатов, все за укрытием" % [squad.squad_id, candidates])


## Текущая цель из кэша (null, если кэш пуст/истёк/цель освобождена).
func get_cached_target(squad: Squad) -> Squad:
	if squad == null or not is_instance_valid(squad):
		return null
	var entry: Variant = _target_cache.get(squad)
	if typeof(entry) != TYPE_DICTIONARY:
		return null
	var dict: Dictionary = entry
	var now := Time.get_ticks_msec() / 1000.0
	if now > float(dict.get("expires", 0.0)):
		return null
	# Цель могла быть удалена (тест/гибель отделения) — кэш чистим.
	var target = dict.get("target")
	if target == null:
		return null
	if not is_instance_valid(target):
		_target_cache.erase(squad)
		return null
	return target as Squad


## Попытка ОДНОЙ атаки (M2.2). Перед выстрелом — повторная проверка линии (§2c).
func _try_fire(squad: Squad) -> void:
	if not squad.can_attack():
		return
	var target := get_cached_target(squad)
	if target == null:
		return
	# Повторная проверка линии внутри perform_attack (MECHANICS §2b п.3).
	var started := Time.get_ticks_usec()
	var result := squad.perform_attack(target, _rng.randf())
	last_attack_ms = (Time.get_ticks_usec() - started) / 1000.0
	if not bool(result.get("fired", false)) and result.get("reason", "") != "":
		# Причина уже залогирована внутри perform_attack для line blocked.
		pass


## Пополнение БК у строений снабжения (M2.3). Медики НЕ пополняют БК.
func _tick_supply(delta: float) -> void:
	var nodes := get_tree().get_nodes_in_group(supply_group)
	if nodes.is_empty():
		return
	for squad in _squads:
		if squad == null or not is_instance_valid(squad) or squad.weapon == null:
			continue
		if squad.alive_count() <= 0:
			continue
		for node in nodes:
			var supply := node as SupplyPoint
			if supply == null:
				continue
			if not supply.is_in_range(squad.get_footprint_center()):
				continue
			var rounds := int(round(supply.ammo_per_second * delta))
			if rounds > 0:
				squad.resupply(rounds)
			break


## Итоговая сводка по всем отделениям — для тестов/отчёта.
func battle_summary() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var entry := squad.combat_summary()
		entry["id"] = squad.squad_id
		entry["team"] = squad.team
		result.append(entry)
	return result
