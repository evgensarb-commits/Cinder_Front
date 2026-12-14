# > SUPERSEDED by README и решением R1 (огонь = пер-выстрел, без пакетов/компрессии) от 2026-12. Временная база под пер-выстрел — НЕ удалять, переписать под per-shot. Актуальная спецификация — README.md.
class_name CombatLog
extends RefCounted

## INF-1.6 — ФАЙЛОВЫЙ ЛОГ БОЯ (в M2 был только консольный).
##
## Две независимые функции:
## 1) КОЛЬЦЕВОЙ БУФЕР последних N подпакетов — для инспектора (F4). Живёт всегда,
##    стоит копейки (запись в массив фиксированной длины).
## 2) ФАЙЛ user://combat_log.txt — пишется ТОЛЬКО когда включён.
##    По умолчанию ВЫКЛЮЧЕН: в M2 print искажал замеры в 25 раз, поэтому
##    перф-прогоны должны идти с выключенным логом.
##
## Медики БК не пополняют — это лог только боёв и пополнений у строений.

## Сколько последних записей хранить для инспектора.
const RING_SIZE := 30

## Включён ли файловый лог.
var enabled: bool = false
## Путь файла. По умолчанию user://combat_log.txt; если окружение не даёт
## писать в user:// — используется fallback (см. _open).
var path: String = "user://combat_log.txt"
## Запасной путь, если user:// недоступен (некоторые окружения/песочницы).
var fallback_path: String = "res://combat_log.txt"
## Реально использованный путь (для инспектора/отчёта).
var active_path: String = ""

var _file: FileAccess
## Кольцевой буфер записей подпакетов (Dictionary).
var _ring: Array[Dictionary] = []
var _started: bool = false


## Включить/выключить файловый лог. При включении файл перезаписывается.
func set_enabled(value: bool) -> void:
	if value == enabled:
		return
	enabled = value
	if value:
		_open()
	else:
		_close()


func toggle() -> bool:
	set_enabled(not enabled)
	return enabled


func _open() -> void:
	_close()
	# Пробуем user:// (как просил автор), при неудаче — fallback рядом с проектом.
	# В некоторых окружениях (песочница/headless) user:// недоступен для записи.
	DirAccess.make_dir_recursive_absolute("user://")
	_file = FileAccess.open(path, FileAccess.WRITE)
	active_path = path
	if _file == null:
		_file = FileAccess.open(fallback_path, FileAccess.WRITE)
		active_path = fallback_path
	if _file == null:
		enabled = false
		push_warning("CombatLog: не удалось открыть ни %s, ни %s" % [path, fallback_path])
		return
	_started = true
	_write_raw("# INF-1 combat log — %s" % Time.get_datetime_string_from_system())
	_write_raw("# time\tsquad\ttarget\tshooter\tchance%%\troll\thit\tdmg\tap_mult\tdist\tband\tranging\thp\tkilled\tammo")


func _close() -> void:
	if _file != null:
		_file.close()
		_file = null
	_started = false


func _write_raw(line: String) -> void:
	if _file == null:
		return
	_file.store_line(line)
	# Немедленный сброс: иначе при проверке файла во время боя он ещё пуст.
	_file.flush()


## Записать событие в кольцевой буфер (для инспектора).
func _push_ring(entry: Dictionary) -> void:
	_ring.append(entry)
	if _ring.size() > RING_SIZE:
		_ring.remove_at(0)


## Записать подпакет (и в буфер инспектора, и в файл — если включён).
func log_subpacket(entry: Dictionary) -> void:
	# Кольцевой буфер — всегда (для инспектора).
	_push_ring(entry)

	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\t%s\t%s\t%6.1f\t%5.3f\t%s\t%5.3f\t%4.2f\t%6.1f\t%+5.1f\tx%.3f\t%5.1f\t%d\t%d" % [
		float(entry.get("time", 0.0)),
		str(entry.get("squad", "")),
		str(entry.get("target", "")),
		str(entry.get("shooter", "")),
		float(entry.get("chance", 0.0)),
		float(entry.get("roll", 0.0)),
		"HIT" if bool(entry.get("hit", false)) else "miss",
		float(entry.get("damage", 0.0)),
		float(entry.get("ap_mult", 1.0)),
		float(entry.get("distance", 0.0)),
		float(entry.get("band_bonus", 0.0)),
		float(entry.get("ranging", 1.0)),
		float(entry.get("target_hp", 0.0)),
		int(entry.get("killed", 0)),
		int(entry.get("ammo", 0))
	])


func log_death(squad_id: String, soldier: String, role: String,
		hp_pool: float, alive: int) -> void:
	_push_ring({"kind": "death", "squad": squad_id, "soldier": soldier,
		"role": role, "target_hp": hp_pool, "alive": alive})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tDEATH\t%s (%s)\thp=%.1f\talive=%d" % [
		Time.get_ticks_msec() / 1000.0, squad_id, soldier, role, hp_pool, alive])


func log_resupply(squad_id: String, rounds: int, pool_after: int) -> void:
	_push_ring({"kind": "resupply", "squad": squad_id, "rounds": rounds,
		"ammo": pool_after})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tRESUPPLY\t+%d\tpool=%d" % [
		Time.get_ticks_msec() / 1000.0, squad_id, rounds, pool_after])


func log_line_blocked(squad_id: String, target_id: String) -> void:
	_push_ring({"kind": "line_blocked", "squad": squad_id, "target": target_id})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tLINE_BLOCKED\ttarget=%s" % [
		Time.get_ticks_msec() / 1000.0, squad_id, target_id])


## POLY-1.4: урон от радиации.
func log_radiation(squad_id: String, damage: float, source: String,
		hp_pool: float) -> void:
	_push_ring({"kind": "radiation", "squad": squad_id, "damage": damage,
		"source": source, "target_hp": hp_pool})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tRADIATION\t%.3f\t%s\thp=%.1f" % [
		Time.get_ticks_msec() / 1000.0, squad_id, damage, source, hp_pool])


## POLY-1.5: события окопки.
func log_digging(squad_id: String, event: String) -> void:
	_push_ring({"kind": "digging", "squad": squad_id, "event": event})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tDIGGING\t%s" % [
		Time.get_ticks_msec() / 1000.0, squad_id, event])


## POLY-1.3: вход/выход из здания.
func log_building(squad_id: String, event: String, building: String) -> void:
	_push_ring({"kind": "building", "squad": squad_id, "event": event,
		"building": building})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tBUILDING\t%s\t%s" % [
		Time.get_ticks_msec() / 1000.0, squad_id, event, building])


## POLY-1.3: применённый множитель укрытия (для тестов B1/B3/C1-C5).
func log_cover(squad_id: String, target_id: String, cover_id: String,
		channel: String, multiplier: float) -> void:
	_push_ring({"kind": "cover", "squad": squad_id, "target": target_id,
		"cover": cover_id, "channel": channel, "mult": multiplier})
	if not enabled or _file == null:
		return
	_write_raw("%7.2f\t%s\tCOVER\t%s\t%s\t%s\tx%.3f" % [
		Time.get_ticks_msec() / 1000.0, squad_id, target_id, cover_id,
		channel, multiplier])


## Последние записи для инспектора (копия).
func recent(count: int = RING_SIZE) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var start := maxi(_ring.size() - count, 0)
	for index in range(start, _ring.size()):
		result.append(_ring[index])
	return result


## Сколько записей в кольцевом буфере.
func size() -> int:
	return _ring.size()


## Очистить буфер (для тестов).
func clear_ring() -> void:
	_ring.clear()
