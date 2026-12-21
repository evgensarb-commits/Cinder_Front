class_name InfantryMorale
extends RefCounted
## МЕХАНИКА МОРАЛИ ОТДЕЛЕНИЯ: шкала, состояния, восстановление, отступление и
## спринт. Вынесена из infantry_squad.gd по образцу infantry_pickup.gd:
## RefCounted, без узлов и без дерева сцены; состояние отряда читается через
## публичные доступы InfantrySquad (squad_def, is_moving(), flat_distance(),
## order_move_to(), squad_controller, ...), в приватные поля отряда механика не
## лезет.
##
## ШКАЛА (числа — ТОЛЬКО из data/*.json):
##   • максимум морали — поле morale карточки ОТРЯДА (очки); у каждого отряда
##     своя шкала 0..максимум;
##   • попадание по отряду: −morale_damage_on_hit карточки ОРУЖИЯ стрелявшего;
##   • промах: −половина того же значения (отдельного поля в данных нет);
##   • гибель бойца: −morale_loss_per_death карточки ОТРЯДА;
##   • ниже нуля мораль не опускается;
##   • восстановление: morale_regen_per_sec очков в секунду, когда по отряду НЕ
##     стреляют, но НЕ раньше, чем через MORALE_REGEN_DELAY с после последнего
##     выстрела по нему. Отсчёт задержки начинается заново при каждом попадании
##     и каждом промахе по отряду; пока задержка не истекла, мораль не растёт.
##     Само число задержки — структурное и общее для всех отрядов, поэтому живёт
##     в этой механике, а не в карточках отрядов.
##
## СОСТОЯНИЯ — по ДОЛЕ текущей морали от максимума (у разных отрядов максимум
## разный, поэтому пороги заданы долями, а не очками):
##   • доля > 0.80        — НОРМА, эффектов нет;
##   • 0.05 ≤ доля ≤ 0.80 — дебафы: t = (0.80 − доля) / (0.80 − 0.25), кламп 0…1;
##                          множитель точности 1 − 0.5·t (при 0.25 — половина
##                          базовой), множитель паузы между очередями 1 + 3·t
##                          (при 0.25 — вчетверо длиннее базовой);
##   • 0.05 ≤ доля ≤ 0.30 — ПРИЖАТ (pinned): скорость движения ×0.1 (падение на
##                          90 %), стреляющие ПО отряду получают −10 пунктов
##                          точности, штраф за движение цели не применяется;
##   • доля < 0.05        — ОТСТУПАЕТ (routed): отступает, игрок им не
##                          управляет; все штрафы pinned сохраняются, отряд сам
##                          не стреляет.
##   Точные границы: pinned начинается при доле ≤ 0.30 и снимается при доле
##   > 0.30; routed начинается при доле < 0.05 и заканчивается ТОЛЬКО при
##   восстановлении доли ≥ 0.80 — после чего отряд снова подчиняется игроку.
##
## ОТСТУПЛЕНИЕ (routed): приказы движения и атаки отменяются, очередь приказов
## очищается. Цель отступления выбирается по порядку:
##   1) ближайший офицер — ЗАГЛУШКА НА БУДУЩЕЕ (офицеров в игре нет, всегда
##      переходим к п. 2);
##   2) ближайший союзный отряд в радиусе видимости отступающего;
##   3) КРАЙ СВОЕЙ СТОРОНЫ карты: точку ближайшей к отряду кромки своего края
##      (у отряда игрока — own_edge_side карты, у вражеского — enemy_edge_side)
##      отдаёт контроллер отрядов; зашитых направлений краёв в механике нет.
##      Запасной вариант, когда контроллера/краёв нет: прежний выбор из четырёх
##      сторон карты, КРОМЕ краёв, путь к которым приближает к противнику
##      (противник — ближайший вражеский отряд). Край считается приближающим,
##      если расстояние от его точки до противника меньше текущего расстояния
##      отступающего до противника. Если все края приближают — берётся ближайший.
##   Отряд идёт к цели своим ходом с учётом штрафов pinned; придя раньше
##   восстановления — стоит и ждёт, игроку не подчиняется. Отступление не
##   прерывается приказами игрока. Видимость и путь — только сетка GridData и
##   математика (рейкастов и PhysicsServer нет).
##
## СПРИНТ: длительность sprint_duration_s и пауза после окончания
## sprint_cooldown_s — из карточки ОТРЯДА; множитель скорости ×2 — структурная
## константа. На время спринта штраф скорости от pinned НЕ действует; штрафы
## точности и пауз от низкой морали и штраф за движение сохраняются. Спринт
## доступен, только когда отряду есть куда двигаться (задан путь) или отряд
## отступает; во время спринта и паузы кнопка/клавиша неактивны.
##
## Параметр squad — БЕЗ аннотации типа: InfantrySquad держит InfantryMorale как
## тип поля, поэтому типизированный параметр замкнул бы разбор классов.

## Состояния отряда.
const STATE_NORMAL := 0
const STATE_PINNED := 1
const STATE_ROUTED := 2
## ДОБРОВОЛЬНАЯ ЭВАКУАЦИЯ (приказ игрока, кнопка «ЭВАК»): отряд бежит к СВОЕМУ
## краю карты. Отдельное состояние — внешний вид и движение как у отступающего по
## морали, но ПРИЧИНА другая (приказ игрока, а не мораль), и по прибытии отряд
## удаляется с поля. Отступление по морали (STATE_ROUTED) при этом не меняется.
const STATE_EVACUATING := 3

## Короткие подписи состояний для панели и рамки на поле.
const STATE_LABELS := {
	STATE_NORMAL: "НОРМА",
	STATE_PINNED: "ПРИЖАТ",
	STATE_ROUTED: "ОТСТУПАЕТ",
	STATE_EVACUATING: "ЭВАКУАЦИЯ",
}

## Пороги состояний — ДОЛИ от максимума отряда (структурные числа: это границы
## состояний, а не баланс юнита).
const THRESHOLD_NORMAL := 0.80
## Порог ПРИЖАТИЯ (pinned): доля ≤ 0.30 — отряд прижат. Отдельная константа,
## не точка максимума дебафов: между прижатием и отступлением (THRESHOLD_ROUTED)
## остаётся промежуток 0.05–0.30.
const THRESHOLD_PINNED := 0.30
const THRESHOLD_ROUTED := 0.05
## Дебафы низкой морали достигают максимума при этой доле (0.25): точность —
## половина базовой, пауза между очередями — вчетверо длиннее базовой (+3·t).
## Порог прижатия и точка максимума дебафов — РАЗНЫЕ числа.
const DEBUFF_FULL_AT := 0.25
const DEBUF_ACCURACY_LOSS := 0.5
const DEBUF_PAUSE_GAIN := 3.0
## Прижатый отряд: множитель скорости 0.1 (падение на 90 %).
const PINNED_SPEED_MULTIPLIER := 0.1
## Множитель скорости спринта (число структурное: «до 200 % базовой»).
const SPRINT_SPEED_MULTIPLIER := 2.0
## Пауза между попытками поставить путь к цели отступления, с: путь может быть
## отклонён (круг не пролезет), попытку повторяем, отступление не прекращаем.
const RETREAT_RETRY_INTERVAL := 1.0
## Допуск прибытия к цели отступления, м: ближе — отряд считается пришедшим и
## ждёт восстановления морали на месте (структурное число, как ARRIVAL_EPSILON).
const RETREAT_ARRIVAL_EPSILON := 1.0
## Задержка восстановления морали, с: восстановление начинается через это время
## после последнего выстрела по отряду. Правило общее для ВСЕХ отрядов, поэтому
## число живёт в механике морали, а не в карточках отрядов; скорость роста после
## истечения задержки по-прежнему берётся из карточки (morale_regen_per_sec).
const MORALE_REGEN_DELAY := 5.0

## ВРЕМЯ СТОЯНКИ У КРАЯ после добровольной эвакуации, с: отряд дошёл до своего
## края, стоит у него это время и затем удаляется с поля (структурное число
## механики, одно для всех отрядов — как MORALE_REGEN_DELAY).
const EVACUATION_WAIT_S := 5.0
## Допуск «круг коснулся кромки», м: прибытием считается расстояние от центра
## отряда до кромки не больше радиуса круга плюс этот допуск. Нужен потому, что
## последние сантиметры добора центра к кромке гасит клиренс сетки (клетка цели и
## запас бойца у стены), и строгое «ровно радиус» не сработало бы никогда.
const EVAC_EDGE_TOLERANCE := 0.3

var _squad = null
var _current := 0.0
var _maximum := 0.0
var _regen_per_sec := 0.0
var _loss_per_death := 0.0
var _sprint_duration := 0.0
var _sprint_cooldown := 0.0
var _state := STATE_NORMAL
## Был ли выстрел ПО отряду в прошлом кадре (пока стреляют — не восстанавливаемся).
var _contact := false
## Остаток задержки восстановления, с: взводится в MORALE_REGEN_DELAY при каждом
## попадании и промахе по отряду и убывает в тике; пока больше нуля, мораль не растёт.
var _regen_delay_left := 0.0
var _sprinting := false
var _sprint_timer := 0.0
var _cooldown_timer := 0.0
var _routed := false
var _retreat_target := Vector3.ZERO
var _retreat_has_target := false
var _retreat_arrived := false
var _retreat_retry := 0.0
## ДОБРОВОЛЬНАЯ ЭВАКУАЦИЯ (приказ игрока): флаг, цель (свой край карты), флаг
## прибытия и остаток стоянки у края до удаления отряда.
var _evacuating := false
var _evac_target := Vector3.ZERO
var _evac_has_target := false
var _evac_arrived := false
var _evac_wait_left := 0.0
## Стоянка у края истекла — отряд удаляется с поля контроллером отрядов тем же
## путём, что и уничтоженный (process_wiped_squads).
var _evac_finished := false
## Пауза между попытками поставить путь к своему краю (как у отступления).
var _evac_retry := 0.0
## Путь к краю УЖЕ поставлен (признак для лога/состояния). Прибытие считается НЕ
## по нему, а по расстоянию до кромки (_step_evacuation): прежнее правило
## «путь поставлен и отряд не идёт» давало ложное прибытие, когда путь не доходил.
var _evac_path_issued := false
var _initialized := false


# ==========================================================================
# ИНИЦИАЛИЗАЦИЯ (зовёт InfantrySquad.setup)
# ==========================================================================

## Разложить числа морали из карточки ОТРЯДА. Отряд начинает бой с полной
## моралью: урон морали приходит только от боя.
func setup(squad) -> void:
	_squad = squad
	var definition: Dictionary = squad.squad_def
	_maximum = maxf(float(definition.get("morale", 0.0)), 0.0)
	_current = _maximum
	_regen_per_sec = maxf(float(definition.get("morale_regen_per_sec", 0.0)), 0.0)
	_loss_per_death = maxf(float(definition.get("morale_loss_per_death", 0.0)), 0.0)
	_sprint_duration = maxf(float(definition.get("sprint_duration_s", 0.0)), 0.0)
	_sprint_cooldown = maxf(float(definition.get("sprint_cooldown_s", 0.0)), 0.0)
	if _maximum <= 0.0:
		push_warning("InfantryMorale '%s': максимум морали не задан (morale=0) — механика морали выключена" % squad.squad_id)
	_state = STATE_NORMAL
	_contact = false
	_regen_delay_left = 0.0
	_sprinting = false
	_sprint_timer = 0.0
	_cooldown_timer = 0.0
	_routed = false
	_retreat_target = Vector3.ZERO
	_retreat_has_target = false
	_retreat_arrived = false
	_retreat_retry = 0.0
	_evacuating = false
	_evac_target = Vector3.ZERO
	_evac_has_target = false
	_evac_arrived = false
	_evac_wait_left = 0.0
	_evac_finished = false
	_evac_retry = 0.0
	_evac_path_issued = false
	_initialized = true


# ==========================================================================
# ТИК (зовёт InfantrySquad.tick_movement)
# ==========================================================================

## Тик морали: таймеры спринта → задержка восстановления → восстановление (если
## задержка истекла и по отряду не стреляли) → пересчёт состояния → шаг
## отступления. Зовётся ДО шага якоря, чтобы множитель скорости текущего состояния
## применился в этом же кадре.
func tick(squad, delta: float) -> void:
	if not _initialized or delta <= 0.0:
		return
	_tick_sprint(delta)
	var in_contact := _contact
	_contact = false
	if in_contact:
		# Выстрел по отряду в этом кадре: отсчёт задержки начинается заново
		# (сброс делает _apply_loss, здесь только страховка на случай, если
		# контакт отмечен не через _apply_loss).
		_regen_delay_left = MORALE_REGEN_DELAY
	elif _regen_delay_left > 0.0:
		_regen_delay_left = maxf(_regen_delay_left - delta, 0.0)
	if not in_contact and _regen_delay_left <= 0.0:
		_current = minf(_current + _regen_per_sec * delta, _maximum)
		# Отступление заканчивается ТОЛЬКО при восстановлении до 0.80.
		if _routed and _fraction() >= THRESHOLD_NORMAL:
			_end_rout(squad)
	# ДОБРОВОЛЬНАЯ ЭВАКУАЦИЯ (приказ игрока): состояние и шаг — свои. Отступление
	# по морали при этом не заводится: отряд уже уходит с поля по приказу, и его
	# удалит контроллер. Пометка «по отряду стреляли» и восстановление морали
	# выше отработали как обычно.
	if _evacuating:
		_state = STATE_EVACUATING
		_step_evacuation(squad, delta)
		return
	# Состояние пересчитывается КАЖДЫЙ тик: мораль падает от попаданий в этом же
	# кадре, и отряд должен стать прижатым/отступающим сразу.
	_refresh_state(squad)
	if _routed:
		_step_retreat(squad, delta)


# ==========================================================================
# УРОН МОРАЛИ (зовут механики огня и урона)
# ==========================================================================

## Попадание по отряду: минус morale_damage_on_hit оружия стрелявшего.
func note_hit(damage: float) -> void:
	_apply_loss(damage)


## Промах: минус ПОЛОВИНА попадания тем же оружием (отдельного поля в данных
## нет). Промах снижает мораль только если выстрел был направлен в этот отряд —
## все выстрелы идут по отряду-цели, поэтому иной проверки не нужно.
func note_miss(damage: float) -> void:
	_apply_loss(damage * 0.5)


## Гибель бойца отряда: минус morale_loss_per_death карточки ОТРЯДА.
func note_death() -> void:
	_apply_loss(_loss_per_death)


## Общий путь потери морали: кламп снизу нулём, отметка «по отряду стреляли»
## (в этом кадре восстановления не будет) и перезапуск задержки восстановления:
## каждое попадание и каждый промах откладывают начало роста на MORALE_REGEN_DELAY.
func _apply_loss(amount: float) -> void:
	if not _initialized or amount <= 0.0:
		return
	_contact = true
	_regen_delay_left = MORALE_REGEN_DELAY
	_current = maxf(_current - amount, 0.0)


# ==========================================================================
# СОСТОЯНИЯ И ЭФФЕКТЫ
# ==========================================================================

## Пересчёт состояния по текущей доле морали. Routed не снимается здесь: его
## снимает только восстановление до 0.80 (см. tick). Максимум морали не задан
## (0) — эффектов и состояний нет: отряд без шкалы не отступает и не прижимается.
func _refresh_state(squad) -> void:
	if _maximum <= 0.0:
		_state = STATE_NORMAL
		return
	var frac := _fraction()
	if frac < THRESHOLD_ROUTED:
		if not _routed:
			_begin_rout(squad)
		return
	if _routed:
		_state = STATE_ROUTED
		return
	_state = STATE_PINNED if frac <= THRESHOLD_PINNED else STATE_NORMAL


## Множитель скорости отряда для движения (якорь и бойцы): спринт — ×2, pinned и
## routed — ×0.1, норма — ×1. На время спринта штраф pinned не действует.
## При НУЛЕВОЙ морали (максимум не задан в карточке) эффектов нет: множитель 1.
func speed_multiplier() -> float:
	if not _initialized or _maximum <= 0.0:
		return 1.0
	if _sprinting:
		return SPRINT_SPEED_MULTIPLIER
	if _state == STATE_PINNED or _state == STATE_ROUTED:
		return PINNED_SPEED_MULTIPLIER
	return 1.0


## Множитель точности отряда от низкой морали (1.0 при доле > 0.80, 0.5 при
## доле ≤ 0.25). Действует и во время спринта.
func accuracy_multiplier() -> float:
	if not _initialized or _maximum <= 0.0:
		return 1.0
	return 1.0 - DEBUF_ACCURACY_LOSS * _debuff_t()


## Множитель случайной паузы между очередями от низкой морали (1.0 при доле
## > 0.80, 4.0 при доле ≤ 0.25). Действует и во время спринта.
func pause_multiplier() -> float:
	if not _initialized or _maximum <= 0.0:
		return 1.0
	return 1.0 + DEBUF_PAUSE_GAIN * _debuff_t()


## Прижат ли отряд-цель настолько, что стреляющие по нему получают штраф
## точности (pinned 0.05–0.30 или routed < 0.05). САМО ЧИСЛО штрафа живёт в
## механике огня (infantry_fire.PINNED_TARGET_PENALTY) — одна константа на все
## стволы, как MOVING_TARGET_PENALTY: здесь только состояние.
func is_target_penalized() -> bool:
	if not _initialized or _maximum <= 0.0:
		return false
	return _state == STATE_PINNED or _state == STATE_ROUTED


## Доля низкой морали t: 0 при 0.80 и выше, 1 при 0.25 и ниже — то есть при
## достижении точки максимума дебафов DEBUFF_FULL_AT (кламп 0…1).
func _debuff_t() -> float:
	var frac := _fraction()
	if frac >= THRESHOLD_NORMAL:
		return 0.0
	return clampf(
		(THRESHOLD_NORMAL - frac) / (THRESHOLD_NORMAL - DEBUFF_FULL_AT), 0.0, 1.0)


func _fraction() -> float:
	if _maximum <= 0.0:
		return 0.0
	return clampf(_current / _maximum, 0.0, 1.0)


# ==========================================================================
# СПРИНТ
# ==========================================================================

## Доступен ли спринт: не идёт спринт, пауза истекла и отряду есть куда
## двигаться (задан путь) либо отряд отступает. Иначе спринт не тратится.
func sprint_available(squad) -> bool:
	if not _initialized or _sprinting or _cooldown_timer > 0.0:
		return false
	if _sprint_duration <= 0.0:
		return false
	return squad.is_moving() or squad.is_routed()


## Запустить спринт. true — спринт начался (и записан в лог).
func start_sprint(squad) -> bool:
	if not sprint_available(squad):
		return false
	_sprinting = true
	_sprint_timer = _sprint_duration
	print("[МОРАЛЬ] '%s': спринт %.0f с" % [squad.callsign, _sprint_duration])
	return true


## Таймеры спринта: длительность, затем пауза sprint_cooldown_s.
func _tick_sprint(delta: float) -> void:
	if _sprinting:
		_sprint_timer -= delta
		if _sprint_timer <= 0.0:
			_sprinting = false
			_sprint_timer = 0.0
			_cooldown_timer = _sprint_cooldown
		return
	if _cooldown_timer > 0.0:
		_cooldown_timer = maxf(_cooldown_timer - delta, 0.0)


func is_sprinting() -> bool:
	return _sprinting


## Остаток спринта, с (0 — спринт не идёт).
func sprint_time_left() -> float:
	return _sprint_timer if _sprinting else 0.0


## Остаток паузы между спринтами, с (0 — паузы нет).
func sprint_cooldown_left() -> float:
	return _cooldown_timer


# ==========================================================================
# ОТСТУПЛЕНИЕ (ROUTED)
# ==========================================================================

## Начало отступления: отмена приказов, очистка очереди, выбор цели.
func _begin_rout(squad) -> void:
	_routed = true
	_state = STATE_ROUTED
	squad.cancel_orders_for_rout()
	print("[МОРАЛЬ] '%s': отступление (мораль %.0f%%)" % [
		squad.callsign, _fraction() * 100.0])
	_choose_retreat_target(squad)


## Конец отступления: отряд возвращается под контроль игрока и НИЧЕГО не
## начинает делать сам — просто останавливается там, где стоит.
func _end_rout(squad) -> void:
	_routed = false
	_state = STATE_NORMAL
	_retreat_has_target = false
	_retreat_arrived = false
	squad.halt_movement("мораль восстановлена")
	print("[МОРАЛЬ] '%s': отступление окончено, отряд снова подчиняется" % squad.callsign)


## Поставить путь к цели отступления (если цель выбрана). Таймер повторной
## попытки взводится ЗДЕСЬ и всегда: поиск пути тяжёлый, а цель могла не
## выбраться (союзников рядом нет, край карты не годится) или путь не встать
## (круг не пролезет) — повторяем не чаще RETREAT_RETRY_INTERVAL.
func _choose_retreat_target(squad) -> void:
	var point: Variant = _pick_retreat_point(squad)
	_retreat_has_target = point != null
	_retreat_arrived = false
	_retreat_retry = RETREAT_RETRY_INTERVAL
	if not _retreat_has_target:
		return
	_retreat_target = point
	# Путь ставит ОТДЕЛЬНЫЙ вход (order_retreat_move): обычный приказ движения
	# отступающий отряд отклонил бы, а идти к цели отступления он обязан.
	if squad.order_retreat_move(_retreat_target):
		print("[МОРАЛЬ] '%s': цель отступления (%.1f, %.1f)" % [
			squad.callsign, _retreat_target.x, _retreat_target.z])


## Выбор точки отступления: офицер (заглушка) → союзник в радиусе видимости →
## край карты, не приближающий к противнику. null — цели нет (стоим на месте).
func _pick_retreat_point(squad) -> Variant:
	var squads: Array = []
	var map_size := 0.0
	var controller = squad.squad_controller
	if controller != null and is_instance_valid(controller):
		squads = controller.all_squads()
		map_size = controller.map_size()
	var center: Vector3 = squad.get_center()

	# 1) Ближайший офицер — ЗАГЛУШКА НА БУДУЩЕЕ: офицеров в игре нет, отряд
	# InfantrySquad.nearest_officer() всегда возвращает null, и правило переходит
	# к п. 2. Когда офицеры появятся, здесь уже готов порядок выбора.
	var officer = squad.nearest_officer()
	if officer != null and is_instance_valid(officer):
		return _flat(officer.get_center() if officer.has_method("get_center") \
			else officer.global_position)

	# 2) Ближайший союзный отряд в радиусе видимости отступающего.
	var best_allied = null
	var best_allied_distance := INF
	for other in squads:
		if other == null or not is_instance_valid(other) or other == squad:
			continue
		if String(other.team) != String(squad.team):
			continue
		if not other.has_alive_soldiers():
			continue
		var distance: float = squad.flat_distance(center, other.get_center())
		if distance > squad.get_view_radius():
			continue
		if distance < best_allied_distance:
			best_allied_distance = distance
			best_allied = other
	if best_allied != null:
		return _flat(best_allied.get_center())

	# 3) Край карты: СТОРОНУ края выбирает КОНТРОЛЛЕР по стороне отряда (свой край
	# для "player" — own_edge_side карты, вражеский для "enemy" — enemy_edge_side),
	# а точка — БЛИЖАЙШАЯ к отряду точка этой кромки. Зашитых направлений краёв в
	# механике морали нет: сторону и геометрию кромки знает только узел краёв.
	# Отступ от кромки внутрь — радиус круга, но не меньше клетки сетки (как у
	# эвакуации): точка кромки лежит на границе сетки, и её клетка для северного/
	# восточного края оказалась бы ВНЕ сетки — приказ был бы отклонён как blockMove,
	# и отряд не пошёл бы вовсе.
	if controller != null and is_instance_valid(controller) \
			and controller.has_method("squad_edge_point"):
		var grid: GridData = squad.grid_data()
		var inset: float = squad.get_footprint_radius()
		if grid != null:
			inset = maxf(inset, grid.cell_size)
		var own_edge: Vector3 = controller.squad_edge_point(squad, inset)
		if own_edge != Vector3.INF:
			return _flat(own_edge)
	# Запасной вариант (контроллера или краёв нет): прежний выбор из четырёх
	# сторон карты, кроме краёв, приближающих к противнику.
	var enemy = null
	var enemy_distance := INF
	for other in squads:
		if other == null or not is_instance_valid(other) or other == squad:
			continue
		if String(other.team) == String(squad.team):
			continue
		if not other.has_alive_soldiers():
			continue
		var distance: float = squad.flat_distance(center, other.get_center())
		if distance < enemy_distance:
			enemy_distance = distance
			enemy = other
	var edges: Array[Vector3] = _edge_points(squad, map_size)
	if edges.is_empty():
		return null
	var best_edge := Vector3.ZERO
	var best_edge_distance := INF
	var fallback := Vector3.ZERO
	var fallback_distance := INF
	for edge in edges:
		var to_squad: float = squad.flat_distance(center, edge)
		if to_squad < fallback_distance:
			fallback_distance = to_squad
			fallback = edge
		if enemy != null and squad.flat_distance(edge, enemy.get_center()) < enemy_distance:
			# Этот край приближает к противнику — не годится.
			continue
		if to_squad < best_edge_distance:
			best_edge_distance = to_squad
			best_edge = edge
	if best_edge_distance < INF:
		return best_edge
	# Все края приближают к противнику — берём ближайший (отступать всё равно надо).
	return fallback


## ЗАПАСНОЙ выбор края (когда контроллер или узел краёв недоступны): точки краёв
## карты — середины четырёх сторон. Размер карты — от контроллера отрядов, иначе
## из сетки (клетки × шаг). Совсем без данных о карте — четыре точки на радиусе
## видимости отряда (математика, без рейкастов).
func _edge_points(squad, map_size: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var side := map_size
	if side <= 0.0:
		var grid: GridData = squad.grid_data()
		if grid != null:
			side = maxf(float(grid.width), float(grid.height)) * grid.cell_size
	var center: Vector3 = squad.get_center()
	if side > 0.0:
		result.append(Vector3(side * 0.5, 0.0, 0.0))
		result.append(Vector3(side * 0.5, 0.0, side))
		result.append(Vector3(0.0, 0.0, side * 0.5))
		result.append(Vector3(side, 0.0, side * 0.5))
		return result
	var reach: float = maxf(squad.get_view_radius(), 1.0)
	result.append(_flat(center + Vector3(reach, 0.0, 0.0)))
	result.append(_flat(center + Vector3(-reach, 0.0, 0.0)))
	result.append(_flat(center + Vector3(0.0, 0.0, reach)))
	result.append(_flat(center + Vector3(0.0, 0.0, -reach)))
	return result


## Шаг отступления: идём к цели (движение ведёт обычный шаг якоря), по прибытии
## СТОИМ и ждём восстановления морали — новые попытки не делаются. Цель не
## выбрана или путь поставить не удалось — повторяем попытку с паузой
## RETREAT_RETRY_INTERVAL (путь может быть отклонён: круг не пролезет).
func _step_retreat(squad, delta: float) -> void:
	# Пришли к цели раньше восстановления — стоим здесь, игроку не подчиняемся.
	if _retreat_arrived:
		return
	if _retreat_has_target:
		if squad.is_moving():
			# Идём к цели: поиск пути не нужен, таймер повтора не тратится.
			return
		if squad.flat_distance(squad.get_center(), _retreat_target) <= RETREAT_ARRIVAL_EPSILON:
			_retreat_arrived = true
			return
	# Цель не выбрана ИЛИ отряд стоит не у цели (путь не встал) — повторяем
	# попытку не чаще RETREAT_RETRY_INTERVAL: поиск пути тяжёлый.
	_retreat_retry -= delta
	if _retreat_retry > 0.0:
		return
	_choose_retreat_target(squad)


func _flat(point: Vector3) -> Vector3:
	return Vector3(point.x, 0.0, point.z)


# ==========================================================================
# ДОБРОВОЛЬНАЯ ЭВАКУАЦИЯ (ПРИКАЗ ИГРОКА, кнопка «ЭВАК»)
# ==========================================================================

## Начать эвакуацию: отряд идёт к СВОЕМУ краю карты и по прибытии удаляется с
## поля. Цель передаёт отряд (InfantrySquad.start_evacuation) — точка кромки своего
## края, ближайшая к отряду, сдвинутая внутрь карты так, чтобы круг отряда дошёл до
## кромки вплотную; здесь цель только запоминается. false — эвакуация уже идёт или
## отряд отступает по морали (приказов игрока он не выполняет).
func start_evacuation(squad, target: Vector3) -> bool:
	if not _initialized or _evacuating:
		return false
	if not squad.is_player_controllable():
		print("[МОРАЛЬ] '%s': эвакуация отклонена — отряд отступает" % squad.squad_id)
		return false
	_evacuating = true
	# Состояние ставим СРАЗУ (как _begin_rout): иначе панель HUD и рамка на поле
	# показали бы «НОРМА» до первого тика, хотя отряд уже уходит с поля.
	_state = STATE_EVACUATING
	_evac_finished = false
	_evac_target = _flat(target)
	_evac_has_target = true
	_evac_arrived = false
	_evac_wait_left = 0.0
	_evac_path_issued = false
	_evac_retry = 0.0
	# Приказы игрока отряду больше не нужны: он уходит с поля. Чистим путь,
	# очередь и приказ атаки тем же входом, что и отступление по морали.
	squad.cancel_orders_for_rout()
	print("[МОРАЛЬ] '%s': эвакуация — отряд уходит к своему краю (%.1f, %.1f)" % [
		squad.callsign, _evac_target.x, _evac_target.z])
	_issue_evac_path(squad)
	return true


## Снять эвакуацию по приказу игрока (движение/атака/СТОП/спринт/очередь):
## отряд остаётся на поле и снова подчиняется игроку. Состояние пересчитает
## ближайший тик (_refresh_state).
func cancel_evacuation(squad) -> void:
	if not _evacuating:
		return
	_evacuating = false
	_evac_has_target = false
	_evac_arrived = false
	_evac_wait_left = 0.0
	_evac_finished = false
	_evac_path_issued = false
	_evac_retry = 0.0
	if squad != null and is_instance_valid(squad):
		print("[МОРАЛЬ] '%s': эвакуация снята приказом игрока" % squad.callsign)


## Поставить путь к своему краю. Путь ставит ОТДЕЛЬНЫЙ вход (order_retreat_move):
## обычный приказ движения отряд-эвакуант отклонил бы, а идти к краю он обязан.
## true — путь встал.
func _issue_evac_path(squad) -> bool:
	_evac_retry = RETREAT_RETRY_INTERVAL
	if not _evac_has_target:
		return false
	if squad.order_retreat_move(_evac_target):
		_evac_path_issued = true
		return true
	return false


## Шаг эвакуации: идём к своему краю (движение ведёт обычный шаг якоря), по
## прибытии стоим EVACUATION_WAIT_S, затем помечаем отряд ушедшим — удаляет его
## с поля контроллер отрядов (тем же путём, что и уничтоженный). Путь не встал
## (круг не пролезет) — повторяем попытку не чаще RETREAT_RETRY_INTERVAL.
## ПРИБЫТИЕ считается ПО РАССТОЯНИЮ до кромки: круг отряда коснулся кромки, если
## расстояние от центра отряда до кромки не больше радиуса круга плюс
## EVAC_EDGE_TOLERANCE. Прежняя проверка «путь был поставлен и отряд не идёт»
## давала ложное прибытие, когда путь не доходил (отряд застревал вдали от края);
## здесь она не используется.
func _step_evacuation(squad, delta: float) -> void:
	if _evac_arrived:
		_evac_wait_left = maxf(_evac_wait_left - delta, 0.0)
		if _evac_wait_left <= 0.0 and not _evac_finished:
			_evac_finished = true
			print("[МОРАЛЬ] '%s': эвакуация завершена — отряд покидает поле" % squad.callsign)
		return
	# Круг коснулся кромки — отсчёт стоянки. Стоящий у края отряд НЕ получает
	# нового пути и не считается «застрявшим»: ожидание не сбрасываем.
	if _evac_edge_distance(squad) <= squad.get_footprint_radius() + EVAC_EDGE_TOLERANCE:
		_evac_arrived = true
		_evac_wait_left = EVACUATION_WAIT_S
		print("[МОРАЛЬ] '%s': отряд у своего края — стоянка %.0f с" % [
			squad.callsign, EVACUATION_WAIT_S])
		return
	# Идём к краю: путь поставлен, поиск не нужен, таймер повтора не тратится.
	if squad.is_moving():
		return
	# Отряд стоит не у кромки — значит путь не встал: повторяем попытку.
	_evac_retry -= delta
	if _evac_retry > 0.0:
		return
	_issue_evac_path(squad)


## Расстояние от центра отряда до БЛИЖАЙШЕЙ точки кромки ЕГО стороны (плоскость
## XZ, м). Кромку отдаёт контроллер отрядов (squad_edge_point: свой край для
## "player", вражеский для "enemy"); контроллера нет — берём цель эвакуации, она
## уже посчитана от кромки. INF — кромка неизвестна (прибытием не считаем).
func _evac_edge_distance(squad) -> float:
	var controller = squad.squad_controller
	if controller != null and is_instance_valid(controller) \
			and controller.has_method("squad_edge_point"):
		var edge: Vector3 = controller.squad_edge_point(squad, 0.0)
		if edge != Vector3.INF:
			return squad.flat_distance(squad.get_center(), edge)
	if _evac_has_target:
		return squad.flat_distance(squad.get_center(), _evac_target)
	return INF


func is_evacuating() -> bool:
	return _evacuating


## Стоянка у края истекла — отряд должен уйти с поля. Читает контроллер отрядов
## в process_wiped_squads: удаление — тот же путь, что у уничтоженного отряда.
func evacuation_finished() -> bool:
	return _evac_finished


# ==========================================================================
# ПУБЛИЧНЫЙ API ДЛЯ HUD / КОНТРОЛЛЕРА / ОГНЯ
# ==========================================================================

func current() -> float:
	return _current


func maximum() -> float:
	return _maximum


func fraction() -> float:
	return _fraction()


func state() -> int:
	return _state


func state_label() -> String:
	return String(STATE_LABELS.get(_state, ""))


func is_pinned() -> bool:
	return _state == STATE_PINNED


func is_routed() -> bool:
	return _routed


## Дошёл ли отступающий отряд до цели отступления и ждёт восстановления.
func is_retreat_arrived() -> bool:
	return _retreat_arrived


func initialized() -> bool:
	return _initialized
