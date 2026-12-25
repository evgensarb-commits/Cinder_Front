class_name InfantryFire
extends RefCounted
## МЕХАНИКА ОГНЯ ОТРЯДА (R1) — вынесена из infantry_squad.gd (Стадия 1).
##
## Здесь ВСЯ машина огня: скан целей 1 Гц, видимость по сетке, общее наведение
## отделения, личный цикл стрелков, очередь/пауза, броски, ЛИЧНАЯ пристрелка,
## урон за патрон, пул БК, режимы FirePolicy, сводки и тестовые геттеры времени
## первых выстрелов.
##
## Механика НЕ создаёт узлов и НЕ зависит от дерева сцены: тот же вызов делает и
## CombatDirector в игре, и headless-тест (_tmp_check_fire.gd) напрямую.
## Состояние отряда читается через публичные доступы InfantrySquad
## (squad_positions(), soldiers_data(), rng(), grid_data(), ...) — в приватные
## поля отряда механика не лезет.
##
## Параметр squad — БЕЗ аннотации типа: InfantrySquad держит InfantryFire как
## тип поля, поэтому типизированный параметр замкнул бы разбор классов.
##
## Контракт R1 (отступления запрещены):
##  1) СТРЕЛКИ — бойцы с weapon == "sg71" (8 из 10: все, кроме пулемётчика и
##     гранатомётчика). Не стреляют погибшие, отключённые (enabled=false) и
##     подобравшие спецоружие.
##  2) НАВЕДЕНИЕ ОБЩЕЕ НА ОТДЕЛЕНИЕ: при получении НОВОЙ цели-отряда (цели не
##     было ИЛИ она сменилась) — один таймер aim_time (карточка sg71, 1.0 c).
##     Все стрелки ждут его разом, патроны не тратятся. Потеря цели отменяет
##     наведение; повторное обнаружение — наведение заново.
##  3) ЛИЧНЫЙ ЦИКЛ: очередь burst_rounds патронов с интервалом
##     60/fire_rate_rpm → случайная пауза burst_pause_min..burst_pause_max →
##     следующая очередь. Первая очередь после наведения — со случайной
##     стартовой задержкой 0..(burst_pause_max − burst_pause_min) из карточки
##     оружия (против одновременного залпа; ≤ 0 → задержки нет).
##  4) ЦЕЛЬ ОТРЯДА — скан раз в 1 c: ближайший вражеский отряд (по расстоянию
##     ЦЕНТРОВ), у которого есть живой боец в нашем view_radius (с учётом
##     скрытности этого отряда — его get_stealth_divisor) от ЦЕНТРА нашего
##     отряда и с чистой линией центр → боец по GridData (blockSight).
##  5) ЦЕЛЬ СТРЕЛКА — случайный живой боец целевого отряда, видимый СТРЕЛКУ
##     (линия позиция стрелка → позиция бойца чиста по сетке). Список видимых
##     пересчитывается раз в 1 c. Стрелок ДЕРЖИТ выбранного, пока тот жив и
##     виден; перевыбор — когда погиб/стал невидим.
##  6) ШАНС — ОДИН раз на очередь, чистое сложение в ПУНКТАХ процента:
##     percent = base + ranging + бонус за дистанцию + move (кламп 0..100), затем
##     burst_rounds НЕЗАВИСИМЫХ бросков. Все броски — через _rng отряда.
##     base — base_accuracy карточки ОТРЯДА. БОНУС ЗА ДИСТАНЦИЮ — по границам
##     карточки оружия, записанным ТРЕМЯ числами (range_short_end / range_medium_end /
##     range_max; последняя — максимальная дальность):
##     +10 в короткой зоне, 0 в средней, −10 за каждые начатые 100 м сверх средней;
##     ближе close_bonus_disabled_below бонуса нет (отдельное НЕОБЯЗАТЕЛЬНОЕ поле
##     карточки — спецправило встроенной оптики; нет поля — бонус с нуля метров).
##     Дальше range_max оружия цель не
##     обстреливается (патрон не тратится). ПРИСТРЕЛКА (ranging) — ЛИЧНАЯ у
##     каждого стрелка: min(его завершённых очередей × ranging_step, ranging_cap),
##     то есть кап достигается за 8 его собственных очередей. Сброс пристрелки —
##     у ВСЕХ стрелков при смене цели-отряда (включая потерю цели). Смена
##     бойца-цели стрелка пристрелку НЕ сбрасывает.
##  7) УРОН — каждый попавший патрон целиком ОДНОМУ случайному живому бойцу
##     врага через существующий apply_damage (жертву выбирает он сам).
##  8) БК — ОДНО число на отряд (ammo_pool), −1 за каждый выстрел.
##  9) РЕЖИМЫ — FirePolicy.Mode, HOLD блокирует стрельбу, RETURN разрешает
##     автоогонь только после первого попадания по отряду.
## 11) ВИЗУАЛ — сигнал round_fired; симуляция от визуала не зависит. Параметр
##     tracer — видимый отрезок на КАЖДОМ ТРЕТЬЕМ патроне очереди (у винтовки и у
##     пулемёта): вспышка и пыль есть на каждом выстреле, отрезок — нет.
## 12) ШТРАФ ЗА ДВИЖУЩУЮСЯ ЦЕЛЬ — ОДНА константа MOVING_TARGET_PENALTY (−10
##     пунктов) на ВСЕ стволы: применяется и к винтовке, и к пулемёту; в карточки
##     оружия не прописывается.
## 13) МОРАЛЬ (scripts/units/infantry_morale.gd): попадание по отряду-цели
##     снижает ЕГО мораль на morale_damage_on_hit оружия стрелявшего, промах — на
##     половину этого значения (числа — из карточки оружия; у пулемёта поле лежит
##     в карточке РЕЖИМА, как accuracy_modifier). Дебафы низкой морали стрелка —
##     множители: точность ×(1 − 0.5·t) к ИТОГОВЫМ пунктам процента (и у
##     винтовки, и у пулемёта), случайная пауза между очередями ×(1 + 3·t) (и у
##     винтовок, и у пулемёта). Штраф −10 по ПРИЖАТОМУ/ОТСТУПАЮЩЕМУ отряду-цели —
##     ОДНА константа PINNED_TARGET_PENALTY, при ней штраф за движение цели не
##     применяется. Отступающий (routed) отряд сам НЕ стреляет, но по нему
##     попадания/промахи считаются как обычно.
##
## Стадия 2: цель-отряд считается ПОТЕРЯННОЙ, если её узел недействителен ИЛИ в
## ней нет живых бойцов — проверяется и при выборе цели, и перед каждым выстрелом.
##
## Стадия 4: НАЗНАЧЕННАЯ ЦЕЛЬ (приказ атаки) имеет приоритет над автоподбором;
## отряд стреляет только по ней, других врагов игнорирует. Цель потеряна —
## приказ снимается, отряд возвращается к самостоятельному выбору.
##
## Числа баланса — ТОЛЬКО в data/*.json (карточка sg71). Raycast не используется:
## видимость — только GridData.

## ГРАНАТОМЁТ: цикл подствольника отряда вынесен в отдельный скрипт (AG-71,
## тип "ugl"); числа — только в его карточке data/weapons/.
const GRENADE_SCRIPT := preload("res://scripts/combat/grenade_fire.gd")

## Фазы личного цикла стрелка.
const PHASE_NOT_ARMED := 0  ## ждёт ОБЩЕЕ наведение отделения
const PHASE_FIRST_DELAY := 1  ## личная стартовая задержка 0..(пауза_max − пауза_min)
const PHASE_FIRING := 2  ## идёт очередь
const PHASE_PAUSE := 3  ## пауза между очередями

## Каденс скана целей/видимых бойцов, с.
const TARGET_SCAN_INTERVAL := 1.0

## КАЖДЫЙ ТРЕТИЙ патрон очереди — видимый трассер (у винтовки и у пулемёта).
## Счётчик патронов внутри очереди ведёт симуляция: у стрелка — _shooter_rounds,
## у пулемёта — _mg_roll_index (порядковый номер вышедшего патрона очереди).
## Трассер — патроны 0, 3, 6… (первый, четвёртый, седьмой…). Вспышка у дула и
## пыль от промаха есть на КАЖДОМ выстреле: их рисует визуал по флагу tracer.
const TRACER_EVERY_ROUNDS := 3

## ШТРАФ ЗА ДВИЖУЩУЮСЯ ЦЕЛЬ, пункты процента: отряд-цель в движении —
## стреляющему по ней труднее. Общий для ВСЕХ стволов: применяется и в
## _accuracy_percent (винтовка), и в _mg_accuracy_percent (пулемёт). В карточки
## оружия не прописывается (число одно на все стволы) и складывается со штрафом
## за собственное движение стрелка (move_penalty карточки).
const MOVING_TARGET_PENALTY := -10.0

## ШТРАФ ПО ПРИЖАТОМУ/ОТСТУПАЮЩЕМУ ОТРЯДУ-ЦЕЛИ, пункты процента: мораль цели в
## зоне pinned (0.05–0.30) или routed (< 0.05) — стрелять по ней легче на 10
## пунктов. ОДНА константа на ВСЕ стволы (как MOVING_TARGET_PENALTY); при этом
## штрафе штраф за движение цели НЕ применяется. В карточки оружия не пишется.
const PINNED_TARGET_PENALTY := -10.0

## БОНУС ЗА КОРОТКУЮ ДИСТАНЦИЮ, пункты процента: дистанция от
## close_bonus_disabled_below (необязательное поле карточки; нет поля — от 0 м) до
## range_short_end — +10. Число структурное (одно на все
## стволы), границы — из карточки оружия.
const RANGE_SHORT_BONUS := 10.0
## ШТРАФ ЗА ДАЛЬНЮЮ ДИСТАНЦИЮ, пункты процента за каждые НАЧАТЫЕ
## RANGE_PENALTY_STEP_M метров СВЕРХ range_medium_end. Числа структурные
## (одни на все стволы), границы — из карточки оружия.
const RANGE_PENALTY_POINTS := -10.0
const RANGE_PENALTY_STEP_M := 100.0

## ПУЛЕМЁТ MG: id оружия носителя ищется В ДАННЫХ — первое включённое оружие с
## "type": "mg" (data/weapons/), которое есть у бойцов отряда основным оружием.
## Здесь только ТИП, а не id: у каждого отряда свой пулемёт (mg71/propatria_mg).
## Числа пулемёта — только в его карточке (data/weapons/).
const MG_WEAPON_TYPE := "mg"
## Фазы цикла пулемёта: пауза между очередями / идёт очередь.
const MG_PHASE_PAUSE := 0
const MG_PHASE_FIRING := 1

## Режим огня отряда (FirePolicy.Mode), дефолт — «огонь без приказа».
var _fire_policy: int = FirePolicy.Mode.FIRE_AT_WILL
## Карточка винтовки sg71 (числа — из data/weapons.json).
var _rifle: Dictionary = {}
## ВСЕ карточки папки data/weapons/ (id -> карточка): запоминаются в setup из уже
## загруженного словаря. Нужны оружию с ЛИЧНЫМ БК — его носитель стреляет по СВОЕЙ
## карточке, а не по карточке обычного оружия отряда.
var _weapon_cards: Dictionary = {}
## ЛИЧНЫЙ БК оружия: id оружия -> остаток патронов у ОТРЯДА. Оружие с полем
## own_ammo стреляет из своего счётчика, а не из общего пула _ammo_pool.
var _own_ammo: Dictionary = {}
## Стартовые максимумы личных БК (id -> own_ammo × число носителей) для HUD.
var _own_ammo_max: Dictionary = {}
var _fire_initialized := false
## БК — ОДИН пул на отряд.
var _ammo_pool := 0
## Общее на отряд наведение по текущей цели-отряду.
var _aim_timer := 0.0
var _aim_done := false
var _aim_time := 0.0
## Текущая цель-отряд (ссылка, не id: два отряда могут иметь один id).
var _target_squad = null
var _scan_timer := 0.0
## Отряд получил попадание (RETURN_FIRE → автоогонь разрешён до конца боя).
var _took_hit := false
## Личное состояние стрелков — параллельные массивы по индексу бойца.
var _shooter_phase := PackedByteArray()
var _shooter_rounds := PackedInt32Array()
var _shooter_timer := PackedFloat32Array()
var _shooter_target := PackedInt32Array()
var _shooter_roll_index := PackedInt32Array()
## ПРИСТРЕЛКА — ЛИЧНАЯ у каждого стрелка (пункт 6): число ЗАВЕРШЁННЫХ очередей
## этого стрелка. Сбрасывается всем при смене цели-отряда (включая потерю цели)
## и ЛИЧНО по правилу потери цели (_tick_lost_time).
var _shooter_bursts := PackedInt32Array()
## Выдержка ПРАВИЛА ПОТЕРИ ЦЕЛИ, с (data/combat.json: ranging_lost_reset_s).
## ≤ 0 — правило выключено: пристрелка сбрасывается только при смене цели-отряда.
var _ranging_lost_reset_s := 0.0
## ПРАВИЛО ПОТЕРИ ЦЕЛИ: сколько секунд ПОДРЯД боец не может стрелять по цели
## (не видит ни одного её живого бойца ИЛИ его цель вне дальности его оружия),
## по индексу бойца. Дольше _ranging_lost_reset_s — личная пристрелка в ноль.
var _shooter_lost_time := PackedFloat32Array()
## То же для носителя пулемёта (отдельный таймер: носитель — не стрелок в
## цикле _tick_shooters). _mg_lost_index — индекс носителя, которому он принадлежит.
var _mg_lost_time := 0.0
var _mg_lost_index := -1
## Предброски попаданий текущей очереди (int -> PackedByteArray), по стрелку.
var _shooter_rolls: Dictionary = {}
## Видимые стрелку бойцы цели (int -> PackedInt32Array), пересчёт раз в 1 с.
var _visible_by_shooter: Dictionary = {}
## Время боя отряда (для самопроверки тайминга) и моменты ПЕРВЫХ очередей.
var _combat_time := 0.0
var _shooter_first_burst := PackedFloat32Array()

# --- ПУЛЕМЁТ MG (пер-выстрел, как винтовка) ---
## id пулемёта ЭТОГО отряда из данных; "" — пулемёта в отряде нет.
var _mg_weapon_id := ""
## Карточка пулемёта отряда (числа — из data/weapons/).
var _mg_card: Dictionary = {}
## Лента и запас (патроны). Лента стартует полной, запас — belt_capacity × spare_belts.
var _mg_belt := 0
var _mg_spare := 0
## Текущий режим очереди ("long"/"short"); смена применяется со СЛЕДУЮЩЕЙ очереди.
var _mg_mode := ""
## Перезарядка: флаг и остаток таймера reload_time.
var _mg_reloading := false
var _mg_reload_timer := 0.0
## СВОЁ наведение носителя (aim_time карточки MG), независимо от винтовочного.
var _mg_aim_timer := 0.0
var _mg_aim_done := false
## Цикл: фаза (пауза/очередь) и таймер текущей фазы.
var _mg_phase := MG_PHASE_PAUSE
var _mg_timer := 0.0
## Патронов осталось в ТЕКУЩЕЙ очереди.
var _mg_rounds_left := 0
## Индекс носителя (боец с weapon == _mg_weapon_id), -1 — носителя нет. Ищется каждый тик.
var _mg_index := -1
## Предброски попаданий текущей очереди (считаются ОДИН раз на очередь).
var _mg_rolls := PackedByteArray()
var _mg_roll_index := 0
## Начата ли первая очередь (первая после наведения — сразу, без паузы).
var _mg_started := false

# --- ГРАНАТОМЁТЫ (подствольники AG-71/M200 "ugl", РПГ-7 "rpg") ---
## Цикл КАЖДОГО ствола отряда (GrenadeFire): ПО ОДНОМУ экземпляру на id из
## data/weapons/ с типом из GrenadeFire.WEAPON_TYPES, enabled и который носят
## бойцы. У отделения НСР их два — AG-71 (сержант) и РПГ-7 (rpg_gunner): у
## каждого своё наведение, пауза, БК и точка падения. Пуст — таких стволов нет.
var grenade_launchers: Array = []

# --- ВЗРЫВ (AG-71, часть 3): ВСЕ отряды поля и осколки ---
## Директор боя (CombatDirector): единственный, кто знает ВСЕ отряды поля и
## физику мира. null — директора нет (headless-тест): взрыв бьёт только по
## СВОЕМУ отряду, осколкам некуда лететь (submit_shrapnel ничего не делает).
var director = null
## Отряд-владелец этой механики: нужен, когда директора нет (all_squads).
## Заполняется в setup(), дальше не меняется.
var _owner_squad = null

# --- Сводка/журнал MG (ОТДЕЛЬНО от винтовочных) ---
var _mg_rounds := 0
var _mg_hits := 0
var _mg_reloads := 0
## ЗАВЕРШЁННЫЕ очереди (растёт по факту окончания очереди).
var _mg_bursts := 0
var _mg_damage_dealt := 0.0
var _mg_damage_applied := 0.0
## ТЕСТ: размеры завершённых очередей (сколько патронов реально вышло).
var _mg_burst_sizes: Array[int] = []

# --- Сводка/журнал для теста ---
var _rounds_fired := 0
var _hits := 0
## НОМИНАЛЬНЫЙ урон (попадания × урон за патрон) — как считает стрелок.
var _damage_dealt := 0.0
## ФАКТИЧЕСКИ снятый HP (с учётом «перебора» через ноль у последнего патрона).
var _damage_applied := 0.0
var _deaths := 0
## Роли в порядке ФАКТИЧЕСКОЙ гибели бойцов (пишет InfantryPickup).
var _death_log: Array[String] = []

# --- Стадия 4: ПРИКАЗ АТАКИ ---
## Назначенная цель (ссылка на отряд) — приоритет над автоподбором.
var _ordered_target = null
## true — приказ «МАКСИМАЛЬНАЯ МОЩЬ» (двойной ПКМ): сближение по короткобойному
## оружию, при невидимой цели — к точке видимости, по прибытии — перестроение.
var _attack_move := false
## Перестроение по видимости уже сделано в этом прибытии (одно на прибытие).
## Сбрасывается при новом приказе, при снятии приказа и при возобновлении
## движения: каждое прибытие перестраивает отряд ровно один раз.
var _reformed := false
## Максимальная дальность самого короткобойного оружия отряда, м (кэш на время
## приказа «максимальная мощь»; 0.0 — сближение не требуется).
var _closest_range_max := 0.0
## Пауза между попытками построить путь attack-move, с. Поиск пути имеет бюджет
## времени (GridData.SEARCH_TIME_BUDGET_MS) и под нагрузкой может не успеть —
## тогда попытку ПОВТОРЯЕМ, а приказ НЕ снимаем (цель жива, просто нет пути).
var _attack_move_cooldown := 0.0
const ATTACK_MOVE_RETRY_PAUSE := 0.5
## Минимальная пауза между попытками приказа attack-move, с. Постановка пути —
## тяжёлый поиск, поэтому после ЛЮБОЙ попытки (удачной или нет) приказ не
## повторяется раньше этой паузы: иначе поиск вызывается почти каждый кадр.
const ATTACK_MOVE_MIN_PAUSE := 1.0
## Проверка видимости для attack-move — 4 раза в секунду, не каждый кадр.
var _los_timer: float = 0.0
var _los_visible: bool = false
const LOS_CHECK_INTERVAL := 0.25
## Неудачные попытки поставить путь подряд: пауза между ними растёт.
var _approach_failures: int = 0


# ==========================================================================
# ИНИЦИАЛИЗАЦИЯ (зовёт InfantrySquad.setup)
# ==========================================================================

## Разложить карточку sg71 в поля огня и инициализировать состояние стрелков.
func setup(squad) -> void:
	_owner_squad = squad
	var weapons := DataLoader.load_weapons()
	_weapon_cards = weapons
	# ПРАВИЛО ПОТЕРИ ЦЕЛИ: выдержка — из общих правил боя (data/combat.json).
	var combat: Dictionary = DataLoader.load_combat_config()
	_ranging_lost_reset_s = maxf(float(combat.get("ranging_lost_reset_s", 0.0)), 0.0)
	var ordinary: String = squad.ordinary_weapon()
	_rifle = weapons.get(ordinary, {})
	if _rifle.is_empty():
		push_warning("InfantrySquad '%s': нет карточки оружия '%s' в %s" % [
			squad.squad_id, ordinary, DataLoader.WEAPONS_DIR])
	_aim_time = maxf(float(_rifle.get("aim_time", 1.0)), 0.0)
	# ЧИСТКА ДАННЫХ: пул БК винтовок — НА ОТРЯД, но норма — у ОРУЖИЯ
	# (ammo_per_soldier карточки оружия × число носителей). Расчёт сделан один
	# раз при инициализации отряда; здесь только берём готовое число.
	_ammo_pool = maxi(int(squad.get_ammo_max()), 0)
	var count: int = squad.get_soldier_count()
	_shooter_phase.resize(count)
	_shooter_phase.fill(PHASE_NOT_ARMED)
	_shooter_rounds.resize(count)
	_shooter_rounds.fill(0)
	_shooter_timer.resize(count)
	_shooter_timer.fill(0.0)
	_shooter_target.resize(count)
	_shooter_target.fill(-1)
	_shooter_roll_index.resize(count)
	_shooter_roll_index.fill(0)
	_shooter_first_burst.resize(count)
	_shooter_first_burst.fill(-1.0)
	# 1А: счётчик завершённых очередей КАЖДОГО стрелка (личная пристрелка).
	_shooter_bursts.resize(count)
	_shooter_bursts.fill(0)
	# ПРАВИЛО ПОТЕРИ ЦЕЛИ: таймеры «не могу стрелять по цели» — с нуля.
	_shooter_lost_time.resize(count)
	_shooter_lost_time.fill(0.0)
	_mg_lost_time = 0.0
	_mg_lost_index = -1
	# ПУЛЕМЁТ: id и карточка пулемёта ОТРЯДА (первое включённое оружие с
	# "type": "mg", которое бойцы носят основным), стартовое состояние ленты.
	_mg_weapon_id = _resolve_mg_weapon(squad, weapons)
	_mg_card = weapons.get(_mg_weapon_id, {})
	_mg_belt = maxi(int(_mg_card.get("belt_capacity", 0)), 0)
	_mg_spare = _mg_belt * maxi(int(_mg_card.get("spare_belts", 0)), 0)
	_mg_mode = String(_mg_card.get("default_fire_mode", ""))
	_mg_reloading = false
	_mg_reload_timer = 0.0
	_mg_aim_timer = 0.0
	_mg_aim_done = false
	_mg_phase = MG_PHASE_PAUSE
	_mg_timer = 0.0
	_mg_rounds_left = 0
	_mg_index = -1
	_mg_rolls = PackedByteArray()
	_mg_roll_index = 0
	_mg_started = false
	# ЛИЧНЫЙ БК: максимум = own_ammo карточки оружия × число бойцов, у которых
	# оно ОСНОВНОЕ (поле weapon). Носители стреляют из своего счётчика, а не из
	# общего пула винтовок. Счётчики — на id оружия: подобрал это оружие другой
	# боец — стреляет он, остаток общий.
	_own_ammo.clear()
	_own_ammo_max.clear()
	var roster: Array[Dictionary] = squad.soldiers_data()
	for soldier in roster:
		var id := str(soldier.get("weapon", ""))
		if id.is_empty():
			continue
		var card: Dictionary = weapons.get(id, {})
		if int(card.get("own_ammo", 0)) <= 0:
			continue
		if not bool(card.get("enabled", true)):
			continue
		_own_ammo[id] = int(_own_ammo.get(id, 0)) + int(card.get("own_ammo", 0))
	_own_ammo_max = _own_ammo.duplicate()
	# ГРАНАТОМЁТЫ: цикл на КАЖДЫЙ ствол отряда — id из weapons с типом из
	# WEAPON_TYPES, enabled и который есть в списке "weapons" хоть одного бойца.
	# Экземпляр свой на ствол: setup получает id явно (forced_id).
	grenade_launchers.clear()
	for id in weapons:
		var card: Dictionary = weapons[id]
		if not GRENADE_SCRIPT.WEAPON_TYPES.has(String(card.get("type", "")).to_lower()):
			continue
		if not bool(card.get("enabled", true)):
			continue
		if not _squad_carries_weapon(squad, String(id)):
			continue
		var launcher = GRENADE_SCRIPT.new()
		launcher.setup(squad, weapons, String(id))
		grenade_launchers.append(launcher)
	_fire_initialized = true


## Есть ли оружие id в списке "weapons" хоть одного бойца отряда (данные ростера).
func _squad_carries_weapon(squad, id: String) -> bool:
	var roster: Array[Dictionary] = squad.soldiers_data()
	for soldier in roster:
		var raw: Variant = soldier.get("weapons", [])
		if typeof(raw) != TYPE_ARRAY:
			continue
		var list: Array = raw
		for entry in list:
			if String(entry) == id:
				return true
	return false


# ==========================================================================
# ЕДИНАЯ ТОЧКА ВХОДА
# ==========================================================================

## ЕДИНАЯ ТОЧКА ВХОДА машины огня. В игре зовёт CombatDirector._process(delta),
## в headless-тесте — сам тест (без дерева и без директора).
## enemies: массив других InfantrySquad (директор раздаёт список врагов отряда).
func tick_fire(squad, delta: float, enemies: Array) -> void:
	if not squad.squad_initialized() or not _fire_initialized or delta <= 0.0:
		return
	# Тик движения/построения отряда. В игре его уже сделал _process отряда
	# (SceneTree) ДО вызова машины огня — повторный тик запрещён флагом кадра;
	# в headless-тесте узел вне дерева, поэтому двигает сам вызов огня.
	squad.tick_movement_if_needed(delta)
	_combat_time += delta

	# --- Скан раз в 1 c: цель отряда + списки видимых бойцов у стрелков ---
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = TARGET_SCAN_INTERVAL
		_rescan_targets(squad, enemies)

	# --- Стадия 2: цель потеряна (узел удалён ИЛИ живых бойцов нет) — сброс
	# наведения и личных пристрелок немедленно, не дожидаясь скана 1 Гц ---
	if _target_squad != null and (not is_instance_valid(_target_squad) \
			or not _target_squad.has_alive_soldiers()):
		_set_order_target(squad, null)

	# --- Стадия 4: приказ атаки (назначенная цель / потеря цели) ---
	_tick_attack_order(squad, delta)

	# --- ОБЩЕЕ наведение отделения (патроны не тратятся) ---
	if _target_squad != null and not _aim_done:
		_aim_timer += delta
		if _aim_timer >= _aim_time:
			_aim_done = true

	# --- ПУЛЕМЁТ: СВОЁ наведение носителя (aim_time карточки MG) ---
	if _target_squad != null and not _mg_aim_done:
		_mg_aim_timer += delta
		if _mg_aim_timer >= _mg_aim_time():
			_mg_aim_done = true

	# HOLD — полный блок стрельбы (циклы стоят на месте, патроны целы).
	if _fire_policy == FirePolicy.Mode.HOLD_FIRE:
		return
	# МОРАЛЬ: отступающий (routed) отряд сам не стреляет — приказов он не
	# выполняет, огонь вести не может. По нему при этом попадания/промахи
	# считаются как обычно (это считает СТРЕЛЯЮЩИЙ отряд).
	if squad.is_routed():
		return
	# Стадия 4: назначенная цель в «ответном» режиме стреляет без ожидания
	# попадания по отряду (игрок прямо указал цель) — FirePolicy.allows_fire.
	if not _auto_fire_allowed():
		return
	_tick_shooters(squad, delta)
	_tick_mg(squad, delta)
	for launcher in grenade_launchers:
		launcher.tick(squad, self, delta)


## Разрешён ли автоогонь в текущем режиме. RETURN_FIRE — только после первого
## попадания по отряду (флаг ставит apply_damage) и до конца боя.
## Приказ атаки (назначенная цель) действует и в «ответном» режиме: игрок прямо
## указал цель (FirePolicy.allows_fire(mode, manual_order=true)); HOLD блокирует.
func _auto_fire_allowed() -> bool:
	return FirePolicy.allows_fire(_fire_policy, _ordered_target != null) \
		or (_fire_policy == FirePolicy.Mode.RETURN_FIRE and _took_hit)


# ==========================================================================
# СТАДИЯ 4 — ПРИКАЗ АТАКИ
# ==========================================================================

## Назначить цель приказом (ПКМ по врагу / двойной ПКМ — максимальная мощь).
func set_attack_order(squad, target, attack_move: bool) -> void:
	_ordered_target = target
	_attack_move = attack_move
	# Новый приказ — видимость пересчитать на ближайшем тике, перестроение сбросить.
	_los_timer = 0.0
	_approach_failures = 0
	_reformed = false
	# Предел дальности самого короткобойного оружия считается ОДИН раз на приказ:
	# чтение карточек оружия (файл JSON) в каждом кадре недопустимо на слабом
	# GPU/CPU.
	_closest_range_max = closest_weapon_range_max(squad) if attack_move else 0.0
	_set_order_target(squad, target)


## Снять приказ атаки (СТОП, новый приказ движения, потеря цели).
func clear_attack_order() -> void:
	_ordered_target = null
	_attack_move = false
	_reformed = false
	_closest_range_max = 0.0


## true — цель видна ИЗ ЗАДАННОЙ ТОЧКИ (центр отряда, если точка не задана):
## у цели есть живой боец в пределах view_radius / делителя скрытности цели
## (get_stealth_divisor: в стойке — stealth, в движении — 1) и с чистой линией
## по сетке. Нужно приказу attack-move (Стадия 4C) и скану целей.
func is_visible_from(squad, target, from_point: Vector3 = Vector3.INF) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if not target.has_alive_soldiers():
		return false
	var origin: Vector3 = squad.squad_anchor() if from_point == Vector3.INF else from_point
	# Скрытный отряд в стойке замечается только на view_radius / его stealth.
	var view_radius: float = squad.get_view_radius() / target.get_stealth_divisor()
	for index in range(target.get_soldier_count()):
		if not target.soldier_alive(index):
			continue
		var point: Vector3 = target.soldier_position(index)
		if squad.flat_distance(origin, point) > view_radius:
			continue
		if _line_clear(squad, origin, point):
			return true
	return false


## Виден ли ЖИВОЙ боец target_index отряда target из точки from_point:
## в пределах view_radius / делителя скрытности цели и с чистой линией по сетке.
## ОДИН проход линии.
func is_soldier_visible_from(squad, target, target_index: int, from_point: Vector3) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if target_index < 0 or target_index >= target.get_soldier_count():
		return false
	if not target.soldier_alive(target_index):
		return false
	var point: Vector3 = target.soldier_position(target_index)
	# Скрытный отряд в стойке замечается только на view_radius / его stealth.
	var view_radius: float = squad.get_view_radius() / target.get_stealth_divisor()
	if squad.flat_distance(from_point, point) > view_radius:
		return false
	return _line_clear(squad, from_point, point)


## Индекс ближайшего ЖИВОГО бойца отряда target к точке from_point (-1 — нет живых).
func nearest_alive_soldier_index(squad, target, from_point: Vector3) -> int:
	if target == null or not is_instance_valid(target):
		return -1
	var best_index := -1
	var best_distance := INF
	for index in range(target.get_soldier_count()):
		if not target.soldier_alive(index):
			continue
		var distance: float = squad.flat_distance(from_point, target.soldier_position(index))
		if distance < best_distance:
			best_distance = distance
			best_index = index
	return best_index


## Есть ли действующий приказ атаки.
func has_attack_order() -> bool:
	return _ordered_target != null


## Текущая цель-отряд (приказ атаки или автоподбор) — для теста/отладки.
func get_target_squad():
	return _target_squad


## Тик приказа атаки: потеря цели снимает приказ. «МАКСИМАЛЬНАЯ МОЩЬ» (двойной
## ПКМ): (б) цель не видна — идём к точке, откуда она видна (приоритет); (а) цель
## видна, но дистанция центр-центр БОЛЬШЕ range_max самого короткобойного оружия
## отряда — сближаемся; (в) по прибытии (отряд стоит, цель видна и мы в её
## дальности) — одно перестроение по видимости.
## Поиск точки видимости ограничен бюджетом; проверка видимости — 4 раза в секунду.
func _tick_attack_order(squad, delta: float) -> void:
	if _attack_move_cooldown > 0.0:
		_attack_move_cooldown = maxf(_attack_move_cooldown - delta, 0.0)
	if _ordered_target == null:
		return
	if not is_instance_valid(_ordered_target) or not _ordered_target.has_alive_soldiers():
		_lose_ordered_target(squad)
		return
	if not _attack_move:
		return
	# Видимость пересчитываем не чаще LOS_CHECK_INTERVAL (4 раза в секунду).
	_los_timer -= delta
	if _los_timer <= 0.0:
		_los_timer = LOS_CHECK_INTERVAL
		_los_visible = _has_visible_soldier(squad, _ordered_target)
	var in_range := _in_weapon_range(squad)
	if not squad.is_stopped():
		# Отряд ИДЁТ: цель видна И мы уже в её дальности — движение снимаем,
		# приказ атаки и очередь приказов остаются (стрельба в _tick_shooters).
		# Перестроение по видимости делается ОДИН раз на следующем тике, когда
		# отряд уже стоит.
		if _los_visible and in_range:
			squad.halt_movement("цель видна в дальности оружия")
			_attack_move_cooldown = 0.0
			_approach_failures = 0
		return
	# Отряд СТОИТ: цель видна и мы в дальности — перестроение и стрельба.
	if _los_visible and in_range:
		_reform(squad)
		_approach_failures = 0
		return
	if _attack_move_cooldown > 0.0:
		return
	# Попытка стоит дорого (поиск пути + поиск точки видимости), поэтому после
	# ЛЮБОЙ попытки — не меньше ATTACK_MOVE_MIN_PAUSE: иначе поиск идёт почти
	# каждый кадр и шаг симуляции растягивается на сотни миллисекунд.
	var moved := false
	if not _los_visible:
		# (б) ЦЕЛЬ НЕ ВИДНА — приоритет над сближением: к точке, откуда видна.
		moved = squad.order_attack_move(_ordered_target)
		if not moved:
			moved = squad.order_attack_approach(_ordered_target)
	else:
		# (а) ЦЕЛЬ ВИДНА, НО ДАЛЬШЕ range_max самого короткобойного оружия —
		# сближаемся к цели, пока не войдём в его дальность.
		moved = squad.order_attack_approach(_ordered_target)
		if not moved:
			# Подойти ближе нечем (пути нет, круг не пролезет) — считаем, что
			# отряд прибыл: цель видна, дальше только перестроение и стрельба.
			_reform(squad)
			_approach_failures = 0
			return
	if moved:
		_approach_failures = 0
		# Пошли заново — по прибытии перестроение по видимости делается ещё раз.
		_reformed = false
		_attack_move_cooldown = maxf(ATTACK_MOVE_RETRY_PAUSE, ATTACK_MOVE_MIN_PAUSE)
	else:
		_approach_failures += 1
		_attack_move_cooldown = maxf(minf(
			ATTACK_MOVE_RETRY_PAUSE * pow(2.0, _approach_failures), 4.0),
			ATTACK_MOVE_MIN_PAUSE)


## Перестроение по видимости — РОВНО ОДИН раз на прибытие (пункт «в»).
func _reform(squad) -> void:
	if _reformed:
		return
	_reformed = true
	squad.reform_by_visibility(_ordered_target)


## Ближняя граница максимальной дальности самого короткобойного оружия отряда, м:
## минимум range_max среди ВКЛЮЧЁННЫХ карточек оружия отряда (у выключенных
## РПГ/подствольника enabled=false — они пропускаются). Цель ДАЛЬШЕ этого предела
## не обстреливается самым короткобойным стволом — по приказу максимальной мощи
## отряд сближается. Предела нет (range_max = 0) — 0.0: сближение не требуется.
## Числа — из data/*.json, в коде только выбор.
func closest_weapon_range_max(squad) -> float:
	var weapons := DataLoader.load_weapons()
	var best := INF
	for id in weapons:
		var card: Dictionary = weapons[id]
		if not bool(card.get("enabled", false)):
			continue
		var limit := weapon_range_max(card)
		if limit <= 0.0:
			continue
		best = minf(best, limit)
	return 0.0 if best == INF else best


## Вошёл ли отряд в дальность самого короткобойного оружия: дистанция ЦЕНТР-ЦЕНТР
## до цели не больше его range_max (_closest_range_max — посчитан при постановке
## приказа). false — цель дальше, нужно сближаться.
func _in_weapon_range(squad) -> bool:
	if _ordered_target == null or not is_instance_valid(_ordered_target):
		return true
	if _closest_range_max <= 0.0:
		return true
	var distance: float = squad.flat_distance(
		squad.get_center(), _ordered_target.get_center())
	return distance <= _closest_range_max


## Потеря назначенной цели: приказ снимается, при максимальной мощи отряд
## останавливается там, где стоит.
func _lose_ordered_target(squad) -> void:
	var was_move := _attack_move
	_ordered_target = null
	_attack_move = false
	_reformed = false
	_closest_range_max = 0.0
	_set_order_target(squad, null)
	if was_move:
		squad.stop_all_orders()
	squad.resume_queued_orders()


# ==========================================================================
# ЦЕЛЬ ОТРЯДА И ВИДИМОСТЬ (только сетка, без лучей)
# ==========================================================================

## Скан раз в 1 c: перевыбор цели-отряда и пересчёт видимости для стрелков.
func _rescan_targets(squad, enemies: Array) -> void:
	var candidate = _pick_enemy_squad(squad, enemies)
	if candidate != _target_squad:
		_set_order_target(squad, candidate)
	if _target_squad == null:
		_visible_by_shooter.clear()
		return
	_refresh_visibility(squad)


## Ближайший вражеский отряд (по расстоянию ЦЕНТРОВ), у которого есть хотя бы
## один живой боец в нашем view_radius с учётом скрытности этого отряда и с
## чистой линией от нашего ЦЕНТРА.
## Стадия 4: при назначенной цели автоподбор не работает — только она.
func _pick_enemy_squad(squad, enemies: Array):
	if _ordered_target != null:
		if not is_instance_valid(_ordered_target) or not _ordered_target.has_alive_soldiers():
			return null
		return _ordered_target
	var best = null
	var best_distance := INF
	for entry in enemies:
		var other = entry
		if other == null or not is_instance_valid(other) or other == squad:
			continue
		if other.team == squad.team:
			continue
		if not other.has_alive_soldiers():
			continue
		var distance: float = squad.flat_distance(squad.squad_anchor(), other.get_center())
		if distance >= best_distance:
			continue
		if not _has_visible_soldier(squad, other):
			continue
		best_distance = distance
		best = other
	return best


## Есть ли у отряда other живой боец в нашем view_radius (с учётом скрытности
## other) с чистой линией от нашего ЦЕНТРА (пункты 4а и 4б).
func _has_visible_soldier(squad, other) -> bool:
	return is_visible_from(squad, other)


## Чиста ли линия мира по сетке (blockSight). Сетки нет — считаем чистотой
## (headless-тест без стен задаёт grid всегда; null — режим «препятствий нет»).
func _line_clear(squad, from_world: Vector3, to_world: Vector3) -> bool:
	var grid: GridData = squad.grid_data()
	if grid == null:
		return true
	return grid.line_clear_world_cached(from_world, to_world)


## Смена цели-отряда: наведение заново, ЛИЧНАЯ пристрелка всех стрелков в ноль
## (ПУНКТ 6: сброс при смене цели-отряда, включая потерю цели). ПУЛЕМЁТ: своё
## наведение (aim_time карточки MG) сбрасывается здесь же; пристрелка носителя —
## тот же счётчик _shooter_bursts, поэтому обнуляется вместе со стрелками.
func _set_order_target(squad, next) -> void:
	if next == _target_squad:
		return
	_target_squad = next
	_aim_timer = 0.0
	_aim_done = false
	_mg_aim_timer = 0.0
	_mg_aim_done = false
	_mg_started = false
	_mg_phase = MG_PHASE_PAUSE
	_mg_timer = 0.0
	_mg_rounds_left = 0
	_visible_by_shooter.clear()
	for index in range(_shooter_target.size()):
		_shooter_target[index] = -1
		if index < _shooter_bursts.size():
			_shooter_bursts[index] = 0


## Бюджет пересчёта списков видимости, мкс. Полный пересчёт — 10 стрелков ×
## 10 врагов × линия по сетке (~600 клеток): 76–85 мс за один скан, то есть
## просадка кадра раз в секунду. Считаем, сколько успели за бюджет; остальные
## стрелки получат списки на следующем скане (раз в 1 c).
const VISIBILITY_REFRESH_BUDGET_USEC := 20000

## Раз в 1 c: список видимых СТРЕЛКУ бойцов цели и удержание/перевыбор цели
## стрелка (случайный видимый; перевыбор — только если текущий погиб/невидим).
func _refresh_visibility(squad) -> void:
	var started := Time.get_ticks_usec()
	_visible_by_shooter.clear()
	if _target_squad == null or not is_instance_valid(_target_squad):
		for index in range(_shooter_target.size()):
			_shooter_target[index] = -1
		return
	var positions: PackedVector3Array = squad.squad_positions()
	var enemy_alive: Array[int] = []
	for index in range(_target_squad.get_soldier_count()):
		if _target_squad.soldier_alive(index):
			enemy_alive.append(index)
	for index in range(squad.get_soldier_count()):
		# Бюджет: время вышло — выходим из обоих циклов, уже посчитанные списки
		# видимости остаются как есть.
		if Time.get_ticks_usec() - started > VISIBILITY_REFRESH_BUDGET_USEC:
			break
		# Носитель MG получает список видимых и держит цель ТАК ЖЕ, как стрелок.
		if not _is_shooter(squad, index) and not _is_mg_carrier(squad, index):
			_shooter_target[index] = -1
			continue
		var visible := PackedInt32Array()
		for enemy_index in enemy_alive:
			if Time.get_ticks_usec() - started > VISIBILITY_REFRESH_BUDGET_USEC:
				break
			if _line_clear(squad, positions[index],
					_target_squad.soldier_position(enemy_index)):
				visible.append(enemy_index)
		_visible_by_shooter[index] = visible
		var held := _shooter_target[index]
		if held >= 0 and visible.has(held) and _target_squad.soldier_alive(held):
			continue
		if visible.is_empty():
			_shooter_target[index] = -1
		else:
			_shooter_target[index] = visible[squad.rng().randi_range(0, visible.size() - 1)]


# ==========================================================================
# ЛИЧНЫЙ ЦИКЛ СТРЕЛКОВ
# ==========================================================================

## Стрелок: жив, включён, weapon == обычное оружие отряда ИЛИ оружие с ЛИЧНЫМ БК
## (own_ammo карточки — носитель стреляет по своей карточке). Подобравший
## спецоружие без личного БК стрелком уже не является.
## ГЕЙТ ТИПА ОРУЖИЯ: если игрок выключил оружие бойца у отряда, стрелков нет —
## существующая ветка сброса личного цикла в _tick_shooters отработает сама
## (пристрелка _shooter_bursts при этом НЕ сбрасывается).
func _is_shooter(squad, index: int) -> bool:
	var soldiers: Array[Dictionary] = squad.soldiers_data()
	if index < 0 or index >= soldiers.size():
		return false
	if not squad.soldier_alive(index):
		return false
	if not bool(soldiers[index].get("enabled", true)):
		return false
	var weapon := _soldier_weapon_id(squad, index)
	if not squad.is_weapon_enabled(weapon):
		return false
	return weapon == squad.ordinary_weapon() or _own_ammo.has(weapon)


## id оружия бойца (поле weapon; "" — бойца/поля нет).
func _soldier_weapon_id(squad, index: int) -> String:
	var soldiers: Array[Dictionary] = squad.soldiers_data()
	if index < 0 or index >= soldiers.size():
		return ""
	return str(soldiers[index].get("weapon", ""))


## Карточка ОРУЖИЯ СТРЕЛКА: оружие с личным БК — его собственная карточка, всё
## остальное (обычное оружие, нет карточки) — карточка обычного оружия отряда.
func _shooter_card(squad, index: int) -> Dictionary:
	var id := _soldier_weapon_id(squad, index)
	if _own_ammo.has(id):
		var card: Dictionary = _weapon_cards.get(id, {})
		if not card.is_empty():
			return card
	return _rifle


func _tick_shooters(squad, delta: float) -> void:
	for index in range(squad.get_soldier_count()):
		if not _is_shooter(squad, index):
			# Сменил оружие / погиб / отключён — личный цикл сбрасывается.
			# ПУЛЕМЁТ: цель носителя MG НЕ трогаем — её ведёт его собственный цикл
			# (та же таблица _shooter_target, но сбрасывать её здесь нельзя).
			_shooter_phase[index] = PHASE_NOT_ARMED
			_shooter_rounds[index] = 0
			# Выключенный/погибший/сменивший оружие боец цель не «теряет»: его
			# таймер потери цели — в ноль. ПУЛЕМЁТ: у носителя таймер ОТДЕЛЬНЫЙ
			# (_mg_lost_time), поэтому эта ветка ему не мешает.
			_shooter_lost_time[index] = 0.0
			if not _is_mg_carrier(squad, index):
				_shooter_target[index] = -1
			continue

		# ЧИСЛА ЦИКЛА — из карточки ОРУЖИЯ ЭТОГО СТРЕЛКА: у оружия с личным БК
		# (own_ammo) своя очередь, свой интервал и своя пауза.
		var card := _shooter_card(squad, index)
		var burst := _card_burst_rounds(card)
		var interval := _card_burst_interval(card)
		var phase := int(_shooter_phase[index])

		# ПРАВИЛО ПОТЕРИ ЦЕЛИ: стрелок не видит ни одного врага цели ИЛИ его
		# цель вне дальности ЕГО оружия — копим таймер; цель есть — сбрасываем.
		# Считается ДО фазовой логики: таймер обязан копиться при любой фазе.
		var lost: bool = (not _shooter_has_target(squad, index)) \
			or (not _shooter_in_weapon_range(squad, index))
		_tick_lost_time(index, lost, delta)

		if phase == PHASE_NOT_ARMED:
			# Пункт 2: все стрелки ждут ОБЩЕЕ наведение отделения разом.
			if not _aim_done:
				continue
			# Пункт 3: личная стартовая задержка против одновременного залпа.
			# 1Б: граница задержки — ИЗ КАРТОЧКИ ОРУЖИЯ (burst_pause_max −
			# burst_pause_min); ≤ 0 → задержки нет. Числа баланса в коде нет.
			# ОРУЖИЕ С ЛИЧНЫМ БК: вместо случайной задержки — aim_time ЕГО карточки
			# (снайпер начинает после своего наведения).
			_shooter_phase[index] = PHASE_FIRST_DELAY
			if _own_ammo.has(_soldier_weapon_id(squad, index)):
				_shooter_timer[index] = maxf(float(card.get("aim_time", 0.0)), 0.0)
			else:
				_shooter_timer[index] = squad.rng().randf_range(
					0.0, _first_burst_delay_max())
			phase = PHASE_FIRST_DELAY

		if phase == PHASE_PAUSE:
			# Пункт 3: случайная пауза между очередями, у каждого стрелка своя.
			_shooter_timer[index] -= delta
			if _shooter_timer[index] > 0.0:
				continue
			_shooter_phase[index] = PHASE_FIRING
			_shooter_rounds[index] = 0
			_shooter_timer[index] = 0.0
			phase = PHASE_FIRING

		if phase == PHASE_FIRST_DELAY:
			_shooter_timer[index] -= delta
			if _shooter_timer[index] > 0.0:
				continue
			_shooter_phase[index] = PHASE_FIRING
			_shooter_rounds[index] = 0
			_shooter_timer[index] = 0.0
			phase = PHASE_FIRING

		# --- ФАЗА ОГНЯ: очередь burst_rounds с интервалом 60/fire_rate_rpm ---
		if not _shooter_has_target(squad, index):
			# Пункт 5: нет видимого бойца — не стреляем и патроны НЕ тратим.
			# Начатая очередь прерывается и уходит в свою паузу.
			if _shooter_rounds[index] > 0 or _shooter_phase[index] != PHASE_PAUSE:
				_shooter_rounds[index] = 0
				_shooter_phase[index] = PHASE_PAUSE
				_shooter_timer[index] = _roll_card_burst_pause(squad, card)
			continue

		# ДАЛЬНОСТЬ: цель дальше range_max карточки ОРУЖИЯ СТРЕЛКА — выстрела
		# нет, патрон НЕ тратится. Цикл не сбрасываем: пристрелка держится, пока
		# действует выдержка ranging_lost_reset_s, дальше — правило потери цели.
		if not _shooter_in_weapon_range(squad, index):
			continue

		# ДВИЖЕНИЕ: оружие с can_fire_on_move = false в движении не стреляет —
		# патрон не тратится, цикл и пристрелка НЕ сбрасываются (отряд встанет —
		# стрельба продолжится).
		if squad.is_moving() and not bool(card.get("can_fire_on_move", true)):
			continue

		_shooter_timer[index] -= delta
		if _shooter_timer[index] > 0.0:
			continue

		if _shooter_rounds[index] <= 0:
			# Пункт 6: шанс считается ОДИН раз на очередь — броски сразу все
			# (число бросков — очередь ОРУЖИЯ этого стрелка).
			_shooter_rolls[index] = _roll_burst(squad, _burst_chance(squad, index),
				burst)
			_shooter_roll_index[index] = 0
		_shooter_timer[index] += interval

		# Трассер — каждый третий патрон очереди (порядковый номер в _shooter_rounds
		# ДО инкремента: 0, 3, 6…). Остальные выстрелы летят невидимо.
		_fire_round(squad, index, _round_hits(index),
			_is_tracer_round(_shooter_rounds[index]))

		_shooter_rounds[index] += 1
		if _shooter_rounds[index] >= burst:
			# Очередь ЭТОГО стрелка ЗАВЕРШЕНА: растёт ЕГО личная пристрелка.
			_shooter_rounds[index] = 0
			_shooter_phase[index] = PHASE_PAUSE
			_shooter_timer[index] = _roll_card_burst_pause(squad, card)
			_shooter_bursts[index] += 1


## Есть ли у стрелка живой видимый боец цели (условие выстрела, пункт 5).
## Стадия 2: цель-отряд потеряна, если её узел недействителен или в ней нет живых.
func _shooter_has_target(squad, index: int) -> bool:
	if _target_squad == null or not is_instance_valid(_target_squad):
		return false
	if not _target_squad.has_alive_soldiers():
		return false
	var victim := _shooter_target[index]
	return victim >= 0 and _target_squad.soldier_alive(victim)


## ДАЛЬНОСТЬ ВЫСТРЕКА стрелка: дистанция боец → его цель не больше range_max
## карточки ЕГО оружия (оружие с личным БК — своя дальность). false — цель
## дальше дальности оружия: выстрела нет, патрон не тратится, цикл и пристрелка
## не сбрасываются.
func _shooter_in_weapon_range(squad, index: int) -> bool:
	var victim := _shooter_target[index]
	if victim < 0:
		return false
	var distance: float = squad.flat_distance(
		squad.soldier_position(index), _target_squad.soldier_position(victim))
	return in_weapon_range(distance, _shooter_card(squad, index))


## ДАЛЬНОСТЬ ВЫСТРЕЛА пулемётчика: дистанция носитель → его цель не больше
## range_max карточки пулемёта отряда. false — выстрела нет, патрон не тратится.
func _mg_in_weapon_range(squad) -> bool:
	var victim := _shooter_target[_mg_index]
	if victim < 0:
		return false
	var distance: float = squad.flat_distance(
		squad.soldier_position(_mg_index), _target_squad.soldier_position(victim))
	return in_weapon_range(distance, _mg_card)


## Один выстрел стрелка: расход патрона (попал/промах), сигнал визуалу, урон.
## tracer — рисовать ли ВИДИМЫЙ отрезок (каждый третий патрон очереди); вспышка
## и пыль от промаха есть на каждом выстреле, их решает визуал по этому флагу.
func _fire_round(squad, shooter_index: int, hit: bool, tracer: bool = true) -> void:
	var weapon_id := _soldier_weapon_id(squad, shooter_index)
	var own_ammo := _own_ammo.has(weapon_id)
	var card := _shooter_card(squad, shooter_index)
	# Пункт 8: пул пуст — стрельбы нет (патрон не тратится и не «сгорает»).
	# ОРУЖИЕ С ЛИЧНЫМ БК: патроны — из СВОЕГО счётчика (id оружия), общий пул не
	# трогается; остаток ≤ 0 — стрельбы нет.
	if own_ammo:
		if int(_own_ammo[weapon_id]) <= 0:
			return
	else:
		if _ammo_pool <= 0:
			return
	var victim := _shooter_target[shooter_index]
	if _target_squad == null or not is_instance_valid(_target_squad):
		return
	# Стадия 2: перед КАЖДЫМ выстрелом цель проверяется на живость целиком.
	if not _target_squad.has_alive_soldiers():
		return
	if victim < 0 or not _target_squad.soldier_alive(victim):
		return

	# МОРАЛЬ: попадание снижает мораль цели на morale_damage_on_hit оружия
	# стрелявшего, промах — на половину этого значения. Считается ДО выхода
	# (промах тоже снижает мораль).
	var morale_damage := maxf(float(card.get("morale_damage_on_hit", 0.0)), 0.0)
	if hit:
		_target_squad.note_morale_hit(morale_damage)
	else:
		_target_squad.note_morale_miss(morale_damage)

	if own_ammo:
		_own_ammo[weapon_id] = int(_own_ammo[weapon_id]) - 1
	else:
		_ammo_pool -= 1
	_rounds_fired += 1
	if _shooter_first_burst[shooter_index] < 0.0:
		_shooter_first_burst[shooter_index] = _combat_time
	squad.ammo_changed.emit()
	var positions: PackedVector3Array = squad.squad_positions()
	# Визуалу — id оружия стрелка (у оружия с личным БК — своё), площадь
	# отряда-цели (веер/промах) и трассерный ли патрон; расчёт боя тот же.
	var signal_weapon: String = weapon_id if own_ammo else squad.ordinary_weapon()
	squad.round_fired.emit(
		positions[shooter_index], _target_squad.soldier_position(victim), hit,
		signal_weapon, _target_squad.get_center(),
		_target_squad.get_footprint_radius(), tracer)
	if not hit:
		return
	_hits += 1
	# Пункт 7: урон целиком одному случайному живому бойцу врага (жертву
	# выбирает сам apply_damage — подбор оружия и роли уже реализованы там).
	var damage := maxf(float(card.get("damage_per_round", 0.0)), 0.0) \
		* CombatMath.ap_multiplier(
			float(card.get("ap", 0.0)),
			float(_target_squad.squad_def.get("armor", 0.0)))
	if damage <= 0.0:
		return
	_damage_dealt += damage
	var result: Dictionary = _target_squad.apply_damage(damage)
	# Фактически снятый HP (последний патрон по бойцу может «перебрать» ноль).
	_damage_applied += float(result.get("applied", 0.0))


# ==========================================================================
# ПУЛЕМЁТ MG — пер-выстрел, по образцу личного цикла стрелков
# ==========================================================================
##
## Носитель — живой включённый боец с weapon == _mg_weapon_id (ПЕРВЫЙ такой в
## списке бойцов), ищется КАЖДЫЙ тик: после подбора оружия погибшего пулемётчика
## стреляет уже подобравший (у него weapon становится id пулемёта отряда).
##
## Своё наведение: aim_time карточки MG, сброс при смене цели-отряда/потере цели.
## Цель бойца — как у стрелков: _shooter_target[носитель] (случайный видимый).
##
## Цикл: пауза (случайная из burst_pause_min..burst_pause_max РЕЖИМА) → очередь
## min(rounds_per_packet, лента) патронов с интервалом 60/fire_rate_rpm → пауза.
## Первая очередь после наведения — сразу, без случайной задержки. Смена режима
## применяется на старте СЛЕДУЮЩЕЙ очереди (режим читается при старте очереди).
## Движение отряда очередь НЕ прерывает.
##
## Лента: 0 → перезарядка reload_time → spare −1, лента полная. Запас 0 и лента
## пуста — тишина до конца боя. Гейты FirePolicy/приказа атаки — общие (tick_fire).

## Носитель пулемёта: жив, включён, weapon == _mg_weapon_id.
## ГЕЙТ ТИПА ОРУЖИЯ: если игрок выключил тип пулемёта отряда, носителя нет —
## _tick_mg уходит в существующую ветку «носителя нет» (очередь стоит, патроны
## не тратятся), пристрелка _shooter_bursts при этом НЕ сбрасывается.
func _is_mg_carrier(squad, index: int) -> bool:
	if _mg_weapon_id.is_empty() or not squad.is_weapon_enabled(_mg_weapon_id):
		return false
	var soldiers: Array[Dictionary] = squad.soldiers_data()
	if index < 0 or index >= soldiers.size():
		return false
	if not squad.soldier_alive(index):
		return false
	if not bool(soldiers[index].get("enabled", true)):
		return false
	return str(soldiers[index].get("weapon", "")) == _mg_weapon_id


## Индекс ПЕРВОГО живого включённого носителя пулемёта отряда; -1 — носителя нет.
func _find_mg_carrier(squad) -> int:
	for index in range(squad.get_soldier_count()):
		if _is_mg_carrier(squad, index):
			return index
	return -1


## Пулемёт отряда: первое включённое оружие с "type": "mg" (data/weapons/),
## которое бойцы отряда носят ОСНОВНЫМ (поле weapon). Сначала ищем у ЖИВЫХ
## бойцов, затем — у любых: после подбора оружия пулемёт может быть у другого
## бойца. "" — пулемёта в отряде нет.
func _resolve_mg_weapon(squad, weapons: Dictionary) -> String:
	for want_alive in [true, false]:
		var soldiers: Array[Dictionary] = squad.soldiers_data()
		for soldier in soldiers:
			if want_alive and not bool(soldier.get("alive", true)):
				continue
			var id := str(soldier.get("weapon", ""))
			if id.is_empty():
				continue
			var card: Dictionary = weapons.get(id, {})
			if String(card.get("type", "")).to_lower() != MG_WEAPON_TYPE:
				continue
			if not bool(card.get("enabled", true)):
				continue
			return id
	return ""


## Есть ли у отряда пулемёт (иначе пулемётной механики у отряда нет).
func has_mg() -> bool:
	return not _mg_weapon_id.is_empty()


## Тик пулемёта: поиск носителя, перезарядка, наведение, цикл пауза/очередь.
func _tick_mg(squad, delta: float) -> void:
	if not has_mg():
		return
	_mg_index = _find_mg_carrier(squad)
	if _mg_index < 0:
		# Носителя нет: начатая очередь не «сгорает», цикл стоит на паузе.
		_mg_rounds_left = 0
		_mg_phase = MG_PHASE_PAUSE
		_mg_timer = 0.0
		return

	# ПРАВИЛО ПОТЕРИ ЦЕЛИ (как у стрелков): носитель не видит ни одного
	# врага цели ИЛИ цель вне дальности пулемёта. Смена носителя — таймер с нуля.
	if _mg_index != _mg_lost_index:
		_mg_lost_index = _mg_index
		_mg_lost_time = 0.0
	var mg_lost: bool = (not _shooter_has_target(squad, _mg_index)) \
		or (not _mg_in_weapon_range(squad))
	_mg_lost_time = _mg_lost_time + delta if mg_lost else 0.0
	if _ranging_lost_reset_s > 0.0 and _mg_lost_time >= _ranging_lost_reset_s \
			and _mg_index < _shooter_bursts.size():
		_shooter_bursts[_mg_index] = 0

	# --- Перезарядка: таймер идёт, лента восстанавливается из запаса ---
	if _mg_reloading:
		_mg_reload_timer -= delta
		if _mg_reload_timer > 0.0:
			return
		_mg_reloading = false
		_mg_reload_timer = 0.0
		if _mg_spare > 0:
			_mg_spare -= 1
			_mg_belt = maxi(int(_mg_card.get("belt_capacity", 0)), 0)
			_mg_reloads += 1
		# Запаса нет — лента остаётся пустой, дальше тишина.
		if _mg_belt <= 0:
			_mg_rounds_left = 0
			_mg_phase = MG_PHASE_PAUSE
			_mg_timer = 0.0
			return
	# Лента пуста и запаса нет — тишина до конца боя (даже без перезарядки).
	if _mg_belt <= 0 and _mg_spare <= 0:
		_mg_rounds_left = 0
		return

	# --- Наведение носителя: своё, независимо от винтовочного ---
	if not _mg_aim_done:
		return

	# --- Цель бойца (как у стрелков): жив и виден ---
	if not _shooter_has_target(squad, _mg_index):
		# Цели нет: очередь прерывается, патроны НЕ тратятся.
		_mg_rounds_left = 0
		_mg_phase = MG_PHASE_PAUSE
		_mg_timer = 0.0
		return

	# --- ДАЛЬНОСТЬ: цель дальше range_max карточки пулемёта отряда — выстрела нет, лента не
	# тратится. Цикл и фазу не сбрасываем: пристрелка держится, пока действует
	# выдержка ranging_lost_reset_s, дальше — правило потери цели.
	if not _mg_in_weapon_range(squad):
		return

	# --- Первая очередь после наведения — сразу, без случайной паузы ---
	if not _mg_started:
		_mg_started = true
		_start_mg_burst(squad)
		_mg_timer = 0.0

	if _mg_phase == MG_PHASE_PAUSE:
		_mg_timer -= delta
		if _mg_timer > 0.0:
			return
		_start_mg_burst(squad)
		_mg_timer = 0.0

	# --- ФАЗА ОГНЯ: очередь с интервалом 60/fire_rate_rpm ---
	if _mg_belt <= 0:
		# Лента кончилась посреди очереди — уходим в перезарядку.
		_finish_mg_burst()
		_begin_mg_reload()
		return
	_mg_timer -= delta
	if _mg_timer > 0.0:
		return
	_mg_timer += _mg_burst_interval()
	# Номер патрона в очереди — ДО _mg_round_hits (она сдвигает _mg_roll_index):
	# трассер на патронах 0, 3, 6…
	var tracer := _is_tracer_round(_mg_roll_index)
	_fire_mg_round(squad, _mg_round_hits(), tracer)
	_mg_rounds_left -= 1
	if _mg_rounds_left <= 0 or _mg_belt <= 0:
		_finish_mg_burst()
		if _mg_belt <= 0:
			_begin_mg_reload()
		else:
			_mg_phase = MG_PHASE_PAUSE
			_mg_timer = _roll_mg_pause(squad)


## Старт очереди: РЕЖИМ читается ЗДЕСЬ (смена режима действует со следующей
## очереди), размер = min(rounds_per_packet режима, лента), броски — ОДИН раз.
## Лента пуста — очередь не начинается: сразу перезарядка (или тишина).
func _start_mg_burst(squad) -> void:
	if _mg_belt <= 0:
		_begin_mg_reload()
		return
	_mg_phase = MG_PHASE_FIRING
	var rounds := mini(_mg_mode_rounds(_mg_mode), _mg_belt)
	_mg_rounds_left = maxi(rounds, 0)
	_mg_roll_index = 0
	_mg_rolls = _roll_mg_burst(squad, _mg_burst_chance(squad))


## Завершение очереди: растёт счётчик очередей (пристрелка носителя — ОБЩАЯ с
## винтовочной: тот же _shooter_bursts) и записывается РЕАЛЬНЫЙ размер очереди
## (число вышедших патронов — для самопроверки M2). Повторный вызов в той же
## очереди (без старта новой) очередь НЕ досчитывает; прерванная потеря цели
## очередь (как у стрелков) не считается завершённой.
func _finish_mg_burst() -> void:
	if _mg_phase != MG_PHASE_FIRING:
		return
	var fired := maxi(_mg_roll_index, 0)
	_mg_rounds_left = 0
	if fired <= 0:
		return
	_mg_bursts += 1
	_mg_burst_sizes.append(fired)
	if _mg_index >= 0 and _mg_index < _shooter_bursts.size():
		_shooter_bursts[_mg_index] += 1


## Начало перезарядки (лента пуста).
func _begin_mg_reload() -> void:
	if _mg_reloading:
		return
	if _mg_spare <= 0:
		return
	_mg_reloading = true
	_mg_reload_timer = _mg_reload_time()
	_mg_phase = MG_PHASE_PAUSE
	_mg_timer = 0.0


## Один патрон пулемёта: расход ленты, сигнал визуалу, урон (счётчики MG свои).
## tracer — рисовать ли ВИДИМЫЙ отрезок: патроны 0, 3, 6… очереди (номер берётся
## из _mg_roll_index ДО его инкремента в _mg_round_hits — там же, где выстрел).
func _fire_mg_round(squad, hit: bool, tracer: bool = true) -> void:
	if _mg_belt <= 0:
		return
	if _target_squad == null or not is_instance_valid(_target_squad):
		return
	if not _target_squad.has_alive_soldiers():
		return
	var victim := _shooter_target[_mg_index]
	if victim < 0 or not _target_squad.soldier_alive(victim):
		return

	_mg_belt -= 1
	_mg_rounds += 1
	# МОРАЛЬ: попадание/промах пулемёта снижает мораль цели на
	# morale_damage_on_hit ТЕКУЩЕГО РЕЖИМА (long 0.5 / short 0.25). Считается ДО
	# выхода (промах тоже снижает мораль).
	var mg_morale_damage := _mg_morale_damage()
	if hit:
		_target_squad.note_morale_hit(mg_morale_damage)
	else:
		_target_squad.note_morale_miss(mg_morale_damage)
	var from_point: Vector3 = squad.soldier_position(_mg_index)
	# Визуалу — id пулемёта, площадь отряда-цели (веер) и трассерный ли патрон.
	squad.round_fired.emit(from_point, _target_squad.soldier_position(victim), hit,
		_mg_weapon_id, _target_squad.get_center(),
		_target_squad.get_footprint_radius(), tracer)
	if not hit:
		return
	_mg_hits += 1
	var damage := _mg_damage_per_round() * CombatMath.ap_multiplier(
		_mg_ap(), float(_target_squad.squad_def.get("armor", 0.0)))
	if damage <= 0.0:
		return
	_mg_damage_dealt += damage
	var result: Dictionary = _target_squad.apply_damage(damage)
	_mg_damage_applied += float(result.get("applied", 0.0))


## Шанс попадания НА ОЧЕРЕДЬ (пункты): base_accuracy отряда + пристрелка носителя
## + бонус за дистанцию по карточке MG + accuracy_modifier РЕЖИМА + move_penalty,
## кламп 0..100.
func _mg_burst_chance(squad) -> float:
	if _target_squad == null or not is_instance_valid(_target_squad):
		return 0.0
	var victim := _shooter_target[_mg_index]
	if victim < 0:
		return 0.0
	var distance: float = squad.flat_distance(
		squad.soldier_position(_mg_index), _target_squad.soldier_position(victim))
	return clampf(_mg_accuracy_percent(squad, distance), 0.0, 100.0) / 100.0


func _mg_accuracy_percent(squad, distance: float) -> float:
	var percent := _shooter_accuracy(squad) + _mg_ranging()
	# БОНУС/ШТРАФ ЗА ДИСТАНЦИЮ по границам карточки пулемёта отряда (общая формула
	# range_bonus_points): +10 в короткой зоне, 0 в средней, −10 за каждые
	# начатые 100 м сверх средней. Ближе close_bonus_disabled_below бонуса нет.
	percent += range_bonus_points(distance, _mg_card)
	percent += _mg_mode_modifier(_mg_mode)
	if squad.is_moving():
		percent += float(_mg_card.get("move_penalty", 0.0))
	# Штраф за движущуюся ЦЕЛЬ — общий для всех стволов (та же константа, что у
	# винтовки): в карточку пулемёта он не прописан. МОРАЛЬ: по прижатому или
	# отступающему отряду штраф за движение НЕ применяется — вместо него −10.
	percent += _target_penalty()
	# МОРАЛЬ: дебаф точности от низкой морали СТРЕЛЯЮЩЕГО — множитель к итоговым
	# пунктам процента (1 − 0.5·t; действует и во время спринта).
	percent *= squad.morale_accuracy_multiplier()
	return percent


## Все броски очереди разом (детерминизм: RNG отряда). Размер — текущая очередь.
func _roll_mg_burst(squad, chance: float) -> PackedByteArray:
	var rolls := PackedByteArray()
	var count := maxi(_mg_rounds_left, 0)
	rolls.resize(count)
	var rng: RandomNumberGenerator = squad.rng()
	for index in range(count):
		rolls[index] = 1 if rng.randf() < chance else 0
	return rolls


## Следующий бросок очереди; броски кончились — промах (страховка).
func _mg_round_hits() -> bool:
	if _mg_roll_index < 0 or _mg_roll_index >= _mg_rolls.size():
		return false
	var hit := _mg_rolls[_mg_roll_index] == 1
	_mg_roll_index += 1
	return hit


# --- ЧИСЛА ПУЛЕМЁТА — только из карточки пулемёта отряда (никаких чисел баланса в коде) ---

func _mg_aim_time() -> float:
	return maxf(float(_mg_card.get("aim_time", 0.0)), 0.0)


func _mg_reload_time() -> float:
	return maxf(float(_mg_card.get("reload_time", 0.0)), 0.0)


func _mg_damage_per_round() -> float:
	return maxf(float(_mg_card.get("damage_per_round", 0.0)), 0.0)


func _mg_ap() -> float:
	return float(_mg_card.get("ap", 0.0))


## Карточка ТЕКУЩЕГО режима ("long"/"short"); пустой словарь — режима нет.
func _mg_mode_card(mode: String) -> Dictionary:
	var modes: Variant = _mg_card.get("fire_modes", {})
	if typeof(modes) != TYPE_DICTIONARY:
		return {}
	var table: Dictionary = modes
	if not table.has(mode):
		return {}
	var card: Variant = table[mode]
	return card if typeof(card) == TYPE_DICTIONARY else {}


func _mg_mode_rounds(mode: String) -> int:
	return maxi(int(_mg_mode_card(mode).get("rounds_per_packet", 0)), 0)


func _mg_mode_modifier(mode: String) -> float:
	return float(_mg_mode_card(mode).get("accuracy_modifier", 0.0))


## Пауза между очередями — ИЗ КАРТОЧКИ РЕЖИМА (у каждого режима своя).
## МОРАЛЬ: пауза умножается на множитель дебафа низкой морали (1 + 3·t).
func _roll_mg_pause(squad) -> float:
	var card := _mg_mode_card(_mg_mode)
	if card.is_empty():
		return 0.0
	var low := float(card.get("burst_pause_min", 0.0))
	var high := maxf(float(card.get("burst_pause_max", low)), low)
	return squad.rng().randf_range(low, high) * squad.morale_pause_multiplier()


func _mg_burst_interval() -> float:
	var rpm := maxf(float(_mg_card.get("fire_rate_rpm", 0.0)), 0.001)
	return 60.0 / rpm


## ПРИСТРЕЛКА носителя пулемёта в ПУНКТАХ: счётчик завершённых очередей — ОБЩИЙ
## на бойца (_shooter_bursts, как у стрелков), а шаг и кап — ИЗ КАРТОЧКИ MG
## (ranging_step/ranging_cap): min(очередей × шаг, кап).
func _mg_ranging() -> float:
	if _mg_index < 0 or _mg_index >= _shooter_bursts.size():
		return 0.0
	var step := maxf(float(_mg_card.get("ranging_step", 0.0)), 0.0)
	var cap := maxf(float(_mg_card.get("ranging_cap", 0.0)), 0.0)
	return minf(float(_shooter_bursts[_mg_index]) * step, cap)


# ==========================================================================
# ГРАНАТОМЁТ — шанс попадания (пристрелка ЛИЧНАЯ у гранатомётчика)
# ==========================================================================

## Шанс попадания гранатой/ракетой в точку target_point, пункты 0..100: та же
## формула, что у стрелков (_accuracy_percent), по карточке СТВОЛА weapon_id.
## Пристрелка — ЛИЧНАЯ у гранатомётчика по ВЫСТРЕЛАМ ИЗ ЭТОГО СТВОЛА
## (GrenadeFire.get_ranging_points), а не по винтовочным очередям бойца:
## ranging_points >= 0.0 — готовые пункты пристрелки ствола (передаёт
## GrenadeFire); ranging_points < 0.0 — прежнее поведение (пристрелка бойца по
## его очередям). Несколько стволов в отряде — карточка берётся по id ствола.
func gunner_hit_chance(squad, gunner_index: int, target_point: Vector3,
		weapon_id: String = "", ranging_points: float = -1.0) -> float:
	var distance: float = squad.flat_distance(
		squad.soldier_position(gunner_index), target_point)
	var percent: float = _accuracy_percent(squad, _shooter_accuracy(squad), distance,
		gunner_index, _grenade_card(weapon_id), ranging_points)
	return clampf(percent, 0.0, 100.0)


## Карточка гранатомёта с id weapon_id (экземпляр из grenade_launchers); ствола
## нет — пустой словарь (тогда _accuracy_percent берёт карточку обычного оружия).
func _grenade_card(weapon_id: String = "") -> Dictionary:
	for launcher in grenade_launchers:
		if String(launcher._weapon_id) == weapon_id:
			var card: Dictionary = launcher._card
			return card
	return {}


# ==========================================================================
# ЧИСЛА ИЗ КАРТОЧКИ ОРУЖИЯ (никаких чисел баланса в коде)
# ==========================================================================

func _burst_rounds() -> int:
	return _card_burst_rounds(_rifle)


func _burst_interval() -> float:
	return _card_burst_interval(_rifle)


func _roll_burst_pause(squad) -> float:
	return _roll_card_burst_pause(squad, _rifle)


## Числа очереди — ИЗ КАРТОЧКИ КОНКРЕТНОГО СТВОЛА (у оружия с личным БК своя
## очередь, свой темп и своя пауза; у стрелков — карточка обычного оружия).
func _card_burst_rounds(card: Dictionary) -> int:
	return maxi(int(card.get("burst_rounds", 1)), 1)


func _card_burst_interval(card: Dictionary) -> float:
	var rpm := maxf(float(card.get("fire_rate_rpm", 0.0)), 0.001)
	return 60.0 / rpm


func _roll_card_burst_pause(squad, card: Dictionary) -> float:
	var low := float(card.get("burst_pause_min", 0.0))
	var high := maxf(float(card.get("burst_pause_max", low)), low)
	# МОРАЛЬ: дебаф паузы от низкой морали — множитель к случайной паузе между
	# очередями (1 + 3·t; действует и во время спринта).
	return squad.rng().randf_range(low, high) * squad.morale_pause_multiplier()


## МОРАЛЬ: урон морали за ПОПАДАНИЕ этим оружием, очки (поле карточки оружия
## morale_damage_on_hit). Промах даёт половину этого значения — отдельного поля
## в данных нет.
func _rifle_morale_damage() -> float:
	return maxf(float(_rifle.get("morale_damage_on_hit", 0.0)), 0.0)


## МОРАЛЬ: урон морали за попадание пулемёта — morale_damage_on_hit ТЕКУЩЕГО
## РЕЖИМА (long/short), как accuracy_modifier: у каждого режима своё число.
func _mg_morale_damage() -> float:
	return maxf(float(_mg_mode_card(_mg_mode).get("morale_damage_on_hit", 0.0)), 0.0)


## 1Б: верхняя граница ЛИЧНОЙ стартовой задержки первой очереди — ИЗ КАРТОЧКИ
## ОРУЖИЯ: burst_pause_max − burst_pause_min. ≤ 0 → задержки нет (0.0).
func _first_burst_delay_max() -> float:
	var low := float(_rifle.get("burst_pause_min", 0.0))
	var high := maxf(float(_rifle.get("burst_pause_max", low)), low)
	return maxf(high - low, 0.0)


func _damage_per_round() -> float:
	return maxf(float(_rifle.get("damage_per_round", 0.0)), 0.0)


func _rifle_ap() -> float:
	return float(_rifle.get("ap", 0.0))


func _ranging_step() -> float:
	return maxf(float(_rifle.get("ranging_step", 0.0)), 0.0)


func _ranging_cap() -> float:
	return maxf(float(_rifle.get("ranging_cap", 0.0)), 0.0)


## Пункт 6: percent = base + ranging + бонус за дистанцию + move, кламп 0..100,
## затем /100. Считается ОДИН раз на очередь, для конкретного СТРЕЛКА и его цели.
func _burst_chance(squad, shooter_index: int) -> float:
	if _target_squad == null or not is_instance_valid(_target_squad):
		return 0.0
	var victim := _shooter_target[shooter_index]
	if victim < 0:
		return 0.0
	var positions: PackedVector3Array = squad.squad_positions()
	var distance: float = squad.flat_distance(
		positions[shooter_index], _target_squad.soldier_position(victim))
	return clampf(
		_accuracy_percent(squad, _shooter_accuracy(squad), distance, shooter_index,
			_shooter_card(squad, shooter_index)),
		0.0, 100.0) / 100.0


## Трассерный ли патрон очереди: патроны 0, 3, 6… (каждый третий, начиная с
## первого). round_index — порядковый номер патрона в очереди (0-based).
static func _is_tracer_round(round_index: int) -> bool:
	return round_index >= 0 and round_index % TRACER_EVERY_ROUNDS == 0


## Пункт 6: percent = base + ranging(СТРЕЛКА) + бонус за дистанцию + move,
## кламп 0..100. Бонус за дистанцию и move_penalty — по границам ПЕРЕДАННОЙ
## карточки (оружие с личным БК — своя карточка); пустая card → карточка обычного
## оружия отряда (обратная совместимость существующих вызовов). Дополнительно:
## штраф за ДВИЖУЩУЮСЯ цель (MOVING_TARGET_PENALTY) — общий для всех стволов,
## складывается со штрафом за собственное движение.
## ranging_override >= 0.0 — готовые пункты пристрелки (гранатомёт: выстрелы из
## ЕГО ствола, GrenadeFire.get_ranging_points) вместо _shooter_ranging стрелка;
## < 0.0 — прежнее поведение (пристрелка по очередям бойца).
func _accuracy_percent(squad, base_points: float, distance: float,
		shooter_index: int, card: Dictionary = {},
		ranging_override: float = -1.0) -> float:
	var shooter_card: Dictionary = _rifle if card.is_empty() else card
	var ranging := ranging_override if ranging_override >= 0.0 \
		else _shooter_ranging(shooter_index, shooter_card)
	var percent := base_points + ranging
	percent += range_bonus_points(distance, shooter_card)
	# Пункт 6: move = move_penalty, если отряд движется.
	if squad.is_moving():
		percent += float(shooter_card.get("move_penalty", 0.0))
	# Штраф за движущуюся ЦЕЛЬ — общий для всех стволов. МОРАЛЬ: по прижатому
	# или отступающему отряду штраф за движение НЕ применяется — вместо него −10.
	percent += _target_penalty()
	# МОРАЛЬ: дебаф точности от низкой морали СТРЕЛЯЮЩЕГО — множитель к итоговым
	# пунктам процента (1 − 0.5·t; действует и во время спринта).
	percent *= squad.morale_accuracy_multiplier()
	return percent


## БОНУС/ШТРАФ ЗА ДИСТАНЦИЮ, пункты процента — ОБЩАЯ формула для ВСЕХ стволов
## (винтовка и пулемёт). Границы дальности — из карточки оружия, ТРЕМЯ числами
## (последнее — максимальная дальность, дальше оружие не стреляет):
##   • close_bonus_disabled_below … range_short_end — бонус короткой дистанции:
##     range_short_bonus карточки (НЕОБЯЗАТЕЛЬНОЕ поле; нет его — +10);
##   • range_short_end … range_medium_end — 0;
##   • дальше range_medium_end — RANGE_PENALTY_POINTS (−10) за каждые НАЧАТЫЕ
##     RANGE_PENALTY_STEP_M метров сверх средней границы (350 при 300 → −10,
##     400 → −20, 401 → −30);
##   • ближе close_bonus_disabled_below — 0: спецправило встроенной оптики, ближе
##     этой границы бонус за короткую дистанцию не даётся. Поле НЕОБЯЗАТЕЛЬНОЕ:
##     нет его в карточке — бонус короткой дистанции действует с нуля метров.
## Полос dist_bands/band_bonus больше нет; CombatMath.distance_bonus не зовётся.
static func range_bonus_points(distance: float, card: Dictionary) -> float:
	var close_from := float(card.get("close_bonus_disabled_below", 0.0))
	var short_end := float(card.get("range_short_end", 0.0))
	var medium_end := float(card.get("range_medium_end", 0.0))
	if distance < close_from:
		return 0.0
	if distance <= short_end:
		return float(card.get("range_short_bonus", RANGE_SHORT_BONUS))
	if distance <= medium_end:
		return 0.0
	var steps := ceili((distance - medium_end) / RANGE_PENALTY_STEP_M)
	return RANGE_PENALTY_POINTS * float(steps)


## Максимальная дальность оружия из карточки (range_max, м). 0 — не задана:
## ограничения по дальности нет (стрельба не блокируется).
static func weapon_range_max(card: Dictionary) -> float:
	return maxf(float(card.get("range_max", 0.0)), 0.0)


## Может ли ствол стрелять по цели на этой дистанции: цель дальше range_max
## оружия — выстрела нет (патрон не тратится). Предел не задан — стрельба есть.
static func in_weapon_range(distance: float, card: Dictionary) -> bool:
	var limit := weapon_range_max(card)
	if limit <= 0.0:
		return true
	return distance <= limit


## МОРАЛЬ: штраф по отряду-цели, пункты процента. Прижатый/отступающий отряд —
## PINNED_TARGET_PENALTY (−10), штраф за движение в этом случае не применяется;
## иначе — MOVING_TARGET_PENALTY (−10), если цель движется. Общий для ВСЕХ стволов.
func _target_penalty() -> float:
	if _target_squad != null and is_instance_valid(_target_squad):
		if _target_squad.morale_target_penalized():
			return PINNED_TARGET_PENALTY
	if _target_is_moving():
		return MOVING_TARGET_PENALTY
	return 0.0


## Двигается ли отряд-цель (для общего штрафа MOVING_TARGET_PENALTY).
func _target_is_moving() -> bool:
	return _target_squad != null and is_instance_valid(_target_squad) \
		and _target_squad.is_moving()


## Пункт 6 + 1А: пристрелка ЛИЧНАЯ, ПУНКТЫ процента:
## min(завершённых очередей стрелка × ranging_step, ranging_cap).
## Пристрелка — из карточки оружия СТРЕЛКА: у оружия с личным БК своя
## (ranging_step/ranging_cap ЕГО карточки); пустая card → карточка обычного
## оружия отряда (обратная совместимость существующих вызовов).
func _shooter_ranging(index: int, card: Dictionary = {}) -> float:
	if index < 0 or index >= _shooter_bursts.size():
		return 0.0
	var step := _ranging_step()
	var cap := _ranging_cap()
	if not card.is_empty():
		step = maxf(float(card.get("ranging_step", 0.0)), 0.0)
		cap = maxf(float(card.get("ranging_cap", 0.0)), 0.0)
	return minf(float(_shooter_bursts[index]) * step, cap)


## ПРАВИЛО ПОТЕРИ ЦЕЛИ: lost — боец СЕЙЧАС не может стрелять по цели (не видит
## ни одного её живого бойца ИЛИ его цель вне дальности его оружия). Пока lost —
## таймер растёт; цель появилась — обнуляется. Таймер достиг
## _ranging_lost_reset_s — ЛИЧНАЯ пристрелка бойца (пристрелка = число
## завершённых очередей) обнуляется. Правило выключено (≤ 0) — таймер всегда 0.
func _tick_lost_time(index: int, lost: bool, delta: float) -> void:
	if index < 0 or index >= _shooter_lost_time.size():
		return
	if not lost or _ranging_lost_reset_s <= 0.0:
		_shooter_lost_time[index] = 0.0
		return
	_shooter_lost_time[index] += delta
	if _shooter_lost_time[index] >= _ranging_lost_reset_s:
		_shooter_bursts[index] = 0


## Точность стрелка в ПУНКТАХ: base_accuracy карточки ОТРЯДА (fallback 50).
func _shooter_accuracy(squad) -> float:
	return float(squad.squad_def.get("base_accuracy", 50.0))


## Все броски очереди разом (детерминизм: _rng отряда). Размер — очередь ОРУЖИЯ
## СТРЕЛКА: count < 0 → burst_rounds обычного оружия (существующий вызов).
func _roll_burst(squad, chance: float, count: int = -1) -> PackedByteArray:
	var rolls := PackedByteArray()
	var size: int = _burst_rounds() if count < 0 else maxi(count, 0)
	rolls.resize(size)
	var rng: RandomNumberGenerator = squad.rng()
	for index in range(size):
		rolls[index] = 1 if rng.randf() < chance else 0
	return rolls


## Следующий бросок очереди; броски кончились — промах (страховка).
func _round_hits(shooter_index: int) -> bool:
	var rolls: Variant = _shooter_rolls.get(shooter_index)
	if typeof(rolls) != TYPE_PACKED_BYTE_ARRAY:
		return false
	var list: PackedByteArray = rolls
	var cursor := int(_shooter_roll_index[shooter_index])
	if cursor < 0 or cursor >= list.size():
		return false
	_shooter_roll_index[shooter_index] = cursor + 1
	return list[cursor] == 1


# ==========================================================================
# ПУБЛИЧНЫЙ API ОГНЯ (HUD / тест / директор) — отряд отдаёт его обёртками
# ==========================================================================

## Текущий режим огня отряда.
func get_fire_policy() -> FirePolicy.Mode:
	return _fire_policy


## R1: индекс режима в порядке BattleHUD.FIRE_MODES = ["НЕ СТРЕЛЯТЬ",
## "ОТВЕТНЫЙ ОГОНЬ", "ОГОНЬ БЕЗ ПРИКАЗА"] → HOLD/RETURN/FIRE_AT_WILL.
## Enum FirePolicy идёт в другом порядке (FIRE_AT_WILL=0), поэтому перевод явный.
func fire_mode_hud_index() -> int:
	match _fire_policy:
		FirePolicy.Mode.HOLD_FIRE:
			return 0
		FirePolicy.Mode.RETURN_FIRE:
			return 1
		_:
			return 2


## Переключить режим огня отряда. HOLD полностью блокирует стрельбу.
func set_fire_policy(mode: FirePolicy.Mode) -> void:
	if _fire_policy == int(mode):
		return
	_fire_policy = int(mode)


## Отряд получил попадание: режим «ответный огонь» разрешает автоогонь
## (пункт 9); до конца боя флаг больше не сбрасывается.
func note_took_hit() -> void:
	_took_hit = true


## Учесть гибель бойца: счётчик и журнал ролей в порядке ФАКТИЧЕСКОЙ гибели.
func note_death(role: String) -> void:
	_deaths += 1
	_death_log.append(role)


## Роли в порядке ФАКТИЧЕСКОЙ гибели бойцов (для теста/сводки).
func get_death_log() -> Array:
	return _death_log.duplicate()


## Реальный остаток общего пула БК отряда (HUD показывает его).
func get_ammo_pool() -> int:
	return _ammo_pool


# --- ЛИЧНЫЙ БК ОРУЖИЯ: публичный API (HUD / отряд) ---
## Счётчики — на id ОРУЖИЯ, не на бойца: погиб носитель, другой боец подобрал это
## оружие (поле weapon сменилось) — стреляет он, остаток общий.

## Есть ли у оружия личный БК в этом отряде (поле own_ammo его карточки).
func has_own_ammo(id: String) -> bool:
	return _own_ammo.has(id)


## Остаток личного БК оружия; 0 — у оружия личного БК нет.
func get_own_ammo(id: String) -> int:
	return int(_own_ammo.get(id, 0))


## Стартовый максимум личного БК оружия; 0 — у оружия личного БК нет.
func get_own_ammo_max(id: String) -> int:
	return int(_own_ammo_max.get(id, 0))


## id оружия отряда с личным БК (для HUD/отладки).
func own_ammo_weapons() -> Array:
	return _own_ammo.keys()


# --- ГРАНАТОМЁТЫ: публичный API (HUD / отряд / сводка) ---

## Остаток БК ствола с id weapon_id — сумма остатков экземпляров с этим
## _weapon_id (ствол один, сумма — на случай повторов); 0 — ствола нет.
func grenade_ammo_of(weapon_id: String) -> int:
	var total := 0
	for launcher in grenade_launchers:
		if String(launcher._weapon_id) == weapon_id:
			total += launcher.get_ammo()
	return total


## Есть ли у отряда гранатомётный ствол с id weapon_id (AG-71, M200, РПГ-7).
func has_grenade_launcher_id(weapon_id: String) -> bool:
	for launcher in grenade_launchers:
		if String(launcher._weapon_id) == weapon_id:
			return true
	return false


## РПГ-7: выбрать тип ракеты ствола weapon_id (id ракеты из default_loadout).
## false — ствола нет или у него нет такого типа ракеты.
func set_selected_rocket(weapon_id: String, rocket_id: String) -> bool:
	for launcher in grenade_launchers:
		if String(launcher._weapon_id) == weapon_id:
			return launcher.set_selected_rocket(rocket_id)
	return false


## РПГ-7: выбранный тип ракеты ствола weapon_id; "" — авто/ствола нет.
func get_selected_rocket(weapon_id: String) -> String:
	for launcher in grenade_launchers:
		if String(launcher._weapon_id) == weapon_id:
			return launcher.get_selected_rocket()
	return ""


## РПГ-7: записи боезапаса по типам ракет ствола weapon_id для HUD/меню;
## [] — ствола нет или у него нет боезапаса по типам.
func rocket_entries(weapon_id: String) -> Array:
	for launcher in grenade_launchers:
		if String(launcher._weapon_id) == weapon_id:
			return launcher.rocket_entries()
	return []


# --- ПУЛЕМЁТ: публичный API (HUD / контроллер / тест) ---

## Текущий режим пулемёта отряда ("long"/"short"); "" — пулемёта у отряда нет.
func get_mg_fire_mode() -> String:
	return _mg_mode


## Переключить режим пулемёта. false — у отряда нет пулемёта или такого
## режима. Режим применяется на старте СЛЕДУЮЩЕЙ очереди (читается там).
func set_mg_fire_mode(mode: String) -> bool:
	if not has_mg():
		return false
	if _mg_mode_card(mode).is_empty():
		return false
	if _mg_mode == mode:
		return true
	_mg_mode = mode
	return true


## Состояние пулемёта для UI: лента, запас, режим, перезарядка и её прогресс 0..1.
func get_mg_state() -> Dictionary:
	var progress := 0.0
	if _mg_reloading:
		var total := _mg_reload_time()
		if total > 0.0:
			progress = clampf(1.0 - _mg_reload_timer / total, 0.0, 1.0)
		else:
			progress = 1.0
	return {
		"belt": _mg_belt,
		"spare": _mg_spare,
		"mode": _mg_mode,
		"reloading": _mg_reloading,
		"reload_progress": progress,
	}


## ТЕСТ: поставить ленту/запас и снять флаг перезарядки.
func debug_set_mg_belt(belt: int, spare: int) -> void:
	_mg_belt = maxi(belt, 0)
	_mg_spare = maxi(spare, 0)
	_mg_reloading = false
	_mg_reload_timer = 0.0
	_mg_phase = MG_PHASE_PAUSE
	_mg_timer = 0.0
	_mg_rounds_left = 0


## ТЕСТ: размеры ЗАВЕРШЁННЫХ очередей пулемёта (сколько патронов вышло в каждой).
func get_mg_burst_sizes() -> Array:
	var result: Array = []
	for size in _mg_burst_sizes:
		result.append(int(size))
	return result


## ТЕСТ: ПРИСТРЕЛКА носителя пулемёта в пунктах (шаг/кап — из карточки MG):
## min(завершённых очередей носителя × ranging_step, ranging_cap).
func get_mg_ranging() -> float:
	return _mg_ranging()


## Сводка огня — для теста и лога боя. Винтовочные поля (rounds/hits/ammo/
## damage_*) — ТОЛЬКО винтовочные; пулемёт считается в отдельных ключах mg_*.
func get_fire_summary() -> Dictionary:
	# ГРАНАТОМЁТЫ: сумма остатков БК ВСЕХ стволов отряда (0 — стволов нет).
	var grenades := 0
	for launcher in grenade_launchers:
		grenades += launcher.get_ammo()
	return {
		"rounds": _rounds_fired,
		"hits": _hits,
		"ammo": _ammo_pool,
		"deaths": _deaths,
		"damage_dealt": _damage_dealt,
		"damage_applied": _damage_applied,
		"mg_rounds": _mg_rounds,
		"mg_hits": _mg_hits,
		"mg_reloads": _mg_reloads,
		"mg_bursts": _mg_bursts,
		"mg_belt": _mg_belt,
		"mg_spare": _mg_spare,
		"mg_mode": _mg_mode,
		"mg_damage_dealt": _mg_damage_dealt,
		"mg_damage_applied": _mg_damage_applied,
		# ТЕСТ/лог: индекс носителя (-1 — нет) и его пристрелка в пунктах.
		"mg_gunner": _mg_index,
		"mg_ranging": _mg_ranging(),
		# ГРАНАТОМЁТЫ: сумма остатков БК всех стволов отряда (0 — стволов нет).
		"grenades": grenades,
	}


## Время боя отряда, с (для самопроверки тайминга в тесте).
func get_combat_time() -> float:
	return _combat_time


## Момент ПЕРВОГО выстрела отряда, с; -1 — выстрелов не было (тест R1).
func get_first_shot_time() -> float:
	var first := -1.0
	for value in _shooter_first_burst:
		if value < 0.0:
			continue
		if first < 0.0 or value < first:
			first = value
	return first


## Разброс моментов ПЕРВЫХ ОЧЕРЕДЕЙ стрелков отряда, с (max − min).
## 0.0 — стрелков меньше двух (разброса нет по определению). Нужен критерию D:
## против одновременного залпа каждая первая очередь имеет свою задержку.
func get_first_burst_spread() -> float:
	var low := INF
	var high := -INF
	for value in _shooter_first_burst:
		if value < 0.0:
			continue
		low = minf(low, value)
		high = maxf(high, value)
	if low == INF or high == -INF:
		return 0.0
	return high - low


## ТЕСТ: моменты первых очередей каждого стрелка (по индексу бойца), -1 — не стрелял.
func get_first_burst_times() -> Array:
	var result: Array = []
	for value in _shooter_first_burst:
		result.append(float(value))
	return result


# ==========================================================================
# ВЗРЫВ ГРАНАТЫ: отряды поля и осколки (AG-71, часть 3)
# ==========================================================================

## Все отряды поля, по которым бьёт ударная волна: в игре — реестр директора,
## без директора (headless-тест, одиночный отряд) — только свой отряд. Пустой
## список — машина огня ещё не знает своего отряда (setup не проходил).
func all_squads() -> Array:
	if director != null:
		return director.get_squads()
	if _owner_squad != null:
		return [_owner_squad]
	return []


## Отдать осколки на обсчёт полёта и попаданий: их ведёт директор (в игре). Без
## директора осколков нет — визуала и физики мира тоже нет.
func submit_shrapnel(list: Array) -> void:
	if director != null:
		director.add_shrapnel(list)
