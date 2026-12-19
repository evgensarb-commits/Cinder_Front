class_name InfantryFormation
extends RefCounted
## МЕХАНИКА ПОСТРОЕНИЯ И ЗАБЕГА ЗА ОРУЖИЕМ (Стадия 1) — вынесена из
## infantry_squad.gd.
##
## Здесь: слоты и паттерн рассадки бойцов, шаги бойцов к слоту, прижатие внутрь
## круга, проверка построения у стены, забег к телу за оружием (фазы RUN_*).
## БОЙЦЫ ЖЁСТКО ПРИВЯЗАНЫ К СВОИМ СЛОТАМ ВНУТРИ КРУГА и при движении отряда едут
## вместе с ним как единое целое: позиция бойца каждый кадр — ровно
## slot_at(центр, yaw). Круг сдвинулся — бойцы сдвинулись; круг довернулся —
## бойцы довернулись, каждый на своём месте. Никто никого не догоняет, клампа при
## движении нет. Заранее рассчитанных «финальных мест» у цели больше нет: при
## изломе маршрута бойцы не перебегают на другую сторону круга, а поворачиваются
## вместе с ним (плавный доворот yaw делает отряд, см. SQUAD_TURN_RATE).
##
## Бойцы внутри отряда не имеют собственной коллизии друг с другом: они
## проходят друг сквозь друга. Поэтому никакого расталкивания и обхода соседей
## нет — каждый боец идёт прямо к своей точке.
##
## Механика НЕ создаёт узлов и НЕ зависит от дерева сцены. Состояние отряда
## читается через публичные доступы InfantrySquad (squad_positions(),
## squad_facings(), soldiers_data(), squad_anchor(), formation_yaw(), ...).
##
## Параметр squad — БЕЗ аннотации типа: InfantrySquad держит InfantryFormation
## как тип поля, поэтому типизированный параметр замкнул бы разбор классов.
## Константы геометрии берутся у отряда (squad.SOLDIER_SIZE и т.п.) — единый
## источник, без дублирования чисел.

## Фазы забега за оружием погибшего.
const RUN_TO_BODY := 0
const RUN_WAIT := 1
const RUN_RETURN := 2


# ==========================================================================
# ПАТТЕРН РАССАДКИ
# ==========================================================================

## Смещения бойцов внутри круга (по индексу бойца), м.
var _offsets: Array[Vector2] = []
## Забеги за оружием: индекс бойца -> {"point": Vector3, "phase": int, "timer": float}.
var _runs: Dictionary = {}


## Построить случайный, но РАВНОМЕРНЫЙ паттерн внутри круга («best candidate»).
## Детерминированно: seed от squad_id + имя узла (два отряда одного типа стоят
## по-разному, повторный расчёт для того же узла — тот же результат).
func setup(squad) -> void:
	_offsets.clear()
	var count: int = squad.get_soldier_count()
	if count <= 0:
		return

	var soldier_size: Vector3 = squad.SOLDIER_SIZE
	var circle_margin: float = squad.CIRCLE_MARGIN
	var separation: float = squad.SOLDIER_SEPARATION
	var candidates: int = squad.SCATTER_CANDIDATES
	var footprint_radius: float = squad.get_footprint_radius()

	var soldier_radius := Vector2(soldier_size.x, soldier_size.z).length() * 0.5
	var limit := maxf(footprint_radius - circle_margin - soldier_radius, 0.35)
	var min_gap := minf(separation, limit * 0.9)

	var rng := RandomNumberGenerator.new()
	rng.seed = squad.formation_seed()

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

	_offsets = placed


## Смещение бойца внутри круга.
func offset(index: int) -> Vector2:
	if index >= 0 and index < _offsets.size():
		return _offsets[index]
	return Vector2.ZERO


# ==========================================================================
# СЛОТЫ И ШАГИ БОЙЦОВ
# ==========================================================================

## Слот бойца в строю, гарантированно приведённый внутрь круга отделения.
## Приоритеты:
##   1) забег за оружием — точка тела (фазы RUN_TO_BODY/RUN_WAIT; отряд стоит);
##   2) всё остальное (в том числе ДВИЖЕНИЕ отряда) — текущий слот по центру и
##      текущему yaw (slot_at): боец жёстко привязан к месту в круге и едет
##      вместе с ним.
func slot_for(squad, index: int) -> Vector3:
	if _runs.has(index):
		var run: Dictionary = _runs[index]
		if int(run.get("phase", RUN_TO_BODY)) != RUN_RETURN:
			return run.get("point", slot_at(squad, index, squad.squad_anchor()))
	return slot_at(squad, index, squad.squad_anchor())


## Слот бойца при заданном центре построения (Юнит-2: проверка «дотянется ли
## центр до стены, не задев бойцов»).
func slot_at(squad, index: int, center: Vector3) -> Vector3:
	return slot_at_yaw(squad, index, center, squad.formation_yaw())


## Слот бойца при заданном центре и yaw построения.
func slot_at_yaw(squad, index: int, center: Vector3, yaw: float) -> Vector3:
	var form_offset := offset(index)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var slot := center + right * form_offset.x - forward * form_offset.y
	var delta := slot - center
	delta.y = 0.0
	var limit := maxf(squad.get_footprint_radius() - squad.CIRCLE_MARGIN, 0.3)
	if delta.length() > limit:
		slot = center + delta.normalized() * limit
	return slot


## Бойцы держат строй внутри круга.
## Бойцы не имеют собственной коллизии и проходят друг сквозь друга, поэтому
## каждый боец движется прямо к своей точке — без обхода соседей.
##
## ДВИЖЕНИЕ отряда (squad.is_moving()): боец СТАВИТСЯ РОВНО В СВОЙ СЛОТ
## относительно текущего центра и yaw — ни шага со скоростью, ни клампа. За кадр
## боец смещается ровно настолько, насколько сместился/повернулся круг, поэтому
## отряд едет единым целым. Ориентация доворачивается к направлению движения
## круга с SOLDIER_TURN_RATE.
##
## СТОЙКА (нет пути): как раньше — боец идёт к slot_at со скоростью base_speed и
## прижимается clamp_into_circle; нужно для возврата в строй и забега за оружием.
func step_soldiers(squad, delta: float) -> void:
	var positions: PackedVector3Array = squad.squad_positions()
	var facings: PackedFloat32Array = squad.squad_facings()
	var anchor: Vector3 = squad.squad_anchor()
	var yaw: float = squad.formation_yaw()
	var base_speed: float = squad.get_move_speed() * squad.CATCH_UP_FACTOR
	var turn := clampf(squad.SOLDIER_TURN_RATE * delta, 0.0, 1.0)
	var moving: bool = squad.is_moving()
	for index in range(positions.size()):
		if not squad.soldier_alive(index):
			continue
		var current := positions[index]
		if moving:
			# Жёсткая привязка: боец — часть круга, а не самостоятельная единица.
			# Место берём НАПРЯМУЮ (slot_at), без забега за оружием: при приказе
			# движения забег уже отменён (cancel_pickup_run).
			positions[index] = slot_at(squad, index, anchor)
			facings[index] = lerp_angle(facings[index], yaw, turn)
			continue
		var slot := slot_for(squad, index)
		var to_slot := slot - current
		to_slot.y = 0.0
		var distance := to_slot.length()
		if distance <= 0.02:
			facings[index] = lerp_angle(facings[index], yaw, turn)
			continue
		var direction := to_slot / distance
		var speed := base_speed
		if _runs.has(index):
			speed *= squad.RUN_SPEED_FACTOR
		var next_position := current + direction * minf(speed * delta, distance)
		# ИНВАРИАНТ: боец НИКОГДА не выходит за круг отделения.
		positions[index] = clamp_into_circle(squad, next_position)
		facings[index] = lerp_angle(facings[index], yaw_from_direction(direction), turn)
	squad.set_squad_positions(positions)
	squad.set_squad_facings(facings)


## Расталкивания нет: бойцы не имеют собственной коллизии и проходят друг
## сквозь друга. Функция оставлена как пустая заглушка — её вызывает отряд.
func separate_soldiers(_squad) -> void:
	return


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
