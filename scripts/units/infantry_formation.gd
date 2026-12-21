class_name InfantryFormation
extends RefCounted
## МЕХАНИКА ПОСТРОЕНИЯ, РУЛЕНИЯ БОЙЦОВ И ЗАБЕГА ЗА ОРУЖИЕМ (Стадия 1) —
## вынесена из infantry_squad.gd.
##
## МОДЕЛЬ ДВИЖЕНИЯ (утверждена автором: «круг едет, бойцы идут сами»):
##   • ЯКОРЬ идёт по пути (infantry_squad._step_anchor) — круг отделения и есть
##     его место на карте. Якорь отставших НЕ ждёт: ожидание удалено, центр
##     всегда идёт с полной скоростью, а перестроение бойцов на ходу отряд не
##     тормозит.
##   • СЛОТЫ — случайные точки вокруг якоря (setup, «best candidate» по seed
##     отряда; генерация НЕ менялась). ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: слоты жёстко
##     закреплены за кругом и НЕ поворачиваются при движении (считаются с yaw = 0),
##     круг не «прокручивается».
##   • ПЕРЕНАЗНАЧЕНИЕ БЛИЖНИМ (жадный алгоритм): один раз при ОСТАНОВКЕ отряда
##     (переход «шёл → встал») и при перестроении по видимости. Все пары
##     (боец, слот) сортируются по расстоянию и раздаются по возрастанию; занятый
##     боец/слот из раздачи выпадает. После раздачи боец №i держит СВОЙ новый слот
##     до следующего переназначения. Разворот отряда слотов больше не двигает,
##     поэтому триггера по смене курса нет.
##   • РАЗВОРОТ БОЙЦОВ — ИХ СОБСТВЕННОЕ ДЕЛО (см. InfantrySquad.stand_facing_yaw):
##     в движении боец смотрит на свой слот, в стойке — на цель приказа атаки, а
##     без цели — в сторону последнего движения.
##   • РУЛЕНИЕ, А НЕ ТЕЛЕПОРТ: боец ИДЁТ к своему слоту сам. Скорость — базовая
##     get_move_speed() с личным множителем ±SOLDIER_SPEED_SPREAD (назначен в
##     setup отряда, фиксирован на бой) и с множителем состояния отряда
##     (InfantryMorale.speed_multiplier: спринт ×2, прижат/отступает ×0.1 — берётся
##     через squad.get_effective_move_speed()). Arrive: на подходе ближе
##     SOLDIER_ARRIVE_RADIUS боец плавно замедляется, но последние сантиметры
##     доходит (минимум — SOLDIER_ARRIVE_MIN_FACTOR от скорости). ДОГОН — только
##     скоростью: ВНЕ круга боец идёт ×OUT_OF_CIRCLE_SPEED_FACTOR, ВНУТРИ круга,
##     пока ещё идёт к своему слоту, — ×IN_CIRCLE_APPROACH_FACTOR, на самом слоте —
##     обычная. Якорь при этом не останавливается.
##   • ТЕЛЕПОРТ ВНЕ КРУГА: боец, проведший вне круга больше
##     OUT_OF_CIRCLE_TELEPORT_S подряд, появляется на своём слоте (таймер на
##     бойце, сбрасывается при возвращении внутрь круга).
##   • SEPARATION: бойцы ОДНОГО отряда мягко разводятся, если сблизились ближе
##     SOLDIER_SEPARATION_DISTANCE; сила падает с расстоянием. Это поправка к
##     сдвигу за кадр (не пружина) и работает и в стойке. Расталкивание не
##     выводит бойца за круг (кламп остаётся) и не двигает мёртвых.
##     Зазор ПАТТЕРНА слотов задаёт режим строя (formation_modes combat.json):
##     separation = SOLDIER_SEPARATION × spacing_scale (плотный ×1.0, «разойтись»
##     ×2.0), но не больше limit × 0.9 — в тесный круг зазор не влезает и
##     уменьшается сам, бойцы за границу круга не выходят.
##   • СТЕНЫ ПО СЕТКЕ (без рейкастов и PhysicsServer): слот, попавший в
##     blockMove-клетку, сдвигается к ближайшей свободной клетке в сторону центра
##     отряда (спираль по 8 соседям до SLOT_WALL_SEARCH_RINGS клеток). Боец,
##     оказавшийся в blockMove-клетке, отталкивается от центров задетых клеток
##     (4–6 сэмплов на 0.5–1 м вокруг бойца); если выйти не удалось — остаётся на
##     прежнем месте. Инвариант «живой боец не в blockMove-клетке» держится.
##   • ЗАБЕГ ЗА ОРУЖИЕМ ПОГИБШЕГО (фазы RUN_*) — поверх той же механики: цель
##     бойца на время забега — точка тела, а не слот.
##
## Механика НЕ создаёт узлов и НЕ зависит от дерева сцены. Состояние отряда
## читается через публичные доступы InfantrySquad (squad_positions(),
## squad_facings(), soldiers_data(), squad_anchor(), stand_facing_yaw(), ...).
##
## Параметр squad — БЕЗ аннотации типа: InfantrySquad держит InfantryFormation
## как тип поля, поэтому типизированный параметр замкнул бы разбор классов.
## Константы геометрии и скоростей берутся у отряда (squad.SOLDIER_SIZE,
## squad.SOLDIER_ARRIVE_RADIUS и т.п.) — единый источник, без дублирования чисел.

## Фазы забега за оружием погибшего.
const RUN_TO_BODY := 0
const RUN_WAIT := 1
const RUN_RETURN := 2

## Направления сэмплов стены вокруг бойца (6 штук, шаг 60°).
const WALL_PROBE_DIRECTIONS: Array[Vector3] = [
	Vector3(1.0, 0.0, 0.0),
	Vector3(0.5, 0.0, 0.866),
	Vector3(-0.5, 0.0, 0.866),
	Vector3(-1.0, 0.0, 0.0),
	Vector3(-0.5, 0.0, -0.866),
	Vector3(0.5, 0.0, -0.866),
]

## Проходов парного улучшения раздачи слотов (2-opt), шт.
const PAIR_SWAP_PASSES := 4
## Минимальный выигрыш, ради которого стоит менять слоты двух бойцов, м.
const PAIR_SWAP_EPSILON := 0.05


# ==========================================================================
# ПАТТЕРН РАССАДКИ, СЛОТЫ И ЛИЧНЫЕ СКОРОСТИ
# ==========================================================================

## Смещения бойцов внутри круга (по индексу СЛОТА), м.
var _offsets: Array[Vector2] = []
## Боец -> его слот (индекс в _offsets). Меняется переназначением ближним.
var _slot_of: PackedInt32Array = PackedInt32Array()
## Личный множитель скорости бойца (setup, фиксирован на бой).
var _speed_mult: PackedFloat32Array = PackedFloat32Array()
## Секунды, что боец провёл ВНЕ круга подряд (телепорт на слот по
## OUT_OF_CIRCLE_TELEPORT_S; сбрасывается, как только боец вернулся в круг).
var _outside_time: PackedFloat32Array = PackedFloat32Array()
## Слоты, переназначенные перестроением по видимости (приказ максимальной мощи):
## индекс бойца -> индекс слота. Пусто — обычная раздача ближним.
var _visibility_slots: Dictionary = {}
## Отряд шёл в прошлом кадре — по переходу «шёл → встал» делаем финальную раздачу.
var _was_moving: bool = false
var _final_assign_pending: bool = false
## Забеги за оружием: индекс бойца -> {"point": Vector3, "phase": int, "timer": float}.
var _runs: Dictionary = {}


## Построить случайный, но РАВНОМЕРНЫЙ паттерн внутри круга («best candidate»).
## Детерминированно: seed от squad_id + имя узла (два отряда одного типа стоят
## по-разному, повторный расчёт для того же узла — тот же результат).
## Зазор между бойцами — SOLDIER_SEPARATION × spacing_scale РЕЖИМА СТРОЯ (плотный
## ×1.0, «разойтись» ×2.0); в тесном круге увеличенный зазор уменьшается сам
## (см. _build_offsets), бойцы за границу круга не выходят. Радиус круга
## читается через squad.get_footprint_radius(): в «разойтись» он увеличен на
## radius_scale режима.
## Здесь же — стартовая раздача слотов (боец i -> слот i) и личные множители
## скорости ±SOLDIER_SPEED_SPREAD: тот же rng отряда, порядок вызовов
## детерминирован, генерация паттерна от добавления вызовов не меняется.
func setup(squad) -> void:
	_offsets.clear()
	var count: int = squad.get_soldier_count()
	if count <= 0:
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = squad.formation_seed()
	var separation: float = squad.SOLDIER_SEPARATION * squad.formation_spacing_scale()
	# rng передаётся в общее построение паттерна, чтобы личные множители скорости
	# ниже считались тем же детерминированным рядом, что и раньше.
	_offsets = _build_offsets(squad, rng, separation)

	# Стартовая раздача слотов и личные скорости (детерминированно, тот же rng).
	_slot_of.resize(count)
	_speed_mult.resize(count)
	_outside_time.resize(count)
	var spread: float = squad.SOLDIER_SPEED_SPREAD
	for index in range(count):
		_slot_of[index] = index
		_speed_mult[index] = 1.0 + rng.randf_range(-spread, spread)
		_outside_time[index] = 0.0
	_was_moving = false
	_final_assign_pending = false
	_runs.clear()
	_visibility_slots.clear()


## ПЕРЕСОБРАТЬ ПАТТЕРН ПОСТРОЕНИЯ при смене РЕЖИМА СТРОЯ (плотный ↔ разойтись).
## Меняется ТОЛЬКО геометрия слотов (_offsets; тот же seed и алгоритм, что в
## setup). Раздача слотов (_slot_of), личные множители скорости (_speed_mult),
## таймеры вне круга (_outside_time) и забеги за оружием (_runs) СОХРАНЯЮТСЯ:
## стоячие бойцы дойдут до новых слотов обычным шагом (slot_for ведёт к своему).
func rebuild(squad) -> void:
	var count: int = squad.get_soldier_count()
	if count <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = squad.formation_seed()
	var separation: float = squad.SOLDIER_SEPARATION * squad.formation_spacing_scale()
	var offsets := _build_offsets(squad, rng, separation)
	if not offsets.is_empty():
		_offsets = offsets


## Построить смещения СЛОТОВ внутри круга («best candidate», детерминированно от
## rng отряда). separation — желаемый зазор между бойцами (SOLDIER_SEPARATION ×
## spacing_scale режима): min_gap = min(separation, limit × 0.9), поэтому в тесном
## круге зазор уменьшается и бойцы остаются внутри границы. Радиус круга берётся
## через squad.get_footprint_radius() и в «разойтись» увеличен на radius_scale,
## зазор min_gap = min(separation, limit × 0.9) при этом сохраняется.
func _build_offsets(squad, rng: RandomNumberGenerator,
		separation: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var count: int = squad.get_soldier_count()
	if count <= 0:
		return result

	var soldier_size: Vector3 = squad.SOLDIER_SIZE
	var circle_margin: float = squad.CIRCLE_MARGIN
	var candidates: int = squad.SCATTER_CANDIDATES
	var footprint_radius: float = squad.get_footprint_radius()

	var soldier_radius := Vector2(soldier_size.x, soldier_size.z).length() * 0.5
	var limit := maxf(footprint_radius - circle_margin - soldier_radius, 0.35)
	var min_gap := minf(separation, limit * 0.9)

	var placed: Array[Vector2] = []
	# Первый боец — ближе к центру, чтобы паттерн не «уезжал».
	placed.append(Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * limit * 0.25)

	for index in range(1, count):
		var best_point := Vector2.ZERO
		var best_score := -1.0
		for attempt in range(candidates):
			# Равномерно по площади круга: радиус = limit * sqrt(u).
			var angle := rng.randf_range(0.0, TAU)
			var radius := limit * sqrt(rng.randf())
			var candidate := Vector2(cos(angle), sin(angle)) * radius
			var nearest := INF
			for other in placed:
				nearest = minf(nearest, candidate.distance_to(other))
			var score := nearest
			if nearest < min_gap:
				score = nearest - min_gap
			if score > best_score:
				best_score = score
				best_point = candidate
		placed.append(best_point)
	return placed


## Смещение СЛОТА внутри круга (не бойца!).
func offset(slot_index: int) -> Vector2:
	if slot_index >= 0 and slot_index < _offsets.size():
		return _offsets[slot_index]
	return Vector2.ZERO


## Слот, закреплённый за бойцом (индекс в _offsets).
func slot_index_of(index: int) -> int:
	if index >= 0 and index < _slot_of.size():
		return _slot_of[index]
	return index


func _ensure_slots(squad) -> void:
	var count: int = squad.get_soldier_count()
	if _slot_of.size() == count:
		return
	_slot_of.resize(count)
	for index in range(count):
		_slot_of[index] = index


func _speed_mult_of(index: int) -> float:
	if index >= 0 and index < _speed_mult.size():
		return _speed_mult[index]
	return 1.0


# ==========================================================================
# СЛОТЫ И ШАГИ БОЙЦОВ
# ==========================================================================

## Цель бойца в строю, гарантированно приведённая внутрь круга отделения.
## Приоритеты:
##   1) забег за оружием — точка тела (фазы RUN_TO_BODY/RUN_WAIT);
##   2) ПЕРЕСТРОЕНИЕ ПО ВИДИМОСТИ (приказ максимальной мощи) — точка-кандидат,
##      назначенная слепому бойцу (reform_by_visibility);
##   3) всё остальное — СВОЙ слот бойца (закреплён за ним раздачей).
func slot_for(squad, index: int) -> Vector3:
	if _runs.has(index):
		var run: Dictionary = _runs[index]
		if int(run.get("phase", RUN_TO_BODY)) != RUN_RETURN:
			return run.get("point", slot_at(squad, index, squad.squad_anchor()))
	if _visibility_slots.has(index):
		return _visibility_slots[index]
	return slot_at(squad, index, squad.squad_anchor())


## Слот бойца при заданном центре построения (Юнит-2: проверка «дотянется ли
## центр до стены, не задев бойцов»; тесты сверяют позиции бойцов именно с ним).
## ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: yaw построения всегда 0 (см. slot_at_yaw).
func slot_at(squad, index: int, center: Vector3) -> Vector3:
	return slot_at_yaw(squad, index, center, 0.0)


## Слот бойца при заданном центре и yaw построения. yaw оставлен параметром для
## совместимости, но вызывающие передают 0: слоты не поворачиваются.
func slot_at_yaw(squad, index: int, center: Vector3, yaw: float) -> Vector3:
	_ensure_slots(squad)
	return slot_point_at(squad, slot_index_of(index), center, yaw)


## Точка слота с индексом slot_index при центре center и курсе yaw: смещение
## прижимается внутрь круга и уводится из стены. Круг направления не имеет,
## поэтому yaw = 0: смещения берутся в локальных осях круга без поворота.
func slot_point_at(squad, slot_index: int, center: Vector3, yaw: float) -> Vector3:
	var form_offset := offset(slot_index)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var slot := center + right * form_offset.x - forward * form_offset.y
	var delta := slot - center
	delta.y = 0.0
	var limit := maxf(squad.get_footprint_radius() - squad.CIRCLE_MARGIN, 0.3)
	if delta.length() > limit:
		slot = center + delta.normalized() * limit
	# СТЕНА: слот в непроходимой клетке уводим к ближайшей свободной в сторону
	# центра отряда (спираль по 8 соседям). Сдвиг — по сетке, без рейкастов.
	var cleared := _clear_slot_point(squad, slot, center)
	if cleared.is_equal_approx(slot):
		return slot
	# Сдвинутая клетка могла выйти за круг — прижимаем и, если снова стена,
	# ещё раз уводим из неё (двух проходов хватает: клетка 1 м, запас 0.2 м).
	var clamped := clamp_into_circle(squad, cleared)
	return _clear_slot_point(squad, clamped, center)


## Слот, попавший в blockMove-клетку, — к ближайшей свободной клетке в сторону
## центра отряда: кольца 1..SLOT_WALL_SEARCH_RINGS по 8 соседям, внутри кольца
## берём свободную клетку, ближайшую к центру.
func _clear_slot_point(squad, point: Vector3, center: Vector3) -> Vector3:
	var grid: GridData = squad.grid_data()
	if grid == null:
		return point
	var cell := grid.world_to_cell(point)
	if not grid.is_block_move(cell):
		return point
	var best := point
	var best_distance := INF
	for ring in range(1, squad.SLOT_WALL_SEARCH_RINGS + 1):
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var candidate: Vector2i = cell + Vector2i(dx, dy)
				if grid.is_block_move(candidate):
					continue
				var candidate_point := grid.cell_center(candidate)
				candidate_point.y = point.y
				var distance := _flat_distance(candidate_point, center)
				if distance < best_distance:
					best_distance = distance
					best = candidate_point
		if best_distance < INF:
			break
	return best


## Бойцы держат строй внутри круга: каждый ИДЁТ к своему слоту сам (Arrive),
## расталкивание — мягкая поправка к сдвигу, стены — по сетке. Жёсткой привязки
## «позиция = слот» нет: круг сдвинулся — боец догоняет свой слот.
##
## СХЕМА СКОРОСТИ (якорь отставших НЕ ждёт — догон целиком на бойце):
##   • боец ВНЕ круга — ×OUT_OF_CIRCLE_SPEED_FACTOR;
##   • боец ВНУТРИ круга и ещё не у слота — ×IN_CIRCLE_APPROACH_FACTOR;
##   • боец у своего слота — обычная скорость;
##   • поверх — личный разброс ±SOLDIER_SPEED_SPREAD и Arrive у слота.
## Боец, проведший вне круга больше OUT_OF_CIRCLE_TELEPORT_S, телепортируется на
## свой слот (позиция = слот): иначе прижатый стеной отстающий не догнал бы отряд.
func step_soldiers(squad, delta: float) -> void:
	_ensure_slots(squad)
	var positions: PackedVector3Array = squad.squad_positions()
	var facings: PackedFloat32Array = squad.squad_facings()
	# ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: yaw построения = 0. Бойцы разворачиваются сами —
	# в движении на свой слот, в стойке на цель (или в сторону последнего движения).
	var stand_yaw: float = squad.stand_facing_yaw()
	# МОРАЛЬ: скорость бойцов — базовая × множитель состояния (спринт ×2,
	# прижат/отступает ×0.1). Тот же множитель, что у якоря, — строй не рвётся.
	var base_speed: float = squad.get_effective_move_speed() * squad.CATCH_UP_FACTOR
	var turn := clampf(squad.SOLDIER_TURN_RATE * delta, 0.0, 1.0)
	var anchor: Vector3 = squad.squad_anchor()
	var circle_limit := maxf(squad.get_footprint_radius() - squad.CIRCLE_MARGIN, 0.3)
	# Раздача слотов ДО шагов: боец этого же кадра идёт уже к своему новому слоту.
	_update_slot_assignment(squad, squad.is_moving())
	# Позиции на начало кадра: нужны, если бойца прижало к стене и выйти не вышло.
	var before := positions.duplicate()
	for index in range(positions.size()):
		if not squad.soldier_alive(index):
			continue
		var current := positions[index]
		var slot := slot_for(squad, index)
		var to_slot := slot - current
		to_slot.y = 0.0
		var distance := to_slot.length()
		var direction := Vector3.ZERO
		if distance > 0.0001:
			direction = to_slot / distance
		# ВНЕ КРУГА: боец отстал от отделения — догоняет втрое быстрее.
		var outside := Vector2(current.x - anchor.x, current.z - anchor.z).length() > circle_limit
		var outside_time := _outside_time_of(index)
		# Забег за оружием ведёт бойца к телу ВНЕ круга своей механикой — телепорт
		# на слот его бы прервал, поэтому таймер вне круга здесь не считается.
		if _runs.has(index):
			_set_outside_time(index, 0.0)
			outside_time = 0.0
		elif outside:
			outside_time += delta
			if outside_time >= squad.OUT_OF_CIRCLE_TELEPORT_S:
				# ЗАСТРЯЛ ВНЕ КРУГА: появляется на СВОЁМ СЛОТЕ (позиция = слот).
				positions[index] = slot
				facings[index] = stand_yaw
				_set_outside_time(index, 0.0)
				continue
		else:
			outside_time = 0.0
		_set_outside_time(index, outside_time)
		var speed_factor := 1.0
		if outside:
			speed_factor = squad.OUT_OF_CIRCLE_SPEED_FACTOR
		elif distance > SOLDIER_AT_SLOT_EPSILON:
			# ВНУТРИ круга, но ещё идёт к своему слоту (перестроение на ходу).
			speed_factor = squad.IN_CIRCLE_APPROACH_FACTOR
		var speed := base_speed * _speed_mult_of(index) * speed_factor
		if _runs.has(index):
			speed *= squad.RUN_SPEED_FACTOR
		# Arrive: на подходе ближе SOLDIER_ARRIVE_RADIUS скорость падает
		# пропорционально остатку (минимум — чтобы дойти последние сантиметры).
		if distance < squad.SOLDIER_ARRIVE_RADIUS:
			speed *= maxf(distance / squad.SOLDIER_ARRIVE_RADIUS,
				squad.SOLDIER_ARRIVE_MIN_FACTOR)
		if distance <= SOLDIER_AT_SLOT_EPSILON:
			# Уже на месте: боец разворачивается САМ — к цели (или в сторону
			# последнего движения), а не «вместе с кругом».
			facings[index] = lerp_angle(facings[index], stand_yaw, turn)
			continue
		positions[index] = current + direction * minf(speed * delta, distance)
		facings[index] = lerp_angle(facings[index], yaw_from_direction(direction), turn)
	positions = _apply_separation(squad, positions, delta)
	for index in range(positions.size()):
		if not squad.soldier_alive(index):
			continue
		var previous := positions[index]
		if index < before.size():
			previous = before[index]
		# КЛАМП КРУГА — только в стойке и на забеге за оружием: идущий отряд
		# отставшего рывком не втаскивает, тот догоняет сам (и телепортируется,
		# если застрял вне круга дольше OUT_OF_CIRCLE_TELEPORT_S).
		var clamp_circle: bool = not squad.is_moving() or _runs.has(index)
		positions[index] = _settle_position(
			squad, positions[index], previous, clamp_circle)
	squad.set_squad_positions(positions)
	squad.set_squad_facings(facings)


## Допуск «боец уже у своего слота», м: ближе этого — скорость обычная.
const SOLDIER_AT_SLOT_EPSILON := 0.05


## Сколько секунд боец уже провёл вне круга (0 — внутри).
func _outside_time_of(index: int) -> float:
	if index >= 0 and index < _outside_time.size():
		return _outside_time[index]
	return 0.0


func _set_outside_time(index: int, value: float) -> void:
	if index < 0 or index >= _outside_time.size():
		return
	_outside_time[index] = value


## Раздача слотов: ОДИН раз при остановке отряда (переход «шёл → встал»). Отряд не
## имеет направления, слоты при движении не поворачиваются, поэтому триггера по
## смене курса здесь больше нет.
func _update_slot_assignment(squad, moving: bool) -> void:
	if moving:
		_was_moving = true
		_final_assign_pending = false
		return
	if _was_moving:
		# Путь кончился — одно финальное переназначение ближним.
		_final_assign_pending = true
	_was_moving = false
	if _final_assign_pending:
		_final_assign_pending = false
		_reassign_slots(squad)


## Жадная раздача «ближайший свободный слот»: все пары (боец, слот) сортируются
## по расстоянию, пары берутся по возрастанию, занятые боец/слот выпадают.
## Живые бойцы получают слоты погибших (их слоты свободны).
##
## После жадного прохода идёт ОГРАНИЧЕННОЕ парное улучшение (2-opt): у чистого
## жадного на остановке мог возникать каскад — один боец уезжал на слот на
## противоположной стороне круга. Обмен слотами двух бойцов принимается, если
## сумма расстояний уменьшается, поэтому раздача остаётся «ближней» и каскадов не
## даёт. Число проходов — PAIR_SWAP_PASSES, то есть расчёт детерминирован и
## ограничен по времени.
func _reassign_slots(squad) -> void:
	_ensure_slots(squad)
	var count: int = squad.get_soldier_count()
	if count <= 0 or _offsets.is_empty():
		return
	var positions: PackedVector3Array = squad.squad_positions()
	var center: Vector3 = squad.squad_anchor()
	var pairs: Array = []
	var cost: Dictionary = {}
	var alive: Array = []
	for index in range(count):
		if not squad.soldier_alive(index):
			continue
		alive.append(index)
		var point: Vector3 = center
		if index < positions.size():
			point = positions[index]
		for slot_index in range(_offsets.size()):
			var pair_cost := _flat_distance(
				point, slot_point_at(squad, slot_index, center, 0.0))
			cost[Vector2i(index, slot_index)] = pair_cost
			pairs.append([pair_cost, index, slot_index])
	if pairs.is_empty():
		return
	pairs.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var taken_soldiers: Dictionary = {}
	var taken_slots: Dictionary = {}
	for pair in pairs:
		var soldier := int(pair[1])
		var slot := int(pair[2])
		if taken_soldiers.has(soldier) or taken_slots.has(slot):
			continue
		taken_soldiers[soldier] = true
		taken_slots[slot] = true
		_slot_of[soldier] = slot
	# Парное улучшение: меняем слоты бойцов, если суммарная цена падает.
	for _pass in range(PAIR_SWAP_PASSES):
		var improved := false
		for first in range(alive.size()):
			for second in range(first + 1, alive.size()):
				var a := int(alive[first])
				var b := int(alive[second])
				var slot_a := _slot_of[a]
				var slot_b := _slot_of[b]
				if slot_a == slot_b:
					continue
				var before := float(cost[Vector2i(a, slot_a)]) + float(cost[Vector2i(b, slot_b)])
				var after := float(cost[Vector2i(a, slot_b)]) + float(cost[Vector2i(b, slot_a)])
				if after < before - PAIR_SWAP_EPSILON:
					_slot_of[a] = slot_b
					_slot_of[b] = slot_a
					improved = true
		if not improved:
			break


## Separation: мягкая поправка к сдвигу за кадр для пар бойцов ОДНОГО отряда,
## сблизившихся ближе SOLDIER_SEPARATION_DISTANCE. Сила падает с расстоянием,
## поправка делится пополам между парой и ограничена
## SOLDIER_SEPARATION_MAX_STEP на бойца за кадр. Мёртвых не двигает.
## Возвращает тот же (поправленный) массив — вызывающий сохраняет его отряду.
func _apply_separation(squad, positions: PackedVector3Array, delta: float) \
		-> PackedVector3Array:
	var count := positions.size()
	if count < 2:
		return positions
	var limit: float = squad.SOLDIER_SEPARATION_DISTANCE
	var fraction := minf(squad.SOLDIER_SEPARATION_RATE * delta, 1.0)
	var max_step: float = squad.SOLDIER_SEPARATION_MAX_STEP
	var shifts := PackedVector3Array()
	shifts.resize(count)
	for index in range(count):
		shifts[index] = Vector3.ZERO
	for i in range(count):
		if not squad.soldier_alive(i):
			continue
		for j in range(i + 1, count):
			if not squad.soldier_alive(j):
				continue
			var between := Vector3(
				positions[i].x - positions[j].x, 0.0, positions[i].z - positions[j].z)
			var distance := between.length()
			if distance >= limit:
				continue
			var direction := Vector3.ZERO
			if distance > 0.0001:
				direction = between / distance
			else:
				# Точно в одной точке: разводим детерминированно, по индексам.
				var angle := float((i * 7 + j * 13) % 360) * PI / 180.0
				direction = Vector3(cos(angle), 0.0, sin(angle))
			var push := direction * ((limit - distance) * 0.5 * fraction)
			shifts[i] += push
			shifts[j] -= push
	for index in range(count):
		if not squad.soldier_alive(index):
			continue
		var shift := shifts[index]
		if shift.length() > max_step:
			shift = shift.normalized() * max_step
		positions[index] = positions[index] + shift
	return positions


## Расталкивание уже применено в step_soldiers (шаг и separation — один кадр
## одного расчёта). Хук оставлен: отряд зовёт его в общем порядке тика.
func separate_soldiers(_squad) -> void:
	return


# ==========================================================================
# ПЕРЕСТРОЕНИЕ ПО ВИДИМОСТИ (ПРИКАЗ «МАКСИМАЛЬНАЯ МОЩЬ»)
# ==========================================================================

## Точки-кандидаты вокруг якоря для перестроения по видимости: концентрические
## кольца радиусов в долях лимита круга (снаружи внутрь), по CANDIDATE_ANGLES
## направлений в кольце — 3 кольца × 8 = 24 точки.
const VISIBILITY_CANDIDATE_RINGS: Array[float] = [0.95, 0.6, 0.3]
## Направлений (точек) в каждом кольце кандидатов.
const VISIBILITY_CANDIDATE_ANGLES := 8

## Перестроение по видимости: бойцы, которым линия до цели ЗАКРЫТА, получают
## слоты внутри круга, из которых линия до ближайшего живого бойца цели чиста.
## Перебор точек-кандидатов вокруг якоря (кольца радиусов × 8 направлений), для
## каждого «слепого» бойца — ПЕРВАЯ точка с чистой линией; слот занимает один
## боец (занятые точки из раздачи выпадают). Видимость считается по сетке через
## механику огня (fire.is_soldier_visible_from / nearest_alive_soldier_index) —
## рейкастов и PhysicsServer нет. Зовётся ОДИН раз при прибытии приказа.
func reform_by_visibility(squad, target, fire) -> void:
	_ensure_slots(squad)
	_visibility_slots.clear()
	if target == null or not is_instance_valid(target):
		return
	if fire == null or not target.has_alive_soldiers():
		return
	var grid: GridData = squad.grid_data()
	if grid == null:
		# Стены не заданы (headless без сетки) — линия всегда чиста, менять нечего.
		return
	var count: int = squad.get_soldier_count()
	var center: Vector3 = squad.squad_anchor()
	var positions: PackedVector3Array = squad.squad_positions()
	var candidates := _visibility_candidates(squad, center, 0.0)
	if candidates.is_empty():
		return
	# Видимость КАНДИДАТА считается ОДИН раз (24 проверки линии на весь пересчёт,
	# а не 24 × число слепых): линия по сетке — самая дорогая операция, а
	# пересчёт идёт в кадре и на слабом CPU заметен.
	var visible: Array[Vector3] = []
	for candidate in candidates:
		if _sees_target(squad, target, fire, candidate):
			visible.append(candidate)
	if visible.is_empty():
		return
	var taken: Dictionary = {}
	# Слепые бойцы — те, из чьей позиции НИ ОДИН живой боец цели не виден.
	for index in range(count):
		if not squad.soldier_alive(index):
			continue
		var point: Vector3 = center
		if index < positions.size():
			point = positions[index]
		if _sees_target(squad, target, fire, point):
			continue
		for candidate in visible:
			if taken.has(candidate):
				continue
			taken[candidate] = true
			_visibility_slots[index] = candidate
			break


## Виден ли из точки point хотя бы один живой боец цели (через механику огня:
## view_radius + чистая линия по сетке).
func _sees_target(squad, target, fire, point: Vector3) -> bool:
	var victim: int = fire.nearest_alive_soldier_index(squad, target, point)
	if victim < 0:
		return false
	return bool(fire.is_soldier_visible_from(squad, target, victim, point))


## Точки-кандидаты для перестроения: кольца радиусов (снаружи внутрь) × 8
## направлений; точка прижимается внутрь круга и уводится из blockMove-клетки.
func _visibility_candidates(squad, center: Vector3, yaw: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var limit := maxf(squad.get_footprint_radius() - squad.CIRCLE_MARGIN, 0.3)
	for ring in VISIBILITY_CANDIDATE_RINGS:
		for step in range(VISIBILITY_CANDIDATE_ANGLES):
			var angle := TAU * float(step) / float(VISIBILITY_CANDIDATE_ANGLES) + yaw
			var offset := Vector3(cos(angle), 0.0, sin(angle)) * (limit * float(ring))
			var point := center + offset
			var clamped := clamp_into_circle(squad, point)
			result.append(_clear_slot_point(squad, clamped, center))
	return result


## Перестроение по видимости уже дало слоты (тест/отладка).
func visibility_slots() -> Dictionary:
	return _visibility_slots.duplicate()


## Снять слоты перестроения по видимости (новый приказ движения / СТОП):
## бойцы возвращаются к обычной раздаче ближним.
func clear_visibility_slots() -> void:
	_visibility_slots.clear()


## Позиция бойца после шага: прижать внутрь круга (clamp_circle — только в стойке
## и на забеге за оружием; идущий отряд отставшего не втаскивает) и не пустить в
## blockMove-клетку. Попал в стену — отталкивание от центров задетых клеток
## (сэмплы 4–6 направлений на 0.5–1 м); выйти не удалось — остаёмся на прежнем
## месте (инвариант стен).
func _settle_position(squad, point: Vector3, previous: Vector3,
		clamp_circle: bool = true) -> Vector3:
	var clamped := point if not clamp_circle else clamp_into_circle(squad, point)
	var grid: GridData = squad.grid_data()
	if grid == null:
		return clamped
	if not grid.is_block_move(grid.world_to_cell(clamped)):
		return clamped
	var probe := clamped
	for _iteration in range(squad.SOLDIER_WALL_PROBE_ITERATIONS):
		var push := Vector3.ZERO
		var hits := 0
		for direction in WALL_PROBE_DIRECTIONS:
			for distance in squad.SOLDIER_WALL_PROBE_DISTANCES:
				var sample: Vector3 = probe + direction * float(distance)
				var cell := grid.world_to_cell(sample)
				if not grid.is_block_move(cell):
					continue
				var cell_center := grid.cell_center(cell)
				var away := Vector3(probe.x - cell_center.x, 0.0, probe.z - cell_center.z)
				if away.length() < 0.0001:
					away = -direction
				push += away.normalized()
				hits += 1
		if hits == 0:
			break
		var stepped: Vector3 = probe + push.normalized() * squad.SOLDIER_WALL_PUSH_STEP
		probe = stepped if not clamp_circle else clamp_into_circle(squad, stepped)
		if not grid.is_block_move(grid.world_to_cell(probe)):
			return probe
	# Стена не отпустила: остаёмся на прежнем (свободном) месте.
	var fallback := previous if not clamp_circle else clamp_into_circle(squad, previous)
	if not grid.is_block_move(grid.world_to_cell(fallback)):
		return fallback
	return probe


## Дошёл ли боец до точки (допуск на точность движения).
func _at_slot(positions: PackedVector3Array, index: int, slot: Vector3) -> bool:
	if index >= positions.size():
		return false
	var point := positions[index]
	return Vector2(point.x - slot.x, point.z - slot.z).length() <= 0.25


## Прижать точку внутрь круга отделения. Единая точка контроля инварианта
## «боец всегда внутри круга».
func clamp_into_circle(squad, point: Vector3) -> Vector3:
	var anchor: Vector3 = squad.squad_anchor()
	var limit := maxf(squad.get_footprint_radius() - squad.CIRCLE_MARGIN, 0.3)
	var delta := Vector3(point.x - anchor.x, 0.0, point.z - anchor.z)
	var distance := delta.length()
	if distance <= limit:
		return point
	return anchor + delta / distance * limit


## Направление (XZ) -> yaw так, чтобы forward = (-sin yaw, 0, -cos yaw).
static func yaw_from_direction(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


# ==========================================================================
# ПРОВЕРКА ПОСТРОЕНИЯ У СТЕН (Юнит-2)
# ==========================================================================

## Юнит-2: свободно ли построение (все живые бойцы) при центре в точке center.
## Проверяются позиции бойцов, а не клиренс всего круга.
func formation_clear_of_walls(squad, center: Vector3) -> bool:
	var grid: GridData = squad.grid_data()
	if grid == null:
		return true
	for index in range(squad.get_soldier_count()):
		if not squad.soldier_alive(index):
			continue
		if not point_clear_for_soldier(squad, slot_at(squad, index, center)):
			return false
	return true


## Юнит-2: не попадает ли боец (габарит ≈ SOLDIER_WALL_MARGIN) в blockMove.
## Проверяем саму точку и четыре смещения на габарит — этого достаточно при
## клетке 1 м и запасе 0,2 м.
func point_clear_for_soldier(squad, point: Vector3) -> bool:
	var grid: GridData = squad.grid_data()
	if grid == null:
		return true
	var margin: float = squad.SOLDIER_WALL_MARGIN
	if grid.is_block_move(grid.world_to_cell(point)):
		return false
	if grid.is_block_move(grid.world_to_cell(point + Vector3(margin, 0.0, 0.0))):
		return false
	if grid.is_block_move(grid.world_to_cell(point - Vector3(margin, 0.0, 0.0))):
		return false
	if grid.is_block_move(grid.world_to_cell(point + Vector3(0.0, 0.0, margin))):
		return false
	if grid.is_block_move(grid.world_to_cell(point - Vector3(0.0, 0.0, margin))):
		return false
	return true


# ==========================================================================
# ЗАБЕГ ЗА ОРУЖИЕМ ПОГИБШЕГО
# ==========================================================================

## Начать забег бойца к телу (точка — место гибели носителя спецоружия).
func start_run(squad, index: int, point: Vector3) -> void:
	_runs[index] = {
		"point": clamp_into_circle(squad, point),
		"phase": RUN_TO_BODY,
		"timer": 0.0,
	}


## Тик забегов за оружием: к телу → пауза PICKUP_PAUSE → назад в строй.
func tick_pickup_run(squad, delta: float) -> void:
	if _runs.is_empty():
		return
	# Отряд получил приказ движения — все забеги отменяются (оружие остаётся
	# у нового носителя).
	if squad.is_moving():
		cancel_pickup_run(squad, "отряд движется")
		return
	var positions: PackedVector3Array = squad.squad_positions()
	var pause: float = squad.PICKUP_PAUSE
	for index in _runs.keys():
		# Носитель погиб по пути — забег теряет смысл.
		if not squad.soldier_alive(index):
			_runs.erase(index)
			continue
		var run: Dictionary = _runs[index]
		var point: Vector3 = run.get("point", squad.squad_anchor())
		var phase := int(run.get("phase", RUN_TO_BODY))
		match phase:
			RUN_TO_BODY:
				if _flat_distance(positions[index], point) <= 0.6:
					run["phase"] = RUN_WAIT
					run["timer"] = pause
			RUN_WAIT:
				run["timer"] = float(run.get("timer", pause)) - delta
				if float(run["timer"]) <= 0.0:
					run["phase"] = RUN_RETURN
			RUN_RETURN:
				if _flat_distance(positions[index], slot_at(squad, index, squad.squad_anchor())) \
						<= squad.ARRIVAL_EPSILON + 0.2:
					_runs.erase(index)
					continue
		_runs[index] = run


## Отменить забеги: бойцы возвращаются в строй (оружие остаётся у нового
## носителя).
func cancel_pickup_run(squad, reason: String = "") -> void:
	if _runs.is_empty():
		return
	if reason != "":
		print("[ЮНИТ-1] '%s': забег за оружием отменён (%s)" % [squad.squad_id, reason])
	_runs.clear()


## Есть ли незавершённый забег за оружием.
func has_runs() -> bool:
	return not _runs.is_empty()


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
