# > SUPERSEDED by README и решением R1 (огонь = пер-выстрел, без пакетов/компрессии) от 2026-12. Временная база под пер-выстрел — НЕ удалять, переписать под per-shot. Актуальная спецификация — README.md.
class_name CombatMath
extends RefCounted

## INF-1 — МОДЕЛЬ СТРЕЛЬБЫ ПЕХОТНОГО ОТДЕЛЕНИЯ (переделка, не надстройка над M2).
##
## Отделение = 10 человек, стреляют 8 (SG-71). Огонь ведётся ГРУППАМИ оружия
## (rifles / mg / rpg / ugl), у каждой свой таймер наведения и огня.
## В INF-1 работает только rifles.
##
## ЦИКЛ (INF-1.1):
##   cycle_interval    = max(base_interval - N*barrel_step, interval_floor)
##   subpacket_count   = N              (N — живые стволы группы)
##   subpacket_interval= cycle_interval / N
##   subpacket_damage  = damage_per_cycle / N
## Каждый подпакет = ОДНО событие: одна проверка линии по сетке, один бросок
## точности, расход БК = rounds_per_subpacket.
##
## ТОЧНОСТЬ (INF-1.2) — всё в ПУНКТАХ процента:
##   chance% = base_accuracy * (1 + ranging) + distance_bonus + move_penalty
##   затем множитель укрытия цели.
##   ranging: +0.025 за подпакет, кап +0.20 (8 подпакетов).
##
## БРОНЯ (INF-1.3): множитель = 1.0 + (AP - Armor) * armor_step, пол и кап —
## из data/combat.json (armor_min_floor / armor_max_cap); ниже пола урон 0.
##
## ВАЖНО: ни одного числа баланса здесь нет — все числа приходят из data/*.json.
## Здесь только ФОРМУЛЫ механики.

## Шаг пристрелки за один подпакет (INF-1.2).
const RANGING_STEP := 0.025
## Потолок пристрелки (INF-1.2: максимум x1.20).
const RANGING_CAP := 0.20
## Сколько подпакетов нужно до потолка (8).
const RANGING_MAX_STACKS := 8

## Укрытие цели режет шанс не более чем до этого множителя (как в M2).
const COVER_MIN_MULTIPLIER := 0.35

## Пороги таблицы AP/Armor (INF-1.3) убраны: числа пробития живут в
## data/combat.json (armor_step / armor_min_floor / armor_max_cap).


# ============================================================================
# INF-1.1 — ЦИКЛ И ПОДПАКЕТЫ
# ============================================================================

## Длительность одного цикла огня группы из N стволов.
## Чем больше стволов — тем быстрее цикл (каждый добавляет barrel_step).
static func cycle_interval(
		base_interval: float,
		barrel_count: int,
		barrel_step: float,
		interval_floor: float
) -> float:
	var n := maxi(barrel_count, 1)
	return maxf(base_interval - float(n) * barrel_step, interval_floor)


## Интервал между подпакетами внутри цикла.
static func subpacket_interval(cycle: float, barrel_count: int) -> float:
	return cycle / float(maxi(barrel_count, 1))


## Урон одного подпакета (весь damage_per_cycle делится на N стволов).
static func subpacket_damage(damage_per_cycle: float, barrel_count: int) -> float:
	return maxf(damage_per_cycle, 0.0) / float(maxi(barrel_count, 1))


## Сколько подпакетов в цикле (= число стволов).
static func subpacket_count(barrel_count: int) -> int:
	return maxi(barrel_count, 0)


# ============================================================================
# INF-1.2 — ТОЧНОСТЬ
# ============================================================================

## Множитель пристрелки от числа накопленных подпакетов.
## 0 стаков → 1.0; 8 стаков → 1.20; больше 8 не растёт.
static func ranging_multiplier(stacks: int) -> float:
	var effective := clampi(stacks, 0, RANGING_MAX_STACKS)
	return 1.0 + minf(float(effective) * RANGING_STEP, RANGING_CAP)


## Индекс дистанционной полосы. -1 = цель вне пределов огня.
## bands — возрастающие границы из data (например [350, 550, 600]).
static func distance_band_index(distance_m: float, bands: Array) -> int:
	for index in range(bands.size()):
		if distance_m <= float(bands[index]):
			return index
	return -1


## Бонус полосы в ПУНКТАХ. 0, если цель вне пределов огня.
## fixed_magnification_min: на дистанции <= этого значения бонус короткой
## дистанции НЕ даётся (оптика фиксированной кратности).
static func distance_bonus(
		distance_m: float,
		bands: Array,
		bonuses: Array,
		fixed_magnification_min: float
) -> float:
	var band := distance_band_index(distance_m, bands)
	if band < 0:
		return 0.0
	# Оптика фиксированной кратности: вплотную короткий бонус не работает.
	if band == 0 and distance_m <= fixed_magnification_min:
		return 0.0
	if band >= bonuses.size():
		return 0.0
	return float(bonuses[band])


## Итоговый шанс попадания (0…1) для одного подпакета.
## base_accuracy — ПУНКТЫ (50 = 50%).
static func accuracy_chance(
		base_accuracy: float,
		ranging: float,
		distance_bonus_points: float,
		move_penalty_points: float
) -> float:
	var percent := accuracy_percent(
		base_accuracy, ranging, distance_bonus_points, move_penalty_points
	)
	return clampf(percent / 100.0, 0.0, 1.0)


## Итоговая точность в ПУНКТАХ процента — для инспектора и лога.
## percent = base * (1 + ranging) + band + move
##
## POLY-1.3: УКРЫТИЕ СНЯТО С ШАНСА ПОПАДАНИЯ. Логика Broken Arrow: пули
## доходят, но слабее — укрытие режет УРОН, а не вероятность попасть.
##
## ПОДАВЛЕНИЕ стрелка режет точность (INF-3 §5.4): пороги 30/60/90.
static func accuracy_percent(
		base_accuracy: float,
		ranging: float,
		distance_bonus_points: float,
		move_penalty_points: float,
		accuracy_modifier_points: float = 0.0,
		shooter_suppression: float = 0.0
) -> float:
	var base := maxf(base_accuracy, 0.0)
	var percent := base * (1.0 + clampf(ranging, 0.0, RANGING_CAP))
	percent += distance_bonus_points
	percent += move_penalty_points
	percent += accuracy_modifier_points
	percent *= suppression_accuracy_multiplier(shooter_suppression)
	return clampf(percent, 0.0, 100.0)


# ============================================================================
# INF-3 §5 — ПОДАВЛЕНИЕ
# ============================================================================
#
# Под обстрелом подавление ТОЛЬКО накапливается, спада нет.
# Восстановление начинается через RETURN_DELAY с после последней атаки
# и идёт по DECAY_RATE ед./с.
#
# Пороги (§5.4):
#   0–30   норма
#   30–60  точность ×0.8, скорость ×0.8
#   60–90  точность ×0.5, скорость ×0.5, запрет спринта
#   90–100 PIN (не двигается, не стреляет)

## Задержка перед началом восстановления, с.
const SUPPRESSION_RETURN_DELAY := 5.0
## Скорость восстановления, ед./с.
const SUPPRESSION_DECAY_RATE := 2.0
## Максимум шкалы.
const SUPPRESSION_MAX := 100.0


## Прибавить подавление (накапливается, спада нет).
static func suppression_add(current: float, amount: float) -> float:
	return clampf(current + maxf(amount, 0.0), 0.0, SUPPRESSION_MAX)


## Тик восстановления. time_since_attack — секунд с последней полученной атаки.
static func suppression_decay(current: float, time_since_attack: float,
		delta: float) -> float:
	if time_since_attack < SUPPRESSION_RETURN_DELAY:
		return current
	return maxf(current - SUPPRESSION_DECAY_RATE * delta, 0.0)


## Множители от текущего подавления отделения (§5.4).
static func suppression_effects(suppression: float) -> Dictionary:
	var value := clampf(suppression, 0.0, SUPPRESSION_MAX)
	if value >= 90.0:
		return {"accuracy": 0.0, "speed": 0.0, "pinned": true, "forbid_sprint": true}
	if value >= 60.0:
		return {"accuracy": 0.5, "speed": 0.5, "pinned": false, "forbid_sprint": true}
	if value >= 30.0:
		return {"accuracy": 0.8, "speed": 0.8, "pinned": false, "forbid_sprint": false}
	return {"accuracy": 1.0, "speed": 1.0, "pinned": false, "forbid_sprint": false}


## Множитель точности стрелка от его подавления.
static func suppression_accuracy_multiplier(suppression: float) -> float:
	return float(suppression_effects(suppression).get("accuracy", 1.0))


## Множитель скорости от подавления.
static func suppression_speed_multiplier(suppression: float) -> float:
	return float(suppression_effects(suppression).get("speed", 1.0))


## Текстовая метка порога.
static func suppression_label(suppression: float) -> String:
	var value := clampf(suppression, 0.0, SUPPRESSION_MAX)
	if value >= 90.0:
		return "PIN"
	if value >= 60.0:
		return "тяжёлое"
	if value >= 30.0:
		return "лёгкое"
	return "норма"


## Множитель урона от укрытия (POLY-1.3). Значения приходят из data/cover.json
## через CoverPlace; здесь только формула игнора укрытия оружием.
##
##     множитель = 1 − (1 − база) × (1 − cover_ignore)
##
## Пример по зданию (база 0.50): стрелковка 0.000 → ×0.500,
## крупнокалиберный МГ 0.25 → ×0.625, лёгкая снайперка 0.50 → ×0.750,
## тяжёлая снайперка 1.00 → ×1.000.
static func cover_damage_multiplier(base_multiplier: float, cover_ignore: float) -> float:
	return CoverDef.apply_cover_ignore(base_multiplier, cover_ignore)


## Старое поведение M2 (укрытие как бонус 0…1 на шанс) — больше НЕ используется
## в расчёте боя. Оставлено только для отладочной сетки/оверлеев.
static func cover_multiplier(cover_bonus: float) -> float:
	var cover := clampf(cover_bonus, 0.0, 1.0)
	return clampf(lerpf(1.0, COVER_MIN_MULTIPLIER, cover), COVER_MIN_MULTIPLIER, 1.0)


# ============================================================================
# INF-1.3 — AP / БРОНЯ
# ============================================================================
#
# Множитель урона по разнице delta = AP - Armor:
#   mult = 1.0 + delta * armor_step
#   если mult < armor_min_floor -> 0.0 (не пробито)
#   иначе min(mult, armor_max_cap)
#
# Числа (armor_step = 0.06, armor_min_floor = 0.5, armor_max_cap = 1.2)
# приходят из data/combat.json через DataLoader.load_combat_config() и
# кэшируются в статической переменной — файл не читается на каждом выстреле.

## Кэш чисел пробития из data/combat.json (см. _ap_params).
static var _ap_params_cache: Dictionary = {}


## Числа пробития из данных, читаются один раз и кэшируются.
static func _ap_params() -> Dictionary:
	if _ap_params_cache.is_empty():
		_ap_params_cache = DataLoader.load_combat_config()
	return _ap_params_cache


## Множитель урона по разнице AP - Armor (формула, числа — из данных).
static func ap_multiplier(ap: float, armor: float) -> float:
	var params := _ap_params()
	var step := float(params.get("armor_step", 0.0))
	var floor_mult := float(params.get("armor_min_floor", 0.0))
	var cap := float(params.get("armor_max_cap", 1.0))
	var diff := ap - armor
	var mult := 1.0 + diff * step
	if mult < floor_mult:
		return 0.0
	return minf(mult, cap)


## Текстовая метка множителя AP — для инспектора.
static func ap_tier_label(ap: float, armor: float) -> String:
	var params := _ap_params()
	var step := float(params.get("armor_step", 0.0))
	var floor_mult := float(params.get("armor_min_floor", 0.0))
	var cap := float(params.get("armor_max_cap", 1.0))
	var diff := ap - armor
	var mult := 1.0 + diff * step
	if mult < floor_mult:
		return "delta %.2f → x0.00 (не пробито, порог %.2f)" % [diff, floor_mult]
	if mult > cap:
		return "delta %.2f → x%.2f (кап %.2f)" % [diff, cap, cap]
	return "delta %.2f → x%.2f" % [diff, mult]
