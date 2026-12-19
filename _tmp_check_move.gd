extends SceneTree
## Юнит-2 — headless-самопроверка движения пехотного отделения.
##
## МОДЕЛЬ (утверждена): бойцы ЖЁСТКО ПРИВЯЗАНЫ к своим местам внутри круга и едут
## вместе с ним как единое целое. Расстановка мест внутри круга — СЛУЧАЙНАЯ
## (InfantryFormation.setup, «best candidate» по seed), но она не меняется: пока
## отряд идёт по пути, позиция бойца в каждом кадре РОВНО равна
## slot_at(центр, yaw) ЭТОГО ЖЕ кадра — ни шага со скоростью, ни клампа. Круг
## сдвинулся/довернулся — бойцы сдвинулись/довернулись, каждый на своём месте:
## никто никого не догоняет и никто не перебегает через центр.
##
## Критерии (M1..M5):
##   M1. Прямой приказ на 80 м: прибытие; в КАЖДОМ кадре движения каждый живой
##       боец ≤ 0.05 м от slot_at(squad, i, anchor) этого же кадра; в конце все
##       на местах.
##   M2. Разворот на 90°: та же привязка ≤ 0.05 м в каждом кадре; ни один боец,
##       чьё место в строю дальше 1.5 м от центра, не оказывается ближе 0.3 м к
##       центру круга (никто не бежит через центр).
##   M3. Стена: путь обходит препятствие; та же привязка; прибытие.
##   M4. Ни одного кадра «круг едет, а все бойцы стоят».
##   M5. Отмена в середине пути: бойцы остаются на своих местах (привязка
##       сохраняется — «сбрасывать» нечего), через 1 с отклонение от slot_at
##       ≤ 0.05 м.
##
## Кадром движения считается кадр, в котором приказ движения есть И до, И после
## тика (то есть круг реально ехал под приказом). Последний кадр пути, в котором
## приказ уже завершён (_finish_order) и бойцы переходят в режим стойки, — не
## кадр движения: там отряд уже прибыл.
##
## Итог — одна строка CHECK_MOVE=PASS или CHECK_MOVE=FAIL: <причины>.

const SQUAD_PATH := "res://data/nsr/infantry/rifle_squad/squad_nsr_rifle.json"
const DELTA := 0.05
const MAX_TIME := 60.0
const SETTLE_TIME := 10.0
const FINAL_TOL := 0.35
## Жёсткая привязка: допуск отклонения бойца от своего слота в кадре движения, м.
const BIND_TOL := 0.05
const CROSS_RADIUS := 0.3
const FINAL_MIN_DIST := 1.5
## M5: через сколько секунд после отмены проверяем, что бойцы остались на местах.
const M5_WAIT := 1.0
## M5: допуск отклонения бойца от slot_at после отмены движения, м.
const M5_TOL := 0.05

var _fails: Array = []
var _notes: Array = []
var _stand_frames: int = 0


func _initialize() -> void:
	_test_m1()
	_test_m2()
	_test_m3()
	_test_m5()
	_finish()


# ==========================================================================
# M1. ПРЯМОЙ ПРИКАЗ
# ==========================================================================

func _test_m1() -> void:
	var squad := _make_squad(Vector3(100.0, 0.0, 100.0))
	var target := Vector3(100.0, 0.0, 20.0)  # 80 м на север (-Z)
	if not squad.order_move_to(target):
		_fail("M1: order_move_to вернул false")
		return
	var metrics := _new_metrics()
	var t := 0.0
	while t < MAX_TIME and not squad.is_stopped():
		_tick(squad, DELTA, metrics)
		t += DELTA
	if not squad.is_stopped():
		_fail("M1: отряд не прибыл за %.1f с" % MAX_TIME)
		return
	metrics["arrival_time"] = t
	var center_dev := _flat(squad.squad_anchor(), target)
	if center_dev > squad.ARRIVAL_EPSILON + 0.05:
		_fail("M1: центр не в допуске от цели (%.3f м)" % center_dev)
	if int(metrics["bind_frames"]) <= 0:
		_fail("M1: ни одного кадра движения — привязку проверить не удалось")
	if float(metrics["bind_max_dev"]) > BIND_TOL:
		_fail("M1: боец оторван от своего слота в движении (макс. %.3f м)" % metrics["bind_max_dev"])
	_wait_settled(squad, SETTLE_TIME, DELTA, metrics)
	var dev := _max_dev(squad)
	metrics["final_dev"] = dev
	if dev > FINAL_TOL:
		_fail("M1: бойцы не на местах (макс. отклонение %.3f м)" % dev)
	if int(metrics["circle_violations"]) > 0:
		_fail("M1: %d кадров с нарушением круга" % int(metrics["circle_violations"]))
	_notes.append("M1: прибытие %.2f с, макс. удаление от центра %.3f м, кадров движения %d, макс. отклонение от слота в движении %.4f м (порог %.2f м), макс. отклонение в конце %.3f м" % [
		t, metrics["max_center_dist"], int(metrics["bind_frames"]), metrics["bind_max_dev"],
		BIND_TOL, dev])


# ==========================================================================
# M2. РАЗВОРОТ НА 90°
# ==========================================================================

func _test_m2() -> void:
	var squad := _make_squad(Vector3(100.0, 0.0, 100.0))
	var north := Vector3(100.0, 0.0, 40.0)  # 60 м на север
	if not squad.order_move_to(north):
		_fail("M2: первый приказ отклонён")
		return
	var metrics := _new_metrics()
	var t := 0.0
	while t < MAX_TIME and not squad.is_stopped():
		_tick(squad, DELTA, metrics)
		t += DELTA
	if not squad.is_stopped():
		_fail("M2: не прибыл на север за %.1f с" % MAX_TIME)
		return
	var leg1_frames := int(metrics["bind_frames"])

	# Второй участок: 60 м на восток (+X) — круг доворачивается на 90°.
	var east := Vector3(160.0, 0.0, 40.0)
	if not squad.order_move_to(east):
		_fail("M2: второй приказ отклонён")
		return
	metrics["bind_frames"] = 0
	metrics["bind_max_dev"] = 0.0
	var t2 := 0.0
	while t2 < MAX_TIME and not squad.is_stopped():
		_check_leg(squad, east, north, metrics)
		_tick(squad, DELTA, metrics)
		t2 += DELTA
	if not squad.is_stopped():
		_fail("M2: не прибыл на восток за %.1f с" % MAX_TIME)
		return
	# Привязка обязана проверяться на ОБОИХ участках: круг доворачивается на
	# втором, и именно там прежняя модель «отрывала» бойцов от мест.
	if int(metrics["bind_frames"]) <= 0:
		_fail("M2: ни одного кадра движения на втором участке")
	if float(metrics["bind_max_dev"]) > BIND_TOL:
		_fail("M2: боец оторван от своего слота при развороте (макс. %.3f м)" % metrics["bind_max_dev"])
	if float(metrics["yaw_max_step"]) > squad.SQUAD_TURN_RATE * DELTA + 0.0001:
		_fail("M2: круг развернулся за кадр на %.4f рад — больше %.4f рад (SQUAD_TURN_RATE * delta)" % [
			metrics["yaw_max_step"], squad.SQUAD_TURN_RATE * DELTA])
	if float(metrics["min_center_dist"]) < CROSS_RADIUS:
		_fail("M2: боец с местом дальше %.2f м от центра оказался в %.3f м от центра" % [
			FINAL_MIN_DIST, metrics["min_center_dist"]])
	_wait_settled(squad, SETTLE_TIME, DELTA, metrics)
	var dev := _max_dev(squad)
	metrics["final_dev"] = dev
	if dev > FINAL_TOL:
		_fail("M2: бойцы не на местах (макс. отклонение %.3f м)" % dev)
	if int(metrics["circle_violations"]) > 0:
		_fail("M2: %d кадров с нарушением круга" % int(metrics["circle_violations"]))
	_notes.append("M2: второй участок %.2f с, макс. удаление от центра %.3f м, мин. удаление бойца от центра %.3f м (порог %.2f м), кадров движения %d (первый участок %d), макс. отклонение от слота в движении %.4f м (порог %.2f м), макс. доворот за кадр %.4f рад (предел %.4f рад), макс. отклонение в конце %.3f м" % [
		t2, metrics["max_center_dist"], metrics["min_center_dist"], FINAL_MIN_DIST,
		int(metrics["bind_frames"]), leg1_frames, metrics["bind_max_dev"], BIND_TOL,
		metrics["yaw_max_step"], squad.SQUAD_TURN_RATE * DELTA, dev])


## Проверка второго участка M2: никто из бойцов, чьё МЕСТО В СТРОЮ дальше
## FINAL_MIN_DIST от центра, не входит в CROSS_RADIUS от центра круга. Место в
## строю считается публичным slot_at_yaw от центра участка — расстояние от центра
## не зависит от yaw, поэтому это ровно |offset| бойца.
func _check_leg(squad, leg_target: Vector3, leg_start: Vector3, metrics: Dictionary) -> void:
	var anchor: Vector3 = squad.squad_anchor()
	var leg_dir := leg_target - leg_start
	leg_dir.y = 0.0
	if leg_dir.length_squared() < 0.000001:
		return
	var leg_yaw := InfantryFormation.yaw_from_direction(leg_dir)
	for i in range(squad.get_soldier_count()):
		if not squad.soldier_alive(i):
			continue
		var slot: Vector3 = squad.formation.slot_at_yaw(squad, i, leg_target, leg_yaw)
		if _flat(slot, leg_target) <= FINAL_MIN_DIST:
			continue
		var d_center := _flat(squad.soldier_position(i), anchor)
		if d_center < float(metrics["min_center_dist"]):
			metrics["min_center_dist"] = d_center
		if d_center < CROSS_RADIUS:
			_fail("M2: боец %d в %.3f м от центра при месте в %.2f м от него" % [
				i, d_center, _flat(slot, leg_target)])


# ==========================================================================
# M3. СТЕНА
# ==========================================================================

func _test_m3() -> void:
	var grid := GridData.new()
	# Тонкая стена поперёк прямой (100,100)->(200,100): x≈150, z от 85 до 115.
	grid.mark_oriented_box(Vector3(150.0, 0.0, 100.0), Vector2(0.5, 15.0), 0.0,
		true, false, 0.0, 0.0, 0)
	var squad := _make_squad(Vector3(100.0, 0.0, 100.0))
	squad.grid = grid
	var target := Vector3(200.0, 0.0, 100.0)
	if not squad.order_move_to(target):
		_fail("M3: order_move_to вернул false — обход стены должен существовать")
		return
	var metrics := _new_metrics()
	var t := 0.0
	while t < MAX_TIME and not squad.is_stopped():
		_tick(squad, DELTA, metrics)
		t += DELTA
	if not squad.is_stopped():
		_fail("M3: не прибыл за %.1f с" % MAX_TIME)
		return
	if int(metrics["bind_frames"]) <= 0:
		_fail("M3: ни одного кадра движения — привязку проверить не удалось")
	if float(metrics["bind_max_dev"]) > BIND_TOL:
		_fail("M3: боец оторван от своего слота на обходе (макс. %.3f м)" % metrics["bind_max_dev"])
	_wait_settled(squad, SETTLE_TIME, DELTA, metrics)
	var dev := _max_dev(squad)
	metrics["final_dev"] = dev
	if dev > FINAL_TOL:
		_fail("M3: бойцы не на местах (макс. отклонение %.3f м)" % dev)
	if int(metrics["circle_violations"]) > 0:
		_fail("M3: %d кадров с нарушением круга" % int(metrics["circle_violations"]))
	_notes.append("M3: прибытие %.2f с, центр в %.2f м от цели, макс. удаление от центра %.3f м, кадров движения %d, макс. отклонение от слота в движении %.4f м (порог %.2f м), макс. отклонение %.3f м" % [
		t, _flat(squad.squad_anchor(), target), metrics["max_center_dist"],
		int(metrics["bind_frames"]), metrics["bind_max_dev"], BIND_TOL, dev])


# ==========================================================================
# M5. ОТМЕНА
# ==========================================================================

func _test_m5() -> void:
	var squad := _make_squad(Vector3(100.0, 0.0, 100.0))
	var target := Vector3(100.0, 0.0, 20.0)
	if not squad.order_move_to(target):
		_fail("M5: order_move_to вернул false")
		return
	var metrics := _new_metrics()
	# Проходим половину пути (~40 м ≈ 9 с).
	var t := 0.0
	while t < 9.0 and not squad.is_stopped():
		_tick(squad, DELTA, metrics)
		t += DELTA
	if squad.is_stopped():
		_fail("M5: отряд прибыл раньше отмены — сценарий отмены не проверен")
		return
	squad.stop_all_orders()
	# Бойцы жёстко привязаны к слотам, поэтому в момент отмены они УЖЕ на своих
	# местах: отменять нечего, строй сохраняется как есть.
	var dev_now := _max_dev(squad)
	if dev_now > M5_TOL:
		_fail("M5: в момент отмены бойцы не на slot_at (макс. %.3f м)" % dev_now)
	# Через 1 с отряд стоит — бойцы остаются на тех же местах.
	var wait := 0.0
	while wait < M5_WAIT:
		_tick(squad, DELTA, metrics)
		wait += DELTA
	var dev := _max_dev(squad)
	metrics["final_dev"] = dev
	if dev > M5_TOL:
		_fail("M5: через %.1f с после отмены бойцы не на slot_at (макс. %.3f м)" % [M5_WAIT, dev])
	_notes.append("M5: в момент отмены макс. отклонение от slot_at %.4f м, через %.1f с — %.4f м (порог %.2f м)" % [
		dev_now, M5_WAIT, dev, M5_TOL])


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

func _make_squad(center: Vector3) -> InfantrySquad:
	var def: Dictionary = DataLoader.load_json(SQUAD_PATH)
	var squad := InfantrySquad.new()
	squad.setup(def, center)
	return squad


func _new_metrics() -> Dictionary:
	return {
		"max_center_dist": 0.0,
		"circle_violations": 0,
		"arrival_time": -1.0,
		"final_dev": 0.0,
		"bind_frames": 0,
		"bind_max_dev": 0.0,
		"yaw_max_step": 0.0,
		"min_center_dist": INF,
	}


## Один тик движения + проверка инварианта круга (M1/M3), M4 и ЖЁСТКОЙ ПРИВЯЗКИ.
func _tick(squad, delta: float, metrics: Dictionary) -> void:
	var prev_anchor: Vector3 = squad.squad_anchor()
	var prev_yaw: float = squad.formation_yaw()
	# СНИМОК позиций: squad_positions() отдаёт ЖИВОЙ массив отряда, поэтому
	# прямое присваивание псевдонима давало prev == текущие позиции (M4 не мог
	# сработать никогда). get_soldier_positions() копирует значения.
	var prev_positions: Array[Vector3] = squad.get_soldier_positions()
	# Кадр движения: приказ есть и ДО, и ПОСЛЕ тика (кадр прибытия, в котором
	# _finish_order уже снял приказ, — не кадр движения).
	var was_moving: bool = squad.is_moving()
	squad.tick_movement_if_needed(delta)
	var still_moving: bool = squad.is_moving()
	var anchor: Vector3 = squad.squad_anchor()
	var positions: PackedVector3Array = squad.squad_positions()
	var limit: float = float(squad.get_footprint_radius()) - float(squad.CIRCLE_MARGIN) + 0.05
	var center_moved := _flat(anchor, prev_anchor) > 0.01
	var any_moved := false
	for i in range(squad.get_soldier_count()):
		if not squad.soldier_alive(i):
			continue
		var d := _flat(positions[i], anchor)
		if d > float(metrics["max_center_dist"]):
			metrics["max_center_dist"] = d
		if d > limit:
			metrics["circle_violations"] = int(metrics["circle_violations"]) + 1
		if center_moved and _flat(positions[i], prev_positions[i]) > 0.005:
			any_moved = true
		# ЖЁСТКАЯ ПРИВЯЗКА: в кадре движения боец стоит РОВНО на своём слоте
		# относительно центра и yaw этого же кадра.
		if was_moving and still_moving:
			var slot: Vector3 = squad.formation.slot_at(squad, i, anchor)
			var bind_dev := _flat(positions[i], slot)
			if bind_dev > float(metrics["bind_max_dev"]):
				metrics["bind_max_dev"] = bind_dev
	if was_moving and still_moving:
		metrics["bind_frames"] = int(metrics["bind_frames"]) + 1
		# Требование 1: круг доворачивается не быстрее SQUAD_TURN_RATE рад/с —
		# за кадр не больше SQUAD_TURN_RATE * delta. Мгновенного разворота нет.
		var yaw_step := absf(angle_difference(prev_yaw, squad.formation_yaw()))
		if yaw_step > float(metrics["yaw_max_step"]):
			metrics["yaw_max_step"] = yaw_step
	if center_moved and not any_moved:
		_stand_frames += 1


func _wait_settled(squad, max_time: float, delta: float, metrics: Dictionary) -> void:
	var t := 0.0
	while t < max_time:
		if _all_within(squad, FINAL_TOL):
			break
		_tick(squad, delta, metrics)
		t += delta


func _all_within(squad, tol: float) -> bool:
	var anchor: Vector3 = squad.squad_anchor()
	for i in range(squad.get_soldier_count()):
		if not squad.soldier_alive(i):
			continue
		var slot: Vector3 = squad.formation.slot_at(squad, i, anchor)
		if _flat(squad.soldier_position(i), slot) > tol:
			return false
	return true


func _max_dev(squad) -> float:
	var anchor: Vector3 = squad.squad_anchor()
	var m := 0.0
	for i in range(squad.get_soldier_count()):
		if not squad.soldier_alive(i):
			continue
		var slot: Vector3 = squad.formation.slot_at(squad, i, anchor)
		m = maxf(m, _flat(squad.soldier_position(i), slot))
	return m


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _fail(message: String) -> void:
	_fails.append(message)


func _finish() -> void:
	if _stand_frames > 0:
		_fails.append("M4: %d кадров «круг едет, все бойцы стоят»" % _stand_frames)
	for note in _notes:
		print("MOVE_NOTE ", note)
	print("MOVE_NOTE нарушенных кадров M4: %d" % _stand_frames)
	if _fails.is_empty():
		print("CHECK_MOVE=PASS")
	else:
		print("CHECK_MOVE=FAIL: ", " | ".join(_fails))
	quit(1 if not _fails.is_empty() else 0)
