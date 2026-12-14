# > SUPERSEDED by README и решением R1 (огонь = пер-выстрел, без пакетов/компрессии) от 2026-12. Временная база под пер-выстрел — НЕ удалять, переписать под per-shot. Актуальная спецификация — README.md.
class_name WeaponGroup
extends RefCounted

## INF-3 — ГРУППА ОРУЖИЯ отделения. ДВЕ МОДЕЛИ СТРЕЛЬБЫ:
##
## 1) ВИНТОВКИ (группа rifles) — КОМПРЕССИЯ стволов:
##      interval           = max(base_interval - N × interval_step, interval_floor)
##      num_subpackets     = N
##      subpacket_interval = interval / N
##      damage_per_subpacket = damage_per_cycle / N
##    Урон за ЦИКЛ ФИКСИРОВАН (damage_per_cycle), сколько бы стволов ни было.
##    Больше стволов → чаще пакеты, но не больше урона за цикл.
##
## 2) ПУЛЕМЁТ (группа mg) — РЕЖИМЫ ОГНЯ:
##    Интервал задаётся РЕЖИМОМ (long/short), формула стволов НЕ применяется.
##    Каждый пулемёт — отдельное оружие, стреляет независимо.
##    Лента (belt_capacity), перезарядка (reload_time), запасные ленты.
##
## У каждой группы свой таймер наведения и огня.
## Числа приходят из data/weapons.json — здесь нет чисел баланса.

enum State {
	## Нет цели / вне дальности / LOS нет / БК пуст.
	IDLE,
	## Идёт наведение (aim_time).
	AIMING,
	## Идёт цикл: пакеты с интервалом.
	FIRING,
	## Пулемёт перезаряжается.
	RELOADING
}

## Модель стрельбы группы.
enum Model {
	RIFLE_COMPRESSION,  ## винтовки: компрессия стволов
	MG_FIRE_MODES       ## пулемёт: режимы огня + лента
}

var group_id: String = ""
var weapon_id: String = ""
var weapon_name: String = ""
## Включена ли группа в этом этапе.
var enabled: bool = false
## Ручное отключение игроком (клик по индикатору БК). Отдельно от `enabled`:
## `enabled` — из данных, `user_disabled` — временный переключатель для отладки,
## чтобы можно было проверить стрельбу винтовок и пулемёта по отдельности.
var user_disabled: bool = false
## Модель расчёта.
var model: Model = Model.RIFLE_COMPRESSION

# --- Общие данные оружия (из JSON) ---
var damage_per_cycle: float = 0.0
var damage_per_packet: float = 0.0
var ap: float = 0.0
var aim_time: float = 1.0
var dist_bands: Array = []
var band_bonus: Array = []
var fixed_magnification_min: float = 50.0
var base_accuracy: float = 50.0
var can_fire_on_move: bool = true
var move_penalty: float = 0.0
var cover_ignore: float = 0.0

# --- Винтовки: компрессия ---
var base_interval: float = 6.0
var interval_step: float = 0.25
var interval_floor: float = 0.25
var rounds_per_subpacket: int = 3
var has_reload: bool = false
var ammo_pool_max: int = 0
var suppression_per_subpacket: float = 1.0

# --- Пулемёт: режимы и лента ---
var belt_capacity: int = 250
var current_belt: int = 0
var reload_time: float = 8.0
var spare_belts: int = 2
var reload_timer: float = 0.0
var fire_mode: String = "long"
var fire_modes: Dictionary = {}
var default_fire_mode: String = "long"

# --- Состояние ---
var state: State = State.IDLE
var aim_timer: float = 0.0
var subpacket_timer: float = 0.0
var subpacket_index: int = 0
var last_barrel_count: int = 0
var ranging_stacks: int = 0
var ammo_pool: int = 0

# --- Статистика ---
var subpackets_total: int = 0
var hits_total: int = 0
var damage_total: float = 0.0
var ammo_spent_total: int = 0
var suppression_total: float = 0.0
var reloads_total: int = 0
## INF-3: плавный счётчик БК. Убывает ПОСТЕПЕННО в течение интервала пакета,
## а не скачком на весь пакет — так счётчик выглядит как «обработка каждого
## выстрела». Никогда не опускается ниже истинного значения current_belt.
var display_rounds: float = 0.0
## Сколько патронов «стерто» при последней перезарядке (неполный пакет).
var discarded_rounds_total: int = 0
## INF-3: индекс бойца, выпустившего последний пакет. Нужен визуалу, чтобы
## трассер шёл ИМЕННО от стрелявшего — тогда видно, кто вооружён пулемётом.
var last_shooter_index: int = -1


## Загрузить данные оружия. Вызывается один раз при спавне.
func setup(weapon_def: Dictionary) -> void:
	weapon_id = str(weapon_def.get("id", ""))
	weapon_name = str(weapon_def.get("name", weapon_id))
	group_id = str(weapon_def.get("group", "rifles"))
	enabled = bool(weapon_def.get("enabled", false))

	ap = float(weapon_def.get("ap", 0.0))
	aim_time = maxf(float(weapon_def.get("aim_time", aim_time)), 0.0)
	dist_bands = _as_float_array(weapon_def.get("dist_bands", []))
	band_bonus = _as_float_array(weapon_def.get("band_bonus", []))
	fixed_magnification_min = float(weapon_def.get("fixed_magnification_min", 0.0))
	base_accuracy = float(weapon_def.get("base_accuracy", 50.0))
	can_fire_on_move = bool(weapon_def.get("can_fire_on_move", true))
	move_penalty = float(weapon_def.get("move_penalty", 0.0))
	cover_ignore = clampf(float(weapon_def.get("cover_ignore", 0.0)), 0.0, 1.0)

	# Модель определяется типом группы.
	if group_id == "mg":
		model = Model.MG_FIRE_MODES
		_setup_mg(weapon_def)
	else:
		model = Model.RIFLE_COMPRESSION
		_setup_rifle(weapon_def)

	reset_state()


func _setup_rifle(weapon_def: Dictionary) -> void:
	damage_per_cycle = maxf(float(weapon_def.get("damage_per_cycle", 0.0)), 0.0)
	base_interval = maxf(float(weapon_def.get("base_interval", base_interval)), 0.01)
	interval_step = maxf(float(weapon_def.get("interval_step",
		weapon_def.get("barrel_step", interval_step))), 0.0)
	interval_floor = maxf(float(weapon_def.get("interval_floor", interval_floor)), 0.01)
	rounds_per_subpacket = maxi(int(weapon_def.get("rounds_per_subpacket", 3)), 1)
	has_reload = bool(weapon_def.get("has_reload", false))
	ammo_pool_max = maxi(int(weapon_def.get("ammo_pool", 0)), 0)
	ammo_pool = ammo_pool_max
	suppression_per_subpacket = maxf(
		float(weapon_def.get("suppression_per_subpacket", 1.0)), 0.0)


func _setup_mg(weapon_def: Dictionary) -> void:
	damage_per_packet = maxf(float(weapon_def.get("damage_per_packet", 0.0)), 0.0)
	belt_capacity = maxi(int(weapon_def.get("belt_capacity", 250)), 1)
	current_belt = belt_capacity
	reload_time = maxf(float(weapon_def.get("reload_time", 8.0)), 0.1)
	spare_belts = maxi(int(weapon_def.get("spare_belts", 2)), 0)
	fire_modes = {}
	var raw: Variant = weapon_def.get("fire_modes", {})
	if typeof(raw) == TYPE_DICTIONARY:
		for key in (raw as Dictionary).keys():
			fire_modes[str(key)] = (raw as Dictionary)[key]
	default_fire_mode = str(weapon_def.get("default_fire_mode", "long"))
	fire_mode = default_fire_mode if fire_modes.has(default_fire_mode) \
		else (str(fire_modes.keys()[0]) if not fire_modes.is_empty() else "long")


## Работает ли группа СЕЙЧАС: включена данными и не отключена игроком.
func is_active() -> bool:
	return enabled and not user_disabled


## Переключить ручное отключение. Возвращает новое состояние (true = работает).
func toggle_user_disabled() -> bool:
	user_disabled = not user_disabled
	if user_disabled:
		# Отключили на ходу — сбрасываем боевой цикл, чтобы не «дотягивал» пакет.
		reset_state()
	return not user_disabled


## Сбросить ручное отключение (например, при выборе отряда).
func clear_user_disabled() -> void:
	user_disabled = false


## Сбросить боевое состояние (не данные и не БК).
func reset_state() -> void:
	state = State.IDLE
	aim_timer = 0.0
	subpacket_timer = 0.0
	subpacket_index = 0
	ranging_stacks = 0
	reload_timer = 0.0


## Полный сброс (для тестов).
func reset_all() -> void:
	reset_state()
	if model == Model.RIFLE_COMPRESSION:
		ammo_pool = ammo_pool_max
	else:
		current_belt = belt_capacity
	subpackets_total = 0
	hits_total = 0
	damage_total = 0.0
	ammo_spent_total = 0
	suppression_total = 0.0
	reloads_total = 0
	discarded_rounds_total = 0
	display_rounds = float(current_belt if model == Model.MG_FIRE_MODES else ammo_pool)


# ============================================================================
# РАСЧЁТНЫЕ ВЕЛИЧИНЫ
# ============================================================================

## Интервал ЦИКЛА (винтовки) или ПАКЕТА (пулемёт) при текущем N.
##
## ВАЖНО (уточнение автора INF-3): ПЕРВЫЙ ствол НЕ даёт ускорения.
## Модификатор -0.25 с/ствол работает только со ВТОРОГО ствола:
##   1 ствол  → 6.0 с      (просто деление на 6, бонуса нет)
##   2 ствола → 6.0 - 0.5 = 5.5 с
##   4 ствола → 6.0 - 1.0 = 5.0 с
##   8 стволов → 6.0 - 2.0 = 4.0 с
## Поэтому при N=1 интервал равен базовому, а не base - step.
func cycle_interval(barrel_count: int) -> float:
	if model == Model.MG_FIRE_MODES:
		return _mode_interval()
	var n := maxi(barrel_count, 1)
	# Один ствол — бонуса компрессии нет.
	if n < 2:
		return base_interval
	return maxf(base_interval - float(n) * interval_step, interval_floor)


## Интервал между подпакетами внутри цикла (винтовки) / пакетами (МГ).
func subpacket_interval(barrel_count: int) -> float:
	if model == Model.MG_FIRE_MODES:
		return _mode_interval()
	var cycle := cycle_interval(barrel_count)
	return cycle / float(maxi(barrel_count, 1))


## Урон одного подпакета (винтовки) / пакета (МГ).
func subpacket_damage(barrel_count: int) -> float:
	if model == Model.MG_FIRE_MODES:
		return damage_per_packet
	return CombatMath.subpacket_damage(damage_per_cycle, barrel_count)


## Сколько подпакетов в цикле (= N для винтовок, 1 для МГ).
func subpacket_count() -> int:
	if model == Model.MG_FIRE_MODES:
		return 1
	return maxi(last_barrel_count, 0)


## Множитель пристрелки (1.0…1.20).
func ranging_multiplier() -> float:
	return CombatMath.ranging_multiplier(ranging_stacks)


## Текущая прибавка пристрелки как доля (0.0…0.20).
func ranging_value() -> float:
	return minf(float(ranging_stacks) * CombatMath.RANGING_STEP, CombatMath.RANGING_CAP)


## Максимальная дистанция огня (последняя граница полос).
func max_range() -> float:
	if dist_bands.is_empty():
		return 0.0
	return float(dist_bands[dist_bands.size() - 1])


# --- Пулемёт: режимы ---

func _mode_interval() -> float:
	var mode := _mode_data()
	return maxf(float(mode.get("interval", 0.5)), 0.01)


func _mode_data() -> Dictionary:
	var entry: Variant = fire_modes.get(fire_mode, {})
	if typeof(entry) == TYPE_DICTIONARY:
		return entry
	return {}


## Патронов за пакет текущего режима.
func rounds_per_packet() -> int:
	if model == Model.MG_FIRE_MODES:
		return maxi(int(_mode_data().get("rounds_per_packet", 1)), 1)
	return rounds_per_subpacket


## Модификатор точности текущего режима, пункты (−20 / +10).
func accuracy_modifier() -> float:
	if model == Model.MG_FIRE_MODES:
		return float(_mode_data().get("accuracy_modifier", 0.0))
	return 0.0


## Подавление за пакет/подпакет.
func suppression_per_packet() -> float:
	if model == Model.MG_FIRE_MODES:
		return maxf(float(_mode_data().get("suppression_per_packet", 0.0)), 0.0)
	return suppression_per_subpacket


## Переключить режим огня МГ. Возвращает новый режим.
func toggle_fire_mode() -> String:
	if model != Model.MG_FIRE_MODES or fire_modes.size() <= 1:
		return fire_mode
	var keys: Array = fire_modes.keys()
	var index := keys.find(fire_mode)
	fire_mode = str(keys[(index + 1) % keys.size()])
	reset_state()
	return fire_mode


func set_fire_mode(mode: String) -> void:
	if not fire_modes.has(mode):
		return
	fire_mode = mode
	reset_state()


func fire_mode_label() -> String:
	match fire_mode:
		"long":
			return "длинные"
		"short":
			return "короткие"
		_:
			return fire_mode


# --- Боеприпасы ---

## Есть ли чем стрелять следующий пакет.
func has_ammo() -> bool:
	if model == Model.MG_FIRE_MODES:
		return current_belt >= rounds_per_packet() or spare_belts > 0
	return ammo_pool >= rounds_per_subpacket


## Патронов в стволе/ленте (для HUD).
func rounds_ready() -> int:
	if model == Model.MG_FIRE_MODES:
		return current_belt
	return ammo_pool


## Потратить БК за пакет. Возвращает реально потраченное.
func consume_ammo() -> int:
	var per_packet := rounds_per_packet()
	if model == Model.MG_FIRE_MODES:
		var spent := mini(per_packet, current_belt)
		current_belt -= spent
		ammo_spent_total += spent
		return spent
	var spent := mini(per_packet, ammo_pool)
	ammo_pool -= spent
	ammo_spent_total += spent
	return spent


## Пополнить БК у строения снабжения. Медики НЕ пополняют.
func resupply(rounds: int) -> int:
	if rounds <= 0:
		return 0
	if model == Model.MG_FIRE_MODES:
		# Сначала добиваем текущую ленту, затем запасные до spare_belts.
		var added := 0
		if current_belt < belt_capacity:
			var to_belt := mini(rounds, belt_capacity - current_belt)
			current_belt += to_belt
			added += to_belt
			rounds -= to_belt
		var max_belts := spare_belts
		while rounds >= belt_capacity and spare_belts < max_belts + 10:
			spare_belts += 1
			rounds -= belt_capacity
			added += belt_capacity
		return added
	var room := ammo_pool_max - ammo_pool
	var added := mini(rounds, maxi(room, 0))
	ammo_pool += added
	return added


## Добавить стак пристрелки.
func add_ranging_stack() -> void:
	ranging_stacks = mini(ranging_stacks + 1, CombatMath.RANGING_MAX_STACKS)


## Сбросить пристрелку в ноль.
func reset_ranging() -> void:
	ranging_stacks = 0


# ============================================================================
# ТИК
# ============================================================================

## INF-3 — ПЛАВНЫЙ СЧЁТЧИК БК.
## Истинное значение меняется скачком на весь пакет (так устроена математика:
## пакет — одно событие). Но игроку нужен счётчик, который «обрабатывает
## каждый выстрел». Поэтому display_rounds подтягивается к current_belt со
## скоростью реального расхода: rounds_per_packet / interval патронов в секунду.
## Никогда не опускается ниже истинного остатка.
func _tick_display(delta: float) -> void:
	var target := float(current_belt) if model == Model.MG_FIRE_MODES \
		else float(ammo_pool)
	if display_rounds <= target:
		# Отстаёт или равен — подтягиваем мгновенно (перезарядка, пополнение).
		display_rounds = target
		return
	# Идёт расход: тянем вниз с реальной скоростью стрельбы.
	var interval := _mode_interval() if model == Model.MG_FIRE_MODES \
		else subpacket_interval(maxi(last_barrel_count, 1))
	var per_packet := float(rounds_per_packet())
	if interval > 0.001 and per_packet > 0.0:
		display_rounds = maxf(display_rounds - (per_packet / interval) * delta, target)
	else:
		display_rounds = target


## Сколько патронов показывать в счётчике (плавно, дробно).
func rounds_displayed() -> float:
	return display_rounds


## Продвинуть таймеры группы.
## Возвращает true, если в этом кадре надо выпустить ОДИН пакет.
func tick(
		delta: float,
		has_target: bool,
		can_engage: bool,
		barrel_count: int,
		is_moving: bool
) -> bool:
	last_barrel_count = barrel_count
	_tick_display(delta)

	# Перезарядка МГ идёт независимо: её нельзя прервать условиями огня.
	if state == State.RELOADING:
		reload_timer -= delta
		if reload_timer > 0.0:
			return false
		_finish_reload()
		# Сразу переходим к наведению после перезарядки.
		state = State.AIMING
		aim_timer = 0.0
		return false

	if not is_active() or barrel_count <= 0 or not has_target or not can_engage:
		if state != State.IDLE:
			state = State.IDLE
			aim_timer = 0.0
			subpacket_timer = 0.0
			subpacket_index = 0
		return false

	if not _has_ammo_for_next():
		# Патроны кончились: МГ уходит в перезарядку, винтовки просто молчат.
		if model == Model.MG_FIRE_MODES and spare_belts > 0:
			_start_reload()
		else:
			state = State.IDLE
			aim_timer = 0.0
			subpacket_timer = 0.0
			subpacket_index = 0
		return false

	# Пристрелка при непрерывном движении строго 0.
	if is_moving and not can_fire_on_move:
		reset_ranging()

	match state:
		State.IDLE:
			state = State.AIMING
			aim_timer = 0.0
			subpacket_timer = 0.0
			subpacket_index = 0
			return false
		State.AIMING:
			aim_timer += delta
			if aim_timer >= aim_time:
				state = State.FIRING
				subpacket_timer = 0.0
				subpacket_index = 0
			return false
		State.FIRING:
			subpacket_timer -= delta
			if subpacket_timer > 0.0:
				return false
			# Пора выпустить пакет.
			subpacket_timer += subpacket_interval(barrel_count)
			subpacket_index += 1
			if subpacket_index >= subpacket_count():
				subpacket_index = 0
			return true
	return false


## Хватает ли патронов именно на СЛЕДУЮЩИЙ пакет из текущей ленты/пула.
##
## ВАЖНО: для пулемёта это проверка ТЕКУЩЕЙ ленты, без учёта запасных.
## Иначе при ленте 10 патронов и пакете на 12 «патроны есть» (за счёт запаса),
## и пулемёт пытается стрелять, не уходя в перезарядку.
func _has_ammo_for_next() -> bool:
	var per_packet := rounds_per_packet()
	if model == Model.MG_FIRE_MODES:
		return current_belt >= per_packet
	return ammo_pool >= per_packet


func _start_reload() -> void:
	# INF-3: если в ленте осталось меньше, чем нужно на пакет, остаток
	# «стирается» — он не переносится в новую ленту (просьба автора).
	if current_belt > 0 and current_belt < rounds_per_packet():
		discarded_rounds_total += current_belt
		ammo_spent_total += current_belt
		print("[ПУЛЕМЁТ] в ленте %d патр. — меньше пакета (%d), остаток стёрт" % [
			current_belt, rounds_per_packet()])
		current_belt = 0
	state = State.RELOADING
	reload_timer = reload_time
	subpacket_timer = 0.0
	subpacket_index = 0
	aim_timer = 0.0


func _finish_reload() -> void:
	reload_timer = 0.0
	if spare_belts > 0:
		spare_belts -= 1
		current_belt = belt_capacity
		# Счётчик прыгает на полную ленту — это не «расход», подтягиваем сразу.
		display_rounds = float(current_belt)
		reloads_total += 1
	state = State.IDLE


## Сколько всего патронов осталось (лента + запасные).
func total_rounds() -> int:
	if model == Model.MG_FIRE_MODES:
		return current_belt + spare_belts * belt_capacity
	return ammo_pool


## Сколько пакетов хватит ленты (для отчёта/инспектора).
func packets_per_belt() -> float:
	if model != Model.MG_FIRE_MODES:
		return 0.0
	return float(belt_capacity) / float(maxi(rounds_per_packet(), 1))


## Время отстрела одной ленты, с (§3.3).
func belt_fire_duration() -> float:
	return packets_per_belt() * _mode_interval()


## Максимум возможного БК (для шкалы HUD).
func ammo_max_total() -> int:
	if model == Model.MG_FIRE_MODES:
		return belt_capacity * (1 + spare_belts)
	return ammo_pool_max


## Сколько секунд до следующего пакета (для инспектора).
func time_to_next_subpacket() -> float:
	if state != State.FIRING:
		return 0.0
	return maxf(subpacket_timer, 0.0)


## Прогресс наведения 0…1.
func aim_progress() -> float:
	if aim_time <= 0.0:
		return 1.0
	return clampf(aim_timer / aim_time, 0.0, 1.0)


## Текстовая метка состояния.
func state_label() -> String:
	match state:
		State.AIMING:
			return "наведение"
		State.FIRING:
			if model == Model.MG_FIRE_MODES:
				return "огонь (%s)" % fire_mode_label()
			return "огонь"
		State.RELOADING:
			return "перезарядка %.1f с" % maxf(reload_timer, 0.0)
		_:
			return "ожидание"


static func _as_float_array(value: Variant) -> Array:
	var result: Array = []
	if typeof(value) == TYPE_ARRAY:
		for entry in value:
			result.append(float(entry))
	return result