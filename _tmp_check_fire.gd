extends SceneTree
## R1 — headless-самопроверка модели огня ПЕР-ВЫСТРЕЛ и приказа атаки
## (InfantrySquad + механики InfantryFire/InfantryPickup/InfantryFormation).
##
## Тест НЕ строит дерево сцены и НЕ зовёт CombatDirector: машина огня живёт в
## InfantryFire и вызывается напрямую через InfantrySquad.tick_fire(delta, [враг]) —
## ровно так, как её зовёт директор в игре.
##
## Критерии приёмки:
##   A. Базовый прогон 60 c: rounds > 500 у каждого отряда; ammo == пул − rounds
##      (точно, пул — sg71_ammo_pool из КАРТОЧКИ ОТРЯДА); убыль HP == попадания ×
##      урон ИЗ ДАННЫХ (damage_per_round × CombatMath.ap_multiplier(ap, armor));
##      двойной прогон — идентичные сводки.
##   C. Стена между отрядами (blockSight) → 0 выстрелов, ammo не изменился.
##   D. Тайминг: первый выстрел не раньше aim_time из данных; первые очереди
##      стрелков одного отряда разбросаны не меньше чем на 0.3 c.
##   T1. Приказ атаки при ЗАКРЫТОЙ линии (стена): 0 выстрелов, пул цел,
##       отряд не двигался (центр не изменился).
##   T2. Приказ атаки при ОТКРЫТОЙ линии: попадания только в НАЗНАЧЕННУЮ (дальнюю)
##       цель; HP ближнего врага не изменился.
##   T3. Attack-move при закрытой линии: отряд приходит в точку, откуда цель
##       видна, и открывает огонь (rounds > 0); отряд не стоит в blockMove.
##   T4. СТОП снимает приказ атаки; после уничтожения назначенной цели отряд
##       возвращается к самостоятельному выбору (стреляет по оставшемуся врагу).
##   T5. Цель с нулём живых считается потерянной: выстрелов по ней нет, rounds не
##       растёт, цель у стрелка сбрасывается.
##   M1..M5. Пулемёт MG-71 пер-выстрел (лента, режимы, пристрелка, перезарядка).
##   W1..W6. Отключение/включение ТИПА ОРУЖИЯ отряда (клик по плитке HUD):
##       выключенный тип не тратит ни одного патрона и не делает выстрелов;
##       выключение в середине очереди очередь НЕ догорает; пристрелка цела.
##
## Прогон B (soldier_hp=8 и передача спецоружия) УБРАН по требованию автора:
## по действующим правилам боец, подобравший спецоружие (mg71/rpg_placeholder),
## перестаёт быть стрелком, поэтому проверке передачи оружия не место в тесте
## огня.
##
## ВАЖНО про урон: в прогоне A урон за попадание (10) сопоставим с HP бойца
## (100), поэтому бойцы гибнут и «избыток» урона последнего патрона по бойцу
## НЕ снимает HP (см. InfantryFire._damage_applied). Проверка точная:
##   убыль HP == damage_applied (фактически снятый HP) == hits × урон − избыток.

const NSR_SQUAD := "res://data/nsr/infantry/rifle_squad/squad_nsr_rifle.json"
const TEST_SQUAD := "res://data/test/infantry/rifle_squad/test_dummy.json"
const NSR_WEAPONS := "res://data/nsr/infantry/rifle_squad/weapons.json"
const TEST_WEAPONS := "res://data/test/infantry/rifle_squad/weapons.json"

## Шаг симуляции и её длительность, с.
const STEP := 0.1
const DURATION := 60.0
## Дистанция центров отрядов, м (внутри полосы 350 м — бонус +10 пунктов).
const DISTANCE := 150.0
## Центр первого отряда, м. ОБЯЗАТЕЛЬНО внутри карты: GridData считает клетки
## вне сетки блокирующими обзор (край карты — граница видимости), поэтому строй
## у нуля частично оказывался «за краем» и стрелки не видели цели.
const CENTER_A := Vector3(700.0, 0.0, 700.0)
## Шаг строя бойцов поперёк оси X, м. Подобран так, чтобы все 10 бойцов
## помещались в круг отделения (радиус ~3.65 м) без обрезки по границе.
const LINE_STEP := 0.7
## Точка за стеной (для T3): по другую сторону от стены, в 100 м от центра A.
const T3_CENTER_A := Vector3(600.0, 0.0, 900.0)
const T3_DISTANCE := 100.0

## Секция M (пулемёт): длительность прогонов, с.
const MG_RUN_SECONDS := 30.0
## M2: предел прогона до опустошения полной ленты (250 патронов при 800 в/мин
## с паузами между очередями).
const MG_BELT_MAX_STEPS := 30000
## M3: прогон с перезарядкой (очередь 30 + перезарядка + дострел ленты 250).
const MG_RELOAD_RUN_SECONDS := 120.0
## M5: дистанция приказа движения (в стороне от цели), м.
const MG_MOVE_DISTANCE := 300.0

## Секция W (отключение типа оружия): длительность каждого прогона, с.
const W_RUN_SECONDS := 10.0
## W4: предел поиска момента «пулемёт в середине очереди» (тиков по 0.1 c).
const W4_MAX_STEPS := 600
## W4: сколько тиков (0.3 c) следим, что после выключения очередь НЕ догорает.
const W4_WATCH_TICKS := 3

var _fails: Array = []
var _notes: Array = []
## ТЕСТ: моменты уничтожения отрядов A/B в последнем прогоне (для отчёта).
var _wipe_a := -1.0
var _wipe_b := -1.0


func _initialize() -> void:
	var nsr_def: Dictionary = DataLoader.load_json(NSR_SQUAD)
	var test_def: Dictionary = DataLoader.load_json(TEST_SQUAD)
	if nsr_def.is_empty() or test_def.is_empty():
		_fail("данные отрядов не загружены (nsr=%s test=%s)" % [
			nsr_def.is_empty(), test_def.is_empty()])
		_finish()
		return
	if String(test_def.get("team", "")) != "enemy":
		_fail("test_dummy: team=%s, ожидался enemy" % test_def.get("team", "<нет>"))

	_check_a(nsr_def, test_def)
	_check_c(nsr_def, test_def)
	_check_d(nsr_def, test_def)
	_check_t1(nsr_def, test_def)
	_check_t2(nsr_def, test_def)
	_check_t3(nsr_def, test_def)
	_check_t4(nsr_def, test_def)
	_check_t5(nsr_def, test_def)
	_check_t6(nsr_def, test_def)
	_check_m1(nsr_def, test_def)
	_check_m2(nsr_def, test_def)
	_check_m3(nsr_def, test_def)
	_check_m4(nsr_def, test_def)
	_check_m5(nsr_def, test_def)
	_check_w(nsr_def, test_def)
	_finish()


# ==========================================================================
# ЧИСЛА ИЗ ДАННЫХ (никаких вписанных чисел урона/точности/пула)
# ==========================================================================

## Полный пул БК винтовок — ИЗ КАРТОЧКИ ОТРЯДА (sg71_ammo_pool), не константа.
func _ammo_pool_of(definition: Dictionary) -> int:
	return int(definition.get(InfantrySquad.ORDINARY_WEAPON + "_ammo_pool", 0))


## Карточка оружия обычной винтовки отряда (sg71) — из weapons.json фракции.
func _rifle_of(definition: Dictionary, path: String) -> Dictionary:
	var weapons := DataLoader.load_weapons(path)
	return weapons.get(InfantrySquad.ORDINARY_WEAPON, {})


## Урон ОДНОГО попадания ИЗ ДАННЫХ: damage_per_round × множитель AP/броня
## (armor — из карточки цели-отряда).
func _damage_per_hit(rifle: Dictionary, target_def: Dictionary) -> float:
	var ap := float(rifle.get("ap", 0.0))
	var armor := float(target_def.get("armor", 0.0))
	return float(rifle.get("damage_per_round", 0.0)) * CombatMath.ap_multiplier(ap, armor)


## aim_time обычной винтовки из данных, с (нижняя граница тайминга).
func _aim_time_of(rifle: Dictionary) -> float:
	return maxf(float(rifle.get("aim_time", 0.0)), 0.0)


## Карточка пулемёта mg71 отряда (числа — только из weapons.json).
func _mg_of(definition: Dictionary, path: String) -> Dictionary:
	var weapons := DataLoader.load_weapons(path)
	return weapons.get("mg71", {})


## Урон одного попадания пулемёта ИЗ ДАННЫХ: damage_per_round × ap_multiplier.
func _mg_damage_per_hit(mg: Dictionary, target_def: Dictionary) -> float:
	var ap := float(mg.get("ap", 0.0))
	var armor := float(target_def.get("armor", 0.0))
	return float(mg.get("damage_per_round", 0.0)) * CombatMath.ap_multiplier(ap, armor)


## Полный БК пулемёта отряда из карточки: лента + запасные ленты.
func _mg_capacity(definition: Dictionary, path: String) -> int:
	var mg := _mg_of(definition, path)
	return int(mg.get("belt_capacity", 0)) * (1 + int(mg.get("spare_belts", 0)))


## Ожидаемые размеры очередей полной ленты ИЗ КАРТОЧКИ РЕЖИМА (без чисел в коде):
## rounds_per_packet, пока лента не кончится; последняя очередь — остаток.
func _expected_burst_sizes(mg: Dictionary, mode: String) -> Array:
	var modes: Variant = mg.get("fire_modes", {})
	var card: Dictionary = {}
	if typeof(modes) == TYPE_DICTIONARY and (modes as Dictionary).get(mode) is Dictionary:
		card = (modes as Dictionary)[mode]
	var packet := int(card.get("rounds_per_packet", 0))
	var belt := int(mg.get("belt_capacity", 0))
	var sizes: Array = []
	while belt > 0 and packet > 0:
		var size := mini(packet, belt)
		sizes.append(size)
		belt -= size
	return sizes


# ==========================================================================
# A. БАЗОВЫЙ ПРОГОН И ДЕТЕРМИНИЗМ
# ==========================================================================

func _check_a(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var rifle_a := _rifle_of(nsr_def, NSR_WEAPONS)
	var rifle_b := _rifle_of(test_def, TEST_WEAPONS)
	var pair := _run_battle(nsr_def, test_def, GridData.new())
	var a: InfantrySquad = pair[0]
	var b: InfantrySquad = pair[1]
	if a == null or b == null:
		_fail("A: отряды не созданы")
		return

	# (1) rounds > 0 у каждого; ammo == пул(карточка отряда) − rounds ТОЧНО.
	# ОТКЛОНЕНИЕ ОТ БУКВЫ ТЗ: порог rounds > 500 был верен при damage_per_round
	# 1.0 (бойцы не гибли за 60 c). Стадия 3 подняла урон до 10 — один отряд
	# уничтожает другой за ~20 c, после чего стрельба прекращается (в отряде не
	# остаётся живых стрелков). Проверяем «огонь был» и ТОЧНЫЙ баланс БК.
	for squad in [a, b]:
		var summary: Dictionary = squad.get_fire_summary()
		var rounds := int(summary["rounds"])
		var ammo := int(summary["ammo"])
		var pool := _ammo_pool_of(squad.squad_def)
		var expected := pool - rounds
		if rounds <= 0:
			_fail("A1: '%s' не сделал ни одного выстрела за 60 c" % squad.name)
		if ammo != expected:
			_fail("A1: '%s' ammo=%d != %d-%d=%d" % [squad.name, ammo, pool, rounds, expected])
		if int(summary["hits"]) > rounds:
			_fail("A1: '%s' hits=%d > rounds=%d" % [
				squad.name, int(summary["hits"]), rounds])

	# (2) убыль HP == ФАКТИЧЕСКИ снятый HP == hits × урон − «избыток» последнего
	# патрона. Урон — ИЗ ДАННЫХ (damage_per_round × ap_multiplier(ap, armor)).
	# ВИНТОВОЧНЫЕ поля сводки остаются только винтовочными, поэтому полный урон
	# отряда = винтовочный + пулемётный (mg_damage_*); проверка идёт по сумме.
	var dealt_a := _total_dealt(a)
	var dealt_b := _total_dealt(b)
	var applied_a := _total_applied(a)
	var applied_b := _total_applied(b)
	var hit_damage_a := _damage_per_hit(rifle_a, test_def)
	var hit_damage_b := _damage_per_hit(rifle_b, nsr_def)
	var lost_a := _hp_lost(a, nsr_def)
	var lost_b := _hp_lost(b, test_def)
	_approx(applied_a, lost_b, "A2: '%s' фактически снятый HP %f != убыль HP врага %f" % [
		a.name, applied_a, lost_b])
	_approx(applied_b, lost_a, "A2: '%s' фактически снятый HP %f != убыль HP врага %f" % [
		b.name, applied_b, lost_a])
	_approx(lost_a, dealt_b - _overkill(b),
		"A2: '%s' убыль HP %f != урон врага %f − избыток" % [a.name, lost_a, dealt_b])
	_approx(lost_b, dealt_a - _overkill(a),
		"A2: '%s' убыль HP %f != урон врага %f − избыток" % [b.name, lost_b, dealt_a])
	# Номинальный ВИНТОВОЧНЫЙ урон кратен попаданиям × урон за патрон (формула ИЗ ДАННЫХ).
	_approx(float(a.get_fire_summary()["damage_dealt"]),
		float(a.get_fire_summary()["hits"]) * hit_damage_a,
		"A2: '%s' damage_dealt=%f != hits=%d × %f" % [
			a.name, float(a.get_fire_summary()["damage_dealt"]),
			int(a.get_fire_summary()["hits"]), hit_damage_a])
	_approx(float(b.get_fire_summary()["damage_dealt"]),
		float(b.get_fire_summary()["hits"]) * hit_damage_b,
		"A2: '%s' damage_dealt=%f != hits=%d × %f" % [
			b.name, float(b.get_fire_summary()["damage_dealt"]),
			int(b.get_fire_summary()["hits"]), hit_damage_b])
	# ПУЛЕМЁТ: номинальный mg-урон кратен mg-попаданиям × урон за патрон MG.
	_approx(float(a.get_fire_summary()["mg_damage_dealt"]),
		float(a.get_fire_summary()["mg_hits"]) * _mg_damage_per_hit(
			_mg_of(nsr_def, NSR_WEAPONS), test_def),
		"A2: '%s' mg_damage_dealt=%f != mg_hits=%d × урон MG" % [
			a.name, float(a.get_fire_summary()["mg_damage_dealt"]),
			int(a.get_fire_summary()["mg_hits"])])
	_approx(float(b.get_fire_summary()["mg_damage_dealt"]),
		float(b.get_fire_summary()["mg_hits"]) * _mg_damage_per_hit(
			_mg_of(test_def, TEST_WEAPONS), nsr_def),
		"A2: '%s' mg_damage_dealt=%f != mg_hits=%d × урон MG" % [
			b.name, float(b.get_fire_summary()["mg_damage_dealt"]),
			int(b.get_fire_summary()["mg_hits"])])
	# Лента/запас MG: расход ленты == mg_rounds (лента восполняется перезарядкой).
	var mg_a: Dictionary = a.get_fire_summary()
	var mg_b: Dictionary = b.get_fire_summary()
	var mg_total_a := int(mg_a["mg_rounds"])
	var mg_total_b := int(mg_b["mg_rounds"])
	var belt_a := _mg_capacity(nsr_def, NSR_WEAPONS)
	var belt_b := _mg_capacity(test_def, TEST_WEAPONS)
	for entry in [[a, mg_total_a, belt_a], [b, mg_total_b, belt_b]]:
		var squad: InfantrySquad = entry[0]
		var fired: int = entry[1]
		var capacity: int = entry[2]
		if fired > capacity:
			_fail("A2: '%s' патронов MG=%d больше всего БК пулемёта=%d" % [
				squad.name, fired, capacity])
	_notes.append("A: A rounds=%d/%d hits=%d/%d ammo=%d/%d dealt=%.1f/%.1f applied=%.1f/%.1f lost=%.1f/%.1f" % [
		int(a.get_fire_summary()["rounds"]), int(b.get_fire_summary()["rounds"]),
		int(a.get_fire_summary()["hits"]), int(b.get_fire_summary()["hits"]),
		int(a.get_fire_summary()["ammo"]), int(b.get_fire_summary()["ammo"]),
		dealt_a, dealt_b, applied_a, applied_b, lost_a, lost_b])
	_notes.append("A(MG): A rounds=%d hits=%d bursts=%d reloads=%d belt=%d/%d | B rounds=%d hits=%d bursts=%d reloads=%d belt=%d/%d" % [
		int(mg_a["mg_rounds"]), int(mg_a["mg_hits"]), int(mg_a["mg_bursts"]),
		int(mg_a["mg_reloads"]), int(mg_a["mg_belt"]), int(mg_a["mg_spare"]),
		int(mg_b["mg_rounds"]), int(mg_b["mg_hits"]), int(mg_b["mg_bursts"]),
		int(mg_b["mg_reloads"]), int(mg_b["mg_belt"]), int(mg_b["mg_spare"])])
	_notes.append("A(время): отряд A уничтожен в t=%s c, отряд B — в t=%s c (окно %.0f c)" % [
		("%.1f" % _wipe_a) if _wipe_a >= 0.0 else "не уничтожен",
		("%.1f" % _wipe_b) if _wipe_b >= 0.0 else "не уничтожен", DURATION])
	# (3) ДВОЙНОЙ ПРОГОН → полностью идентичные сводки (детерминизм).
	var pair2 := _run_battle(nsr_def, test_def, GridData.new())
	var a2: InfantrySquad = pair2[0]
	var b2: InfantrySquad = pair2[1]
	if a2 == null or b2 == null:
		_fail("A3: повторный прогон не создал отряды")
		return
	_same_summary("A3: A", a.get_fire_summary(), a2.get_fire_summary())
	_same_summary("A3: B", b.get_fire_summary(), b2.get_fire_summary())
	if str(a.get_death_log()) != str(a2.get_death_log()):
		_fail("A3: A журнал гибели отличается: %s vs %s" % [
			str(a.get_death_log()), str(a2.get_death_log())])
	if str(b.get_death_log()) != str(b2.get_death_log()):
		_fail("A3: B журнал гибели отличается: %s vs %s" % [
			str(b.get_death_log()), str(b2.get_death_log())])


## «Избыток» урона: сколько НОМИНАЛЬНОГО урона ушло «в ноль» — последний патрон
## по бойцу снимает только остаток его HP. Считается из сводки по СУММЕ
## (винтовка + пулемёт): избыток = номинальный урон − фактически снятый HP.
func _overkill(squad: InfantrySquad) -> float:
	return _total_dealt(squad) - _total_applied(squad)


## Номинальный урон отряда целиком: винтовочный + пулемётный (счётчики разные).
func _total_dealt(squad: InfantrySquad) -> float:
	var summary: Dictionary = squad.get_fire_summary()
	return float(summary["damage_dealt"]) + float(summary["mg_damage_dealt"])


## Фактически снятый HP отряда целиком: винтовочный + пулемётный.
func _total_applied(squad: InfantrySquad) -> float:
	var summary: Dictionary = squad.get_fire_summary()
	return float(summary["damage_applied"]) + float(summary["mg_damage_applied"])


# ==========================================================================
# C. СТЕНА (blockSight) → НИ ОДНОГО ВЫСТРЕЛА
# ==========================================================================

func _check_c(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	_wall_between(grid, int(CENTER_A.x + DISTANCE * 0.5))
	var pair := _run_battle(nsr_def, test_def, grid)
	var a: InfantrySquad = pair[0]
	var b: InfantrySquad = pair[1]
	if a == null or b == null:
		_fail("C: отряды не созданы")
		return
	for squad in [a, b]:
		var summary: Dictionary = squad.get_fire_summary()
		if int(summary["rounds"]) != 0:
			_fail("C: '%s' выстрелов=%d при стене (ожидалось 0)" % [
				squad.name, int(summary["rounds"])])
		var pool := _ammo_pool_of(squad.squad_def)
		if int(summary["ammo"]) != pool:
			_fail("C: '%s' ammo=%d != %d при стене" % [
				squad.name, int(summary["ammo"]), pool])
	_notes.append("C: при стене rounds=%d/%d ammo=%d/%d" % [
		int(a.get_fire_summary()["rounds"]), int(b.get_fire_summary()["rounds"]),
		int(a.get_fire_summary()["ammo"]), int(b.get_fire_summary()["ammo"])])


# ==========================================================================
# D. ТАЙМИНГ (aim_time и разброс первых очередей)
# ==========================================================================

func _check_d(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var aim_time := _aim_time_of(_rifle_of(nsr_def, NSR_WEAPONS))
	var pair := _run_battle(nsr_def, test_def, GridData.new())
	var a: InfantrySquad = pair[0]
	var b: InfantrySquad = pair[1]
	if a == null or b == null:
		_fail("D: отряды не созданы")
		return
	for squad in [a, b]:
		var first: float = squad.get_first_shot_time()
		if first < 0.0:
			_fail("D: '%s' не сделал ни одного выстрела" % squad.name)
			continue
		if first < aim_time - 0.001:
			_fail("D: '%s' первый выстрел в t=%.2f < aim_time=%.2f" % [
				squad.name, first, aim_time])
		# Моменты первых очередей стрелков одного отряда: разброс не меньше 0.3 c.
		var spread: float = squad.get_first_burst_spread()
		if spread < 0.3:
			_fail("D: '%s' разброс первых очередей %.3f c < 0.3" % [squad.name, spread])
		_notes.append("D: '%s' first_shot=%.2f spread=%.3f aim_time=%.2f" % [
			squad.name, first, spread, aim_time])


# ==========================================================================
# T1. ПРИКАЗ АТАКИ ПРИ ЗАКРЫТОЙ ЛИНИИ (стена) — СТОИТ, НЕ СТРЕЛЯЕТ
# ==========================================================================

func _check_t1(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	_wall_between(grid, int(CENTER_A.x + DISTANCE * 0.5))
	var pair := _run_battle(nsr_def, test_def, grid, true)
	var a: InfantrySquad = pair[0]
	var b: InfantrySquad = pair[1]
	if a == null or b == null:
		_fail("T1: отряды не созданы")
		return
	var center_before := a.get_center()
	var pool := _ammo_pool_of(nsr_def)
	# Отряду A назначена цель B, но линия закрыта стеной.
	a.order_attack(b, false)
	for _step in range(200):
		a.tick_fire(STEP, [b])
	var center_after := a.get_center()
	var summary: Dictionary = a.get_fire_summary()
	if int(summary["rounds"]) != 0:
		_fail("T1: '%s' выстрелов=%d при закрытой линии (ожидалось 0)" % [
			a.name, int(summary["rounds"])])
	if int(summary["ammo"]) != pool:
		_fail("T1: '%s' ammo=%d != %d (пул не должен меняться)" % [
			a.name, int(summary["ammo"]), pool])
	if center_before.distance_to(center_after) > 0.001:
		_fail("T1: '%s' сдвинулся на %.3f м при приказе атаки (должен стоять)" % [
			a.name, center_before.distance_to(center_after)])
	if a.is_moving():
		_fail("T1: '%s' в движении после приказа атаки" % a.name)
	_notes.append("T1: rounds=%d ammo=%d/%d shift=%.3f" % [
		int(summary["rounds"]), int(summary["ammo"]), pool,
		center_before.distance_to(center_after)])


# ==========================================================================
# T2. ПРИКАЗ АТАКИ ПРИ ОТКРЫТОЙ ЛИНИИ — ТОЛЬКО НАЗНАЧЕННАЯ ЦЕЛЬ
# ==========================================================================

func _check_t2(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	# Три отряда: A (стрелок) и две цели на РАЗНОЙ дистанции от него.
	var a := _make_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var far := _make_squad("EnemyFar", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	var near := _make_squad("EnemyNear", test_def,
		CENTER_A + Vector3(60.0, 0.0, 0.0), grid)
	if a == null or far == null or near == null:
		_fail("T2: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(far, LINE_STEP)
	_line_up(near, LINE_STEP)

	var near_hp_before := near.get_total_hp()
	var far_def := test_def
	var rifle := _rifle_of(nsr_def, NSR_WEAPONS)
	var hit_damage := _damage_per_hit(rifle, far_def)
	# Назначена ДАЛЬНЯЯ цель: пока она ЖИВА, ближний враг не должен получить ни
	# одного попадания (отряд стреляет только по назначенной цели). После гибели
	# назначенной цели отряд возвращается к самостоятельному выбору — это уже
	# проверяет T4, поэтому цикл останавливается на моменте её гибели.
	a.order_attack(far, false)
	var near_hp_at_far_death := near_hp_before
	for _step in range(600):
		a.tick_fire(STEP, [near, far])
		if not far.has_alive_soldiers():
			near_hp_at_far_death = near.get_total_hp()
			break
	var summary: Dictionary = a.get_fire_summary()
	if int(summary["hits"]) <= 0:
		_fail("T2: '%s' не попал по назначенной цели" % a.name)
	if not is_equal_approx(near_hp_before, near_hp_at_far_death):
		_fail("T2: пока назначенная цель была жива, HP ближнего врага изменился (%.1f → %.1f) — стрельба не только по назначенной цели" % [
			near_hp_before, near_hp_at_far_death])
	if far.get_total_hp() >= float(far.get_soldier_count()) * float(test_def.get("soldier_hp", 100.0)):
		_fail("T2: назначенная цель не получила урона")
	_notes.append("T2: hits=%d урон/попадание=%.1f near HP %.1f→%.1f (к моменту гибели цели) far HP=%.1f" % [
		int(summary["hits"]), hit_damage, near_hp_before, near_hp_at_far_death,
		far.get_total_hp()])


# ==========================================================================
# T3. ATTACK-MOVE ПРИ ЗАКРЫТОЙ ЛИНИИ — ПРИХОДИТ И ОТКРЫВАЕТ ОГОНЬ
# ==========================================================================

func _check_t3(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	# Стена МЕЖДУ отрядами: КОРОТКАЯ (40 м по Z), поэтому её можно обойти, но
	# прямая «отряд → цель» перекрыта. Длинная стена во всю карту заставила бы
	# поиск пути уходить за 250 мс бюджета — обход должен быть коротким.
	var wall_x := int(T3_CENTER_A.x + T3_DISTANCE * 0.5)
	for z in range(880, 921):
		grid.set_block_sight(Vector2i(wall_x, z), true)
		grid.set_block_move(Vector2i(wall_x, z), true)
	var a := _make_squad("TestSquadA", nsr_def, T3_CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		T3_CENTER_A + Vector3(T3_DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("T3: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)

	var start_center := a.get_center()
	a.order_attack(b, true)
	# Attack-move: отряд идёт сам (order_move_to выдаёт механика огня).
	var moved := false
	var arrived_visible := false
	var max_z_deviation := 0.0
	for _step in range(3600):
		a.tick_fire(STEP, [b])
		if a.is_moving():
			moved = true
		max_z_deviation = maxf(max_z_deviation,
			absf(a.get_center().z - start_center.z))
		if a.get_fire_summary()["rounds"] > 0:
			arrived_visible = true
			break
	var summary: Dictionary = a.get_fire_summary()
	var end_center := a.get_center()
	var end_cell := grid.world_to_cell(end_center)
	if not moved:
		_fail("T3: attack-move не сдвинул отряд (центр %.1f,%.1f)" % [end_center.x, end_center.z])
	if end_center.distance_to(start_center) < 5.0:
		_fail("T3: отряд прошёл всего %.1f м (ожидался обход стены)" % [
			end_center.distance_to(start_center)])
	if not arrived_visible or int(summary["rounds"]) <= 0:
		_fail("T3: отряд не открыл огонь после attack-move (rounds=%d)" % int(summary["rounds"]))
	if grid.is_block_move(end_cell):
		_fail("T3: отряд остановился в blockMove %s" % str(end_cell))
	if not grid.is_clearance_free(end_cell, a.get_footprint_radius()):
		_fail("T3: финиш %s не свободен по клиренсу круга" % str(end_cell))
	# Обход: отряд обязан отклониться по Z за конец стены (прямой путь невозможен).
	if max_z_deviation < 15.0:
		_fail("T3: максимальное отклонение по Z %.1f м — стена не обойдена, отряд шёл по прямой" % [
			max_z_deviation])
	_notes.append("T3: путь %.1f м, отклонение Z %.1f м, rounds=%d, финиш (%.1f,%.1f) cell %s blockMove=%s" % [
		end_center.distance_to(start_center), max_z_deviation, int(summary["rounds"]),
		end_center.x, end_center.z, str(end_cell), str(grid.is_block_move(end_cell))])


# ==========================================================================
# T4. СТОП СНИМАЕТ ПРИКАЗ АТАКИ; ПОСЛЕ ГИБЕЛИ ЦЕЛИ — САМОСТОЯТЕЛЬНЫЙ ВЫБОР
# ==========================================================================

func _check_t4(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	var a := _make_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var far := _make_squad("EnemyFar", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	var near := _make_squad("EnemyNear", test_def,
		CENTER_A + Vector3(60.0, 0.0, 0.0), grid)
	if a == null or far == null or near == null:
		_fail("T4: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(far, LINE_STEP)
	_line_up(near, LINE_STEP)

	# (а) СТОП снимает приказ атаки: после СТОП отряд не стреляет по назначенной
	# цели, пока не выберет её сам (проверяем через флаг приказа у механики).
	a.order_attack(far, false)
	if not a.fire.has_attack_order():
		_fail("T4: приказ атаки не установлен")
	a.stop_all_orders()
	if a.fire.has_attack_order():
		_fail("T4: СТОП не снял приказ атаки")

	# (б) После уничтожения назначенной цели отряд возвращается к самостоятельному
	# выбору: назначаем ДАЛЬНЮЮ, убиваем её, ждём — отряд должен стрелять по ближней.
	a.order_attack(far, false)
	# Уничтожаем цель: снимаем весь HP (через apply_damage самого отряда).
	while far.has_alive_soldiers():
		far.apply_damage(1000.0)
	var near_hp_before := near.get_total_hp()
	var far_hp_before := far.get_total_hp()
	var hits_before := int(a.get_fire_summary()["hits"])
	for _step in range(1200):
		a.tick_fire(STEP, [near, far])
	var near_hp_after := near.get_total_hp()
	var hits_after := int(a.get_fire_summary()["hits"])
	if far_hp_before != far.get_total_hp():
		_fail("T4: урон нанесён уничтоженной цели (HP %.1f → %.1f)" % [
			far_hp_before, far.get_total_hp()])
	if near_hp_after >= near_hp_before:
		_fail("T4: отряд не переключился на оставшегося врага (HP %.1f → %.1f)" % [
			near_hp_before, near_hp_after])
	if hits_after <= hits_before:
		_fail("T4: попаданий не прибавилось после смены цели")
	if a.fire.has_attack_order():
		_fail("T4: приказ атаки остался после уничтожения цели")
	_notes.append("T4: СТОП снял приказ; после гибели цели hits %d→%d, near HP %.1f→%.1f" % [
		hits_before, hits_after, near_hp_before, near_hp_after])


# ==========================================================================
# T5. ЦЕЛЬ С НУЛЁМ ЖИВЫХ — ПОТЕРЯНА (выстрелов нет, цель сброшена)
# ==========================================================================

func _check_t5(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	var a := _make_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("T5: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)

	a.order_attack(b, false)
	# Цель потеряна ДО первого выстрела: в ней нет живых бойцов.
	while b.has_alive_soldiers():
		b.apply_damage(1000.0)
	var pool := _ammo_pool_of(nsr_def)
	for _step in range(200):
		a.tick_fire(STEP, [b])
	var summary: Dictionary = a.get_fire_summary()
	if int(summary["rounds"]) != 0:
		_fail("T5: выстрелов=%d по цели без живых бойцов (ожидалось 0)" % int(summary["rounds"]))
	if int(summary["ammo"]) != pool:
		_fail("T5: ammo=%d != %d (патроны не должны тратиться)" % [int(summary["ammo"]), pool])
	if a.fire.has_attack_order():
		_fail("T5: приказ атаки не снят после потери цели")
	if a.fire.get_target_squad() != null:
		_fail("T5: цель стрелка не сброшена (осталась '%s')" % a.fire.get_target_squad().name)
	_notes.append("T5: rounds=%d ammo=%d/%d цель сброшена" % [
		int(summary["rounds"]), int(summary["ammo"]), pool])


# ==========================================================================
# T6. РЕЖИМ ОГНЯ ДЕЙСТВУЕТ НА ПРИКАЗ (HOLD — не стреляет; RETURN — стреляет)
# ==========================================================================

func _check_t6(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	var a := _make_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("T6: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)

	# HOLD: приказ атаки есть, но патроны НЕ тратятся.
	a.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)
	a.order_attack(b, false)
	for _step in range(200):
		a.tick_fire(STEP, [b])
	var held: Dictionary = a.get_fire_summary()
	if int(held["rounds"]) != 0:
		_fail("T6: HOLD не заблокировал приказ атаки (rounds=%d)" % int(held["rounds"]))

	# RETURN: приказ атаки (ручная цель) действует и в «ответном» режиме.
	a.set_fire_policy(FirePolicy.Mode.RETURN_FIRE)
	for _step in range(400):
		a.tick_fire(STEP, [b])
	var returned: Dictionary = a.get_fire_summary()
	if int(returned["rounds"]) <= 0:
		_fail("T6: RETURN заблокировал РУЧНОЙ приказ атаки (rounds=%d)" % int(returned["rounds"]))
	_notes.append("T6: HOLD rounds=%d, RETURN rounds=%d" % [
		int(held["rounds"]), int(returned["rounds"])])


# ==========================================================================
# M. ПУЛЕМЁТ MG-71 — ПЕР-ВЫСТРЕЛ (лента, режимы, пристрелка, перезарядка)
# ==========================================================================
##
## M1. Только пулемётчик у A, режим long, 30 c: винтовочных выстрелов 0,
##     mg_bursts > 0, пристрелка носителя растёт по шагу и доходит до капа
##     к третьей очереди (кап за ceil(кап/шаг) завершённых очередей).
## M2. Полная лента, A стоит, цель видна: размеры очередей == расчёту ИЗ
##     КАРТОЧКИ РЕЖИМА (long: 63/63/63/61; short: 42×5+40) — сумма 250.
## M3. debug_set_mg_belt(30, 1): одна очередь 30 патронов → перезарядка
##     reload_time → лента 250, запас 0 → дальше тишина (патроны не тратятся).
## M4. Стена (blockSight) между отрядами: mg_rounds == 0, лента цела.
## M5. Отряд в движении: пулемёт стреляет (очередь движением не прерывается).

func _check_m1(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var mg := _mg_of(nsr_def, NSR_WEAPONS)
	var step := maxf(float(mg.get("ranging_step", 0.0)), 0.0)
	var cap := maxf(float(mg.get("ranging_cap", 0.0)), 0.0)
	# Пристрелка доходит до капа за need завершённых очередей (числа — из карточки).
	var need := 0 if step <= 0.0 else int(ceil(cap / step))
	var grid := GridData.new()
	var a := _make_mg_only_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("M1: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)
	a.set_mg_fire_mode("long")
	# B — мишень: бойцы включены (enabled=true), но огонь у B удерживается, чтобы
	# за 30 c у A успели ЗАВЕРШИТЬСЯ три очереди и пристрелка дошла до капа.
	b.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)

	# Пристрелка ДО первой очереди — 0; далее снимок после каждой завершённой.
	var samples: Array = [a.get_mg_ranging()]
	var seen := 0
	var t := 0.0
	while t < MG_RUN_SECONDS - 0.0001:
		a.tick_fire(STEP, [b])
		b.tick_fire(STEP, [a])
		t += STEP
		var bursts := int(a.get_fire_summary()["mg_bursts"])
		while seen < bursts:
			seen += 1
			samples.append(a.get_mg_ranging())
		if need > 0 and seen >= need:
			break

	var summary: Dictionary = a.get_fire_summary()
	if int(summary["rounds"]) != 0:
		_fail("M1: у A винтовочных выстрелов=%d при одном включённом пулемётчике (ожидалось 0)" % [
			int(summary["rounds"])])
	if int(summary["mg_bursts"]) <= 0:
		_fail("M1: пулемёт не сделал ни одной очереди за %.0f c" % MG_RUN_SECONDS)
	# Пристрелка: шаг за завершённую очередь, кап — за ceil(кап/шаг) очередей.
	if need > 0:
		if not is_zero_approx(float(samples[0])):
			_fail("M1: пристрелка до первой очереди %.1f != 0" % float(samples[0]))
		if seen >= need:
			var at_cap := float(samples[need])
			if not is_equal_approx(at_cap, cap):
				_fail("M1: пристрелка после %d очередей %.1f != кап %.1f" % [
					need, at_cap, cap])
			if seen >= 1:
				var first := float(samples[1])
				if not is_equal_approx(first, minf(step, cap)):
					_fail("M1: пристрелка после первой очереди %.1f != min(шаг %.1f, кап %.1f)" % [
						first, step, cap])
		else:
			_fail("M1: завершённых очередей %d < %d — пристрелка не дошла до капа" % [
				seen, need])
	_notes.append("M1: mg_bursts=%d rounds=0 пристрелка по очередям=%s (шаг %.1f кап %.1f, время %.1f c)" % [
		int(summary["mg_bursts"]), str(samples), step, cap, t])


## M2: прогон ПОЛНОЙ ленты в заданном режиме до опустошения/перезарядки.
## A — только пулемётчик, B — полный состав, но в режиме HOLD (не стреляет:
## проверяется расход ленты A, а не бой). Возвращает отряд A.
func _run_mg_belt(
		nsr_def: Dictionary, test_def: Dictionary, grid: GridData,
		mode: String, steps: int
	) -> InfantrySquad:
	var a := _make_mg_only_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		return null
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)
	a.set_mg_fire_mode(mode)
	b.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)
	var expected: Array = _expected_burst_sizes(_mg_of(nsr_def, NSR_WEAPONS), mode)
	for _step in range(steps):
		a.tick_fire(STEP, [b])
		b.tick_fire(STEP, [a])
		if int(a.get_fire_summary()["mg_bursts"]) >= expected.size():
			break
	return a


func _check_m2(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var mg := _mg_of(nsr_def, NSR_WEAPONS)
	for mode in ["long", "short"]:
		var expected: Array = _expected_burst_sizes(mg, mode)
		var a := _run_mg_belt(nsr_def, test_def, GridData.new(), mode, MG_BELT_MAX_STEPS)
		if a == null:
			_fail("M2(%s): отряды не созданы" % mode)
			continue
		var summary: Dictionary = a.get_fire_summary()
		var sizes: Array = a.get_mg_burst_sizes()
		var total := 0
		for size in sizes:
			total += int(size)
		if str(sizes) != str(expected):
			_fail("M2(%s): размеры очередей %s != ожидаемых из карточки %s" % [
				mode, str(sizes), str(expected)])
		var belt := int(mg.get("belt_capacity", 0))
		if total != belt:
			_fail("M2(%s): сумма очередей %d != лента %d (остаток стирается?)" % [
				mode, total, belt])
		if int(summary["mg_rounds"]) != belt:
			_fail("M2(%s): израсходовано патронов %d != лента %d" % [
				mode, int(summary["mg_rounds"]), belt])
		if int(summary["mg_belt"]) != 0:
			_fail("M2(%s): лента после опустошения %d != 0" % [
				mode, int(summary["mg_belt"])])
		if int(summary["mg_reloads"]) != 0:
			_fail("M2(%s): перезарядок %d до опустошения ленты (ожидалось 0)" % [
				mode, int(summary["mg_reloads"])])
		_notes.append("M2(%s): очереди %s (сумма %d = лента %d), патронов %d, режим=%s" % [
			mode, str(sizes), total, belt, int(summary["mg_rounds"]),
			String(summary["mg_mode"])])


func _check_m3(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var mg := _mg_of(nsr_def, NSR_WEAPONS)
	var reload_time := maxf(float(mg.get("reload_time", 0.0)), 0.0)
	var belt := int(mg.get("belt_capacity", 0))
	var packet := int(_expected_burst_sizes(mg, "long")[0]) if not _expected_burst_sizes(
		mg, "long").is_empty() else 0
	var grid := GridData.new()
	var a := _make_mg_only_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("M3: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)
	a.set_mg_fire_mode("long")
	b.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)
	# Тестовый хук: лента 30, запас 1.
	a.debug_set_mg_belt(30, 1)

	var sizes_after_first := 0
	var reload_seen := false
	var reload_ticks := 0
	var belt_after_reload := -1
	var spare_after_reload := -1
	var rounds_after_reload := -1
	var rounds_at_mid := -1
	var t := 0.0
	while t < MG_RELOAD_RUN_SECONDS - 0.0001:
		a.tick_fire(STEP, [b])
		b.tick_fire(STEP, [a])
		t += STEP
		var state: Dictionary = a.get_mg_state()
		if int(a.get_fire_summary()["mg_bursts"]) == 1 and sizes_after_first == 0:
			sizes_after_first = int(a.get_fire_summary()["mg_rounds"])
		if bool(state["reloading"]):
			reload_seen = true
			reload_ticks += 1
		elif reload_seen and belt_after_reload < 0:
			belt_after_reload = int(state["belt"])
			spare_after_reload = int(state["spare"])
			rounds_after_reload = int(a.get_fire_summary()["mg_rounds"])
		if is_equal_approx(t, MG_RELOAD_RUN_SECONDS * 0.5):
			rounds_at_mid = int(a.get_fire_summary()["mg_rounds"])

	var summary: Dictionary = a.get_fire_summary()
	var sizes: Array = a.get_mg_burst_sizes()
	var expected_first := mini(packet, 30)
	if sizes.is_empty() or int(sizes[0]) != expected_first:
		_fail("M3: первая очередь %s != %d патронов (min(очередь режима %d, лента 30))" % [
			str(sizes), expected_first, packet])
	if sizes_after_first != expected_first:
		_fail("M3: после первой очереди израсходовано %d != %d патронов" % [
			sizes_after_first, expected_first])
	if not reload_seen:
		_fail("M3: перезарядка не началась после опустошения ленты 30")
	else:
		var elapsed := float(reload_ticks) * STEP
		if elapsed < reload_time - STEP - 0.0001:
			_fail("M3: перезарядка длилась %.1f c < reload_time %.1f c" % [
				elapsed, reload_time])
	if belt_after_reload < belt - 1:
		_fail("M3: лента после перезарядки %d < %d (лента не восполнена; допускается один патрон уже начатой очереди)" % [
			belt_after_reload, belt])
	if spare_after_reload != 0:
		_fail("M3: запас после перезарядки %d != 0" % spare_after_reload)
	if int(summary["mg_reloads"]) != 1:
		_fail("M3: перезарядок %d != 1" % int(summary["mg_reloads"]))
	# Тишина после опустошения: запас 0, лента 0, патроны больше не тратятся.
	if int(summary["mg_belt"]) != 0 or int(summary["mg_spare"]) != 0:
		_fail("M3: в конце лента/запас %d/%d != 0/0" % [
			int(summary["mg_belt"]), int(summary["mg_spare"])])
	if rounds_at_mid >= 0 and int(summary["mg_rounds"]) != rounds_at_mid:
		_fail("M3: после опустошения ленты и запаса патроны продолжили тратиться (%d → %d)" % [
			rounds_at_mid, int(summary["mg_rounds"])])
	if int(summary["mg_rounds"]) != expected_first + belt:
		_fail("M3: всего патронов %d != %d (первая очередь + лента %d)" % [
			int(summary["mg_rounds"]), expected_first + belt, belt])
	_notes.append("M3: очереди %s, перезарядок=%d (%.1f c), лента/запас %d/%d, всего патронов %d, в середине %d" % [
		str(sizes), int(summary["mg_reloads"]), float(reload_ticks) * STEP,
		int(summary["mg_belt"]), int(summary["mg_spare"]),
		int(summary["mg_rounds"]), rounds_at_mid])


func _check_m4(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var mg := _mg_of(nsr_def, NSR_WEAPONS)
	var belt := int(mg.get("belt_capacity", 0))
	var grid := GridData.new()
	_wall_between(grid, int(CENTER_A.x + DISTANCE * 0.5))
	var a := _make_mg_only_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("M4: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)
	a.set_mg_fire_mode("long")
	for _step in range(int(MG_RUN_SECONDS / STEP)):
		a.tick_fire(STEP, [b])
		b.tick_fire(STEP, [a])
	var summary: Dictionary = a.get_fire_summary()
	if int(summary["mg_rounds"]) != 0:
		_fail("M4: пулемёт стрелял через стену (%d патронов)" % int(summary["mg_rounds"]))
	if int(summary["mg_belt"]) != belt:
		_fail("M4: лента через стену %d != %d (патроны не должны тратиться)" % [
			int(summary["mg_belt"]), belt])
	if int(summary["mg_bursts"]) != 0:
		_fail("M4: очередей через стену %d != 0" % int(summary["mg_bursts"]))
	_notes.append("M4: при стене mg_rounds=%d mg_bursts=%d лента=%d/%d" % [
		int(summary["mg_rounds"]), int(summary["mg_bursts"]),
		int(summary["mg_belt"]), belt])


func _check_m5(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	var a := _make_mg_only_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("M5: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)
	a.set_mg_fire_mode("long")
	b.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)
	# Приказ движения в стороне от цели: отряд идёт весь прогон.
	if not a.order_move_to(CENTER_A + Vector3(0.0, 0.0, MG_MOVE_DISTANCE)):
		_fail("M5: приказ движения не принят")
		return
	var moving_ticks := 0
	for _step in range(int(MG_RUN_SECONDS / STEP)):
		a.tick_fire(STEP, [b])
		b.tick_fire(STEP, [a])
		if a.is_moving():
			moving_ticks += 1
	var summary: Dictionary = a.get_fire_summary()
	if moving_ticks <= 0:
		_fail("M5: отряд не двигался (проверка движения не состоялась)")
	if int(summary["mg_rounds"]) <= 0:
		_fail("M5: пулемёт не стрелял в движении (rounds=%d)" % int(summary["mg_rounds"]))
	if int(summary["mg_bursts"]) <= 0:
		_fail("M5: в движении не завершилось ни одной очереди")
	_notes.append("M5: в движении %.1f c: mg_rounds=%d mg_bursts=%d очереди=%s" % [
		float(moving_ticks) * STEP, int(summary["mg_rounds"]),
		int(summary["mg_bursts"]), str(a.get_mg_burst_sizes())])


## Отряд, у которого включён ТОЛЬКО пулемётчик (остальные enabled=false) — M1/M2.
func _make_mg_only_squad(
		node_name: String, definition: Dictionary,
		center: Vector3, grid: GridData
	) -> InfantrySquad:
	var squad := _make_squad(node_name, definition, center, grid)
	if squad == null:
		return null
	var carrier := _mg_carrier_index(squad)
	for index in range(squad.get_soldier_count()):
		squad.set_soldier_enabled(index, index == carrier)
	return squad


## Индекс живого бойца с основным оружием mg71; -1 — нет такого.
func _mg_carrier_index(squad: InfantrySquad) -> int:
	var states: Array = squad.get_soldier_states()
	for index in range(states.size()):
		var state: Dictionary = states[index]
		if not bool(state.get("alive", false)):
			continue
		if String(state.get("weapon", "")) == "mg71":
			return index
	return -1


# ==========================================================================
# W. ОТКЛЮЧЕНИЕ ТИПА ОРУЖИЯ ОТРЯДА (клик по плитке оружия в HUD)
# ==========================================================================
##
## W1. sg71 выключен, 10 c: приращение винтовочных rounds = 0, mg_rounds > 0.
## W2. sg71 снова включён, ещё 10 c: винтовочные rounds растут (> 0).
## W3. mg71 выключен, ещё 10 c: приращение mg_rounds = 0, винтовочные растут.
## W4. Выключение mg71 В СЕРЕДИНЕ очереди: за следующие 3 тика (0.3 c)
##     mg_rounds не изменилось и лента не уменьшилась (очередь не «догорает»
##     задним числом).
## W5. set_weapon_enabled: true при изменении, false при повторе;
##     get_disabled_weapons() содержит/не содержит id.
## W6. get_ui_data(): "enabled" false для выключенного типа, true после включения.
##
## Отряды — СВОИ (не отряды секции A). Дистанция 150 м, обе стороны видят друг
## друга; B держит огонь (HOLD), чтобы за 30 c не выбить стрелков A и все
## приращения считались по одному источнику (как M1/M2).

func _check_w(nsr_def: Dictionary, test_def: Dictionary) -> void:
	var grid := GridData.new()
	var a := _make_squad("TestSquadA", nsr_def, CENTER_A, grid)
	var b := _make_squad("TestSquadB", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		_fail("W: отряды не созданы")
		return
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)
	b.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)

	# --- W1: винтовка выключена → винтовочных выстрелов нет, пулемёт работает ---
	if not a.set_weapon_enabled("sg71", false):
		_fail("W1: set_weapon_enabled('sg71', false) не изменил состояние")
	var r0 := int(a.get_fire_summary()["rounds"])
	var m0 := int(a.get_fire_summary()["mg_rounds"])
	_run_w_ticks(a, b, W_RUN_SECONDS)
	var d_rifle := int(a.get_fire_summary()["rounds"]) - r0
	var d_mg := int(a.get_fire_summary()["mg_rounds"]) - m0
	if d_rifle != 0:
		_fail("W1: при выключенной винтовке винтовочных выстрелов %d != 0" % d_rifle)
	if d_mg <= 0:
		_fail("W1: пулемёт не стрелял при выключенной винтовке (mg +%d)" % d_mg)
	_notes.append("W1: sg71 выключен %.0f c: винтовочных +%d, mg +%d" % [
		W_RUN_SECONDS, d_rifle, d_mg])

	# --- W2: винтовка включена → цикл продолжается с обычных условий ---
	if not a.set_weapon_enabled("sg71", true):
		_fail("W2: set_weapon_enabled('sg71', true) не изменил состояние")
	r0 = int(a.get_fire_summary()["rounds"])
	_run_w_ticks(a, b, W_RUN_SECONDS)
	d_rifle = int(a.get_fire_summary()["rounds"]) - r0
	if d_rifle <= 0:
		_fail("W2: после включения винтовки винтовочных выстрелов %d (ожидалось > 0)" % d_rifle)
	_notes.append("W2: sg71 включён %.0f c: винтовочных +%d" % [W_RUN_SECONDS, d_rifle])

	# --- W3: пулемёт выключен → mg-выстрелов нет, винтовка продолжает ---
	if not a.set_weapon_enabled("mg71", false):
		_fail("W3: set_weapon_enabled('mg71', false) не изменил состояние")
	r0 = int(a.get_fire_summary()["rounds"])
	m0 = int(a.get_fire_summary()["mg_rounds"])
	_run_w_ticks(a, b, W_RUN_SECONDS)
	d_rifle = int(a.get_fire_summary()["rounds"]) - r0
	d_mg = int(a.get_fire_summary()["mg_rounds"]) - m0
	if d_mg != 0:
		_fail("W3: при выключенном пулемёте mg-выстрелов %d != 0" % d_mg)
	if d_rifle <= 0:
		_fail("W3: винтовка не стреляла при выключенном пулемёте (винтовочных +%d)" % d_rifle)
	_notes.append("W3: mg71 выключен %.0f c: винтовочных +%d, mg +%d" % [
		W_RUN_SECONDS, d_rifle, d_mg])

	# --- W4: выключение mg71 В СЕРЕДИНЕ очереди ---
	# ОТДЕЛЬНАЯ пара отрядов: в W1–W3 отряд B выбит винтовочным огнём A (за 30 c
	# урона больше, чем HP отряда), а W4 нужно поймать ЖИВУЮ цель в середине
	# очереди пулемёта (первая очередь — сразу после наведения 1.5 c).
	var grid4 := GridData.new()
	var a4 := _make_squad("TestSquadW4A", nsr_def, CENTER_A, grid4)
	var b4 := _make_squad("TestSquadW4B", test_def,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid4)
	if a4 == null or b4 == null:
		_fail("W4: отряды не созданы")
		return
	_line_up(a4, LINE_STEP)
	_line_up(b4, LINE_STEP)
	b4.set_fire_policy(FirePolicy.Mode.HOLD_FIRE)
	var caught := false
	var guard := 0
	while guard < W4_MAX_STEPS:
		guard += 1
		var belt_before := int(a4.get_fire_summary()["mg_belt"])
		var bursts_before := int(a4.get_fire_summary()["mg_bursts"])
		a4.tick_fire(STEP, [b4])
		b4.tick_fire(STEP, [a4])
		var belt_after := int(a4.get_fire_summary()["mg_belt"])
		var bursts_after := int(a4.get_fire_summary()["mg_bursts"])
		# Лента уменьшилась, а очередь НЕ завершилась → патрон в середине очереди
		# (остаток в текущей очереди > 0 и < её размера).
		if belt_after < belt_before and bursts_after == bursts_before:
			caught = true
			break
	if not caught:
		_fail("W4: не удалось поймать пулемёт в середине очереди за %d тиков" % W4_MAX_STEPS)
	else:
		var mid_rounds := int(a4.get_fire_summary()["mg_rounds"])
		var mid_belt := int(a4.get_fire_summary()["mg_belt"])
		if not a4.set_weapon_enabled("mg71", false):
			_fail("W4: выключение mg71 в середине очереди не изменило состояние")
		for _step in range(W4_WATCH_TICKS):
			a4.tick_fire(STEP, [b4])
			b4.tick_fire(STEP, [a4])
		var after_rounds := int(a4.get_fire_summary()["mg_rounds"])
		var after_belt := int(a4.get_fire_summary()["mg_belt"])
		if after_rounds != mid_rounds:
			_fail("W4: за %d тика после выключения mg_rounds %d != %d (очередь догорела)" % [
				W4_WATCH_TICKS, after_rounds, mid_rounds])
		if after_belt != mid_belt:
			_fail("W4: за %d тика после выключения лента %d != %d (патроны потрачены)" % [
				W4_WATCH_TICKS, after_belt, mid_belt])
		_notes.append("W4: середина очереди поймана на тике %d (лента %d→%d, mg_rounds=%d), после выключения за %.1f c mg_rounds=%d лента=%d" % [
			guard, mid_belt + 1, mid_belt, mid_rounds, float(W4_WATCH_TICKS) * STEP,
			after_rounds, after_belt])

	# --- W5: возвращаемые значения и список выключенных id ---
	if a.is_weapon_enabled("sg71"):
		if not a.set_weapon_enabled("sg71", false):
			_fail("W5: первое выключение sg71 вернуло false")
	if a.set_weapon_enabled("sg71", false):
		_fail("W5: повторное выключение sg71 вернуло true")
	if not a.get_disabled_weapons().has("sg71"):
		_fail("W5: get_disabled_weapons() не содержит 'sg71': %s" % str(a.get_disabled_weapons()))
	if not a.is_weapon_enabled("mg71"):
		if not a.set_weapon_enabled("mg71", true):
			_fail("W5: включение mg71 вернуло false")
	if not a.set_weapon_enabled("sg71", true):
		_fail("W5: включение sg71 вернуло false")
	if a.set_weapon_enabled("sg71", true):
		_fail("W5: повторное включение sg71 вернуло true")
	if a.get_disabled_weapons().has("sg71"):
		_fail("W5: после включения get_disabled_weapons() содержит 'sg71'")
	_notes.append("W5: выключено после проверки: %s" % str(a.get_disabled_weapons()))

	# --- W6: get_ui_data() отдаёт РЕАЛЬНОЕ состояние типа оружия ---
	if not a.set_weapon_enabled("sg71", false):
		_fail("W6: выключение sg71 не изменило состояние")
	var state := _weapon_state_by_id(a)
	if not state.has("sg71"):
		_fail("W6: в get_ui_data() нет записи sg71")
	elif bool(state["sg71"].get("enabled", true)):
		_fail("W6: sg71 выключен, но get_ui_data() отдаёт enabled=true")
	if not a.set_weapon_enabled("sg71", true):
		_fail("W6: включение sg71 не изменило состояние")
	state = _weapon_state_by_id(a)
	if not state.has("sg71"):
		_fail("W6: в get_ui_data() нет записи sg71 после включения")
	elif not bool(state["sg71"].get("enabled", false)):
		_fail("W6: sg71 включён, но get_ui_data() отдаёт enabled=false")
	if state.has("mg71") and not bool(state["mg71"].get("enabled", false)):
		_fail("W6: mg71 включён, но get_ui_data() отдаёт enabled=false")
	_notes.append("W6: enabled в get_ui_data(): sg71=%s mg71=%s" % [
		str(state.get("sg71", {}).get("enabled", "<нет>")),
		str(state.get("mg71", {}).get("enabled", "<нет>"))])


## Прогон секунд шагом STEP с тиком ОБОИХ отрядов (как в прочих секциях).
func _run_w_ticks(a: InfantrySquad, b: InfantrySquad, seconds: float) -> void:
	for _step in range(int(seconds / STEP)):
		a.tick_fire(STEP, [b])
		b.tick_fire(STEP, [a])


## Записи оружия из get_ui_data() отряда по id (состояние ТИПА оружия).
func _weapon_state_by_id(squad: InfantrySquad) -> Dictionary:
	var out := {}
	for w in squad.get_ui_data().get("weapons", []):
		if w is Dictionary:
			out[String(w.get("id", ""))] = w
	return out


# ==========================================================================
# СИМУЛЯЦИЯ
# ==========================================================================

## Прогон боя: два отряда на DISTANCE м, 60 c шагом 0.1, прямые tick_fire.
## pair: [наш InfantrySquad, вражеский InfantrySquad].
## attack_order — если true, отряду A сразу назначается цель B (T1).
func _run_battle(
		def_a: Dictionary, def_b: Dictionary,
		grid: GridData, attack_order: bool = false
	) -> Array:
	var a := _make_squad("TestSquadA", def_a, CENTER_A, grid)
	var b := _make_squad("TestSquadB", def_b,
		CENTER_A + Vector3(DISTANCE, 0.0, 0.0), grid)
	if a == null or b == null:
		return [null, null]

	# Позиции бойцов внутри круга расходятся случайно (паттерн от seed), поэтому
	# выравниваем строй в шеренгу поперёк оси X: проверки видимости становятся
	# предсказуемыми, а все бойцы остаются в пределах карты.
	_line_up(a, LINE_STEP)
	_line_up(b, LINE_STEP)

	if attack_order:
		a.order_attack(b, false)

	var enemies_a: Array = [b]
	var enemies_b: Array = [a]
	var t := 0.0
	var wipe_a := -1.0
	var wipe_b := -1.0
	while t < DURATION - 0.0001:
		if a.has_alive_soldiers():
			a.tick_fire(STEP, enemies_a)
		if b.has_alive_soldiers():
			b.tick_fire(STEP, enemies_b)
		t += STEP
		if wipe_a < 0.0 and not a.has_alive_soldiers():
			wipe_a = t
		if wipe_b < 0.0 and not b.has_alive_soldiers():
			wipe_b = t
		if wipe_a >= 0.0 and wipe_b >= 0.0:
			break
	# ТЕСТ: моменты уничтожения отрядов (для отчёта) — в статических полях ниже.
	_wipe_a = wipe_a
	_wipe_b = wipe_b
	return [a, b]


## Создать InfantrySquad БЕЗ дерева (SceneTree ScriptObject): setup сам строит
## MultiMesh-визуал, но узлы не обязаны быть в дереве. Состав бойцов — ростер
## "soldiers" ВНУТРИ карточки отряда (один отряд = один файл).
func _make_squad(
		node_name: String, definition: Dictionary,
		center: Vector3, grid: GridData
	) -> InfantrySquad:
	if definition.is_empty():
		return null
	var squad := InfantrySquad.new()
	squad.name = node_name
	squad.grid = grid
	squad.setup(definition, center)
	return squad


## Выстроить живых бойцов в шеренгу поперёк оси X с шагом step, сохраняя центр.
func _line_up(squad: InfantrySquad, step: float) -> void:
	var count := squad.get_soldier_count()
	var center := squad.get_center()
	var half := float(count - 1) * 0.5
	for index in range(count):
		squad.force_soldier_position(index,
			Vector3(center.x, 0.0, center.z + (float(index) - half) * step))


## Ряд блокирующих обзор (и движение) клеток между отрядами: сплошная полоса во
## всю высоту карты, перекрывающая ВСЕ линии стрелок → цель.
func _wall_between(grid: GridData, x: int) -> void:
	for z in range(0, 2000):
		grid.set_block_sight(Vector2i(x, z), true)


# ==========================================================================
# ПРОВЕРКИ
# ==========================================================================

## Убыль HP отряда: сумма (max_hp − hp) по всем бойцам (точные значения).
func _hp_lost(squad: InfantrySquad, definition: Dictionary) -> float:
	var max_hp := maxf(float(definition.get("soldier_hp", 100.0)), 1.0)
	var count := squad.get_soldier_count()
	return max_hp * float(count) - squad.get_total_hp()


func _same_summary(label: String, first: Dictionary, second: Dictionary) -> void:
	for key in first.keys():
		if str(first[key]) != str(second.get(key, "<нет>")):
			_fail("%s: '%s' = %s vs %s (детерминизм нарушен)" % [
				label, key, str(first[key]), str(second.get(key, "<нет>"))])


func _approx(value: float, expected: float, message: String) -> void:
	if not is_equal_approx(value, expected):
		_fail("%s (получено %f, ожидалось %f)" % [message, value, expected])


func _fail(message: String) -> void:
	_fails.append(message)


func _finish() -> void:
	for note in _notes:
		print("FIRE_NOTE ", note)
	if _fails.is_empty():
		print("CHECK_FIRE=PASS")
	else:
		print("CHECK_FIRE=FAIL: ", " | ".join(_fails))
	quit(1 if not _fails.is_empty() else 0)
