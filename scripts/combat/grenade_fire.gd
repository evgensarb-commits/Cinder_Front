class_name GrenadeFire
extends RefCounted
## ЦИКЛ ГРАНАТОМЁТЧИКА — гранатомёт отряда: подствольник AG-71 (type "ugl") и
## РПГ-7 (type "rpg") — один общий механизм.
##
## Механика НЕ создаёт узлов и НЕ зависит от дерева сцены: тик зовёт машина огня
## отряда (InfantryFire.tick_fire) после пулемёта. Числа баланса — ТОЛЬКО в
## data/weapons/*.json (карточка оружия с type "ugl").
##
## Параметр squad — БЕЗ аннотации типа (как у InfantryFire): InfantryFire держит
## GrenadeFire, типизированный параметр замкнул бы разбор классов.
##
## Контракт:
##  1) ВЫБОР ОРУЖИЯ — свой ствол на каждый ЦИКЛ: InfantryFire держит по экземпляру
##     GrenadeFire на каждое ВКЛЮЧЁННОЕ оружие с "type" из WEAPON_TYPES ("ugl"
##     или "rpg"), которое есть в списке "weapons" хоть одного бойца отряда, и
##     передаёт его id в setup (forced_id). Без forced_id — первый подходящий.
##     Нет такого — механики нет.
##  2) НОСИТЕЛЬ — первый ЖИВОЙ ВКЛЮЧЁННЫЙ боец, у которого это оружие в списке
##     "weapons". Ищется каждый тик: погиб носитель — стреляет следующий.
##  3) НАВЕДЕНИЕ — ОДНО на отряд, aim_time карточки (фаза 0). Сброс при смене
##     цели-отряда (включая потерю цели), при пустом БК, отступлении, выключенном
##     оружии и отсутствии носителя.
##  4) ПАУЗА — между выстрелами случайная burst_pause_min..burst_pause_max
##     карточки, бросается ОДИН раз после выстрела (поле _pause), фаза 1.
##     Отсчёт идёт С МОМЕНТА ВЫСТРЕЛА: время полёта в паузу не входит, летящая
##     граната взрывается в _tick_flight независимо от цикла.
##  5) ПРИСТРЕЛКА — ЛИЧНАЯ по ВЫСТРЕЛАМ ИЗ ЭТОГО СТВОЛА: +ranging_step карточки
##     за каждый завершённый выстрел до ranging_cap (при шаге 10 и капе 20 —
##     полная пристрелка за 2 выстрела). Пункты считает get_ranging_points(),
##     их передают в InfantryFire.gunner_hit_chance. Сброс — при смене
##     отряда-цели и после ranging_lost_reset_s (data/combat.json) секунд без
##     возможности стрелять по цели (нет цели/живых, цель дальше range_max, нет
##     носителя). Сброс цикла (reset) пристрелку НЕ трогает.
##  6) ТОЧКА ПОПАДАНИЯ — прицельная точка aim (видимый боец цели, иначе центр):
##     попал — круг hit_spread карточки; промах — всегда вне круга отряда-цели с
##     запасом hit_spread, тем дальше, чем сильнее промах (до miss_spread_max);
##     направление — вбок или за цель. impact.y = 0.
##  7) ВИЗУАЛ — сигнал squad.grenade_thrown (откуда, куда, время полёта, точки
##     траектории); симуляция от визуала не зависит. ВЗРЫВ СЧИТАЕТСЯ ПО ПРИЛЁТУ:
##     выстрел только кладёт гранату в _in_flight, а урон (ударная волна и
##     осколки) наносится в момент прилёта — в _tick_flight по истечении времени
##     полёта.
##  8) БАЛЛИСТИКА — внешняя, с сопротивлением воздуха: сила торможения
##     (rho * Cd * S / 2m) * v^2 против скорости; угол возвышения — НАИМЕНЬШИЙ,
##     при котором боеприпас долетает до точки падения. Не долетает ни один угол —
##     падение на предельной дальности (reached = false). Числа — из карточки
##     оружия с префиксом "grenade_" (гранаты) или "rocket_" (ракеты): velocity,
##     mass_kg, diameter_m, drag_coeff, air_density, gravity. У ракеты есть
##     реактивный двигатель: boost_velocity и boost_distance (разгон на первых
##     boost_distance метрах до boost_velocity, далее только торможение и
##     гравитация).
##  9) БК — одно число own_ammo карточки (AG-71, M200) ИЛИ боезапас по типам
##     default_loadout (id ракеты -> остаток, РПГ-7). Выбранная ракета
##     (_selected_rocket, правый клик в HUD): не пуста — стреляет ТОЛЬКО она,
##     остаток 0 — выстрела нет. Пуста (авто) — стреляет только противопехотная
##     (shrapnel_count > 0) с остатком; её нет — РПГ не стреляет. Числа взрыва —
##     из карточки ракеты (blast_*, shrapnel_*), а не из карточки пусковой трубы.
##
## Raycast не используется: видимость — только GridData (через InfantryFire).

## ТИПЫ ОРУЖИЯ гранатомёта в данных (data/weapons/*.json: "type": "ugl" | "rpg").
const WEAPON_TYPES := ["ugl", "rpg"]

## Фазы цикла: 0 — наведение, 1 — пауза между выстрелами.
const PHASE_AIM := 0
const PHASE_PAUSE := 1

## Точка вылета гранаты над носителем, м (визуальный отсчёт).
const LAUNCH_HEIGHT := 1.2

## Карточка гранатомёта ОТРЯДА (числа — из data/weapons/).
var _card: Dictionary = {}
## Все карточки оружия (id -> карточка), переданные setup: из них берутся
## карточки ракет боезапаса (ракета -> числа взрыва blast_*, shrapnel_*).
var _weapon_cards: Dictionary = {}
## Все карточки оружия (id -> карточка) — ссылка на переданные в setup weapons:
## из неё берутся имена ракет боезапаса для HUD (rocket_entries).
var _weapons: Dictionary = {}
## id СВОЕГО ствола из данных (экземпляр цикла — один ствол); "" — ствола нет.
var _weapon_id: String = ""
## ВЫБРАННАЯ РАКЕТА боезапаса по типам (id ракеты): "" — автовариант (только
## противопехотная с остатком). Задаётся правым кликом по плитке РПГ в HUD.
var _selected_rocket: String = ""
## БК ствола: одно число (own_ammo карточки) ИЛИ поклассный остаток ракет
## (default_loadout карточки: id ракеты -> остаток).
var _ammo: int = 0
## Остатки ракет по типам (id -> число) для оружия с default_loadout;
## пуст — у оружия одиночный счётчик _ammo.
var _loadout: Dictionary = {}
var _ammo_max: int = 0
## Текущая фаза и таймер фазы, с.
var _phase: int = PHASE_AIM
var _timer: float = 0.0
## Длительность ТЕКУЩЕЙ паузы между выстрелами, с: случайная выдержка карточки
## (бросается ОДИН раз после выстрела); отсчёт С МОМЕНТА ВЫСТРЕЛА.
var _pause: float = 0.0
## Текущая цель-отряд (ссылка, не id: два отряда могут иметь один id).
var _target = null
## ЛЕТЯЩИЕ БОЕПРИПАСЫ. Элемент — словарь {"point": Vector3, "time_left": float,
## "card": Dictionary}: точка прилёта, остаток времени полёта, с, и карточка
## боеприпаса (ракета или граната — источник чисел взрыва). Выстрел только
## кладёт сюда боеприпас; взрыв (урон) считает _tick_flight в момент прилёта.
var _in_flight: Array[Dictionary] = []
## ПРИСТРЕЛКА (пункт 5): счётчик выстрелов ствола; растёт в _launch после расхода
## БК. Сброс цикла (reset) его НЕ трогает — это не сброс пристрелки.
var _ranging_bursts: int = 0        # завершённые выстрелы из этого ствола
## ПРАВИЛО ПОТЕРИ ЦЕЛИ: сколько секунд ПОДРЯД ствол не может стрелять по цели
## (нет цели/живых, цель дальше range_max или нет носителя), с.
var _lost_time: float = 0.0         # время «не может стрелять по цели», с
var _lost_target = null             # отряд-цель, на котором копится таймер
## Выдержка ПРАВИЛА ПОТЕРИ ЦЕЛИ, с (data/combat.json: ranging_lost_reset_s).
## ≤ 0 — правило выключено: пристрелка сбрасывается только при смене цели.
var _ranging_lost_reset_s: float = 0.0


# ==========================================================================
# ИНИЦИАЛИЗАЦИЯ (зовёт InfantryFire.setup)
# ==========================================================================

## Найти СВОЙ ствол отряда и поднять его БК. weapons — все карточки
## data/weapons/ (id -> карточка), уже загруженные машиной огня.
## Цикл — ОДИН на ствол: InfantryFire зовёт setup для каждого id отдельно.
## forced_id не пуст — берётся ИМЕННО этот ствол (тип из WEAPON_TYPES, enabled и
## есть в списке "weapons" хоть одного бойца); иначе — первый подходящий по
## порядку weapons (прежний поиск).
func setup(squad, weapons, forced_id: String = ""):
	_target = null
	_phase = PHASE_AIM
	_timer = 0.0
	_pause = 0.0
	_weapon_id = ""
	_selected_rocket = ""
	_card = {}
	_weapon_cards = weapons
	_weapons = weapons
	_ammo = 0
	_loadout.clear()
	_ammo_max = 0
	# ПРИСТРЕЛКА: новый цикл — счётчик выстрелов, таймер потери цели и цель, на
	# которой он копится, с нуля. Выдержка — из общих правил боя (combat.json);
	# ≤ 0 — правило потери цели выключено.
	_ranging_bursts = 0
	_lost_time = 0.0
	_lost_target = null
	_ranging_lost_reset_s = maxf(float(
		DataLoader.load_combat_config().get("ranging_lost_reset_s", 0.0)), 0.0)
	# Новый цикл не наследует гранаты прошлого (иначе взорвались бы не в срок).
	_in_flight.clear()
	var roster: Array[Dictionary] = squad.soldiers_data()
	# id оружия гранатомёта ищется В ДАННЫХ: включённое оружие с типом из
	# WEAPON_TYPES ("ugl" или "rpg"), которое бойцы отряда реально носят (список
	# "weapons" бойца). forced_id задаёт ствол явно (несколько стволов в отряде).
	if not forced_id.is_empty():
		var forced_card: Dictionary = weapons.get(forced_id, {})
		if not forced_card.is_empty() \
				and WEAPON_TYPES.has(String(forced_card.get("type", "")).to_lower()) \
				and bool(forced_card.get("enabled", true)) \
				and _squad_carries(roster, forced_id):
			_weapon_id = forced_id
			_card = forced_card
	else:
		for id in weapons:
			var card: Dictionary = weapons[id]
			if not WEAPON_TYPES.has(String(card.get("type", "")).to_lower()):
				continue
			if not bool(card.get("enabled", true)):
				continue
			if not _squad_carries(roster, String(id)):
				continue
			_weapon_id = String(id)
			_card = card
			break
	if _weapon_id.is_empty():
		return
	# БК: у оружия с default_loadout — остатки ракет по типам, максимум — их
	# сумма; иначе — одно число own_ammo (AG-71, M200), как раньше.
	var loadout_cfg: Variant = _card.get("default_loadout", null)
	if loadout_cfg is Dictionary and not (loadout_cfg as Dictionary).is_empty():
		var loadout: Dictionary = loadout_cfg
		for key in loadout:
			_loadout[String(key)] = maxi(int(loadout[key]), 0)
		_ammo = 0
		_ammo_max = get_ammo()
	else:
		_ammo = maxi(int(_card.get("own_ammo", 0)), 0)
		_ammo_max = _ammo


## Есть ли оружие id в списке "weapons" хоть одного бойца отряда.
func _squad_carries(roster: Array[Dictionary], id: String) -> bool:
	for soldier in roster:
		if _soldier_carries(soldier, id):
			return true
	return false


## Есть ли оружие id в списке "weapons" бойца (поле weapons карточки бойца).
func _soldier_carries(soldier: Dictionary, id: String) -> bool:
	var raw: Variant = soldier.get("weapons", [])
	if typeof(raw) != TYPE_ARRAY:
		return false
	var list: Array = raw
	for entry in list:
		if String(entry) == id:
			return true
	return false


# ==========================================================================
# ПУБЛИЧНЫЙ API
# ==========================================================================

## Остаток БК гранатомёта отряда (HUD/сводка); 0 — гранатомёта нет.
## Оружие с боезапасом по типам (default_loadout) — сумма остатков ракет,
## остальное — счётчик _ammo (own_ammo карточки).
func get_ammo() -> int:
	if _loadout.is_empty():
		return _ammo
	var total := 0
	for id in _loadout:
		total += maxi(int(_loadout[id]), 0)
	return total


## Стартовый максимум БК ствола: у оружия с default_loadout — сумма default_loadout,
## иначе own_ammo карточки (0 — ствола нет).
func get_ammo_max() -> int:
	return _ammo_max


## ПРИСТРЕЛКА ствола в ПУНКТАХ процента: min(завершённых выстрелов этого ствола ×
## ranging_step, ranging_cap) карточки ствола (_card). Личная — по выстрелам ИЗ
## ЭТОГО ствола, от винтовочных очередей бойца не зависит.
func get_ranging_points() -> float:
	var step := maxf(float(_card.get("ranging_step", 0.0)), 0.0)
	var cap := maxf(float(_card.get("ranging_cap", 0.0)), 0.0)
	return minf(float(_ranging_bursts) * step, cap)


## Выбрать тип ракеты боезапаса (id из default_loadout). false — такого ключа в
## боезапасе нет (у ствола без боезапаса по типам — тоже false).
func set_selected_rocket(rocket_id: String) -> bool:
	if not _loadout.has(rocket_id):
		return false
	_selected_rocket = rocket_id
	return true


## Выбранный тип ракеты боезапаса; "" — автовариант.
func get_selected_rocket() -> String:
	return _selected_rocket


## Записи боезапаса по типам ракет для HUD/меню: {"id", "name", "ammo"}. Порядок —
## как в "rockets" карточки (списка нет — порядок боезапаса); name — имя карточки
## ракеты (карточки нет — id). У ствола без боезапаса по типам — [].
func rocket_entries() -> Array:
	if _loadout.is_empty():
		return []
	var rockets: Array = []
	var raw: Variant = _card.get("rockets", [])
	if raw is Array:
		rockets = raw
	if rockets.is_empty():
		rockets = _loadout.keys()
	var entries: Array = []
	for entry in rockets:
		var id := String(entry)
		if not _loadout.has(id):
			continue
		var card: Dictionary = _weapons.get(id, {})
		entries.append({
			"id": id,
			"name": String(card.get("name", id)),
			"ammo": int(_loadout.get(id, 0)),
		})
	return entries


## Есть ли у отряда гранатомёт (иначе этой механики у отряда нет).
func has_grenade_launcher() -> bool:
	return not _weapon_id.is_empty()


## Сброс цикла: наведение заново, цель забыта. БК не трогается.
## Пристрелка (_ranging_bursts) и таймер её потери цели (пункт 5) НЕ сбрасываются:
## сброс цикла — не сброс пристрелки.
func reset() -> void:
	_phase = PHASE_AIM
	_timer = 0.0
	_pause = 0.0
	_target = null


# ==========================================================================
# ЕДИНЫЙ ТИК
# ==========================================================================

## Тик гранатомётчика. fire — InfantryFire отряда (цель, видимость, шанс).
## delta — шаг симуляции, с.
func tick(squad, fire, delta: float) -> void:
	# 0: ПОЛЁТ — ПЕРВЫМ делом: граната в воздухе взрывается даже если оружие
	# выключили, носитель погиб или отряд отступил (взрыв уже случился).
	_tick_flight(squad, fire, delta)
	# 1: гранатомёта в отряде нет — механики нет.
	if _weapon_id.is_empty():
		return
	# 2: БК пуст, отряд отступает или тип оружия выключен игроком — цикл с нуля.
	if get_ammo() <= 0 or squad.is_routed() \
			or squad.is_weapon_enabled(_weapon_id) == false:
		reset()
		return
	# 3: носитель — первый живой включённый боец с этим оружием.
	var gunner: int = _find_gunner(squad)
	var target = fire.get_target_squad()
	# ПРАВИЛО ПОТЕРИ ЦЕЛИ (пункт 5): ствол не может стрелять по цели, если нет
	# носителя, нет цели/живых бойцов или цель дальше range_max карточки. Таймер
	# копится на одном отряде-цели (_lost_target); выдержка — из data/combat.json.
	var lost: bool = gunner < 0 \
		or target == null or not is_instance_valid(target) \
		or not target.has_alive_soldiers() \
		or squad.flat_distance(squad.soldier_position(gunner),
			target.get_center()) > _range_max()
	_tick_lost_target(target, lost, delta)
	if gunner < 0:
		reset()
		return
	# 4: цели нет или в ней нет живых — цикл с нуля.
	if target == null or not is_instance_valid(target) \
			or not target.has_alive_soldiers():
		reset()
		return
	# 5: смена цели-отряда — наведение заново. Старая цель была (не null) —
	# ЛИЧНАЯ пристрелка этого ствола в ноль (пункт 5); потеря и повторное
	# появление цели (старая — null) пристрелку не сбрасывают: её сбрасывает
	# только выдержка потери цели.
	if target != _target:
		if _target != null:
			_ranging_bursts = 0
		_phase = PHASE_AIM
		_timer = 0.0
		_target = target
	var position: Vector3 = squad.soldier_position(gunner)
	# 6: цель дальше range_max карточки — выстрела нет, цикл с нуля.
	if squad.flat_distance(position, target.get_center()) > _range_max():
		reset()
		return
	# 7: в движении оружие с can_fire_on_move = false не стреляет — состояние
	# цикла НЕ меняем (отряд встанет — наведение продолжится).
	if squad.is_moving() and not bool(_card.get("can_fire_on_move", true)):
		return
	# 8: ФАЗА НАВЕДЕНИЯ — aim_time карточки. Затем выстрел и пауза С МОМЕНТА
	# ВЫСТРЕЛА (burst_pause_min..max карточки); летящая граната взрывается в
	# _tick_flight независимо от цикла.
	if _phase == PHASE_AIM:
		_timer += delta
		if _timer >= _aim_time():
			_launch(squad, fire, gunner, position)
			_phase = PHASE_PAUSE
			_timer = 0.0
			_pause = _roll_pause(squad)
		return
	# 9: ФАЗА ПАУЗЫ — выдержка _pause (брошена один раз после выстрела).
	_timer += delta
	if _timer >= _pause:
		_phase = PHASE_AIM
		_timer = 0.0


## ПРАВИЛО ПОТЕРИ ЦЕЛИ (пункт 5): таймер «ствол не может стрелять по цели»
## копится на одном отряде-цели. Отряд-цель сменился (включая потерю и повторное
## появление) — таймер с нуля. lost — ствол СЕЙЧАС не может стрелять по цели (нет
## носителя, нет цели/живых, цель дальше range_max): таймер растёт, иначе — с
## нуля. Таймер достиг ranging_lost_reset_s (data/combat.json) — пристрелка
## ствола в ноль и таймер с нуля; выдержка ≤ 0 — правило выключено.
func _tick_lost_target(target, lost: bool, delta: float) -> void:
	if target != _lost_target:
		_lost_target = target
		_lost_time = 0.0
	if not lost or _ranging_lost_reset_s <= 0.0:
		_lost_time = 0.0
		return
	_lost_time += delta
	if _lost_time >= _ranging_lost_reset_s:
		_ranging_bursts = 0
		_lost_time = 0.0


# ==========================================================================
# ПОЛЁТ И ПРИЛЁТ
# ==========================================================================

## ПОЛЁТ ГРАНАТ: тикает _in_flight и взрывает гранату в точке прилёта, когда
## время полёта истекло. Зовётся ПЕРВОЙ строкой tick: взрыв не зависит от того,
## чем кончился цикл оружия (оружие выключили, носитель погиб, отряд отступил).
func _tick_flight(squad, fire, delta: float) -> void:
	for index in range(_in_flight.size() - 1, -1, -1):
		var grenade: Dictionary = _in_flight[index]
		grenade["time_left"] = float(grenade.get("time_left", 0.0)) - delta
		if float(grenade["time_left"]) > 0.0:
			continue
		var point: Vector3 = grenade.get("point", Vector3.ZERO)
		var ammo_card: Dictionary = grenade.get("card", {})
		_in_flight.remove_at(index)
		# ВЗРЫВ — урон в момент прилёта. Точка не меняется (её же рисует визуал);
		# карточка боеприпаса (граната или ракета) сохранена в элементе полёта.
		explode(squad, fire, point, ammo_card)


# ==========================================================================
# ВЫСТРЕЛ
# ==========================================================================

## Выстрел: прицельная точка, бросок попадания, расход БК и сигнал визуалу.
## Боеприпас: у оружия с default_loadout — выбранная ракета (_selected_rocket),
## а без выбора — автоматически первая противопехотная (shrapnel_count > 0) с
## остатком; противопехотной нет — выстрела нет. Выбранной ракеты нет в
## остатке — выстрела нет. У гранатомёта (own_ammo) боеприпас — его собственная
## карточка _card.
## Траектория — внешняя баллистика с сопротивлением воздуха: угол возвышения —
## наименьший, при котором боеприпас долетает до точки падения (solve_launch);
## время полёта — из интегрирования; точки траектории уходят сигналу. Не долетел
## (reached = false) — точка прилёта и сигнала — конец реальной траектории
## (последняя точка path), а не прицельная точка.
## ВЗРЫВА ЗДЕСЬ НЕТ: боеприпас кладётся в _in_flight (с карточкой боеприпаса) и
## взрывается в _tick_flight по истечении времени полёта (урон — по прилёту).
## Возвращает время полёта, с (0.0 — выстрела не было).
func _launch(squad, fire, gunner: int, position: Vector3) -> float:
	var target = _target
	if target == null or not is_instance_valid(target):
		return 0.0
	# Боеприпас выстрела. Ракета — из "rockets" карточки оружия: выбранная
	# игроком (только она; нет остатка — не стреляем) либо автоматически первая
	# противопехотная с остатком; её нет — не стреляем. ammo_card — источник
	# чисел взрыва (blast_*, shrapnel_*).
	var ammo_card: Dictionary = _card
	var rocket_id := ""
	if not _loadout.is_empty():
		if not _selected_rocket.is_empty():
			if int(_loadout.get(_selected_rocket, 0)) <= 0:
				return 0.0
			rocket_id = _selected_rocket
		else:
			rocket_id = _pick_rocket()
			if rocket_id.is_empty():
				return 0.0
		var rocket_card: Variant = _weapon_cards.get(rocket_id, null)
		if rocket_card is Dictionary and not (rocket_card as Dictionary).is_empty():
			ammo_card = rocket_card
	# Прицельная точка: ближайший ВИДИМЫЙ из позиции носителя живой боец цели по
	# сетке; никого не видно — центр отряда-цели.
	var aim: Vector3 = target.get_center()
	var best_distance := INF
	for index in range(target.get_soldier_count()):
		if not target.soldier_alive(index):
			continue
		if not fire.is_soldier_visible_from(squad, target, index, position):
			continue
		var point: Vector3 = target.soldier_position(index)
		var distance: float = squad.flat_distance(position, point)
		if distance < best_distance:
			best_distance = distance
			aim = point

	# Шанс попадания — ЛИЧНАЯ пристрелка гранатомётчика по ВЫСТРЕЛАМ ИЗ ЭТОГО
	# ствола (GrenadeFire.get_ranging_points), а не по винтовочным очередям
	# бойца; карточка ствола этого экземпляра (_weapon_id) — у каждого ствола своя.
	var chance: float = fire.gunner_hit_chance(squad, gunner, aim, _weapon_id,
		get_ranging_points())
	var roll: float = squad.rng().randf_range(0.0, 100.0)
	# Направление на прицельную точку в плоскости XZ.
	var flat := Vector3(aim.x - position.x, 0.0, aim.z - position.z)
	var direction := flat.normalized() if flat.length_squared() > 0.0 else Vector3.ZERO
	var impact := aim
	var hit_spread := maxf(_num("hit_spread"), 0.0)
	if roll <= chance:
		# Попал: точка в круге hit_spread карточки (равномерно по площади).
		var offset := _circle_point(squad.rng(), hit_spread)
		impact.x += offset.x
		impact.z += offset.y
	else:
		# Промах: точка ВСЕГДА вне круга отряда-цели с запасом hit_spread;
		# дальше — тем сильнее промах (до miss_spread_max). Направление
		# боковое (перпендикуляр к линии «стрелок → цель», сторона по броску)
		# плюс случайный угол ±45° вокруг вертикали: промахи ложатся веером сбоку
		# от линии прицеливания и за целью, а не перед ней.
		var target_radius := maxf(target.get_footprint_radius(), 0.0)
		var miss_spread := maxf(_num("miss_spread_max"), 0.0)
		var t: float = (roll - chance) / maxf(100.0 - chance, 1.0)
		var min_dist := target_radius + hit_spread
		var max_dist := min_dist + miss_spread
		var distance := lerpf(min_dist, max_dist, t)
		# Нулевое направление — стрелок стоит в центре цели: берём мировой +X.
		var side_dir := Vector3.RIGHT
		if direction.length_squared() > 0.0:
			var side := 1.0 if squad.rng().randi_range(0, 1) == 0 else -1.0
			side_dir = Vector3(-direction.z, 0.0, direction.x) * side
		var miss_dir := side_dir.rotated(Vector3.UP,
			deg_to_rad(squad.rng().randf_range(-45.0, 45.0)))
		impact = target.get_center() + miss_dir * distance
	impact.y = 0.0

	# Внешняя баллистика с сопротивлением воздуха: точка вылета — над носителем,
	# угол возвышения и время полёта подбираются по дальности до точки падения.
	# Префикс полей баллистики — по карточке оружия ("rocket_" у РПГ-7, иначе
	# "grenade_"); у ракеты решает реактивный двигатель (boost_* карточки).
	var start := position + Vector3(0.0, LAUNCH_HEIGHT, 0.0)
	var solution := solve_launch(start, impact, _card, _ballistics_prefix())
	# Расход БК: ракета — из поклассного остатка, иначе — одиночный счётчик.
	if rocket_id.is_empty():
		_ammo -= 1
	else:
		_loadout[rocket_id] = maxi(int(_loadout.get(rocket_id, 0)) - 1, 0)
	# ПРИСТРЕЛКА (пункт 5): выстрел из этого ствола завершён — +1 к счётчику.
	_ranging_bursts += 1
	squad.ammo_changed.emit()
	# Полёт: время из баллистического решения; решения нет — прежний расчёт по
	# начальной скорости боеприпаса карточки.
	var velocity: float = maxf(_num("velocity"), 0.001)
	var flight_time: float = squad.flat_distance(position, impact) / velocity
	if not solution.is_empty():
		flight_time = float(solution["time"])
	var path: PackedVector3Array = solution.get("path", PackedVector3Array())
	# Недолёт: граната не долетела (reached = false) — точка прилёта (и сигнала)
	# заменяется последней точкой реальной траектории, до _in_flight.append.
	if not solution.is_empty() and not bool(solution.get("reached", true)) \
			and not path.is_empty():
		impact = path[path.size() - 1]
	squad.grenade_thrown.emit(start, impact, flight_time, path)
	# Урон НЕ сразу: боеприпас летит, взрыв — по прилёту в _tick_flight.
	_in_flight.append({"point": impact, "time_left": flight_time, "card": ammo_card})
	return flight_time


# ==========================================================================
# ВЗРЫВ И ОСКОЛКИ
# ==========================================================================

## ВЗРЫВ СЧИТАЕТСЯ ПО ПРИЛЁТУ: зовётся из _tick_flight, когда истекло время
## полёта (урон — в момент прилёта, а не в момент выстрела).
## УДАРНАЯ ВОЛНА: достаётся ВСЕМ отрядам поля, включая свой (своя граната бьёт
## и своих), укрытия не учитываются. Расстояние — в плоскости XZ от точки
## прилёта до бойца; урон падает ЛИНЕЙНО от центра к краю радиуса, затем гасится
## бронёй отряда (CombatMath.ap_multiplier) и его построением.
## Числа — только из карточки боеприпаса ammo_card (blast_radius / blast_damage /
## blast_ap / blast_morale_damage); пустой ammo_card — из _card (граната —
## собственная карточка оружия). Мораль теряется ОДИН раз на пострадавший отряд.
func explode(squad, fire, point: Vector3, ammo_card: Dictionary = {}) -> void:
	var stats: Dictionary = ammo_card if not ammo_card.is_empty() else _card
	var radius := maxf(float(stats.get("blast_radius", 0.0)), 0.0)
	# Радиуса нет — бьёт только осколками (иначе деление на ноль в спаде урона).
	if radius > 0.0:
		var damage_max := maxf(float(stats.get("blast_damage", 0.0)), 0.0)
		var ap := float(stats.get("blast_ap", 0))
		var morale_damage := maxf(float(stats.get("blast_morale_damage", 0.0)), 0.0)
		var hit: Array = []
		for s in fire.all_squads():
			if s == null or not is_instance_valid(s):
				continue
			for index in range(s.get_soldier_count()):
				if not s.soldier_alive(index):
					continue
				var soldier: Vector3 = s.soldier_position(index)
				var distance := Vector2(soldier.x - point.x, soldier.z - point.z).length()
				if distance > radius:
					continue
				var damage := damage_max * (1.0 - distance / radius)
				damage *= CombatMath.ap_multiplier(ap,
					float(s.squad_def.get("armor", 0.0)))
				damage *= s.formation_incoming_damage_multiplier()
				s.apply_damage_at(index, damage)
				# Мораль — по отряду ОДИН раз, даже если поражено несколько бойцов.
				if not hit.has(s):
					hit.append(s)
		for s in hit:
			if is_instance_valid(s):
				s.note_morale_hit(morale_damage)
	spawn_shrapnel(squad, fire, point, stats)


## Конус разлёта осколков по вертикали, градусы: от настильных (ниже горизонта)
## до навесных. Число СТРУКТУРНОЕ (геометрия веера, не баланс) — как штрафы в
## infantry_fire; урон и количество — в карточке.
const SHRAPNEL_ELEVATION_MIN_DEG := -5.0
const SHRAPNEL_ELEVATION_MAX_DEG := 35.0
## Высота точки рождения веера над землёй, м (геометрия, не баланс).
const SHRAPNEL_ORIGIN_HEIGHT := 0.35

## ОСКОЛКИ: веер обломков из точки взрыва. Здесь только РОЖДЕНИЕ — элементы
## списка (позиция, скорость, время жизни, радиус, урон, AP, мораль); полёт,
## гашение о стены/землю и попадания ведёт CombatDirector._physics_process.
## Числа — только из карточки боеприпаса ammo_card (shrapnel_*); пустой
## ammo_card — из _card (граната — собственная карточка оружия).
func spawn_shrapnel(squad, fire, point: Vector3, ammo_card: Dictionary = {}) -> void:
	var stats: Dictionary = ammo_card if not ammo_card.is_empty() else _card
	var count := maxi(int(stats.get("shrapnel_count", 0)), 0)
	if count <= 0:
		return
	var speed := maxf(float(stats.get("shrapnel_speed", 0.0)), 0.0)
	var lifetime := maxf(float(stats.get("shrapnel_lifetime", 0.0)), 0.0)
	var hit_radius := maxf(float(stats.get("shrapnel_hit_radius", 0.0)), 0.0)
	var damage := maxf(float(stats.get("shrapnel_damage", 0.0)), 0.0)
	var ap := float(stats.get("shrapnel_ap", 0))
	var morale_damage := maxf(float(stats.get("shrapnel_morale_damage", 0.0)), 0.0)
	var origin := point + Vector3(0.0, SHRAPNEL_ORIGIN_HEIGHT, 0.0)
	var list: Array = []
	for index in range(count):
		var azimuth: float = squad.rng().randf_range(0.0, TAU)
		var elevation: float = deg_to_rad(squad.rng().randf_range(
			SHRAPNEL_ELEVATION_MIN_DEG, SHRAPNEL_ELEVATION_MAX_DEG))
		var direction := Vector3(cos(elevation) * cos(azimuth), sin(elevation),
			cos(elevation) * sin(azimuth))
		list.append({
			"pos": origin,
			"vel": direction * speed,
			"life": lifetime,
			"hit_radius": hit_radius,
			"damage": damage,
			"ap": ap,
			"morale_damage": morale_damage,
		})
	fire.submit_shrapnel(list)


## Случайная точка в круге радиуса radius, равномерно по ПЛОЩАДИ:
## угол 0..2π, радиус radius·√randf(). В плоскости XZ (x, z в Vector2).
static func _circle_point(rng: RandomNumberGenerator, radius: float) -> Vector2:
	if radius <= 0.0:
		return Vector2.ZERO
	var angle := rng.randf_range(0.0, TAU)
	var distance := radius * sqrt(rng.randf())
	return Vector2(cos(angle), sin(angle)) * distance


# ==========================================================================
# ВНЕШНЯЯ БАЛЛИСТИКА (расчёт траектории по карточке)
# ==========================================================================

## Шаг интегрирования траектории гранаты, с (фиксированный, const STEP).
const STEP := 0.01
## Предел времени полёта при интегрировании, с: дольше граната не летит.
const MAX_FLIGHT_TIME := 30.0
## Перебор углов возвышения: от −10° до 89° шагом ELEVATION_STEP_DEG — первый угол
## с дальностью >= цели (ранний выход); уточнение между предыдущим (недолёт) и
## найденным углом шагом ELEVATION_FINE_STEP_DEG — первый уточнённый угол с
## дальностью >= цели. Минимум отрицательный: настильная стрельба вниз (РПГ с
## двигателем на 50–300 м), ствол можно опустить ниже горизонта. Градусы.
const ELEVATION_MIN_DEG := -10.0
const ELEVATION_MAX_DEG := 89.0
const ELEVATION_STEP_DEG := 1.0
const ELEVATION_FINE_STEP_DEG := 0.1


## Коэффициент торможения k, 1/м: ускорение торможения = k * v^2, против скорости.
## k = rho * Cd * S / (2m), S = π * (d/2)^2 — площадь сечения. Числа — из карточки
## с префиксом prefix: prefix+air_density (rho), prefix+drag_coeff (Cd),
## prefix+diameter_m (d), prefix+mass_kg (m). Масса или диаметр <= 0 — 0.0.
static func drag_coefficient(card: Dictionary, prefix: String = "grenade_") -> float:
	var mass := float(card.get(prefix + "mass_kg", 0.0))
	var diameter := float(card.get(prefix + "diameter_m", 0.0))
	if mass <= 0.0 or diameter <= 0.0:
		return 0.0
	var density := float(card.get(prefix + "air_density", 0.0))
	var drag := float(card.get(prefix + "drag_coeff", 0.0))
	var radius := diameter * 0.5
	var area := PI * radius * radius
	return density * drag * area / (2.0 * mass)


## Проинтегрировать траекторию боеприпаса от start со скоростью velocity.
## k — коэффициент торможения (drag_coefficient), gravity — м/с², points — сколько
## точек траектории вернуть. Шаг фиксированный STEP: скорость и положение
## обновляются с ускорением g + торможение против скорости. РЕАКТИВНЫЙ ДВИГАТЕЛЬ
## (ракета): пока пройденное от start расстояние меньше boost_distance и скорость
## меньше boost_velocity, вдоль скорости добавляется постоянная тяга
## a_boost = (boost_velocity^2 - v0^2) / (2 * boost_distance), v0 — начальная
## скорость. Нули (по умолчанию) — двигателя нет (граната). Полёт кончается на
## земле (pos.y <= 0, не раньше второго шага) или через MAX_FLIGHT_TIME; точку
## касания земли уточняем линейно между prev_pos и pos: frac = y_prev / (y_prev - y),
## точка = prev_pos + (pos - prev_pos) * frac, y = 0.
## Возврат: {"path": PackedVector3Array из points точек равномерно по времени
## полёта (последняя — точка падения с y = 0), "time": T, "range": горизонтальная
## дальность от start до точки падения, "apex": максимальная высота}.
static func integrate_path(start: Vector3, velocity: Vector3, k: float,
		gravity: float, points: int, boost_velocity: float = 0.0,
		boost_distance: float = 0.0) -> Dictionary:
	var pos := start
	var vel := velocity
	var t := 0.0
	var apex := start.y
	var boost_speed := maxf(boost_velocity, 0.0)
	var boost_len := maxf(boost_distance, 0.0)
	var v0 := vel.length()
	var boost_acc := 0.0
	if boost_speed > v0 and boost_len > 0.0:
		boost_acc = (boost_speed * boost_speed - v0 * v0) / (2.0 * boost_len)
	# Все шаги полёта: позиция после каждого шага STEP (t = (i+1) * STEP).
	var steps: Array[Vector3] = []
	while t < MAX_FLIGHT_TIME:
		var prev_pos := pos
		var speed := vel.length()
		var acc := Vector3(0.0, -gravity, 0.0) - vel.normalized() * (k * speed * speed)
		# Тяга двигателя: вдоль текущей скорости, пока ракета не прошла
		# boost_distance от start и не достигла boost_velocity.
		if boost_acc > 0.0 and speed > 0.0 and speed < boost_speed \
				and (pos - start).length() < boost_len:
			acc += vel.normalized() * boost_acc
		vel += acc * STEP
		pos += vel * STEP
		t += STEP
		if pos.y > apex:
			apex = pos.y
		if pos.y <= 0.0 and t > STEP:
			# Касание земли: точку падения уточняем линейно между предыдущим и
			# текущим шагом (y_prev — высота на предыдущем шаге), y = 0.
			var denom := prev_pos.y - pos.y
			var frac := prev_pos.y / denom if denom > 0.0 else 0.0
			pos = prev_pos.lerp(pos, frac)
			pos.y = 0.0
			steps.append(pos)
			break
		steps.append(pos)
	var flight_time := t
	var end_point: Vector3 = steps[steps.size() - 1] if not steps.is_empty() else start
	var path := PackedVector3Array()
	if points > 0 and not steps.is_empty():
		var last := steps.size() - 1
		# Точки равномерно по ВРЕМЕНИ полёта: t = i * (T / points), i = 1..points;
		# последняя (i = points) — t = T, точка падения.
		for sample in range(1, points + 1):
			var sample_time := flight_time * float(sample) / float(points)
			var index := clampi(roundi(sample_time / STEP), 0, last)
			path.append(steps[index])
		path[path.size() - 1] = end_point
	var flat := Vector2(end_point.x - start.x, end_point.z - start.z)
	return {
		"path": path,
		"time": flight_time,
		"range": flat.length(),
		"apex": apex,
	}


## Скорость вылета под углом возвышения angle_deg к горизонту вдоль dir_h.
static func _launch_velocity(dir_h: Vector3, speed: float, angle_deg: float) -> Vector3:
	var angle := deg_to_rad(angle_deg)
	return (dir_h * cos(angle) + Vector3.UP * sin(angle)) * speed


## Подобрать угол возвышения и траекторию боеприпаса от start до target по карточке.
## prefix — префикс полей баллистики: "grenade_" (граната) или "rocket_" (ракета).
## speed — prefix+velocity, gravity — prefix+gravity (по умолчанию 9.81), k — из
## drag_coefficient(card, prefix). Реактивный двигатель — prefix+boost_velocity и
## prefix+boost_distance (нет полей — двигателя нет). goal — горизонтальная
## дальность от start до target.
## Правило — НАИМЕНЬШИЙ угол, при котором боеприпас ДОЛЕТАЕТ (range >= goal):
## перебор ELEVATION_MIN_DEG..ELEVATION_MAX_DEG шагом ELEVATION_STEP_DEG до первого
## такого угла (ранний выход, остальные углы не считаются); запоминается и
## предыдущий (недолёт) угол. Уточнение между ними шагом ELEVATION_FINE_STEP_DEG:
## итог — первый уточнённый угол с range >= goal. Не долетает ни один угол (даже
## 89°) — берётся угол наибольшей дальности (навесной максимум), reached = false.
## Возврат: {"path", "time", "apex", "angle", "reached"} (angle — градусы; reached —
## долетел ли боеприпас до цели); скорость или дальность <= 0 — {}.
static func solve_launch(start: Vector3, target: Vector3, card: Dictionary,
		prefix: String = "grenade_") -> Dictionary:
	var speed := float(card.get(prefix + "velocity", 0.0))
	var flat := Vector3(target.x - start.x, 0.0, target.z - start.z)
	var goal := flat.length()
	if speed <= 0.0 or goal <= 0.0:
		return {}
	var dir_h := flat / goal
	var k := drag_coefficient(card, prefix)
	var gravity := float(card.get(prefix + "gravity", 9.81))
	var boost_velocity := maxf(float(card.get(prefix + "boost_velocity", 0.0)), 0.0)
	var boost_distance := maxf(float(card.get(prefix + "boost_distance", 0.0)), 0.0)
	# Грубый перебор: от ELEVATION_MIN_DEG до ELEVATION_MAX_DEG шагом
	# ELEVATION_STEP_DEG. Цель — ПЕРВЫЙ угол с range >= goal (граната долетает);
	# на нём перебор прекращается. Запоминаем предыдущий (недолёт) угол и угол
	# наибольшей дальности — если не долетает ни один.
	var found := false
	var angle := ELEVATION_MIN_DEG
	var prev_angle := ELEVATION_MIN_DEG
	var best_angle := ELEVATION_MIN_DEG
	var best_range := -INF
	var coarse_steps := int(round((ELEVATION_MAX_DEG - ELEVATION_MIN_DEG) / ELEVATION_STEP_DEG))
	for index in range(coarse_steps + 1):
		var candidate := minf(ELEVATION_MIN_DEG + float(index) * ELEVATION_STEP_DEG,
			ELEVATION_MAX_DEG)
		var run := integrate_path(start,
			_launch_velocity(dir_h, speed, candidate), k, gravity, 2,
			boost_velocity, boost_distance)
		var dist := float(run["range"])
		if dist > best_range:
			best_range = dist
			best_angle = candidate
		if dist >= goal:
			angle = candidate
			found = true
			break
		prev_angle = candidate
	if found:
		# Уточнение между недолётом (prev_angle) и первым долетающим углом:
		# увеличиваем угол шагом ELEVATION_FINE_STEP_DEG, пока range < goal;
		# итог — первый уточнённый угол с range >= goal.
		var fine_steps := int(round((angle - prev_angle) / ELEVATION_FINE_STEP_DEG))
		var refined := angle
		for index in range(1, fine_steps + 1):
			var candidate := minf(prev_angle + float(index) * ELEVATION_FINE_STEP_DEG, angle)
			var run := integrate_path(start,
				_launch_velocity(dir_h, speed, candidate), k, gravity, 2,
				boost_velocity, boost_distance)
			if float(run["range"]) >= goal:
				refined = candidate
				break
		angle = refined
	else:
		# Не долетает ни один угол — падение на предельной дальности.
		angle = best_angle
	# Итоговая траектория выбранного угла — 48 точек для визуала.
	var final_run := integrate_path(start,
		_launch_velocity(dir_h, speed, angle), k, gravity, 48,
		boost_velocity, boost_distance)
	return {
		"path": final_run["path"],
		"time": final_run["time"],
		"apex": final_run["apex"],
		"angle": angle,
		"reached": found,
	}


# ==========================================================================
# НОСИТЕЛЬ И ЧИСЛА КАРТОЧКИ
# ==========================================================================

## Индекс ПЕРВОГО живого включённого бойца с гранатомётом в списке "weapons";
## -1 — носителя нет.
func _find_gunner(squad) -> int:
	var roster: Array[Dictionary] = squad.soldiers_data()
	for index in range(roster.size()):
		if not squad.soldier_alive(index):
			continue
		if not bool(roster[index].get("enabled", true)):
			continue
		if _soldier_carries(roster[index], _weapon_id):
			return index
	return -1


## Число из карточки оружия с заменой префикса: поле "grenade_"+name (гранаты
## AG-71/M200), иначе "rocket_"+name (РПГ-7); нет обоих — default.
func _num(name: String, default: float = 0.0) -> float:
	if _card.has("grenade_" + name):
		return float(_card.get("grenade_" + name, default))
	if _card.has("rocket_" + name):
		return float(_card.get("rocket_" + name, default))
	return default


## Префикс полей баллистики карточки: "rocket_" у РПГ-7 (есть rocket_velocity),
## иначе "grenade_" (AG-71, M200).
func _ballistics_prefix() -> String:
	return "rocket_" if _card.has("rocket_velocity") else "grenade_"


## Первая ракета из "rockets" карточки с остатком > 0 и shrapnel_count > 0
## (противопехотная); нет такой — "" (противотанковая по пехоте автоматически
## не расходуется). Список ракет не задан — порядок берётся из боезапаса.
func _pick_rocket() -> String:
	var rockets: Array = []
	var raw: Variant = _card.get("rockets", [])
	if raw is Array:
		rockets = raw
	if rockets.is_empty():
		rockets = _loadout.keys()
	for entry in rockets:
		var id := String(entry)
		if int(_loadout.get(id, 0)) <= 0:
			continue
		var card: Dictionary = _weapon_cards.get(id, {})
		if int(card.get("shrapnel_count", 0)) > 0:
			return id
	return ""


## Пауза между выстрелами — из карточки (burst_pause_min..burst_pause_max),
## бросается ОДИН раз после выстрела и живёт в _pause.
func _roll_pause(squad) -> float:
	var low := maxf(float(_card.get("burst_pause_min", 0.0)), 0.0)
	var high := maxf(float(_card.get("burst_pause_max", low)), low)
	return squad.rng().randf_range(low, high)


func _aim_time() -> float:
	return maxf(float(_card.get("aim_time", 0.0)), 0.0)


func _range_max() -> float:
	return maxf(float(_card.get("range_max", 0.0)), 0.0)
