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

var _fails: Array = []
var _notes: Array = []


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
	# Номинальный damage_dealt не меньше фактического: у последнего патрона по
	# бойцу остаток HP может быть меньше урона.
	var dealt_a := float(a.get_fire_summary()["damage_dealt"])
	var dealt_b := float(b.get_fire_summary()["damage_dealt"])
	var applied_a := float(a.get_fire_summary()["damage_applied"])
	var applied_b := float(b.get_fire_summary()["damage_applied"])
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
	# Номинальный урон кратен попаданиям × урон за патрон (формула ИЗ ДАННЫХ).
	_approx(dealt_a, float(a.get_fire_summary()["hits"]) * hit_damage_a,
		"A2: '%s' damage_dealt=%f != hits=%d × %f" % [
			a.name, dealt_a, int(a.get_fire_summary()["hits"]), hit_damage_a])
	_approx(dealt_b, float(b.get_fire_summary()["hits"]) * hit_damage_b,
		"A2: '%s' damage_dealt=%f != hits=%d × %f" % [
			b.name, dealt_b, int(b.get_fire_summary()["hits"]), hit_damage_b])
	_notes.append("A: A rounds=%d/%d hits=%d/%d ammo=%d/%d dealt=%.1f/%.1f applied=%.1f/%.1f lost=%.1f/%.1f" % [
		int(a.get_fire_summary()["rounds"]), int(b.get_fire_summary()["rounds"]),
		int(a.get_fire_summary()["hits"]), int(b.get_fire_summary()["hits"]),
		int(a.get_fire_summary()["ammo"]), int(b.get_fire_summary()["ammo"]),
		dealt_a, dealt_b, applied_a, applied_b, lost_a, lost_b])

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
## по бойцу снимает только остаток его HP. Считается из сводки:
##   избыток = номинальный damage_dealt − фактически снятый damage_applied.
func _overkill(squad: InfantrySquad) -> float:
	var summary: Dictionary = squad.get_fire_summary()
	return float(summary["damage_dealt"]) - float(summary["damage_applied"])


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
	while t < DURATION - 0.0001:
		if a.has_alive_soldiers():
			a.tick_fire(STEP, enemies_a)
		if b.has_alive_soldiers():
			b.tick_fire(STEP, enemies_b)
		t += STEP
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
