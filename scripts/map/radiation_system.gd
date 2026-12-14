class_name RadiationSystem
extends Node

## POLY-1.4 — РАДИАЦИЯ: тик РАЗ В СЕКУНДУ, не покадрово.
##
## Четыре источника (MECHANICS «Укрытия» §6): буря 0.25, воронка 0.12,
## остов 0.12, мусор 0.06 HP/с. Всё остальное — 0.
##
## Иммунитет: has_rhbz = true. Урон идёт в ОБЩИЙ пул HP отделения и копится,
## пока стоишь внутри.

## Период тика, с.
@export var tick_interval: float = 1.0
var cover_field: CoverField
var storm_field: StormField

var _timer: float = 0.0
## Замеры для отчёта.
var tick_count: int = 0
var last_tick_ms: float = 0.0
## Всего урона от радиации за бой (для отчёта).
var total_damage: float = 0.0


func _process(delta: float) -> void:
	_timer += delta
	if _timer < tick_interval:
		return
	var elapsed := _timer
	_timer = 0.0
	_tick(elapsed)


## Один тик по всем отрядам. Вызывается раз в секунду.
func _tick(elapsed: float) -> void:
	var started := Time.get_ticks_usec()
	tick_count += 1
	var squads := get_tree().get_nodes_in_group("squads")
	for node in squads:
		var squad := node as Squad
		if squad == null or not is_instance_valid(squad):
			continue
		if squad.alive_count() <= 0:
			continue
		# Иммунитет РХБЗ.
		if squad.has_rhbz:
			continue

		var rate := _rate_for(squad)
		if rate <= 0.0:
			continue
		var damage := rate * elapsed
		total_damage += damage
		squad.radiation_damage_total += damage
		squad.apply_damage_pool(damage)
		if squad.combat_log != null:
			squad.combat_log.log_radiation(squad.squad_id, damage,
				_source_for(squad), squad.get_hp_pool())
	last_tick_ms = (Time.get_ticks_usec() - started) / 1000.0


## Скорость радиации для отряда, HP/с.
func _rate_for(squad: Squad) -> float:
	var rate := 0.0
	if cover_field != null:
		var place := cover_field.occupied_place_of(squad)
		if place == null:
			place = cover_field.cover_at(squad.get_footprint_center())
		if place != null and place.def != null:
			rate += place.def.rad_per_sec
	if storm_field != null and storm_field.is_inside(squad.get_footprint_center()):
		rate += storm_field.rad_per_sec
	return rate


## Название источника (для лога).
func _source_for(squad: Squad) -> String:
	var parts: Array[String] = []
	if cover_field != null:
		var place := cover_field.occupied_place_of(squad)
		if place == null:
			place = cover_field.cover_at(squad.get_footprint_center())
		if place != null and place.def != null and place.def.rad_per_sec > 0.0:
			parts.append(place.def.display_name)
	if storm_field != null and storm_field.is_inside(squad.get_footprint_center()):
		parts.append(storm_field.display_name)
	return ", ".join(parts) if not parts.is_empty() else "радиация"


## Скорость радиации в точке (для инспектора).
func rate_at(point: Vector3) -> float:
	var rate := 0.0
	if cover_field != null:
		var place := cover_field.cover_at(point)
		if place != null and place.def != null:
			rate += place.def.rad_per_sec
	if storm_field != null and storm_field.is_inside(point):
		rate += storm_field.rad_per_sec
	return rate


func summary() -> String:
	return "радиация: тиков %d, последний %.3f мс, всего урона %.2f" % [
		tick_count, last_tick_ms, total_damage]