# > SUPERSEDED by README и решением R1 (огонь = пер-выстрел, без пакетов/компрессии) от 2026-12. Временная база под пер-выстрел — НЕ удалять, переписать под per-shot. Актуальная спецификация — README.md.
class_name Squad
extends Node3D

## Отделение пехоты — ОДИН агент симуляции (MECHANICS.md §1, CONCEPT.md §4b).
##
## МОДЕЛЬ КОЛЛИЗИИ (задана автором): единственный физический объект — КРУГ отделения
## (footprint). Бойцы внутри круга собственной коллизии НЕ имеют: они лишь визуально
## держат строй и всегда находятся внутри границы круга. Поэтому:
## - путь строится для ЦЕНТРА круга с клиренсом радиуса круга (GridData.find_path_with_clearance),
##   то есть круг сам огибает препятствия, а не каждый боец по отдельности;
## - слоты бойцов прижимаются внутрь круга, если построение шире радиуса.
##
## Визуал бойцов: MultiMeshInstance3D, один меш на всех (CONCEPT.md §7, TESTS.md).
## Координаты: узел стоит в нуле, все позиции мировые (полигон плоский, y = 0).
##
## Визуальные «ручки» для игрока:
## - circle — круг под отделением = граница отделения и объект коллизии (кликабельный);
## - arrow  — стрелка-метка над отделением с символом отряда (плейсхолдер), тоже кликабельная.

signal selection_changed(squad: Squad, selected: bool)

const ARROW_HEIGHT: float = 3.6
const ARROW_TEXTURE_SIZE: int = 96
const ARROW_PIXEL_SIZE: float = 0.012
## Углы локального руления (град, 0 = прямо к путевой точке) — обход углов препятствий.
const STEER_ANGLES: Array[float] = [0.0, 12.0, -12.0, 25.0, -25.0, 40.0, -40.0, 60.0, -60.0, 80.0, -80.0, 100.0, -100.0]

@export_group("Плейсхолдер-вид")
@export var soldier_size: Vector3 = Vector3(0.6, 1.75, 0.45)
@export var soldier_roughness: float = 0.95
@export var selected_tint: Color = Color(1.0, 0.86, 0.25)
@export var marker_tint: Color = Color(0.98, 0.8, 0.25, 0.65)
@export var circle_color: Color = Color(0.72, 0.88, 0.58, 0.80)
@export var circle_selected_color: Color = Color(1.0, 0.92, 0.42, 0.95)
@export var path_color: Color = Color(0.95, 0.9, 0.45, 0.8)

@export_group("Движение и построение")
@export var arrival_epsilon: float = 0.3
@export var catch_up_factor: float = 1.3
@export var soldier_turn_rate: float = 10.0
@export var marker_radius: float = 1.1
## Зазор между бойцами и границей круга, м.
@export var circle_margin: float = 0.2
## Показывать ли линию пути (debug, M1).
@export var draw_path: bool = false
## Сколько секунд держится маркер точки приказа, с (потом гаснет).
@export var marker_lifetime: float = 1.0

@export_group("Бой (M2)")
## Есть ли в отделении офицер (из данных squad.officer_id).
var has_officer: bool = false

@export_group("Позиции бойцов для стрельбы (M2.7)")
## Включён ли поиск позиции с линией видимости каждым бойцом.
## Автор: боец должен смещаться внутри круга отделения, чтобы видеть цель.
@export var soldier_los_search: bool = true
## Как часто перепроверять LOS бойцов, с (не каждый кадр — это дорого).
@export var soldier_los_interval: float = 0.25
## Сколько кандидатов проверять на бойца при поиске позиции с LOS.
@export var soldier_los_candidates: int = 12
## «Личное пространство» бойца, м. Ближе этого бойцы не стоят друг к другу.
@export var soldier_separation: float = 1.05
## Сила расталкивания при перекрытии (доля перекрытия, гасимая за кадр).
@export var soldier_push_strength: float = 0.5

var squad_id: String = ""
## Сторона: "player" или "enemy". В M2 противника-ИИ нет — враг только статичная заглушка.
var team: String = "player"
## Данные бойцов (MECHANICS.md §11 — Soldier), порядок = порядок в построении.
var soldier_defs: Array = []
## Данные командира (CONCEPT.md §4a — офицер; в M1 просто первый боец отряда).
var commander_def: Dictionary = {}
## Радиус обзора, м (MECHANICS.md §2b). Задаётся данными.
var view_radius: float = 30.0
## Сетка карты: пути с клиренсом круга, blockMove, LOS.
var grid: GridData
## POLY-1.3: реестр укрытий на карте. Ставится из TestPolygon.
var cover_field: CoverField
## POLY-1.6: буря (для радиации и множителей). Ставится из TestPolygon.
var storm_field: StormField
## PERIOD тика радиации, с.
const RADIATION_TICK: float = 1.0
## Длительность окопки, с (§7.1).
const DIG_DURATION: float = 30.0
## INF-3: сколько трассеров максимум рисуем за кадр (защита от накопления).
const MAX_VISUAL_SHOTS_PER_FRAME: int = 8
## INF-3: трассер рисуется на каждый N-й выстрел. Вспышка — на каждый.
const TRACER_EVERY_N_SHOTS: int = 3
## POLY-1.4: иммунитет к радиации (РХБЗ).
var has_rhbz: bool = false
## POLY-1.4: накопленное время тика радиации (тик 1 раз в секунду).
var _radiation_timer: float = 0.0
## Всего получено радиационного урона (для лога/инспектора).
var radiation_damage_total: float = 0.0
## POLY-1.5: идёт окопка — прогресс 0…1 и оставшееся время.
var digging: bool = false
var dig_progress: float = 0.0
var _dig_elapsed: float = 0.0
var _dig_total: float = 0.0
## Занятый объект-здание: отряд убирается с карты (POLY-1.3).
var in_building: bool = false
## Оружие отделения (M2.2/M2.3). null — отделение не вооружено (заглушка-мишень).
var weapon: WeaponState
## Набор вооружения отряда: эффективные дальности по типу цели (M2.5).
var weapons_set: WeaponSet
## Режим огня (M2.5): без приказа / ответный / не стрелять.
var fire_mode: FirePolicy.Mode = FirePolicy.Mode.FIRE_AT_WILL
## Тип юнита для правил вооружения: "infantry" | "vehicle".
var unit_kind: String = "infantry"
## Цель, назначенная игроком ПКМ (ручной приказ). null — нет.
var manual_target: Squad
## Цель, обнаруженная АВТОМАТИЧЕСКИ (ставит CombatDirector каждые 0.4 с).
## Используется в режимах «огонь без приказа» и «ответный огонь».
var detected_target: Squad
## Когда по этому отряду последний раз стреляли (секунды боя).
## Нужно для режима «ответный огонь»: стреляем только если нас обстреляли.
var fired_upon_time: float = -999.0
## Кто последним стрелял по этому отряду.
var fired_upon_by: Squad
## Сколько секунд «помним» обстрел для ответного огня.
const RETURN_FIRE_MEMORY: float = 8.0
## Приказ «занять позицию и открыть огонь по этой цели» (одинарный ПКМ по врагу).
var hold_fire_target: Squad
## Очередь приказов (Shift): [{"kind": "move", "point": Vector3} | {"kind": "attack", "target": Squad}]
var order_queue: Array[Dictionary] = []
## Статичная заглушка: не двигается, не стреляет, не обнаруживает (M2.1).
var is_dummy: bool = false

# --- Боевое состояние (M2.2/M2.4) ---
## Здоровье бойцов; <= 0 — боец выведен из строя. [ЧЕРНОВИК]
var _health: PackedFloat32Array = PackedFloat32Array()
## Здоровье бойца в начале боя — из данных (soldier.stats.health) или константа.
var _max_health: float = 100.0
## Секунды до следующей очереди.
var _fire_cooldown: float = 0.0
## INF-3 §5: ПОДАВЛЕНИЕ 0…100. Накапливается под обстрелом, восстанавливается
## через SUPPRESSION_RETURN_DELAY после последней атаки.
var suppression: float = 0.0
## Время (combat_time) последней полученной атаки — для задержки восстановления.
var _last_attack_time: float = -999.0
## Всего нанесено подавления (статистика).
var suppression_dealt: float = 0.0
## INF-3: очередь визуальных выстрелов — один элемент на суб-пакет.
## Хранит, КТО стрелял, чтобы трассер шёл от нужного бойца.
var _visual_shots: Array[Dictionary] = []
## INF-3: сколько визуальных выстрелов реально отрисовано (для тестов).
var visual_shots_drawn: int = 0
## INF-3: сколько трассеров реально отрисовано (каждый 3-й выстрел).
var visual_tracers_drawn: int = 0
## INF-3: счётчик всех выстрелов — для «каждый третий».
var _visual_shot_counter: int = 0
## Статистика боя — для лога и самопроверки.
var shots_events: int = 0
var hits_dealt: int = 0
var soldiers_lost: int = 0

# ==========================================================================
# INF-1 — HP-ПУЛ ОТРЯДА И ПОРЯДОК ПОТЕРЬ
# ==========================================================================
## Максимальный HP-пул отряда (из data/squads.json: hp_total).
var hp_max: float = 50.0
## Текущий HP-пул. Урон идёт СЮДА, а не по отдельным бойцам.
var hp_pool: float = 50.0
## HP на одного бойца: каждые столько урона — одна смерть.
var hp_per_soldier: float = 5.0
## ЕДИНАЯ броня отряда (не по бойцам).
var armor: float = 10.0
## Базовая точность отряда в ПУНКТАХ процента (50 = 50%).
var base_accuracy: float = 50.0
## Порядок смертей (роли). Пусто — смерти идут в порядке построения.
var loss_order: PackedStringArray = PackedStringArray()
## Индексы бойцов в порядке смертей (строится в setup по роли).
var _loss_order_indices: Array[int] = []
## Сколько бойцов уже погибло по порядку.
var _killed_by_order: int = 0
## Всего получено урона (для расчёта порогов смертей).
var damage_taken_total: float = 0.0

# ==========================================================================
# INF-1 — ГРУППЫ ОРУЖИЯ (rifles / mg / rpg / ugl)
# ==========================================================================
## group_id -> WeaponGroup. У каждой группы свой таймер наведения и огня.
var weapon_groups: Dictionary = {}
## Быстрый доступ к группе винтовок (единственная активная в INF-1).
var rifles: WeaponGroup

# ==========================================================================
# INF-1 — ПРИСТРЕЛКА (ranging)
# ==========================================================================
## Якорь стрелка: точка, от которой считается «сдвинулся».
var _ranging_anchor_shooter: Vector3 = Vector3.ZERO
## Якорь цели.
var _ranging_anchor_target: Vector3 = Vector3.ZERO
## Якоря установлены (переустанавливаются ТОЛЬКО когда отряд остановился).
var _anchors_valid: bool = false
## Сколько секунд подряд нет LOS до цели.
var _los_lost_time: float = 0.0
## Причина последнего сброса пристрелки (для инспектора).
var _last_ranging_reset: String = ""
## Заморозить пристрелку (тест-тумблер инспектора).
var _ranging_frozen: bool = false
## Принудительно держать пристрелку в нуле (тест-тумблер инспектора).
var _ranging_force_zero: bool = false

# ==========================================================================
# INF-1 — ЛОГ И ТЕСТОВЫЕ ФОРСИРОВКИ
# ==========================================================================
## Файловый лог боя (ставится из TestPolygon). null — лог выключен.
var combat_log: CombatLog
## Детерминированный RNG отряда (бросок точности).
var _rng := RandomNumberGenerator.new()
## Форсированная дистанция для тестов (м). < 0 — не форсировать.
var _forced_distance: float = -1.0
## Форсированное укрытие цели (0…1). < 0 — не форсировать.
var _forced_cover: float = -1.0
## Пауза алгоритма (инспектор).
var paused: bool = false
## Последний рассчитанный шанс (для инспектора/лога).
var last_chance_percent: float = 0.0
## Последняя дистанция до цели.
var last_distance: float = 0.0
## Последний бонус полосы (пункты).
var last_band_bonus: float = 0.0
## Последняя применённая модификация AP.
var last_ap_multiplier: float = 1.0
## Время боя (с) — для ДПС.
var combat_time: float = 0.0
## Троттлинг лога «линия закрыта».
var _line_blocked_timer: float = 0.0

var _columns: int = 3
var _spacing: float = 1.8
var _rank_gap: float = 2.0
var _move_speed: float = 4.0
var _turn_rate: float = 6.0
var _base_tint: Color = Color(0.36, 0.42, 0.28)

var _positions: PackedVector3Array = PackedVector3Array()
var _facings: PackedFloat32Array = PackedFloat32Array()
## Случайный равномерный паттерн внутри круга (считается один раз в setup).
var _formation_offsets: Array[Vector2] = []

var _anchor: Vector3 = Vector3.ZERO
var _formation_yaw: float = 0.0
var _target: Vector3 = Vector3.ZERO
var _path: Array[Vector3] = []
var _path_index: int = 0
var _has_order: bool = false
var _repath_cooldown: float = 0.0
## Остаток времени жизни маркера точки приказа.
var _marker_time_left: float = 0.0
## Фаза анимации маркера (0…1).
var _marker_wave: float = 0.0
## Сколько раз уже переискивали позицию огня (защита от зацикливания).
var _reposition_attempts: int = 0
const MAX_REPOSITION_ATTEMPTS: int = 3

# --- Позиции бойцов для стрельбы (M2.7) ---
## Целевые позиции бойцов для стрельбы (смещение внутри круга ради LOS).
## Пустой массив — режим выключен, бойцы держат обычный строй.
var _los_slots: PackedVector3Array = PackedVector3Array()
## Активен ли сейчас режим поиска LOS бойцами.
var _los_active: bool = false
## Таймер перепроверки.
var _los_timer: float = 0.0
## Сколько бойцов сейчас реально видят цель (для HUD/тестов).
var _los_visible_count: int = 0
## id цели, под которую назначены позиции (смена цели сбрасывает назначения).
var _los_target_id: int = 0
## Защита от рекурсии при выполнении очереди из _finish_order.
var _executing_queue: bool = false
var _selected: bool = false
var _initialized: bool = false
var _footprint_radius: float = 2.5

var _multimesh_instance: MultiMeshInstance3D
var _multimesh: MultiMesh
var _marker: MeshInstance3D
var _footprint: SquadMarker3D
var _arrow: Sprite3D
var _path_line: MeshInstance3D
## Перерисовывать ли визуал потерь (ставится при получении урона).
var _health_visual_dirty: bool = false


func _process(delta: float) -> void:
	if not _initialized:
		return
	_tick_combat(delta)
	_tick_marker(delta)
	if _has_order:
		_step_anchor(delta)
	# Позиции бойцов для стрельбы (M2.7): считаются только когда отряд СТОИТ
	# и видит цель своим обычным LOS — ровно как просил автор.
	_tick_soldier_los(delta)
	_step_soldiers(delta)
	# Косметика стрельбы — ПОСЛЕ обновления позиций бойцов, иначе трассеры
	# стартовали из прошлогодних точек и «отставали» от отряда.
	_tick_visual_fire(delta)
	_separate_soldiers()
	_push_transforms()
	_update_world_visuals()
	_update_health_visuals()
	if draw_path:
		_push_path_line()


## Тик поиска LOS бойцами (M2.7).
## Условие из ТЗ автора: LOS каждого бойца проверяется ТОЛЬКО когда отряд
## видит цель своим обычным LOS и стоит на месте (не движется).
func _tick_soldier_los(delta: float) -> void:
	if not soldier_los_search or grid == null:
		if _los_active:
			_disable_los_mode()
		return

	var target := manual_target
	var should_run := not _has_order \
		and target != null and is_instance_valid(target) \
		and target.alive_count() > 0 \
		and has_line_to(target)

	if not should_run:
		if _los_active:
			_disable_los_mode()
		return

	# Включаем режим. Позиции НЕ сбрасываются: боец держит уже назначенное место,
	# пока оно валидно — иначе пересчёт каждые 0.25 с заставлял их метаться.
	if not _los_active:
		_los_active = true
		_los_timer = 0.0
		if _los_slots.size() != _positions.size():
			_los_slots.resize(_positions.size())
			_los_slots.fill(Vector3.INF)
		# Новая цель — старые назначения недействительны.
		_los_slots.fill(Vector3.INF)
		_los_target_id = target.get_instance_id()

	# Смена цели обнуляет назначения.
	if _los_target_id != target.get_instance_id():
		_los_target_id = target.get_instance_id()
		_los_slots.resize(_positions.size())
		_los_slots.fill(Vector3.INF)

	_los_timer -= delta
	if _los_timer > 0.0:
		return
	_los_timer = soldier_los_interval
	_recompute_soldier_los(target.get_footprint_center())


## Пересчитать позиции бойцов с линией видимости до цели.
##
## ГЛАВНОЕ ПРАВИЛО СТАБИЛЬНОСТИ: боец, который уже видит цель (из текущей точки
## или из назначенной ему позиции), НЕ ищет новую. Иначе каждые 0.25 с он выбирал
## другое место и «трясся», не заканчивая движение.
##
## Пересчёт нужен только тем, кто ещё не видит цель.
func _recompute_soldier_los(target_pos: Vector3) -> void:
	_los_slots.resize(_positions.size())
	var visible := 0
	# Занятые позиции: куда уже назначен кто-то из бойцов (для резервирования).
	var taken: Array[Vector3] = []

	# Первый проход: собираем тех, кто уже видит цель и не двигается.
	# Их позиции резервируются, чтобы другие не встали на них.
	for index in range(_positions.size()):
		if index < _health.size() and _health[index] <= 0.0:
			_los_slots[index] = Vector3.INF
			continue
		var current := _positions[index]
		var assigned: Vector3 = _los_slots[index]
		# Назначенная позиция ещё действует: боец идёт туда и не пересматривает выбор.
		if assigned != Vector3.INF:
			if grid.line_clear_world(assigned, target_pos):
				taken.append(assigned)
				# Считаем видимым, только если уже дошёл до неё.
				if _at_slot(index, assigned):
					visible += 1
				continue
			# Назначение стало невалидным (позиция потеряла LOS) — сбрасываем.
			_los_slots[index] = Vector3.INF
		# Уже видит из своей текущей точки — держит строй, ничего не меняем.
		if grid.line_clear_world(current, target_pos):
			_los_slots[index] = Vector3.INF
			taken.append(current)
			visible += 1

	# Второй проход: ищем позиции ТОЛЬКО тем, кто не видит и не имеет назначения.
	for index in range(_positions.size()):
		if index < _health.size() and _health[index] <= 0.0:
			continue
		if _los_slots[index] != Vector3.INF:
			continue
		if grid.line_clear_world(_positions[index], target_pos):
			continue
		var found := _find_soldier_los_slot(index, target_pos, taken)
		_los_slots[index] = found
		if found != Vector3.INF:
			taken.append(found)
	_los_visible_count = visible


## Дошёл ли боец до назначенной позиции (допуск на точность движения).
func _at_slot(index: int, slot: Vector3) -> bool:
	if index >= _positions.size():
		return false
	var delta := Vector2(_positions[index].x - slot.x, _positions[index].z - slot.z)
	return delta.length() <= 0.25


## Поиск точки внутри круга отделения, откуда боец видит цель.
## taken — уже занятые/зарезервированные позиции (своих бойцов).
## Возвращает Vector3.INF, если такой точки нет (боец остаётся в строю).
func _find_soldier_los_slot(
		index: int,
		target_pos: Vector3,
		taken: Array[Vector3] = []
) -> Vector3:
	var limit := maxf(_footprint_radius - circle_margin, 0.3)
	var base_slot := _soldier_slot(index)
	# Кандидаты: точки по кругу вокруг ЦЕНТРА отряда (внутри радиуса круга).
	# Начинаем с позиции бойца и расходимся по спирали.
	var candidates: Array[Vector3] = []
	candidates.append(base_slot)
	var rings := 3
	var per_ring := maxi(soldier_los_candidates / rings, 3)
	for ring in range(1, rings + 1):
		var radius := limit * float(ring) / float(rings)
		for step in range(per_ring):
			var angle := TAU * float(step) / float(per_ring)
			# Смещение угла на каждом кольце, чтобы точки не ложились в линию.
			angle += float(ring) * 0.4
			candidates.append(_anchor + Vector3(cos(angle), 0.0, sin(angle)) * radius)

	for candidate in candidates:
		# Инвариант: боец всегда внутри круга отделения.
		var delta := candidate - _anchor
		delta.y = 0.0
		if delta.length() > limit:
			continue
		# Позиция не должна быть в стене (боец не стоит в геометрии).
		if grid.is_block_move(grid.world_to_cell(candidate)):
			continue
		# Позиция не должна быть занята другим бойцом — иначе двое сойдутся
		# в одну точку и «застрянут», толкаясь.
		if _is_spot_taken(candidate, taken, index):
			continue
		if grid.line_clear_world(candidate, target_pos):
			return candidate
	return Vector3.INF


## Занята ли точка другим бойцом (из списка reserved) или стоящим на месте.
## index — свой боец, его позицию не учитываем.
func _is_spot_taken(point: Vector3, reserved: Array[Vector3], index: int) -> bool:
	var min_distance := soldier_separation
	# Зарезервированные позиции (уже назначены другим бойцам в этом проходе).
	for other in reserved:
		if Vector2(other.x - point.x, other.z - point.z).length() < min_distance:
			return true
	# Текущие позиции бойцов, которые уже видят цель и стоят на месте.
	for other_index in range(_positions.size()):
		if other_index == index:
			continue
		if other_index < _health.size() and _health[other_index] <= 0.0:
			continue
		var other := _positions[other_index]
		if Vector2(other.x - point.x, other.z - point.z).length() < min_distance:
			return true
	return false


## Выключить режим поиска LOS: бойцы возвращаются в обычный строй.
func _disable_los_mode() -> void:
	_los_active = false
	_los_timer = 0.0
	_los_slots = PackedVector3Array()
	_los_visible_count = 0


## Сколько бойцов сейчас видят цель (для HUD/тестов).
func get_los_visible_count() -> int:
	return _los_visible_count


## Активен ли режим поиска LOS бойцами.
func is_los_mode_active() -> bool:
	return _los_active


## Инициализация из data/squads.json (squad_def) + data/soldiers.json (soldier_defs_by_id).
func setup(squad_def: Dictionary, soldier_defs_by_id: Dictionary) -> void:
	squad_id = str(squad_def.get("id", "squad"))

	soldier_defs.clear()
	var ids: Variant = squad_def.get("soldier_ids", [])
	if typeof(ids) == TYPE_ARRAY:
		for entry in ids:
			var soldier_id := str(entry)
			var definition: Dictionary = soldier_defs_by_id.get(soldier_id, {})
			if definition.is_empty():
				push_warning("Squad '%s': нет данных бойца '%s'" % [squad_id, soldier_id])
				definition = {"id": soldier_id, "name": soldier_id}
			soldier_defs.append(definition)

	var commander_id := str(squad_def.get("commander_id", ""))
	commander_def = soldier_defs_by_id.get(commander_id, {})
	if commander_def.is_empty() and not soldier_defs.is_empty():
		commander_def = soldier_defs[0]
	has_officer = not str(squad_def.get("officer_id", "")).is_empty()

	var formation: Variant = squad_def.get("formation", {})
	if typeof(formation) == TYPE_DICTIONARY:
		_columns = maxi(int(formation.get("columns", _columns)), 1)
		_spacing = float(formation.get("spacing", _spacing))
		_rank_gap = float(formation.get("rank_gap", _rank_gap))
	_move_speed = float(squad_def.get("move_speed", _move_speed))
	_turn_rate = float(squad_def.get("turn_rate", _turn_rate))
	view_radius = float(squad_def.get("view_radius", view_radius))
	_base_tint = _color_from_array(squad_def.get("accent_color", []), _base_tint)

	# --- INF-1: HP-пул, броня, базовая точность, порядок потерь ---
	hp_max = maxf(float(squad_def.get("hp_total", hp_max)), 1.0)
	hp_per_soldier = maxf(float(squad_def.get("hp_per_soldier", hp_per_soldier)), 0.01)
	hp_pool = hp_max
	armor = float(squad_def.get("armor", armor))
	base_accuracy = float(squad_def.get("base_accuracy", base_accuracy))
	damage_taken_total = 0.0
	_killed_by_order = 0
	_build_loss_order(squad_def)
	_rng.seed = _make_seed(squad_id)

	_anchor = _vector3_from_array(squad_def.get("spawn_position", []), Vector3.ZERO)
	_formation_yaw = deg_to_rad(float(squad_def.get("spawn_facing_deg", 0.0)))

	_footprint_radius = _compute_footprint_radius()
	# Паттерн строится ДО расстановки: он зависит от радиуса круга.
	_build_formation_scatter()
	_positions.resize(soldier_defs.size())
	_facings.resize(soldier_defs.size())
	_health.resize(soldier_defs.size())
	for index in range(soldier_defs.size()):
		_positions[index] = _soldier_slot(index)
		_facings[index] = _formation_yaw
		# INF-1: _health теперь бинарный флаг жизни (1 = жив, 0 = выведен).
		_health[index] = 1.0

	is_dummy = bool(squad_def.get("is_dummy", false))
	team = str(squad_def.get("team", team))

	_build_visuals()
	_refresh_colors()
	_initialized = true
	_push_transforms()
	_update_world_visuals()


## INF-1: построить порядок смертей (роли -> индексы бойцов в построении).
## Если loss_order не задан — смерти идут в порядке построения.
func _build_loss_order(squad_def: Dictionary) -> void:
	_loss_order_indices.clear()
	loss_order = PackedStringArray()
	var raw: Variant = squad_def.get("loss_order", [])
	if typeof(raw) == TYPE_ARRAY and not (raw as Array).is_empty():
		for entry in raw:
			loss_order.append(str(entry))
	# Сопоставляем роль с индексом бойца.
	for role in loss_order:
		var found := -1
		for index in range(soldier_defs.size()):
			var definition: Dictionary = soldier_defs[index]
			if str(definition.get("role", "")) == role:
				found = index
				break
		if found >= 0:
			_loss_order_indices.append(found)
	# Добиваем бойцами, которых нет в списке (страховка от расхождения данных).
	for index in range(soldier_defs.size()):
		if not _loss_order_indices.has(index):
			_loss_order_indices.append(index)


## Детерминированный seed отряда (MECHANICS §1: одинаковый seed → одинаковый бой).
func _make_seed(id: String) -> int:
	var value := 1337
	for character in id:
		value = (value * 31 + character.unicode_at(0)) & 0x7FFFFFFF
	return value


## Подключить группы оружия (INF-1.1). weapon_defs — массив словарей из data.
## Создаются ВСЕ 4 группы (rifles/mg/rpg/ugl), но активна только enabled.
func setup_weapon_groups(weapon_defs: Array) -> void:
	weapon_groups.clear()
	rifles = null
	for entry in weapon_defs:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var definition: Dictionary = entry
		var group := WeaponGroup.new()
		group.setup(definition)
		weapon_groups[group.group_id] = group
		if group.group_id == "rifles":
			rifles = group
	# Совместимость: старая ветка оружия больше не стреляет, но дальность
	# для приказов берём из активной группы.
	if rifles != null:
		weapons_set = WeaponSet.new()
		weapons_set.setup_from_list([_rifle_def_from_group(rifles)])


## Синтетическое описание оружия для WeaponSet (дальность из dist_bands).
func _rifle_def_from_group(group: WeaponGroup) -> Dictionary:
	return {
		"id": group.weapon_id,
		"type": "rifle",
		"tags": ["rifle"],
		"range": group.max_range(),
		"accuracy": base_accuracy / 100.0,
		"damage": group.damage_per_cycle
	}


## Совместимость с M2: подключить оружие одним словарём.
func setup_weapon(weapon_def: Dictionary) -> void:
	setup_weapon_groups([weapon_def])


## Совместимость с M2: набор оружия.
func setup_weapons(weapon_defs: Array) -> void:
	setup_weapon_groups(weapon_defs)


## Тик боя (INF-1): работа групп оружия.
## Обнаружение цели — снаружи (CombatDirector), сам огонь — здесь.
func _tick_combat(delta: float) -> void:
	if paused or is_dummy:
		return

	if _line_blocked_timer > 0.0:
		_line_blocked_timer -= delta

	combat_time += delta
	_tick_suppression(delta)
	_tick_weapon_groups(delta)
	_tick_radiation(delta)
	_tick_digging(delta)


## INF-3 §5.3 — ВОССТАНОВЛЕНИЕ ПОДАВЛЕНИЯ.
## Под обстрелом подавление только накапливается (спада нет). Восстановление
## начинается через 5 с после последней атаки, скорость 2 ед./с.
func _tick_suppression(delta: float) -> void:
	if suppression <= 0.0:
		return
	var since_attack := combat_time - _last_attack_time
	suppression = CombatMath.suppression_decay(suppression, since_attack, delta)


## INF-3 §5.2 — получить подавление от атаки (попадание ИЛИ промах).
func add_suppression(amount: float) -> void:
	if amount <= 0.0:
		return
	suppression = CombatMath.suppression_add(suppression, amount)
	_last_attack_time = combat_time


func get_suppression() -> float:
	return suppression


## PIN (§5.4): не двигается и не стреляет.
func is_pinned() -> bool:
	return suppression >= 90.0


## POLY-1.4 — РАДИАЦИЯ. Тик РАЗ В СЕКУНДУ, не покадрово.
## Источники: укрытие под отрядом (воронка/остов/мусор) + буря.
## Иммунитет: has_rhbz (РХБЗ). Урон идёт в ОБЩИЙ пул HP отделения.
func _tick_radiation(delta: float) -> void:
	_radiation_timer += delta
	if _radiation_timer < RADIATION_TICK:
		return
	var elapsed := _radiation_timer
	_radiation_timer = 0.0

	if has_rhbz:
		return
	if alive_count() <= 0:
		return

	var rate := 0.0
	var source := ""
	if cover_field != null:
		var place := cover_field.occupied_place_of(self)
		if place == null:
			place = cover_field.cover_at(get_footprint_center())
		if place != null and place.def != null and place.def.rad_per_sec > 0.0:
			rate += place.def.rad_per_sec
			source = place.def.display_name
	if storm_field != null and storm_field.is_inside(get_footprint_center()):
		rate += storm_field.rad_per_sec
		source = storm_field.display_name if source.is_empty() \
			else source + " + " + storm_field.display_name

	if rate <= 0.0:
		return

	var damage := rate * elapsed
	radiation_damage_total += damage
	apply_damage_pool(damage)
	if combat_log != null:
		combat_log.log_radiation(squad_id, damage, source, hp_pool)
	if verbose_combat_log:
		print("[РАДИАЦИЯ] отряд '%s' получил %.2f урона от радиации (%s), HP пул %.1f" % [
			squad_id, damage, source, hp_pool])


## POLY-1.5 — ОКОПКА. Прогресс 0…1, прерывается движением (не огнём/PIN).
func _tick_digging(delta: float) -> void:
	if not digging:
		return
	# Движение прерывает окопку (огонь и PIN — нет, §7.5).
	if is_moving():
		cancel_digging("движение")
		return
	_dig_elapsed += delta
	dig_progress = clampf(_dig_elapsed / maxf(_dig_total, 0.01), 0.0, 1.0)
	if _dig_elapsed >= _dig_total:
		_finish_digging()


## Записать в лог «линия закрыта» с троттлингом (не чаще 2 раз в секунду).
func _log_line_blocked(target: Squad) -> void:
	if combat_log == null or target == null:
		return
	if _line_blocked_timer > 0.0:
		return
	_line_blocked_timer = 0.5
	combat_log.log_line_blocked(squad_id, target.squad_id)


## ТЕКУЩАЯ ЦЕЛЬ отряда с учётом режима огня.
##
## Приоритет: ручной приказ игрока → автоматически обнаруженная цель.
## Автоцель используется ТОЛЬКО в режимах «без приказа» и «ответный».
func _current_target() -> Squad:
	if manual_target != null and is_instance_valid(manual_target):
		return manual_target
	if fire_mode == FirePolicy.Mode.HOLD_FIRE:
		return null
	if detected_target == null or not is_instance_valid(detected_target):
		return null
	if detected_target.alive_count() <= 0:
		return null
	return detected_target


## Разрешён ли огонь по этой цели в текущем режиме (INF-1 / M2.5).
##
## «Огонь без приказа» — стреляем по любой обнаруженной цели.
## «Ответный огонь»     — только если по нам стреляли (в пределах памяти).
## «Не стрелять»         — не стреляем никогда.
func _fire_allowed(target: Squad, manual: bool) -> bool:
	match fire_mode:
		FirePolicy.Mode.HOLD_FIRE:
			return false
		FirePolicy.Mode.FIRE_AT_WILL:
			# Ручной приказ и автоцель — оба разрешены.
			return true
		FirePolicy.Mode.RETURN_FIRE:
			# Игрок прямо указал цель — выполняем приказ.
			if manual:
				return true
			# Иначе стреляем только по тому, кто по нам стрелял, и недавно.
			return _was_fired_upon_by(target)
	return false


## Стреляли ли по нам недавно (и именно этот отряд).
func _was_fired_upon_by(target: Squad) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if combat_time - fired_upon_time > RETURN_FIRE_MEMORY:
		return false
	if fired_upon_by != null and is_instance_valid(fired_upon_by):
		return fired_upon_by == target
	# Обстрел был, но источник неизвестен — разрешаем ответить по текущей цели.
	return true


## Отметить, что по этому отряду стреляли (вызывает стреляющая сторона).
func mark_fired_upon(by: Squad) -> void:
	fired_upon_time = combat_time
	fired_upon_by = by


## Сообщить отряду об автоматически обнаруженной цели (из CombatDirector).
func set_detected_target(target: Squad) -> void:
	if detected_target == target:
		return
	detected_target = target
	if target != null and fire_mode == FirePolicy.Mode.FIRE_AT_WILL:
		print("[ОБНАРУЖЕНИЕ] '%s': вижу '%s', открываю огонь (режим «без приказа»)" % [
			squad_id, target.squad_id])


## Текущая цель для инспектора/тестов (ручная или авто).
func get_active_target() -> Squad:
	return _current_target()


## Тик всех групп оружия (INF-1.1). В INF-1 реально стреляет только rifles.
func _tick_weapon_groups(delta: float) -> void:
	var target := _current_target()
	var has_target := target != null and is_instance_valid(target) and target.alive_count() > 0
	var manual := manual_target != null

	for key in weapon_groups.keys():
		var group: WeaponGroup = weapon_groups[key]
		if group == null or not group.is_active():
			continue

		var barrel_count := _count_alive_with_weapon(group.weapon_id)
		var in_range := false
		var can_engage := false

		if has_target:
			var distance := _effective_distance(target)
			in_range = distance <= group.max_range()
			var line_ok := has_line_to(target)
			# Диагностика: цель в дальности, но линия закрыта (ТЗ I5).
			# Троттлинг, чтобы не спамить лог каждый тик.
			if in_range and not line_ok:
				_log_line_blocked(target)
			# Режим огня: HOLD_FIRE блокирует и ручной приказ.
			can_engage = in_range \
				and line_ok \
				and _fire_allowed(target, manual)

		# Пристрелка ведётся только для rifles-группы (INF-1.2).
		if group.group_id == "rifles":
			_update_ranging(delta, target, has_target, can_engage)

		if group.tick(delta, has_target and in_range, can_engage, barrel_count, is_moving()):
			_fire_subpacket(target, group)


## Обновить пристрелку (INF-1.2).
## Якоря переустанавливаются ТОЛЬКО когда отряд остановился.
func _update_ranging(delta: float, target: Squad, has_target: bool, can_engage: bool) -> void:
	if rifles == null:
		return
	if _ranging_force_zero:
		rifles.reset_ranging()
		_last_ranging_reset = "принудительно (инспектор)"
		return
	if _ranging_frozen:
		return

	var moving := is_moving()

	# При непрерывном движении пристрелка СТРОГО 0.
	if moving:
		if rifles.ranging_stacks > 0:
			_last_ranging_reset = "отряд движется"
		rifles.reset_ranging()
		_anchors_valid = false
		_los_lost_time = 0.0
		return

	# Отряд стоит: якоря ставятся один раз.
	if not _anchors_valid:
		_ranging_anchor_shooter = get_footprint_center()
		_ranging_anchor_target = target.get_footprint_center() if has_target else Vector3.ZERO
		_anchors_valid = true
		_los_lost_time = 0.0

	if not has_target:
		return

	# 1) LOS потерян более 1.5 с — жёсткий сброс.
	if not can_engage:
		_los_lost_time += delta
		if _los_lost_time > 1.5 and rifles.ranging_stacks > 0:
			_last_ranging_reset = "LOS потерян >1.5 с"
			rifles.reset_ranging()
		return
	_los_lost_time = 0.0

	# 2) Стрелок сместился более 5 м от якоря — сброс.
	var shooter_offset := get_footprint_center().distance_to(_ranging_anchor_shooter)
	if shooter_offset > 5.0:
		if rifles.ranging_stacks > 0:
			_last_ranging_reset = "стрелок сместился %.1f м" % shooter_offset
		rifles.reset_ranging()
		return

	# 3) Цель сместилась более 5 м от якоря — сброс.
	var target_offset := target.get_footprint_center().distance_to(_ranging_anchor_target)
	if target_offset > 5.0:
		if rifles.ranging_stacks > 0:
			_last_ranging_reset = "цель сместилась %.1f м" % target_offset
		rifles.reset_ranging()
		return


## Выпустить ОДИН подпакет (INF-1.1). Одно событие атаки:
## одна проверка линии по сетке, один бросок, расход БК.
func _fire_subpacket(target: Squad, group: WeaponGroup) -> void:
	if target == null or not is_instance_valid(target):
		return
	if group == null or not group.has_ammo():
		return

	var barrel_count := _count_alive_with_weapon(group.weapon_id)
	if barrel_count <= 0:
		return

	# 1) ОДНА проверка линии по сетке на подпакет (raycast в бою запрещён).
	if not has_line_to(target):
		if combat_log != null:
			combat_log.log_line_blocked(squad_id, target.squad_id)
		return

	var distance := _effective_distance(target)
	if distance > group.max_range():
		return

	# 2) Стрелок подпакета — случайно среди живых, с весом по меткости.
	var shooter_index := _pick_shooter_weighted(group.weapon_id)
	var shooter_name := _soldier_name(shooter_index)
	group.last_shooter_index = shooter_index

	# 3) ТОЧНОСТЬ (INF-3 §2.4/§3.4).
	#    base × (1 + пристрелка) + бонус_полосы + штраф_движения
	#    + модификатор_режима (МГ)  → затем × множитель подавления стрелка.
	#    Укрытие сюда НЕ входит (POLY-1: оно режет урон).
	var band_bonus := CombatMath.distance_bonus(
		distance, group.dist_bands, group.band_bonus, group.fixed_magnification_min)
	var move_penalty := group.move_penalty if is_moving() else 0.0
	var mode_modifier := group.accuracy_modifier()
	var chance_percent := CombatMath.accuracy_percent(
		group.base_accuracy,
		group.ranging_value(),
		band_bonus,
		move_penalty,
		mode_modifier,
		suppression
	)
	var chance := clampf(chance_percent / 100.0, 0.0, 1.0)

	# 4) Бросок точности: попал -> урон, промах -> 0 урона.
	var roll := _rng.randf()
	var hit := roll < chance

	# 5) Расход БК из ОБЩЕГО пула группы.
	var spent := group.consume_ammo()

	# 6) Урон: subpacket_damage × множитель AP/броня × МНОЖИТЕЛЬ УКРЫТИЯ.
	#    POLY-1.3: укрытие режет УРОН (не шанс). cover_ignore — из оружия.
	var raw_damage := group.subpacket_damage(barrel_count)
	var ap_mult := CombatMath.ap_multiplier(group.ap, target.get_armor())
	var cover_mult := _cover_damage_multiplier(target, group, "ballistic")
	var damage := raw_damage * ap_mult * cover_mult if hit else 0.0
	var killed := target.apply_damage_pool(damage) if hit else 0
	# POLY-1.3: множитель укрытия пишем в лог (тесты B1/B3/C1–C5).
	if combat_log != null and cover_mult < 0.999:
		var cover_place := target.current_cover_place()
		combat_log.log_cover(squad_id, target.squad_id,
			cover_place.def.id if cover_place != null else "?",
			"ballistic", cover_mult)

	# 7) ПОДАВЛЕНИЕ цели (INF-3 §5.2): начисляется за КАЖДЫЙ пакет —
	#    и при попадании, и при промахе. Спада под обстрелом нет.
	var suppression_added := group.suppression_per_packet()
	target.add_suppression(suppression_added)
	suppression_dealt += suppression_added
	group.suppression_total += suppression_added

	# 8) Цель запоминает, что по ней стреляли — это включает её «ответный огонь».
	target.mark_fired_upon(self)

	# 9) Пристрелка растёт за каждый подпакет. Но при движении она СТРОГО 0:
	# приказ движения не мешает стрелять, однако пристрелка на ходу не растёт.
	if not is_moving():
		group.add_ranging_stack()

	# 10) Статистика + лог.
	group.subpackets_total += 1
	# Отметка фактического выстрела: к ней привязан визуал (трассеры/вспышки).
	_last_subpacket_time = combat_time
	# INF-3: визуальный выстрел от фактического стрелка.
	# Винтовки: 8 разных бойцов за цикл — огонь рассыпан по отделению.
	# Пулемёт: один пулемётчик бьёт очередями с одной точки — плотность видна.
	if tracer_fx != null or muzzle_fx != null:
		_visual_shots.append({
			"shooter": shooter_index,
			"target": target,
			# Трассер рисуем на каждый ТРЕТИЙ выстрел (просьба автора).
			# Вспышка — на каждый.
			"tracer": (_visual_shot_counter % TRACER_EVERY_N_SHOTS) == 0,
		})
		_visual_shot_counter += 1
	if hit:
		group.hits_total += 1
		group.damage_total += damage
	shots_events += 1
	if hit:
		hits_dealt += 1

	last_chance_percent = chance_percent
	last_distance = distance
	last_band_bonus = band_bonus
	last_ap_multiplier = ap_mult

	if combat_log != null:
		combat_log.log_subpacket({
			"time": combat_time,
			"squad": squad_id,
			"target": target.squad_id,
			"shooter": shooter_name,
			"roll": roll,
			"chance": chance_percent,
			"hit": hit,
			"damage": damage,
			"ap_mult": ap_mult,
			"distance": distance,
			"band_bonus": band_bonus,
			"ranging": group.ranging_multiplier(),
			"ranging_stacks": group.ranging_stacks,
			"target_hp": target.get_hp_pool(),
			"killed": killed,
			"ammo": group.ammo_pool
		})


## Случайный живой стрелок группы с весом по меткости бойца.
func _pick_shooter_weighted(weapon_id: String) -> int:
	var candidates: Array[int] = []
	var weights: Array[float] = []
	var total := 0.0
	for index in range(soldier_defs.size()):
		if not _is_alive(index):
			continue
		if not _has_weapon(index, weapon_id):
			continue
		var definition: Dictionary = soldier_defs[index]
		var stats: Variant = definition.get("stats", {})
		var accuracy := 0.5
		if typeof(stats) == TYPE_DICTIONARY:
			accuracy = maxf(float((stats as Dictionary).get("accuracy", 0.5)), 0.01)
		candidates.append(index)
		weights.append(accuracy)
		total += accuracy
	if candidates.is_empty():
		return -1
	var pick := _rng.randf() * total
	for i in range(candidates.size()):
		pick -= weights[i]
		if pick <= 0.0:
			return candidates[i]
	return candidates[candidates.size() - 1]


## Живой ли боец.
func _is_alive(index: int) -> bool:
	if index < 0 or index >= _health.size():
		return false
	return _health[index] > 0.0


## Есть ли у бойца оружие группы.
func _has_weapon(index: int, weapon_id: String) -> bool:
	if index < 0 or index >= soldier_defs.size():
		return false
	var definition: Dictionary = soldier_defs[index]
	var weapons: Variant = definition.get("weapons", [])
	if typeof(weapons) == TYPE_ARRAY:
		for entry in weapons:
			if str(entry) == weapon_id:
				return true
	return str(definition.get("weapon", "")) == weapon_id


## Сколько ЖИВЫХ бойцов с этим оружием (= N для группы).
func _count_alive_with_weapon(weapon_id: String) -> int:
	var count := 0
	for index in range(soldier_defs.size()):
		if _is_alive(index) and _has_weapon(index, weapon_id):
			count += 1
	return count


func _soldier_name(index: int) -> String:
	if index < 0 or index >= soldier_defs.size():
		return "—"
	return str((soldier_defs[index] as Dictionary).get("name", "—"))


## Эффективная дистанция до цели с учётом тест-форсировки (инспектор).
func _effective_distance(target: Squad) -> float:
	if _forced_distance >= 0.0:
		return _forced_distance
	if target == null:
		return INF
	return distance_to_squad(target)


## POLY-1.3 — МНОЖИТЕЛЬ УРОНА ОТ УКРЫТИЯ ЦЕЛИ.
## Учитывает тип укрытия цели, направленность (угол на стрелка) и cover_ignore
## оружия. Возвращает 1.0, если цель в открытой местности.
##
## channel: "ballistic" | "he".
func _cover_damage_multiplier(target: Squad, group: WeaponGroup,
		channel: String) -> float:
	if _forced_cover >= 0.0:
		return _forced_cover
	if target == null or cover_field == null:
		return 1.0
	# Здание: цель «внутри» — множитель по типу здания.
	var occupied := cover_field.occupied_place_of(target)
	if occupied != null and occupied.def != null:
		return occupied.multiplier_for(get_footprint_center(), channel,
			group.cover_ignore if group != null else 0.0, false)
	var point := target.get_footprint_center()
	return cover_field.multiplier_at(point, get_footprint_center(), channel,
		group.cover_ignore if group != null else 0.0, false)


## Укрытие, в котором стоит отряд (или null).
func current_cover_place() -> CoverPlace:
	if cover_field == null:
		return null
	var occupied := cover_field.occupied_place_of(self)
	if occupied != null:
		return occupied
	return cover_field.cover_at(get_footprint_center())


## Множитель укрытия отряда по каналу (для инспектора/панели).
func own_cover_multiplier(channel: String) -> float:
	var place := current_cover_place()
	if place == null:
		return 1.0
	return place.def.channel_multiplier(channel)


# ==========================================================================
# POLY-1.5 — ОКОПКА
# ==========================================================================

## Начать окопку (кнопка «Окопаться»). 30 с, слотов = живых бойцов.
## Возвращает false, если копать нельзя (уже копает / нет бойцов / движется).
func start_digging() -> bool:
	if digging or is_moving() or alive_count() <= 0 or cover_field == null:
		return false
	digging = true
	_dig_elapsed = 0.0
	_dig_total = DIG_DURATION
	dig_progress = 0.0
	if combat_log != null:
		combat_log.log_digging(squad_id, "начало")
	print("[ОКОПКА] '%s': начало, %.0f с, слотов %d" % [
		squad_id, DIG_DURATION, alive_count()])
	return true


## Прервать окопку (движение или приказ). Прогресс сбрасывается.
func cancel_digging(reason: String) -> void:
	if not digging:
		return
	digging = false
	_dig_elapsed = 0.0
	_dig_total = 0.0
	dig_progress = 0.0
	if combat_log != null:
		combat_log.log_digging(squad_id, "сброс: " + reason)
	print("[ОКОПКА] '%s': сброс (%s)" % [squad_id, reason])


## Завершить окопку: создать area terrain foxhole под отрядом.
func _finish_digging() -> void:
	digging = false
	dig_progress = 1.0
	var worker_count := alive_count()
	if cover_field == null or worker_count <= 0:
		return
	var def := cover_field.get_def("foxhole")
	if def == null:
		return

	# Докопка: если рядом уже есть наш окоп — добавляем слоты (терраин растёт).
	var existing := cover_field.cover_at(get_footprint_center())
	if existing != null and existing.def != null and existing.def.id == "foxhole":
		existing.capacity_slots += worker_count
		if combat_log != null:
			combat_log.log_digging(squad_id, "докопка +%d слотов" % worker_count)
		print("[ОКОПКА] '%s': докопано +%d слотов (всего %d)" % [
			squad_id, worker_count, existing.capacity_slots])
		return

	var place := CoverPlace.new()
	place.setup(def, 0, get_footprint_center(), 0.0,
		Vector2(_footprint_radius, _footprint_radius))
	place.capacity_slots = worker_count
	cover_field.register(place)
	if combat_log != null:
		combat_log.log_digging(squad_id, "завершено, слотов %d" % worker_count)
	print("[ОКОПКА] '%s': готово, окоп на %d слотов" % [squad_id, worker_count])


## Докопать готовый окоп (кнопка «Докопать»).
func start_digging_more() -> bool:
	if digging or is_moving() or alive_count() <= 0 or cover_field == null:
		return false
	var existing := cover_field.cover_at(get_footprint_center())
	if existing == null or existing.def == null or existing.def.id != "foxhole":
		return false
	if existing.free_slots() >= alive_count():
		return false
	digging = true
	_dig_elapsed = 0.0
	_dig_total = DIG_DURATION
	dig_progress = 0.0
	if combat_log != null:
		combat_log.log_digging(squad_id, "начало докопки")
	return true


## POLY-1.6 — ЭФФЕКТИВНЫЙ РАДИУС ОБЗОРА с учётом бури (§5: обзор наружу ×0.50).
## Скрытность здания/укрытия обзор НЕ меняет — только буря.
func effective_view_radius() -> float:
	if storm_field == null:
		return view_radius
	return view_radius * storm_field.vision_out_multiplier(get_footprint_center())


## POLY-1.6 — МНОЖИТЕЛЬ ОБНАРУЖИМОСТИ отряда (§5: внутрь бури ×0.30).
## Используется тем, кто ищет цель: чем меньше, тем труднее заметить.
func detection_multiplier() -> float:
	if storm_field == null:
		return 1.0
	return storm_field.detect_in_multiplier(get_footprint_center())


## POLY-1.6 — МНОЖИТЕЛЬ СКОРОСТИ (буря ×0.75).
func storm_speed_multiplier() -> float:
	if storm_field == null:
		return 1.0
	return storm_field.speed_multiplier(get_footprint_center())


## Идёт ли окопка.
func is_digging() -> bool:
	return digging


# ==========================================================================
# POLY-1.3 — ЗАНЯТИЕ ЗДАНИЯ
# ==========================================================================

## Войти в здание. Отряд убирается с карты (скрывается визуал), на объекте
## ставится маркер «занято». Возвращает false, если мест нет.
func enter_building(place: CoverPlace) -> bool:
	if place == null or place.def == null or cover_field == null:
		return false
	if place.def.kind != CoverDef.Kind.BUILDING or not place.def.occupiable:
		return false
	if not place.can_admit(alive_count()):
		print("[ЗДАНИЕ] '%s': нет мест в '%s' (нужно %d, свободно %d)" % [
			squad_id, place.def.display_name, alive_count(), place.free_slots()])
		return false
	if not cover_field.occupy(self, place):
		return false
	in_building = true
	# Отряд убирается с карты: визуал скрыт, коллизия не мешает.
	visible = false
	_has_order = false
	_path.clear()
	_path_index = 0
	# Скрытность и обзор НЕ меняются (§2): view_radius остаётся как есть.
	if combat_log != null:
		combat_log.log_building(squad_id, "вход", place.def.display_name)
	print("[ЗДАНИЕ] '%s': занял '%s' (%d/%d слотов)" % [
		squad_id, place.def.display_name, place.occupied_slots, place.capacity_slots])
	return true


## Выйти из здания на ближайшую свободную клетку по периметру.
func exit_building() -> bool:
	if not in_building or cover_field == null:
		return false
	var place := cover_field.occupied_place_of(self)
	cover_field.release(self)
	in_building = false
	visible = true
	# Выходим к фасаду: смещение за габарит объекта.
	if place != null:
		var offset := Vector3(0.0, 0.0, place.half_extents.y + _footprint_radius + 1.0)
		relocate(place.center + offset)
	if combat_log != null:
		combat_log.log_building(squad_id, "выход", "")
	print("[ЗДАНИЕ] '%s': вышел наружу" % squad_id)
	return true


## В здании ли отряд.
func is_in_building() -> bool:
	return in_building


# --- Тест-форсировки для инспектора (INF-1.6) ---

## КНОПКА F — СТОП: сброс ВСЕХ приказов и остановка движения.
##
## По просьбе автора: если юнит куда-то едет и стреляет, F останавливает его
## и сбрасывает приказ стрельбы. Дальше он может снова открыть огонь, если
## режим позволяет («без приказа» / «ответный» при выполнении их условий) —
## автоцель НЕ сбрасывается, сбрасывается только РУЧНОЙ приказ.
func stop_all_orders() -> void:
	# Сброс движения.
	_has_order = false
	_path.clear()
	_path_index = 0
	_repath_cooldown = 0.0
	_hide_marker()
	# Сброс ручного приказа стрельбы.
	manual_target = null
	hold_fire_target = null
	# Сброс очереди приказов и переискивания позиции.
	order_queue.clear()
	_reposition_attempts = 0
	# Сброс боевого цикла и пристрелки: прицел «сбит» остановкой.
	if rifles != null:
		rifles.reset_state()
		rifles.reset_ranging()
	_anchors_valid = false
	_los_lost_time = 0.0
	_last_ranging_reset = "сброс приказов (F)"
	print("[СТОП] '%s': все приказы сброшены, огонь прекращён" % squad_id)


## Остановлено ли отделение (нет приказов движения).
func is_stopped() -> bool:
	return not _has_order and _path.is_empty()


func set_forced_distance(value: float) -> void:
	_forced_distance = value


func set_forced_cover(value: float) -> void:
	_forced_cover = value


func clear_forced_conditions() -> void:
	_forced_distance = -1.0
	_forced_cover = -1.0


func set_ranging_frozen(value: bool) -> void:
	_ranging_frozen = value


func set_ranging_force_zero(value: bool) -> void:
	_ranging_force_zero = value


func reset_ranging_now() -> void:
	if rifles != null:
		rifles.reset_ranging()
	_last_ranging_reset = "вручную (инспектор)"


## Шаг на ОДИН подпакет (кнопка инспектора). Работает и на паузе.
func step_one_subpacket() -> void:
	if rifles == null:
		return
	if manual_target == null or not is_instance_valid(manual_target):
		return
	_fire_subpacket(manual_target, rifles)


# --- приказы и выделение ---

## Приказ движения (ПКМ по земле). true — принят, false — отклонён (круг не пролезет).
## Круг отделения обходит препятствия: путь строится с клиренсом радиуса круга.
func order_move_to(point: Vector3) -> bool:
	if not _initialized:
		return false
	# INF-3 §5.4: PIN — отделение прижато, двигаться не может.
	if is_pinned():
		print("Приказ отклонён: '%s' прижат (PIN)" % squad_id)
		return false
	# INF-1 (ТЗ B7): если оружие стреляет на ходу, цель атаки СОХРАНЯЕТСЯ —
	# цикл огня не приостанавливается при движении отряда.
	var keep_target := rifles != null and rifles.is_active() and rifles.can_fire_on_move
	if not keep_target:
		manual_target = null
	hold_fire_target = null
	var target := Vector3(point.x, 0.0, point.z)

	if grid != null and grid.is_block_move(grid.world_to_cell(target)):
		print("Приказ отклонён: клетка %s непроходима (blockMove)" % str(grid.world_to_cell(target)))
		return false

	var path := _build_path(target)
	if path.is_empty():
		print("Приказ отклонён: круг отделения не пролезет к (%.1f, %.1f)" % [target.x, target.z])
		return false

	# Круг подтягивается к ближайшей точке, где он влезает (цель могла быть вплотную к руине).
	var goal: Vector3 = path[path.size() - 1]
	if grid != null:
		var adjusted := grid.nearest_clearance_free_cell(
			grid.world_to_cell(target), _footprint_radius
		)
		if adjusted != GridData.NO_CELL:
			goal = grid.cell_center(adjusted)

	_target = goal
	_path = path
	_path_index = 0
	_has_order = true
	_show_marker(_target)
	return true


# --- приказы по врагу (M2.5) ---

## ПКМ по врагу: встать на месте и открыть огонь по указанной цели.
## Цель выбирает ИГРОК — режим огня не отменяет приказ, только HOLD_FIRE блокирует.
## true — приказ принят.
func order_attack_hold(target: Squad) -> bool:
	if not _initialized or target == null or not is_instance_valid(target):
		return false
	# Отряд останавливается на месте (сбрасывает маршрут).
	_finish_order()
	manual_target = target
	hold_fire_target = target
	var distance := distance_to_squad(target)
	var limit := weapon_range_against(target)
	print("Приказ огня '%s' → '%s' на месте (%.1f м, дальность %.0f м)%s" % [
		squad_id, target.squad_id, distance, limit,
		"" if distance <= limit else " — цель вне дальности, отряд не достаёт"
	])
	return true


## Двойной ПКМ по врагу: выйти на позицию, ОТКУДА ЦЕЛЬ ВИДНА, и открыть огонь.
##
## Правила:
## - эффективная дистанция = минимальная дальность по оружию отряда (без пистолетов),
##   против техники — только противотанковое оружие (M2.5);
## - но одной дистанции мало: если цель за стеной (нет LOS), отряд должен ОБОЙТИ
##   укрытие и встать так, чтобы линия по сетке была чистой. Иначе он просто
##   упрётся в стену на «правильной» дистанции и не увидит врага.
##
## Порядок: уже видим и в дистанции → стоим; иначе ищем позицию по кольцам вокруг
## цели (от ближнего к дальнему), где линия чистая и круг отряда влезает.
func order_attack_close(target: Squad) -> bool:
	if not _initialized or target == null or not is_instance_valid(target):
		return false
	var kind := target.unit_kind
	if weapons_set != null and not weapons_set.can_engage(kind):
		print("Приказ отклонён: '%s' нечем бить цель '%s' (%s)" % [
			squad_id, target.squad_id, kind])
		return false

	var approach: float = _approach_distance(kind)
	var target_pos := target.get_footprint_center()
	var current := get_footprint_center()
	var distance := current.distance_to(target_pos)
	var can_see := _has_line_to_point(target_pos)

	manual_target = target
	hold_fire_target = target

	# 1) Уже видим и уже в эффективной дистанции — стреляем с места.
	if can_see and distance <= approach:
		_finish_order()
		print("Приказ сближения '%s' → '%s': цель видна и в дистанции (%.1f ≤ %.0f м)" % [
			squad_id, target.squad_id, distance, approach])
		return true

	# 2) Ищем позицию, откуда цель видна и куда круг отделения может дойти.
	var stand_point := _find_firing_position(target_pos, approach)
	if stand_point == Vector3.INF:
		# Позиций не нашлось — идём по прямой на дистанцию (лучшее из возможного).
		print("Приказ сближения '%s' → '%s': видимой позиции не найдено, идём напрямую" % [
			squad_id, target.squad_id])
		var direction := current - target_pos
		direction.y = 0.0
		if direction.length() < 0.001:
			direction = Vector3.FORWARD
		stand_point = target_pos + direction.normalized() * approach

	# Точка уже проверена на клиренс круга и наличие пути в _find_firing_position,
	# поэтому order_move_to должен её принять. Если нет — приказ невыполним.
	if not order_move_to(stand_point):
		print("Приказ отклонён: '%s' не может дойти до позиции огня" % squad_id)
		return false

	# order_move_to сбрасывает цель — возвращаем её после движения.
	manual_target = target
	hold_fire_target = target
	print("Приказ сближения '%s' → '%s': цель %s, идём на позицию %.0f м от цели (сейчас %.1f м)" % [
		squad_id, target.squad_id,
		"видна" if _has_line_to_point(target_pos) else "за укрытием",
		Vector2(stand_point.x - target_pos.x, stand_point.z - target_pos.z).length(),
		distance])
	return true


## Ищет точку, откуда цель видна, выбирая МИНИМАЛЬНОЕ перемещение.
##
## Сэмплируем кольца ВОКРУГ ТЕКУЩЕЙ ПОЗИЦИИ от малого радиуса к большему:
## первая найденная валидная точка автоматически требует наименьшего пути.
## Это даёт естественное поведение «шагнуть в сторону из-за стены», а не
## «убежать на 140 метров на другой конец карты».
##
## Условия кандидата: в пределах эффективной дистанции от цели, круг отряда
## влезает в клетку, линия до цели чистая, путь из текущей точки существует.
func _find_firing_position(target_pos: Vector3, approach: float) -> Vector3:
	if grid == null:
		return Vector3.INF
	var current := get_footprint_center()
	var distance_to_target := current.distance_to(target_pos)
	# Уже видно И уже в дистанции — никуда идти не надо.
	# (Видно, но далеко — это не повод стоять: надо подойти на дистанцию.)
	if distance_to_target <= approach and _line_clear_between(current, target_pos):
		return current

	# Максимальное перемещение: чтобы дотянуться до дистанции, если цель далеко,
	# плюс запас на обход укрытия.
	var max_travel := maxf(distance_to_target - approach + 20.0, 60.0)
	max_travel = minf(max_travel, 260.0)

	# Кольца от малого к большому; 16 направлений достаточно для обхода стены.
	const DIRECTIONS := 16
	var ring := 4.0
	while ring <= max_travel:
		for step in range(DIRECTIONS):
			var angle := TAU * float(step) / float(DIRECTIONS)
			var candidate := current + Vector3(cos(angle), 0.0, sin(angle)) * ring
			# 1) В пределах эффективной дистанции от цели.
			if candidate.distance_to(target_pos) > approach:
				continue
			var cell := grid.world_to_cell(candidate)
			if not grid.is_inside(cell):
				continue
			# 2) Круг отделения должен влезать (иначе застрянет в стене).
			if not grid.is_clearance_free(cell, _footprint_radius):
				continue
			# 3) Главное: из этой точки цель ВИДНА по сетке.
			if not _line_clear_between(candidate, target_pos):
				continue
			# 4) Путь должен существовать.
			var path := grid.find_path_with_clearance(
				grid.world_to_cell(current), cell, _footprint_radius
			)
			if path.is_empty():
				continue
			return candidate
		ring += 4.0
	return Vector3.INF


## Есть ли чистая линия от ТЕКУЩЕЙ позиции отряда до точки (по сетке).
func _has_line_to_point(point: Vector3) -> bool:
	if grid == null:
		return true
	return grid.line_clear_world(get_footprint_center(), point)


## Есть ли чистая линия между двумя произвольными точками (по сетке).
func _line_clear_between(from_point: Vector3, to_point: Vector3) -> bool:
	if grid == null:
		return true
	return grid.line_clear_world(from_point, to_point)


## Дальность оружия отряда против конкретного типа цели (INF-1: из группы rifles).
func weapon_range_against(target: Squad) -> float:
	if weapons_set != null:
		return weapons_set.effective_range(target.unit_kind if target != null else "infantry")
	if rifles != null:
		return rifles.max_range()
	return 0.0


## Дистанция подхода для типа цели.
func _approach_distance(kind: String) -> float:
	if weapons_set != null:
		return weapons_set.approach_distance(kind)
	if rifles != null:
		return rifles.max_range() * 0.9
	return 0.0


## Поставить приказ в очередь (Shift + ПКМ). Не выполняется сразу.
## Пинг точки играет СРАЗУ — игрок должен видеть, куда он поставил приказ в очередь.
func queue_order(order: Dictionary) -> void:
	order_queue.append(order)
	var kind := str(order.get("kind", "move"))
	if kind == "move":
		var point: Vector3 = order.get("point", Vector3.ZERO)
		_show_marker(point)
	elif kind == "attack":
		var target = order.get("target")
		if target != null and is_instance_valid(target):
			_show_marker(target.get_footprint_center())
	print("Очередь '%s': +%s (всего %d)" % [squad_id, kind, order_queue.size()])


## Очистить очередь приказов.
func clear_order_queue() -> void:
	order_queue.clear()


## Копия очереди для отрисовки в Alt-режиме.
func get_order_queue() -> Array[Dictionary]:
	return order_queue.duplicate()


## Текущая цель атаки (ручная или из очереди) для отрисовки красной линии.
func get_current_attack_target() -> Squad:
	return manual_target


## Выполнить следующий приказ из очереди. true — что-то начало выполняться.
func _execute_next_queued_order() -> bool:
	while not order_queue.is_empty():
		var order: Dictionary = order_queue.pop_front()
		var kind := str(order.get("kind", "move"))
		if kind == "move":
			var point: Vector3 = order.get("point", Vector3.ZERO)
			if order_move_to(point):
				return true
		elif kind == "attack":
			var target = order.get("target")
			if target != null and is_instance_valid(target):
				if bool(order.get("close", false)):
					if order_attack_close(target):
						return true
				elif order_attack_hold(target):
					return true
	return false


func set_selected(value: bool) -> void:
	if _selected == value:
		return
	_selected = value
	_refresh_colors()
	selection_changed.emit(self, _selected)


func is_selected() -> bool:
	return _selected


func is_moving() -> bool:
	return _has_order


func soldier_count() -> int:
	return _positions.size()


## Роли бойцов в порядке индексов — для нижней панели (INF-3 UI).
func soldier_roles() -> Array[String]:
	var result: Array[String] = []
	for index in range(soldier_defs.size()):
		var definition: Dictionary = soldier_defs[index]
		result.append(str(definition.get("role", "боец")))
	return result


## Подпись оружия бойца для плитки (коротко: «SG-71», «MG-71», «SG-71+AG»).
func soldier_weapon_label(index: int) -> String:
	if index < 0 or index >= soldier_defs.size():
		return "—"
	var definition: Dictionary = soldier_defs[index]
	var weapons: Variant = definition.get("weapons", [])
	var parts: Array[String] = []
	if typeof(weapons) == TYPE_ARRAY:
		for entry in weapons:
			var weapon_id := str(entry)
			# Служебные группы этого этапа показываем коротко.
			match weapon_id:
				"sg71":
					parts.append("SG-71")
				"mg71":
					parts.append("MG-71")
				"rpg_placeholder":
					parts.append("RPG")
				"ag71":
					parts.append("AG")
				_:
					parts.append(weapon_id.to_upper())
	if parts.is_empty():
		return "—"
	return "+".join(parts)


func get_soldier_positions() -> PackedVector3Array:
	return _positions


## Текущий путь (мировые точки) — для отладки/тестов.
func get_path_points() -> Array[Vector3]:
	return _path.duplicate()


## ОСТАВШИЕСЯ точки маршрута (от текущей до финиша) — для отрисовки линии движения.
## Показывать уже пройденные точки нельзя: линия «тянулась» бы назад и путала.
func get_remaining_path_points() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for index in range(_path_index, _path.size()):
		result.append(_path[index])
	return result


## Радиус круга отделения = радиус коллизии и площадь построения, м.
func get_footprint_radius() -> float:
	return _footprint_radius


## Мировая точка центра круга (= центр коллизии отделения).
func get_footprint_center() -> Vector3:
	return _anchor


## Мировая точка стрелки-метки отделения.
func get_arrow_world_position() -> Vector3:
	return _anchor + Vector3(0.0, ARROW_HEIGHT, 0.0)


## Радиус стрелки-метки в мире, м (для клика по экрану).
func get_arrow_world_radius() -> float:
	return float(ARROW_TEXTURE_SIZE) * ARROW_PIXEL_SIZE * 0.5


## Все ли бойцы внутри круга отделения (инвариант модели коллизии).
func all_soldiers_inside_circle() -> bool:
	var center := _anchor
	var limit := _footprint_radius + 0.001
	for position in _positions:
		var delta := Vector2(position.x - center.x, position.z - center.z)
		if delta.length() > limit:
			return false
	return true


## Наибольшее расстояние от бойца до центра круга (для отчёта/тестов).
func max_soldier_distance_from_center() -> float:
	var center := _anchor
	var worst := 0.0
	for position in _positions:
		worst = maxf(worst, Vector2(position.x - center.x, position.z - center.z).length())
	return worst


## Имя командира (плейсхолдер из data/soldiers.json).
func get_commander_name() -> String:
	return str(commander_def.get("name", "—"))


func get_commander_rank() -> String:
	return str(commander_def.get("rank", "—"))


## Сводка для HUD-панели отряда (числа берутся из data/*.json).
func get_summary() -> Dictionary:
	var accuracy := 0.0
	var reaction := 0.0
	var armor_tier := "—"
	for index in range(soldier_defs.size()):
		var definition: Dictionary = soldier_defs[index]
		var stats: Variant = definition.get("stats", {})
		if typeof(stats) == TYPE_DICTIONARY:
			accuracy += float(stats.get("accuracy", 0.0))
			reaction += float(stats.get("reaction", 0.0))
		if index == 0:
			armor_tier = str(definition.get("armor_tier", "—"))
	var count := maxi(soldier_defs.size(), 1)
	return {
		"count": soldier_defs.size(),
		"accuracy": accuracy / float(count),
		"reaction": reaction / float(count),
		"move_speed": _move_speed,
		"view_radius": view_radius,
		"armor_tier": armor_tier,
	}


## Якорь построения (= центр круга, точка, которая идёт по пути).
func get_anchor_position() -> Vector3:
	return _anchor


## Центр отделения — всегда центр круга: коллизия едина для всего отделения.
func get_center() -> Vector3:
	return _anchor


# --- путь и движение ---

## Путь ЦЕНТРА круга + сглаживание. Клиренс = радиус круга, поэтому круг обходит препятствия.
func _build_path(target: Vector3) -> Array[Vector3]:
	var waypoints: Array[Vector3] = []
	if grid == null:
		waypoints.append(target)
		return waypoints

	var from_cell := grid.world_to_cell(_anchor)
	var to_cell := grid.world_to_cell(target)
	var cells := grid.find_path_with_clearance(from_cell, to_cell, _footprint_radius)
	if cells.is_empty():
		return waypoints

	var points: Array[Vector3] = []
	for cell in cells:
		points.append(grid.cell_center(cell))

	# Сглаживание: пропускаем точки, если центр круга проходит по прямой с тем же клиренсом.
	var current := _anchor
	var index := 0
	while index < points.size():
		var chosen := index
		for probe in range(points.size() - 1, index - 1, -1):
			if probe == index:
				chosen = index
				break
			if grid.clearance_line_clear(current, points[probe], _footprint_radius):
				chosen = probe
				break
		waypoints.append(points[chosen])
		current = points[chosen]
		index = chosen + 1
	return waypoints


func _step_anchor(delta: float) -> void:
	if _path.is_empty() or _path_index >= _path.size():
		_finish_order()
		return

	var waypoint := _path[_path_index]
	var to_waypoint := waypoint - _anchor
	to_waypoint.y = 0.0
	var distance := to_waypoint.length()

	if distance <= arrival_epsilon:
		_path_index += 1
		if _path_index >= _path.size():
			_anchor = _target
			_finish_order()
		return

	var direction := to_waypoint / distance
	# Построение разворачивается по направлению текущего отрезка пути.
	_formation_yaw = lerp_angle(
		_formation_yaw,
		_yaw_from_direction(direction),
		clampf(_turn_rate * delta, 0.0, 1.0)
	)

	var next_anchor := _steer_step(direction, minf(_move_speed * delta, distance))
	if next_anchor.is_equal_approx(_anchor):
		# Круг никуда не может шагнуть без задевания: перестраиваем путь.
		_repath_cooldown -= delta
		if _repath_cooldown <= 0.0:
			_repath_cooldown = 0.3
			var rebuilt := _build_path(_target)
			if not rebuilt.is_empty():
				_path = rebuilt
				_path_index = 0
		return

	_anchor = next_anchor


## Шаг центра круга с локальным рулением: пробуем направление к путевой точке,
## затем отклонения в стороны, чтобы круг плавно огибал угол руины, а не упирался.
## Инвариант: принятая позиция всегда клиренс-свободна (круг не пересекает препятствие).
func _steer_step(direction: Vector3, length: float) -> Vector3:
	if grid == null or length <= 0.0:
		return _anchor + direction * length
	var radius := _footprint_radius
	for angle_deg in STEER_ANGLES:
		var dir := direction
		if not is_zero_approx(angle_deg):
			dir = direction.rotated(Vector3.UP, deg_to_rad(angle_deg))
		var candidate := _anchor + dir * length
		if grid.is_clearance_free(grid.world_to_cell(candidate), radius):
			return candidate
	return _anchor


func _finish_order() -> void:
	_has_order = false
	_path.clear()
	_path_index = 0
	_hide_marker()
	# Пришли на позицию огня, но цель за это время ушла за укрытие — переискиваем
	# позицию с видимостью. Счётчик не даёт зациклиться, если укрыться негде.
	if manual_target != null and is_instance_valid(manual_target) and grid != null:
		if not _has_line_to_point(manual_target.get_footprint_center()):
			if _reposition_attempts < MAX_REPOSITION_ATTEMPTS:
				_reposition_attempts += 1
				var target := manual_target
				print("[ПОЗИЦИЯ] '%s': цель за укрытием, ищем новую позицию (%d/%d)" % [
					squad_id, _reposition_attempts, MAX_REPOSITION_ATTEMPTS])
				order_attack_close(target)
				return
		else:
			_reposition_attempts = 0
	# Дошли до конца — берём следующий приказ из очереди (Shift).
	# Флаг не даёт рекурсии, если следующий приказ сразу же завершится.
	if not order_queue.is_empty() and not _executing_queue:
		_executing_queue = true
		_execute_next_queued_order()
		_executing_queue = false


## Бойцы держат строй внутри круга. Своей коллизии у них нет — коллизия у круга,
## поэтому отдельного обхода препятствий бойцу не нужно.
func _step_soldiers(delta: float) -> void:
	# POLY-1.6: буря замедляет (×0.75).
	var soldier_speed := _move_speed * catch_up_factor \
		* storm_speed_multiplier() * speed_multiplier()
	var turn := clampf(soldier_turn_rate * delta, 0.0, 1.0)
	for index in range(_positions.size()):
		var current := _positions[index]
		# В режиме стрельбы боец идёт на позицию с LOS (M2.7), иначе — в строй.
		var slot := _soldier_slot(index)
		if _los_active and index < _los_slots.size():
			var los_slot := _los_slots[index]
			if los_slot != Vector3.INF:
				slot = los_slot
		var to_slot := slot - current
		to_slot.y = 0.0
		var distance := to_slot.length()
		if distance <= 0.02:
			_facings[index] = lerp_angle(_facings[index], _formation_yaw, turn)
			continue
		var direction := to_slot / distance
		# Обход соседей: только когда боец ДАЛЕКО от своей точки. Вблизи цели
		# обход не нужен и только мешает — боец начинает кружить у слота
		# и «не заканчивает движение» (тряска у цели).
		if distance > 1.5:
			direction = _sidestep_around_soldiers(index, direction)
		var next_position := current + direction * minf(soldier_speed * delta, distance)
		# ИНВАРИАНТ (проверка автора): боец НИКОГДА не выходит за круг отделения.
		# Обход соседей и расталкивание могут вытолкнуть его наружу — прижимаем.
		_positions[index] = _clamp_into_circle(next_position)
		_facings[index] = lerp_angle(
			_facings[index],
			_yaw_from_direction(direction),
			turn
		)


## Обход соседей при движении к позиции (M2.7).
## Если прямо по курсу стоит другой боец ближе soldier_separation, поворачиваем
## направление в сторону, чтобы обойти. Иначе боец упирается в товарища.
func _sidestep_around_soldiers(index: int, direction: Vector3) -> Vector3:
	var ahead := soldier_separation * 1.15
	var blocked_left := false
	var blocked_right := false
	for other_index in range(_positions.size()):
		if other_index == index:
			continue
		if other_index < _health.size() and _health[other_index] <= 0.0:
			continue
		var to_other := _positions[other_index] - _positions[index]
		to_other.y = 0.0
		var distance := to_other.length()
		if distance > ahead or distance < 0.0001:
			continue
		var forward_dot := direction.dot(to_other / distance)
		# Сосед впереди (в конусе ~60°).
		if forward_dot < 0.5:
			continue
		# Определяем сторону объезда по знаку бокового смещения.
		var side := direction.cross(to_other).y
		if side >= 0.0:
			blocked_left = true
		else:
			blocked_right = true

	if not blocked_left and not blocked_right:
		return direction
	# Поворачиваем в свободную сторону; если обе заняты — вправо.
	var angle_deg := -55.0 if blocked_right and not blocked_left else 55.0
	if blocked_left and blocked_right:
		angle_deg = -55.0
	return direction.rotated(Vector3.UP, deg_to_rad(angle_deg)).normalized()


## Расталкивание бойцов (M2.7).## Бойцы не имеют физики, поэтому пересекаются, если идут в близкие точки.
## Эталон: если один не может занять позицию, потому что там стоит другой,
## тот другой сдвигается — то есть бойцы УСТУПАЮТ друг другу место.
## Инварианты: не выходим за круг отделения и не заходим в геометрию стен.
func _separate_soldiers() -> void:
	var count := _positions.size()
	if count < 2:
		return
	# ГИСТЕРЕЗИС против дрожания: толкаем только при заметном перекрытии.
	var trigger := soldier_separation * 0.85
	var limit := maxf(_footprint_radius - circle_margin, 0.3)

	# «ЗАЯКОРЕННЫЕ» бойцы — те, кто уже дошёл до своей точки (строевой или LOS).
	# Их НЕ толкаем: иначе боец, вставший на место, каждый кадр выталкивался
	# соседом и снова шёл назад — бесконечное дрожание у цели.
	var anchored := PackedByteArray()
	anchored.resize(count)
	anchored.fill(0)
	for index in range(count):
		if index < _health.size() and _health[index] <= 0.0:
			anchored[index] = 1
			continue
		var slot := _soldier_slot(index)
		if _los_active and index < _los_slots.size() and _los_slots[index] != Vector3.INF:
			slot = _los_slots[index]
		if _at_slot(index, slot):
			anchored[index] = 1

	var offsets := PackedVector3Array()
	offsets.resize(count)
	offsets.fill(Vector3.ZERO)
	var has_overlap := false

	# Собираем суммарные сдвиги от перекрытий.
	for i in range(count):
		if anchored[i] == 1:
			continue
		for j in range(i + 1, count):
			if anchored[j] == 1:
				continue
			var a := _positions[i]
			var b := _positions[j]
			var dx := b.x - a.x
			var dz := b.z - a.z
			var distance := sqrt(dx * dx + dz * dz)
			if distance >= trigger:
				continue
			var nx := 1.0
			var nz := 0.0
			if distance > 0.0001:
				nx = dx / distance
				nz = dz / distance
			var overlap := (soldier_separation - distance) * 0.5 * soldier_push_strength
			offsets[i] -= Vector3(nx, 0.0, nz) * overlap
			offsets[j] += Vector3(nx, 0.0, nz) * overlap
			has_overlap = true

	if not has_overlap:
		return

	# Применяем сдвиги с проверкой инвариантов.
	for index in range(count):
		if anchored[index] == 1:
			continue
		var offset := offsets[index]
		if offset.length_squared() < 0.000001:
			continue
		var candidate := _positions[index] + offset
		# Не выходим за круг отделения (единая точка контроля инварианта).
		candidate = _clamp_into_circle(candidate)
		# Не заходим в геометрию.
		if grid != null and grid.is_block_move(grid.world_to_cell(candidate)):
			continue
		_positions[index] = candidate


## Прижать точку внутрь круга отделения. Единая точка контроля инварианта
## «боец всегда внутри круга» — используется при движении, расталкивании,
## LOS-перестроении и начальном размещении.
func _clamp_into_circle(point: Vector3) -> Vector3:
	var limit := maxf(_footprint_radius - circle_margin, 0.3)
	var delta := Vector3(point.x - _anchor.x, 0.0, point.z - _anchor.z)
	var distance := delta.length()
	if distance <= limit:
		return point
	# Точка ровно на границе круга.
	return _anchor + delta / distance * limit


## Слот бойца в строю, гарантированно приведённый внутрь круга отделения.
func _soldier_slot(index: int) -> Vector3:
	var offset := _formation_offset(index)
	var forward := Vector3(-sin(_formation_yaw), 0.0, -cos(_formation_yaw))
	var right := Vector3(cos(_formation_yaw), 0.0, -sin(_formation_yaw))
	var slot := _anchor + right * offset.x - forward * offset.y
	# Инвариант модели: боец всегда внутри границы круга.
	var delta := slot - _anchor
	delta.y = 0.0
	var limit := maxf(_footprint_radius - circle_margin, 0.3)
	if delta.length() > limit:
		slot = _anchor + delta.normalized() * limit
	return slot


## Смещение бойца в построении (локальные XZ, поворачиваются по _formation_yaw).
##
## По просьбе автора: НЕ два ряда, а РАВНОМЕРНЫЙ СЛУЧАЙНЫЙ паттерн, который
## заполняет большую часть круга, но бойцы не кучкуются.
## Паттерн считается ОДИН РАЗ в setup() и хранится в _formation_offsets —
## иначе бойцы дёргались бы каждый кадр.
func _formation_offset(index: int) -> Vector2:
	if index >= 0 and index < _formation_offsets.size():
		return _formation_offsets[index]
	# Страховка до генерации паттерна.
	return Vector2.ZERO


## Построить случайный, но РАВНОМЕРНЫЙ паттерн внутри круга.
##
## Алгоритм — «best candidate» (Poisson-disk):
##   для каждого бойца пробуем scatter_candidates случайных точек внутри круга
##   и берём ту, что максимально далека от уже поставленных.
## Это даёт заполнение всего круга без кучкования и без регулярной решётки.
##
## Детерминированно: seed от squad_id → одинаковый паттерн при одинаковом отряде
## (MECHANICS §1: одинаковый seed → одинаковый бой).
func _build_formation_scatter() -> void:
	_formation_offsets.clear()
	var count := soldier_defs.size()
	if count <= 0:
		return

	# Предел, куда можно ставить: внутри круга, с запасом на габарит бойца.
	var soldier_radius := Vector2(soldier_size.x, soldier_size.z).length() * 0.5
	var limit := maxf(_footprint_radius - circle_margin - soldier_radius, 0.35)
	var min_gap := minf(soldier_separation, limit * 0.9)

	var rng := RandomNumberGenerator.new()
	# Seed = id отряда + имя узла: два отряда ОДНОГО типа получают разные
	# паттерны (иначе они стояли бы одинаково), но повторный расчёт для того же
	# узла даёт тот же результат — детерминизм сохраняется.
	rng.seed = _make_seed(squad_id + "|" + name)

	var placed: Array[Vector2] = []
	# Первый боец — случайная точка ближе к центру, чтобы паттерн не «уезжал».
	placed.append(Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * limit * 0.25)

	for index in range(1, count):
		var best_point := Vector2.ZERO
		var best_score := -1.0
		for attempt in range(scatter_candidates):
			# Равномерно по площади круга: радиус = limit * sqrt(u).
			var angle := rng.randf_range(0.0, TAU)
			var radius := limit * sqrt(rng.randf())
			var candidate := Vector2(cos(angle), sin(angle)) * radius
			# Оценка: минимальная дистанция до уже поставленных.
			var nearest := INF
			for other in placed:
				nearest = minf(nearest, candidate.distance_to(other))
			# Штраф за выход за минимальный зазор — лучше искать дальше.
			var score := nearest
			if nearest < min_gap:
				score = nearest - min_gap
			if score > best_score:
				best_score = score
				best_point = candidate
		placed.append(best_point)

	_formation_offsets = placed


## Сколько случайных кандидатов пробовать на бойца (больше — равномернее, дороже).
@export var scatter_candidates: int = 24


## Направление (XZ) -> yaw так, чтобы forward = (-sin yaw, 0, -cos yaw).
func _yaw_from_direction(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


## Радиус круга: под 10 бойцов в РАВНОМЕРНОМ паттерне (не в два ряда).
## Считается от числа бойцов и номинального интервала из данных (_spacing),
## чтобы круг был заполнен, но бойцы не стояли вплотную.
func _compute_footprint_radius() -> float:
	var count := soldier_defs.size()
	if count <= 0:
		return 1.0
	var soldier_radius := Vector2(soldier_size.x, soldier_size.z).length() * 0.5
	# Площадь круга на count бойцов при интервале _spacing (с запасом 1.15).
	var nominal := sqrt(float(count) / PI) * _spacing * 1.15
	return maxf(nominal + soldier_radius + circle_margin, 0.75)


# --- визуал ---

func _build_visuals() -> void:
	if _multimesh_instance != null:
		return

	var mesh := BoxMesh.new()
	mesh.size = soldier_size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.roughness = soldier_roughness
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = soldier_defs.size()

	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "Soldiers"
	_multimesh_instance.multimesh = _multimesh
	add_child(_multimesh_instance)

	_build_marker()
	_build_footprint()
	_build_arrow()
	_build_path_line()


## Круг-площадь под отделением = граница отделения (она же коллизия). Кликабелен.
## INF-3 UI — маркер отряда на земле.
##
## Стилистика System Shock / Peripeteia (просьба автора): НЕ сплошной диск,
## а КОНТУР-кольцо с внутренним кольцом и четырьмя угловыми скобками.
func _build_footprint() -> void:
	_footprint = SquadMarker3D.new()
	_footprint.name = "Footprint"
	_footprint.radius = _footprint_radius
	_footprint.lift = 0.06
	_footprint.color = circle_color
	_footprint.bracket_color = Color(circle_color.r, circle_color.g,
		circle_color.b, minf(circle_color.a * 2.2, 1.0))
	_footprint.position = Vector3(_anchor.x, 0.06, _anchor.z)
	add_child(_footprint)
	_footprint.rebuild()


## Стрелка-метка с символом отряда (плейсхолдер). Кликабельна через SelectionController.
func _build_arrow() -> void:
	_arrow = Sprite3D.new()
	_arrow.name = "SquadArrow"
	_arrow.texture = ImageTexture.create_from_image(_make_arrow_image())
	_arrow.pixel_size = ARROW_PIXEL_SIZE
	_arrow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_arrow.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_arrow.shaded = false
	_arrow.no_depth_test = true
	_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arrow.modulate = _tint_for_state()
	add_child(_arrow)


## Плейсхолдер-иконка: стрелка вниз + бейдж «символ отряда» (пустая плашка).
## Рисуется кодом, чтобы не тянуть арт-ассеты в M1.
func _make_arrow_image() -> Image:
	var size := ARROW_TEXTURE_SIZE
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var solid := Color(1.0, 1.0, 1.0, 1.0)
	var center := size / 2

	# Стрелка (треугольник вершиной вниз).
	var arrow_top := int(size * 0.44)
	var arrow_bottom := int(size * 0.96)
	for y in range(arrow_top, arrow_bottom):
		var t := float(y - arrow_top) / float(maxi(arrow_bottom - arrow_top, 1))
		var half := int(round(lerpf(float(size) * 0.30, 0.0, t)))
		for x in range(center - half, center + half + 1):
			image.set_pixel(x, y, solid)

	# Бейдж «символ отряда» — пока пустая плашка-плейсхолдер.
	var badge := Rect2i(int(size * 0.22), int(size * 0.04), int(size * 0.56), int(size * 0.34))
	image.fill_rect(badge, solid)
	image.fill_rect(badge.grow(-maxi(int(size * 0.06), 2)), Color(0.0, 0.0, 0.0, 0.0))
	return image


func _tint_for_state() -> Color:
	return selected_tint if _selected else _base_tint.lightened(0.35)


func _push_transforms() -> void:
	if _multimesh == null:
		return
	var lift := Vector3(0.0, soldier_size.y * 0.5, 0.0)
	for index in range(_positions.size()):
		_multimesh.set_instance_transform(
			index,
			Transform3D(Basis(Vector3.UP, _facings[index]), _positions[index] + lift)
		)


## Круг и стрелка держатся за центром отделения (= центр круга).
func _update_world_visuals() -> void:
	if _footprint != null:
		_footprint.position = Vector3(_anchor.x, 0.06, _anchor.z)
	if _arrow != null:
		_arrow.position = Vector3(_anchor.x, ARROW_HEIGHT, _anchor.z)


func _build_path_line() -> void:
	_path_line = MeshInstance3D.new()
	_path_line.name = "PathLine"
	_path_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_path_line.visible = false
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = path_color
	material.vertex_color_use_as_albedo = true
	_path_line.material_override = material
	add_child(_path_line)


func _push_path_line() -> void:
	if _path_line == null:
		return
	if not _has_order or _path.is_empty():
		_path_line.visible = false
		return
	var vertices := PackedVector3Array()
	var from := _anchor + Vector3(0.0, 0.12, 0.0)
	for index in range(_path_index, _path.size()):
		var to: Vector3 = _path[index] + Vector3(0.0, 0.12, 0.0)
		vertices.append(from)
		vertices.append(to)
		from = to
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_path_line.mesh = mesh
	_path_line.visible = true


func _refresh_colors() -> void:
	if _multimesh == null:
		return
	var tint := selected_tint if _selected else _base_tint
	for index in range(soldier_defs.size()):
		# Небольшой детерминированный разброс яркости: толпа читаемее, RNG не нужен.
		var shade := 0.92 + 0.04 * float(index % 3)
		_multimesh.set_instance_color(
			index,
			Color(tint.r * shade, tint.g * shade, tint.b * shade, 1.0)
		)
	if _footprint != null:
		# INF-3 UI: контур + угловые скобки, а не сплошной круг.
		var ring := circle_selected_color if _selected else circle_color
		# Скобки всегда заметно ярче кольца — это «выделение предмета».
		var corners := Color(ring.r, ring.g, ring.b, minf(ring.a * 2.2, 1.0))
		_footprint.set_colors(ring, corners)
	if _arrow != null:
		_arrow.modulate = _tint_for_state()


## Показать пинг точки приказа с анимацией (M2.6).
## Анимация играет КАЖДЫЙ раз при использовании, включая приказы в очередь.
func _show_marker(point: Vector3) -> void:
	if _marker == null:
		return
	_marker.position = point + Vector3(0.0, 0.08, 0.0)
	_marker.visible = true
	_marker_time_left = marker_lifetime
	# Две волны за время жизни: масштаб 0.35 → 1.25, альфа 1 → 0.
	_marker_wave = 0.0


func _hide_marker() -> void:
	if _marker != null:
		_marker.visible = false
	_marker_time_left = 0.0
	_marker_wave = 0.0


## Тик анимации маркера: расходящиеся кольца + затухание.
func _tick_marker(delta: float) -> void:
	if _marker_time_left <= 0.0:
		return
	_marker_time_left -= delta
	if _marker_time_left <= 0.0:
		if _marker != null:
			_marker.visible = false
		_marker_wave = 0.0
		return
	if _marker == null:
		return

	# Прогресс 0…1 за время жизни; два цикла = 2 волны.
	var elapsed := marker_lifetime - _marker_time_left
	var progress := clampf(elapsed / maxf(marker_lifetime, 0.001), 0.0, 1.0)
	_marker_wave = progress
	var wave_phase := fmod(progress * 2.0, 1.0)
	# Пульс: кольцо разъезжается и снова подтягивается.
	var wave_scale := lerpf(0.45, 1.35, wave_phase)
	var fade := (1.0 - wave_phase) * (1.0 - progress * 0.35)
	_marker.scale = Vector3(wave_scale, 1.0, wave_scale)
	var material := _marker.material_override as StandardMaterial3D
	if material != null:
		var colour := marker_tint
		colour.a = clampf(marker_tint.a * fade, 0.0, 1.0)
		material.albedo_color = colour


func _build_marker() -> void:
	# Кольцо, а не диск: пульсирующее кольцо читается как «пинг» точки приказа.
	var marker_mesh := TorusMesh.new()
	marker_mesh.inner_radius = marker_radius * 0.72
	marker_mesh.outer_radius = marker_radius
	marker_mesh.rings = 24
	marker_mesh.ring_segments = 8
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = marker_tint
	material.no_depth_test = true
	marker_mesh.material = material

	_marker = MeshInstance3D.new()
	_marker.name = "MoveMarker"
	_marker.mesh = marker_mesh
	_marker.material_override = material
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	add_child(_marker)


# --- бой (INF-1) ---

## Может ли отделение открыть огонь (БК + режим огня).
## В INF-1 условие «есть БК» проверяется по общему пулу группы rifles.
func can_attack() -> bool:
	if is_dummy or rifles == null:
		return false
	if not rifles.is_active() or not rifles.has_ammo():
		return false
	# INF-3 §5.4: PIN (90+) — огонь невозможен.
	if is_pinned():
		return false
	# Режим огня: HOLD_FIRE блокирует и ручной приказ.
	if not FirePolicy.allows_fire(fire_mode, manual_target != null):
		return false
	return true


## Эффективная точность группы rifles в ПУНКТАХ (для HUD/инспектора).
func effective_accuracy() -> float:
	if rifles == null:
		return 0.0
	return base_accuracy


## Множитель скорости. Подавление убрано — всегда 1.0.
## INF-3 §5.4: множитель скорости от подавления (30–60 → ×0.8, 60+ → ×0.5).
func speed_multiplier() -> float:
	return CombatMath.suppression_speed_multiplier(suppression)


## Проверка линии ПЕРЕД атакой (MECHANICS §2b п.3, §2c): цель могла уйти за стену.
func has_line_to(target: Squad) -> bool:
	if grid == null or target == null:
		return false
	return grid.line_clear_world(get_footprint_center(), target.get_footprint_center())


## Дистанция до цели по центрам кругов.
func distance_to_squad(target: Squad) -> float:
	if target == null:
		return INF
	return get_footprint_center().distance_to(target.get_footprint_center())


## Укрытие цели = coverBonus клетки, где она стоит (MECHANICS §2b п.3).
func cover_bonus_at_own_cell() -> float:
	if grid == null:
		return 0.0
	return grid.get_cover_bonus(grid.world_to_cell(get_footprint_center()))


## ОДНА атака = одна очередь (MECHANICS §3c). Возвращает подробный результат.
## Никаких лучей и вычислений на пулю: пакетный расчёт внутри CombatMath.
## Совместимость с M2: выпустить ОДИН подпакет вручную (используется тестами
## и старым CombatDirector). В INF-1 основной путь — таймеры групп.
func perform_attack(target: Squad, _jitter_seed: float) -> Dictionary:
	var result := {
		"fired": false,
		"reason": "",
		"rounds": 0,
		"hits": 0,
		"killed": 0,
		"chance": 0.0
	}
	if rifles == null:
		result["reason"] = "нет группы rifles"
		return result
	if target == null or not is_instance_valid(target):
		result["reason"] = "нет цели"
		return result
	if not can_attack():
		result["reason"] = "нет условий огня"
		return result
	if not has_line_to(target):
		result["reason"] = "line blocked"
		return result

	var before_hits := hits_dealt
	var before_subpackets := rifles.subpackets_total
	_fire_subpacket(target, rifles)

	result["fired"] = rifles.subpackets_total > before_subpackets
	result["hits"] = hits_dealt - before_hits
	result["chance"] = last_chance_percent / 100.0
	result["rounds"] = rifles.rounds_per_subpacket
	return result


## INF-1.3 — урон идёт в ОБЩИЙ HP-пул отряда.
## При пересечении каждого порога hp_per_soldier умирает ОДИН боец по loss_order.
## Возвращает число погибших в этом вызове.
##
## ВАЖНО: накопленный урон считается ПОЛНЫМ (без клампа пула в 0). Иначе при
## пуле, дошедшем до нуля, последний порог никогда не пересекался и последний
## боец оставался жив с HP = 0 (найдено замером зеркального боя).
func apply_damage_pool(amount: float) -> int:
	if amount <= 0.0 or hp_pool <= 0.0:
		return 0
	damage_taken_total += amount
	hp_pool = maxf(hp_max - damage_taken_total, 0.0)

	# Сколько бойцов ДОЛЖНО быть мертво по порогам.
	var should_be_dead := int(floor(damage_taken_total / hp_per_soldier))
	should_be_dead = mini(should_be_dead, _loss_order_indices.size())
	# Пул 0 = всё отделение уничтожено.
	if hp_pool <= 0.0:
		should_be_dead = _loss_order_indices.size()

	var killed := 0
	while _killed_by_order < should_be_dead:
		var index := _loss_order_indices[_killed_by_order]
		_killed_by_order += 1
		if index < 0 or index >= _health.size():
			continue
		if _health[index] <= 0.0:
			continue
		_health[index] = 0.0
		killed += 1
		soldiers_lost += 1
		if combat_log != null:
			combat_log.log_death(squad_id, _soldier_name(index),
				str((soldier_defs[index] as Dictionary).get("role", "")),
				hp_pool, alive_count())
		if verbose_combat_log:
			print("[ПОТЕРИ] '%s': погиб %s (%s), HP пул %.1f, живых %d" % [
				squad_id, _soldier_name(index),
				str((soldier_defs[index] as Dictionary).get("role", "")),
				hp_pool, alive_count()])

	if killed > 0:
		_health_visual_dirty = true
	return killed


## Совместимость с M2: hits × damage_per_hit → HP-пул.
func apply_damage(hits: int, damage_per_hit: float) -> int:
	if hits <= 0 or damage_per_hit <= 0.0:
		return 0
	return apply_damage_pool(float(hits) * damage_per_hit)


## INF-1.3 — текущий HP-пул (для инспектора/лога).
func get_hp_pool() -> float:
	return hp_pool


func get_hp_max() -> float:
	return hp_max


func get_armor() -> float:
	return armor


func get_base_accuracy() -> float:
	return base_accuracy


## Следующий по порядку потерь боец (роль) — для инспектора.
func get_next_loss_role() -> String:
	if _killed_by_order >= _loss_order_indices.size():
		return "—"
	var index := _loss_order_indices[_killed_by_order]
	if index < 0 or index >= soldier_defs.size():
		return "—"
	return str((soldier_defs[index] as Dictionary).get("role", "—"))


## HP до следующей смерти.
func get_hp_to_next_death() -> float:
	var next_threshold := float(_killed_by_order + 1) * hp_per_soldier
	return maxf(next_threshold - damage_taken_total, 0.0)


## Группа rifles (для инспектора).
func get_rifles() -> WeaponGroup:
	return rifles


## Живых стволов SG-71 (= N для группы rifles).
func get_rifle_count() -> int:
	if rifles == null:
		return 0
	return _count_alive_with_weapon(rifles.weapon_id)


# ==========================================================================
# INF-1.5 — КОСМЕТИКА СТРЕЛЬБЫ (отвязана от механики)
# ==========================================================================
## Пулы эффектов (ставятся из TestPolygon). null — визуал выключен.
var tracer_fx: TracerFx
var muzzle_fx: MuzzleFlashFx
## Собственный ритм каждого бойца (НЕ 1:1 к подпакетам).
var _fx_timers: PackedFloat32Array = PackedFloat32Array()
var _fx_phase: PackedFloat32Array = PackedFloat32Array()
## Время последнего ФАКТИЧЕСКОГО подпакета (combat_time). Привязка визуала
## к реальной стрельбе: нет выстрелов — нет трассеров.
var _last_subpacket_time: float = -999.0
## Сколько секунд после последнего подпакета ещё рисуем визуал.
## Больше самого долгого интервала подпакета (при N=1 он 5.75 с).
const VISUAL_FIRE_WINDOW: float = 6.0


## Тик косметики: каждый живой винтовочный боец «стреляет» в своём ритме.
## Подпакет НЕ привязан к бойцу — это отдельный визуальный слой.
##
## ВАЖНО: цель берём через _current_target(), а не manual_target — иначе при
## автообнаружении («огонь без приказа») ручной цели нет и трассеры не рисовались,
## хотя огонь фактически шёл.
##
## Трассеры привязаны к ФАКТИЧЕСКОЙ стрельбе: если группа давно не выпускала
## подпакетов — визуала нет, даже если формально «состояние огня».
func _tick_visual_fire(_delta: float) -> void:
	if tracer_fx == null and muzzle_fx == null:
		return
	# INF-3: визуал привязан к ФАКТИЧЕСКИМ суб-пакетам, а не к таймерам бойцов.
	# На каждый суб-пакет — РОВНО один выстрел, от того бойца, кто его выпустил.
	# Так видно вооружение: винтовки «рассыпают» огонь по отделению,
	# пулемётчик бьёт очередями с одной точки.
	if _visual_shots.is_empty():
		return

	# Забираем события этого кадра. Ограничение сверху — защита от накопления
	# при просадках FPS: за кадр не больше MAX_VISUAL_SHOTS_PER_FRAME.
	var pending := _visual_shots.duplicate()
	_visual_shots.clear()

	var shown := 0
	for event in pending:
		if shown >= MAX_VISUAL_SHOTS_PER_FRAME:
			break
		var shooter_index := int(event.get("shooter", -1))
		var target: Squad = event.get("target")
		if target == null or not is_instance_valid(target):
			continue
		if not _is_alive(shooter_index):
			continue
		if shooter_index < 0 or shooter_index >= _positions.size():
			continue

		# МИРОВЫЕ координаты: позиции бойцов локальны для узла отряда.
		# INF-3: точка выстрела — ЦЕНТР модельки бойца (середина корпуса),
		# а не над головой. Раньше здесь было +1.2 м, и tracer_lift добавлял
		# ещё +1.1 м: суммарно 2.3 м при росте 1.75 м — трассер летел из воздуха.
		var from := to_global(
			_positions[shooter_index] + Vector3(0.0, soldier_size.y * 0.5, 0.0))
		var target_point := target.to_global(
			target.get_footprint_center() + Vector3(0.0, 1.0, 0.0))
		if muzzle_fx != null:
			muzzle_fx.show_flash(from, 1.0)
		# Трассер — только на каждый N-й выстрел (просьба автора).
		if tracer_fx != null and bool(event.get("tracer", false)):
			# Разброс ПОПЕРЁК выстрела — трассер не уходит в сторону.
			var spread := Vector2(
				_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.25, 0.25))
			tracer_fx.show_shot(from, target_point, spread)
			visual_tracers_drawn += 1
		shown += 1
		visual_shots_drawn += 1


# ==========================================================================
# INF-1.6 — СНИМОК ДЛЯ ОКНА ИНСПЕКТОРА
# ==========================================================================

## Все ЖИВЫЕ значения для окна алгоритма стрельбы (F4).
func get_inspector_snapshot(weapon_group: WeaponGroup = null) -> Dictionary:
	# INF-3: снимок можно строить для ЛЮБОЙ группы (rifles или mg).
	# Без аргумента — группа винтовок (поведение INF-1 сохранено).
	var group := rifles if weapon_group == null else weapon_group
	var snapshot := {
		"id": squad_id,
		"team": team,
		"hp_pool": hp_pool,
		"hp_max": hp_max,
		"hp_to_next_death": get_hp_to_next_death(),
		"armor": armor,
		"base_accuracy": base_accuracy,
		"alive": alive_count(),
		"total": _health.size(),
		"next_loss_role": get_next_loss_role(),
		"combat_time": combat_time,
		"paused": paused
	}
	if group == null:
		snapshot["group_enabled"] = false
		return snapshot

	# Для группы винтовок N = стрелков SG-71; для прочих групп — живых
	# бойцов именно с ЭТИМ оружием (INF-3: пулемётчик может быть один).
	var n := _count_alive_with_weapon(group.weapon_id)
	var active := _current_target()
	var distance := _effective_distance(active) if active != null else 0.0
	# Если цели нет, но дистанция форсирована — берём её (тест-условие инспектора).
	if active == null and _forced_distance >= 0.0:
		distance = _forced_distance
	var band_bonus := CombatMath.distance_bonus(
		distance, group.dist_bands, group.band_bonus, group.fixed_magnification_min)
	var move_penalty := group.move_penalty if is_moving() else 0.0
	var chance := CombatMath.accuracy_percent(
		base_accuracy, group.ranging_value(), band_bonus, move_penalty)

	snapshot.merge({
		"group_enabled": group.is_active(),
		"state": group.state_label(),
		"n": n,
		"cycle_interval": group.cycle_interval(n),
		"subpacket_interval": group.subpacket_interval(n),
		"subpacket_damage": group.subpacket_damage(n),
		"aim_progress": group.aim_progress(),
		"aim_timer": group.aim_timer,
		"aim_time": group.aim_time,
		"time_to_next": group.time_to_next_subpacket(),
		"subpacket_index": group.subpacket_index,

		"ranging_mult": group.ranging_multiplier(),
		"ranging_stacks": group.ranging_stacks,
		"ranging_max_stacks": CombatMath.RANGING_MAX_STACKS,
		"band_bonus": band_bonus,
		"move_penalty": move_penalty,
		"cover_mult": _cover_damage_multiplier(active, group, "ballistic"),

		"chance": chance,

		"distance": distance,
		"band_index": CombatMath.distance_band_index(distance, group.dist_bands),
		"fixed_magnification": distance <= group.fixed_magnification_min,
		"max_range": group.max_range(),

		"anchor_shooter": _ranging_anchor_shooter,
		"anchor_target": _ranging_anchor_target,
		"shooter_offset": get_footprint_center().distance_to(_ranging_anchor_shooter),
		"target_offset": (active.get_footprint_center().distance_to(_ranging_anchor_target)
			if active != null else 0.0),
		"los_lost_time": _los_lost_time,
		"last_reset": _last_ranging_reset,

		"ap": group.ap,
		"target_armor": active.get_armor() if manual_target != null else 0.0,
		"ap_delta": group.ap - (active.get_armor() if manual_target != null else 0.0),
		"ap_tier": CombatMath.ap_tier_label(
			group.ap, active.get_armor() if manual_target != null else 0.0),
		"ap_mult": CombatMath.ap_multiplier(
			group.ap, active.get_armor() if manual_target != null else 0.0),
		"damage_before_ap": group.subpacket_damage(n),
		"damage_after_ap": group.subpacket_damage(n) * CombatMath.ap_multiplier(
			group.ap, active.get_armor() if manual_target != null else 0.0),

		"ammo_pool": group.ammo_pool,
		"ammo_per_subpacket": group.rounds_per_subpacket,
		"ammo_spent": group.ammo_spent_total,

		"subpackets_total": group.subpackets_total,
		"hits_total": group.hits_total,
		"damage_total": group.damage_total,
		"ammo_max": group.ammo_pool_max
	})
	return snapshot


## Живых бойцов.
func alive_count() -> int:
	var alive := 0
	for value in _health:
		if value > 0.0:
			alive += 1
	return alive


func health_values() -> PackedFloat32Array:
	return _health


## Пополнение БК (INF-1.4). Общий пул группы rifles. Медики НЕ пополняют БК.
func resupply(rounds: int) -> int:
	if rifles == null:
		return 0
	var restored := rifles.resupply(rounds)
	if restored > 0:
		if combat_log != null:
			combat_log.log_resupply(squad_id, restored, rifles.ammo_pool)
		if verbose_combat_log:
			print("[ПОПОЛНЕНИЕ] '%s': +%d патронов → пул %d" % [
				squad_id, restored, rifles.ammo_pool])
	return restored


## Сводка боевого состояния для HUD/лога.
func combat_summary() -> Dictionary:
	var summary := {
		"pinned": is_pinned(),
		"alive": alive_count(),
		"total": _health.size(),
		"hp_pool": hp_pool,
		"hp_max": hp_max,
		"armor": armor,
		"rifle_count": get_rifle_count()
	}
	if rifles != null:
		summary["ammo"] = "%d" % rifles.ammo_pool
		summary["mode"] = rifles.state_label()
		summary["rounds"] = rifles.ammo_pool
		summary["spares"] = 0
	else:
		summary["ammo"] = "—"
		summary["mode"] = "—"
		summary["rounds"] = 0
		summary["spares"] = 0
	return summary


## Переставить отделение (тест/скриптовый спавн). Двигает всё построение.
func relocate(point: Vector3) -> void:
	_anchor = Vector3(point.x, 0.0, point.z)
	_path.clear()
	_path_index = 0
	_has_order = false
	for index in range(_positions.size()):
		_positions[index] = _soldier_slot(index)
	_push_transforms()
	_update_world_visuals()


## Лог атак отключается для замеров (print искажает замер стоимости).
@export var verbose_combat_log: bool = true


## Бойцы с нулевым здоровьем скрываются из MultiMesh (визуал потерь).
func _update_health_visuals() -> void:
	if _multimesh == null or _health.is_empty():
		return
	if _health_visual_dirty == false:
		return
	_health_visual_dirty = false
	for index in range(_health.size()):
		if index >= _multimesh.instance_count:
			break
		var alive := _health[index] > 0.0
		var scale_factor := 1.0 if alive else 0.001
		var lift := Vector3(0.0, soldier_size.y * 0.5, 0.0)
		var transform := Transform3D(
			Basis(Vector3.UP, _facings[index])
				* Basis.from_scale(Vector3.ONE * scale_factor),
			_positions[index] + lift
		)
		_multimesh.set_instance_transform(index, transform)

func _color_from_array(value: Variant, fallback: Color) -> Color:
	if typeof(value) != TYPE_ARRAY:
		return fallback
	var list: Array = value
	if list.size() < 3:
		return fallback
	return Color(float(list[0]), float(list[1]), float(list[2]), 1.0)


func _vector3_from_array(value: Variant, fallback: Vector3) -> Vector3:
	if typeof(value) != TYPE_ARRAY:
		return fallback
	var list: Array = value
	if list.size() < 3:
		return fallback
	return Vector3(float(list[0]), float(list[1]), float(list[2]))
