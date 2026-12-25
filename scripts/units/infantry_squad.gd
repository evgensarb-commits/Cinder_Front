class_name InfantrySquad
extends Node3D
## Юнит-1 — боевое стрелковое отделение в боевой сцене (10 бойцов).
##
## РАЗДЕЛЕНИЕ МЕХАНИК (Стадия 1): этот файл хранит СОСТОЯНИЕ отряда, считает
## ДВИЖЕНИЕ ПО ПУТИ и отдаёт состояние механикам тонкими обёртками. Сам бой он
## не считает:
##   • scripts/units/infantry_fire.gd      — вся машина огня (R1);
##   • scripts/units/infantry_pickup.gd    — урон, гибель, передача ролей,
##                                           подбор спецоружия;
##   • scripts/units/infantry_formation.gd — построение, расталкивание, забег
##                                           за оружием;
##   • scripts/units/infantry_morale.gd    — МОРАЛЬ отделения: шкала, состояния
##                                           (норма/прижат/отступает), дебафы
##                                           точности и пауз, восстановление,
##                                           отступление и спринт;
##   • scripts/units/infantry_visual.gd    — MultiMesh бойцов и маркер приказа.
##
## МОРАЛЬ (числа — ТОЛЬКО из карточки ОТРЯДА и карточки ОРУЖИЯ):
## максимум морали — поле morale карточки отряда; попадание снижает мораль на
## morale_damage_on_hit оружия стрелявшего, промах — на половину этого значения,
## гибель бойца — на morale_loss_per_death; восстановление — morale_regen_per_sec
## очков в секунду, когда по отряду не стреляют. Состояния считаются в ДОЛЯХ от
## максимума: > 0.80 норма; 0.31–0.80 дебафы точности/пауз (максимум при ≤ 0.25);
## 0.05–0.30 ПРИЖАТ (скорость ×0.1, стреляющие по отряду получают −10 пунктов
## точности);
## < 0.05 ОТСТУПАЕТ (приказы игрока отклоняются, отряд сам не стреляет, идёт к
## цели отступления, пока мораль не восстановится до 0.80). Спринт (клавиша Z /
## кнопка HUD) — ×2 скорости на sprint_duration_s с паузой sprint_cooldown_s.
## Здесь отряд только ХРАНИТ шкалу и отдаёт эффекты механикам: расчёт — в
## infantry_morale.gd, применение точности/пауз — в infantry_fire.gd, скорости —
## в движении (get_effective_move_speed).
## Механики — RefCounted без узлов и без дерева сцены: headless-тест зовёт их
## напрямую через обёртки отряда (tick_fire/apply_damage/...).
##
## МОДЕЛЬ ДВИЖЕНИЯ (утверждена автором; подробности — в infantry_formation.gd):
## якорь идёт по пути, бойцы ИДУТ САМИ к своим слотам (Arrive + Separation +
## стены по сетке GridData). ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: слоты бойцов жёстко
## закреплены за кругом и НЕ поворачиваются при движении, круг не «прокручивается».
## Разворачиваются сами БОЙЦЫ: в движении — к направлению на свой слот, в стойке —
## к цели приказа атаки (её центр), а без цели — к направлению последнего движения
## (_last_move_dir). Переназначение слотов ближним делается только по прибытии
## («шёл → встал») и при перестроении по видимости. Якорь НЕ ждёт
## отставших: центр круга идёт с полной скоростью всегда, а отставший боец
## догоняет за счёт множителей скорости (вне круга ×OUT_OF_CIRCLE_SPEED_FACTOR,
## внутри круга к своему слоту ×IN_CIRCLE_APPROACH_FACTOR, на месте — обычная).
## Застрял вне круга дольше OUT_OF_CIRCLE_TELEPORT_S — телепорт на свой слот.
##
## СТРОЙ: у отряда два режима из data/combat.json (formation_modes) — «ПЛОТНЫЙ
## СТРОЙ» (dense, по умолчанию) и «РАЗОЙТИСЬ» (dispersed). Режим задаёт дистанцию
## между бойцами (spacing_scale), скорость отряда (speed_multiplier) и входящий
## урон (incoming_damage_multiplier); переключает кнопка панели «Действия» HUD.
## Смена режима пересобирает паттерн строя (InfantryFormation.rebuild), не сбрасывая
## личные множители скорости и забеги за оружием. Радиус круга задаёт сам режим:
## в «РАЗОЙТИСЬ» он умножается на radius_scale карточки (1.41), в плотном — ×1.0.
##
## МОДЕЛЬ КОЛЛИЗИИ (перенесена адаптацией из legacy Squad): единственный
## физический объект — КРУГ отделения (footprint). Бойцы внутри круга собственной
## коллизии НЕ имеют: они лишь держат строй и ВСЕГДА находятся внутри границы
## круга. Поэтому:
## - путь строится для ЦЕНТРА круга с клиренсом радиуса круга
##   (GridData.find_path_with_clearance) — круг сам огибает препятствия;
## - слоты бойцов прижимаются внутрь круга, слот в blockMove-клетке уводится к
##   ближайшей свободной клетке в сторону центра (проверки клеток, без рейкастов);
## - расталкивание бойцов внутри отряда — мягкая поправка к сдвигу за кадр.
##
## Данные — только из data/*.json: ОДИН ОТРЯД = ОДИН ФАЙЛ — карточка отряда
## data/nsr/infantry/rifle_squad/squad_nsr_rifle.json со встроенным ростером
## "soldiers" (у бойца только роль, оружие, имя и ранг). Всё, что одинаково для
## бойцов (HP, броня, точность, мораль, пул БК), — поля карточки отряда.
## HP у КАЖДОГО бойца: squad_def.soldier_hp.
## loss_order — очередь гибели/передачи ролей.
##
## Визуал: MultiMeshInstance3D из боксов (один меш на отделение) + пинг точки
## приказа. 2D-рамку-уголки и тактический знак рисует ReinforcementMarkers —
## здесь они не дублируются.

## Изменение HP/состава/оружия — контроллер обновляет данные панели HUD.
signal state_changed
## R1: выстрел стрелка. Визуал (ShotFx) подключает CombatDirector; симуляция от
## визуала НЕ зависит — сигнал можно вообще не слушать (headless-тест).
## weapon_id — из чего стреляли (id оружия отряда), target_center/target_radius — центр и
## радиус отряда-цели (веер пулемёта), tracer — рисовать ли ВИДИМЫЙ отрезок
## (каждый третий патрон очереди; вспышка и пыль есть на КАЖДОМ выстреле).
## Единственный слушатель — CombatDirector (grep round_fired): значения по
## умолчанию у сигнала GDScript не допускает, а параметры эти чисто визуальные —
## расчёт боя они не меняют.
signal round_fired(from: Vector3, to: Vector3, hit: bool, weapon_id: String,
		target_center: Vector3, target_radius: float, tracer: bool)
## R1: изменился общий пул БК отряда (HUD обновляет счётчик).
signal ammo_changed
## AG-71: граната вылетела. from — точка вылета (у ствола), to — точка падения
## (impact), flight_time — время полёта, с, path — точки траектории внешней
## баллистики (последняя — точка падения). Визуал (ShotFx) подключает
## CombatDirector; расчёт боя от сигнала НЕ зависит (headless-тест не слушает).
signal grenade_thrown(from: Vector3, to: Vector3, flight_time: float,
		path: PackedVector3Array)

# --- Константы визуала/геометрии (доступ механикам: InfantryVisual/InfantryFormation) ---
const SOLDIER_SIZE := Vector3(0.6, 1.75, 0.45)
const SOLDIER_ROUGHNESS := 0.95
const DEFAULT_ACCENT := Color(0.36, 0.42, 0.28, 1.0)
const DEFAULT_FOOTPRINT_RADIUS := 3.7
## Площадь круга ×1.5 относительно прежней; радиус ×sqrt(1.5).
const FOOTPRINT_AREA_SCALE := 1.5
## Зазор между бойцами и границей круга, м.
const CIRCLE_MARGIN := 0.2
## «Личное пространство» бойца, м. Ближе этого бойцы не стоят друг к другу.
const SOLDIER_SEPARATION := 1.05
## Сила расталкивания при перекрытии (доля перекрытия, гасимая за кадр).
const SOLDIER_PUSH_STRENGTH := 0.5
## Сколько случайных кандидатов пробовать на бойца (больше — равномернее, дороже).
const SCATTER_CANDIDATES := 24
## Обычное оружие отделения (винтовка). Всё остальное — спецоружие с подбором.
const ORDINARY_WEAPON := "sg71"
## Сколько секунд боец стоит у тела, прежде чем вернуться в строй.
const PICKUP_PAUSE := 1.0
## Множитель скорости забега за оружием (бежит, а не идёт).
const RUN_SPEED_FACTOR := 1.8
## Допуск прибытия центра круга к путевой точке, м.
const ARRIVAL_EPSILON := 0.3
## Базовый множитель скорости бойцов относительно центра круга (1.0 — боец идёт
## со своей скоростью; множители «вне круга»/«внутри круга к слоту» — ниже).
const CATCH_UP_FACTOR := 1.0
## Личный разброс скорости бойца, доля (0.05 = ±5%). Назначается в setup отряда
## rng отряда и фиксирован на бой — задержки старта нет, все идут сразу.
const SOLDIER_SPEED_SPREAD := 0.05
## Arrive: с какого расстояния до слота боец начинает плавно замедляться, м.
const SOLDIER_ARRIVE_RADIUS := 1.0
## Arrive: доля скорости на самой границе слота (ползти вечно нельзя — последние
## сантиметры боец доходит).
const SOLDIER_ARRIVE_MIN_FACTOR := 0.25
## Множитель скорости бойца, находящегося ВНЕ круга отделения: догоняет втрое
## быстрее. Якорь отставших не ждёт (ожидание удалено), поэтому догон — только
## скоростью бойца.
const OUT_OF_CIRCLE_SPEED_FACTOR := 3.0
## Множитель скорости бойца ВНУТРИ круга, пока он идёт к своему слоту
## (перестроение в круге): 1.0 — со своей обычной скоростью.
const IN_CIRCLE_APPROACH_FACTOR := 1.0
## Сколько секунд подряд боец может оставаться ВНЕ круга, прежде чем его
## телепортирует на свой слот, с. Таймер живёт на бойце и сбрасывается, как
## только боец вернулся внутрь круга: иначе прижатый стеной отставший боец
## остался бы снаружи навсегда.
const OUT_OF_CIRCLE_TELEPORT_S := 3.0
## Separation: ближе этого бойцы одного отряда мягко разводятся, м.
const SOLDIER_SEPARATION_DISTANCE := 1.0
## Separation: доля перекрытия, гасимая за секунду (мягкая поправка, не пружина).
const SOLDIER_SEPARATION_RATE := 6.0
## Separation: предел поправки на бойца за кадр, м (поправка, а не рывок).
const SOLDIER_SEPARATION_MAX_STEP := 0.25
## Слот в стене: до скольких колец клеток искать свободную клетку в сторону центра.
const SLOT_WALL_SEARCH_RINGS := 2
## Стена для бойца: дистанции сэмплов вокруг бойца, м (4–6 направлений на 0.5–1 м).
const SOLDIER_WALL_PROBE_DISTANCES: Array[float] = [0.5, 0.75, 1.0]
## Стена для бойца: сколько раз пробовать выйти из задетой клетки.
const SOLDIER_WALL_PROBE_ITERATIONS := 6
## Стена для бойца: шаг отталкивания от центра задетой клетки, м.
const SOLDIER_WALL_PUSH_STEP := 0.5
## Юнит-2: запас до стены для реального бойца, м (габарит бойца у стены).
## Отряд останавливается так, чтобы ближний боец был не дальше этого запаса.
## 0,2 м: клетка 1 м, а боец должен встать почти вплотную к грани стены
## (требование — ближний боец не дальше 0,3 м от стены).
const SOLDIER_WALL_MARGIN := 0.2
## Шаг «дотягивания» центра к стене на финише приказа, м.
const APPROACH_STEP := 0.05
const SOLDIER_TURN_RATE := 10.0
## Углы локального руления (град, 0 = прямо к путевой точке) — обход углов.
const STEER_ANGLES: Array[float] = [0.0, 12.0, -12.0, 25.0, -25.0, 40.0, -40.0, 60.0, -60.0, 80.0, -80.0, 100.0, -100.0]

## Стадия 4C: радиус расширяющегося поиска вокруг середины «отряд → цель»
## при поиске точки, откуда цель видна (в клетках).
const VISIBLE_POINT_SEARCH_RINGS := 20
## Стадия 4C: предел числа пробных клеток вдоль прямой «отряд → цель».
const VISIBLE_POINT_MAX_PROBES := 64
## Бюджет поиска точки видимости, мкс: поиск живёт в кадре, дольше — просадка FPS.
const VISIBLE_POINT_BUDGET_USEC := 3000

# --- Состояние отряда ---
var squad_id := ""
var squad_type := ""
## Позывной отряда (для тактического знака и ростера), выбирается из списка
## callsigns карточки отряда (data/*.json) без повторов среди отрядов на поле;
## при исчерпании имён своей карточки — свободное имя из запаса (другие карточки).
var callsign := ""
var squad_def: Dictionary = {}
var team := "player"
## Сетка карты: пути с клиренсом круга, blockMove. Ставится контроллером.
var grid: GridData
## Очередь приказов (Shift+ПКМ): [{"kind": "move", "point": Vector3}] или
## [{"kind": "attack", "target": InfantrySquad}] (Стадия 4D).
var order_queue: Array[Dictionary] = []
## Порядок гибели/передачи ролей (из squad_def.loss_order).
var loss_order: PackedStringArray = PackedStringArray()
## Выключенные игроком ТИПЫ ОРУЖИЯ (id -> true); пусто — всё включено.
var _disabled_weapons: Dictionary = {}

## Бойцы отделения. Поля: id, name, role, weapons, weapon (ПРОИЗВОДНОЕ —
## weapons[0], в данных его нет), hp, max_hp, alive, enabled, reloading.
var _soldiers: Array[Dictionary] = []
## Индексы бойцов в порядке гибели (строится в setup по роли).
var _loss_order_indices: Array[int] = []

var _accent: Color = DEFAULT_ACCENT
var _view_radius := 700.0
## ОБЗОР В ДВИЖЕНИИ, м: действует, пока отряд идёт; после остановки за
## _view_ramp_s плавно возвращается к _view_radius (обзор в стойке).
var _view_radius_moving := 700.0
## Время плавного перехода обзора от _view_radius_moving к _view_radius после
## остановки, с; 0 — перехода нет (сразу view_radius).
var _view_ramp_s := 0.0
## СКРЫТНОСТЬ: во сколько раз сокращается дистанция обнаружения отряда
## противником в стойке (делитель дальности); 1 — скрытности нет. В движении
## делитель 1 (отряд не скрыт).
var _stealth_max := 1.0
## Время плавного перехода скрытности от 1 (движение) к _stealth_max (стойка)
## после остановки, с; 0 — перехода нет (сразу _stealth_max).
var _stealth_ramp_s := 0.0
## Сколько секунд отряд непрерывно стоит; сбрасывается в движении. От него
## считаются доли плавных переходов обзора и скрытности после остановки.
var _stopped_time := 0.0
var _move_speed := 4.5
## РЕЖИМ СТРОЯ: id карточки formation_modes (data/combat.json). По умолчанию
## dense («ПЛОТНЫЙ СТРОЙ»), второй режим — dispersed («РАЗОЙТИСЬ»).
var _formation_mode: String = "dense"
var _spacing := 1.5
## Радиус круга ПЛОТНОГО строя: от него считается радиус текущего режима
## (get_footprint_radius: база × radius_scale режима).
var _footprint_base: float = DEFAULT_FOOTPRINT_RADIUS
var _footprint_radius := DEFAULT_FOOTPRINT_RADIUS

var _anchor: Vector3 = Vector3.ZERO
## ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: это только СТАРТОВЫЙ разворот бойцов из карточки
## (spawn_facing_deg). На движение он больше не влияет — слоты не поворачиваются,
## а бойцы разворачиваются сами (см. stand_facing_yaw).
var _spawn_facing: float = 0.0
## Направление последнего движения (XZ, нормализованное) — куда смотрят бойцы в
## стойке, когда назначенной цели нет. Обновляется в _step_anchor; до первого
## приказа — стартовый разворот из карточки (spawn_facing_deg).
var _last_move_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _positions: PackedVector3Array = PackedVector3Array()
var _facings: PackedFloat32Array = PackedFloat32Array()

var _target: Vector3 = Vector3.ZERO
## Юнит-2: точка, куда игрок кликнул (может упираться в стену); _target —
## подтянутый к клиренсу круг цель. На финише центр дотягивается до _request_point.
var _request_point: Vector3 = Vector3.ZERO
var _path: Array[Vector3] = []
var _path_index: int = 0
var _has_order: bool = false
var _repath_cooldown: float = 0.0
## Неудачные перестройки пути подряд: после 3 отряд останавливается, иначе
## каждая перестройка — тяжёлый поиск, и отряд зависает в бесконечных попытках.
var _repath_failures: int = 0
## Последний запрос запасного «пошагового обхода» в _set_move_path. Тот же самый
## запрос (та же пара клеток) повторять нельзя: поиск тяжёлый, а отряд стоит.
var _stepped_last_from: Vector2i = GridData.NO_CELL
var _stepped_last_to: Vector2i = GridData.NO_CELL
var _executing_queue: bool = false
var _selected: bool = false
var _initialized: bool = false

## Детерминированный RNG отряда (какой боец получает урон, броски огня).
var _rng := RandomNumberGenerator.new()

## ОБЫЧНОЕ (винтовочное) оружие ЭТОГО отделения: id из карточки оружия с нормой
## БК на бойца (ammo_per_soldier). Считается в setup из данных отряда и папки
## data/weapons/; пусто — константа ORDINARY_WEAPON.
var _ordinary_weapon: String = ""
## Максимум БК обычного оружия отряда (ammo_per_soldier × носители) — считается
## при инициализации отряда из data/weapons/*.json.
var _ammo_max: int = 0
## Карточки оружия (id -> карточка) из data/weapons/ — читаются ОДИН раз в setup.
## Нужны подбору: передаётся только оружие, ВКЛЮЧЁННОЕ в данных (enabled: true).
var _weapon_cards: Dictionary = {}

# --- МЕХАНИКИ (RefCounted, без узлов; ссылку на отряд передают вызовом) ---
var fire: InfantryFire = InfantryFire.new()
var pickup: InfantryPickup = InfantryPickup.new()
var formation: InfantryFormation = InfantryFormation.new()
## МОРАЛЬ: механика подключается через preload — новый файл не требует обновления
## глобального кэша классов Godot (class_name в нём есть, но разбор идёт от пути).
const MORALE_SCRIPT := preload("res://scripts/units/infantry_morale.gd")
var morale = MORALE_SCRIPT.new()
var visuals: InfantryVisual = InfantryVisual.new()

## Контроллер отрядов боя (ReinforcementController): механика морали берёт из
## него список отрядов для выбора цели отступления и размер карты. Ставит
## контроллер при спавне; null — работаем без него (голова не нужна).
var squad_controller: Node = null


# ==========================================================================
# РАДИУС КРУГА (тот же, что у прежней заглушки-отряда)
# ==========================================================================

## Радиус круга-площади: по числу бойцов и номинальному интервалу (spacing из
## formation), с запасом 1.15 + габарит бойца + margin. Тот же радиус используют
## превью-круг под курсором, 2D-рамка и hit-test контроллера.
static func compute_footprint_radius(definition: Dictionary, count: int) -> float:
	if count <= 0:
		return 1.5
	var spacing := 1.5
	if definition.get("formation") is Dictionary:
		spacing = float((definition["formation"] as Dictionary).get("spacing", spacing))
	var soldier_radius := Vector2(SOLDIER_SIZE.x, SOLDIER_SIZE.z).length() * 0.5
	var nominal := sqrt(float(count) / PI) * spacing * 1.15
	return maxf(nominal + soldier_radius + CIRCLE_MARGIN, 0.75) * sqrt(FOOTPRINT_AREA_SCALE)


# ==========================================================================
# ИНИЦИАЛИЗАЦИЯ
# ==========================================================================

## Инициализация отряда в мировой точке center (y=0).
## definition — КАРТОЧКА ОТРЯДА (один отряд = один файл): состав бойцов лежит
## прямо в ней под ключом "soldiers" (порядок массива = порядок индексов бойцов).
## facing_deg < 0 — взять spawn_facing_deg из данных.
## used_callsigns — позывные, уже занятые отрядами на поле.
func setup(
		definition: Dictionary,
		center: Vector3,
		facing_deg: float = -1.0,
		used_callsigns: Array = []
	) -> void:
	squad_def = definition
	squad_id = str(definition.get("id", "squad"))
	squad_type = str(definition.get("type", ""))
	# RNG отряда нужен уже здесь: позывной выбирается его броском. Seed — от
	# id отряда И ИМЕНИ УЗЛА: у всех отделений одной карточки одинаковый id,
	# иначе их первые броски (позывные) и все последующие совпадали бы. Имена
	# узлов уникальны (Squad_1, Squad_2…), как в formation_seed().
	_rng.seed = _make_seed(squad_id + "|" + name)
	callsign = _roll_callsign(used_callsigns)
	team = str(definition.get("team", team))
	_anchor = Vector3(center.x, 0.0, center.z)

	var facing := facing_deg
	if facing < 0.0:
		facing = float(definition.get("spawn_facing_deg", 0.0))
	_spawn_facing = deg_to_rad(facing)
	# Стойка до первого приказа: бойцы смотрят туда же, куда развёрнуты стартом.
	_last_move_dir = Vector3(-sin(_spawn_facing), 0.0, -cos(_spawn_facing))

	_accent = _color_from_array(definition.get("accent_color", []), DEFAULT_ACCENT)
	if definition.get("formation") is Dictionary:
		var formation_def: Dictionary = definition["formation"]
		_spacing = float(formation_def.get("spacing", _spacing))
	_move_speed = float(definition.get("move_speed", _move_speed))
	_view_radius = float(definition.get("view_radius", _view_radius))
	# Обзор в движении (нет поля — как обзор в стойке) и время плавного перехода
	# обзора после остановки; отрицательные значения — 0 (перехода/обзора нет).
	_view_radius_moving = maxf(float(definition.get("view_radius_moving", _view_radius)), 0.0)
	_view_ramp_s = maxf(float(definition.get("view_ramp_s", 0.0)), 0.0)
	# Скрытность в стойке — делитель дальности обнаружения (минимум 0.01, чтобы не
	# делить на ноль) и время её плавного перехода после остановки.
	_stealth_max = maxf(float(definition.get("stealth", 1.0)), 0.01)
	_stealth_ramp_s = maxf(float(definition.get("stealth_ramp_s", 0.0)), 0.0)
	_stopped_time = 0.0

	# --- Состав: ростер ВНУТРИ карточки отряда; HP — squad_def.soldier_hp ---
	var soldier_hp := maxf(float(definition.get("soldier_hp", 100.0)), 1.0)
	_soldiers.clear()
	var roster: Variant = definition.get("soldiers", [])
	if typeof(roster) == TYPE_ARRAY:
		for entry in roster:
			var soldier_def: Dictionary = {}
			if typeof(entry) == TYPE_DICTIONARY:
				soldier_def = entry
			else:
				push_warning("InfantrySquad '%s': боец ростера не словарь" % squad_id)
			if soldier_def.is_empty():
				push_warning("InfantrySquad '%s': пустая запись бойца в ростере" % squad_id)
				soldier_def = {"id": "", "name": "", "role": "",
					"weapons": [ORDINARY_WEAPON]}
			_soldiers.append(_make_soldier(soldier_def, soldier_hp))

	_build_loss_order(definition)
	# Обычное оружие отряда — ИЗ ДАННЫХ (карточка оружия с нормой БК на бойца).
	# Читается один раз на отряд: дальше и огонь, и подбор, и HUD берут готовый id.
	var weapon_cards := DataLoader.load_weapons()
	_weapon_cards = weapon_cards
	_ordinary_weapon = _resolve_ordinary_weapon(weapon_cards)
	_ammo_max = _compute_ammo_max(weapon_cards)

	_footprint_radius = compute_footprint_radius(definition, _soldiers.size())
	# База — радиус плотного строя: от него считается радиус текущего режима.
	_footprint_base = _footprint_radius
	# Паттерн строится ДО расстановки: он зависит от радиуса круга.
	formation.setup(self)
	_positions.resize(_soldiers.size())
	_facings.resize(_soldiers.size())
	for index in range(_soldiers.size()):
		_positions[index] = formation.slot_at(self, index, _anchor)
		# Стартовый разворот бойцов — из карточки (spawn_facing_deg); на движение
		# он не влияет, дальше бойцы разворачиваются сами.
		_facings[index] = _spawn_facing

	visuals.build_visuals(self)
	visuals.refresh_colors(self)
	fire.setup(self)
	morale.setup(self)
	_initialized = true
	visuals.push_transforms(self)
	_update_world_visuals()
	print("[ЮНИТ-1] отряд '%s' (%d бойцов, радиус круга %.2f м) в (%.1f, %.1f)" % [
		squad_id, _soldiers.size(), _footprint_radius, _anchor.x, _anchor.z])


## Боец из карточки отряда: только роль, оружие, имя и ранг. HP — squad_def.soldier_hp,
## weapon — ПРОИЗВОДНОЕ поле (weapons[0], вычисляется кодом, в данных его нет).
## key_role — ОБЩАЯ роль бойца (если задана в карточке): нужна правилу потерь.
func _make_soldier(definition: Dictionary, max_hp: float) -> Dictionary:
	var weapons: Array = []
	var raw: Variant = definition.get("weapons", [])
	if typeof(raw) == TYPE_ARRAY:
		for entry in raw:
			weapons.append(str(entry))
	if weapons.is_empty():
		weapons.append(ORDINARY_WEAPON)
	return {
		"id": str(definition.get("id", "")),
		"name": str(definition.get("name", "")),
		"role": str(definition.get("role", "")),
		# ОБЩАЯ роль бойца (правило потерь): в карточке отряда у пулемётчиков и
		# ПТ-стрелков она одна на несколько номерных ролей (mg_gunner / lat).
		"key_role": str(definition.get("key_role", "")),
		"weapons": weapons,
		"weapon": str(weapons[0]),
		"hp": max_hp,
		"max_hp": max_hp,
		"alive": true,
		"enabled": true,
		"reloading": false,
	}


## Обычное (винтовочное) оружие отделения: id ПЕРВИЧНОГО оружия бойцов, у карточки
## которого есть норма БК на бойца (ammo_per_soldier в data/weapons/). Карточек с
## нормой несколько — берём ту, что стоит основным у БОЛЬШЕГО числа бойцов
## (равенство — раньше по ростеру). Таких карточек нет — константа ORDINARY_WEAPON.
## Числа — только в data/weapons/; в коде — выбор.
func _resolve_ordinary_weapon(weapons: Dictionary) -> String:
	var counts: Dictionary = {}
	var order: Array[String] = []
	for soldier in _soldiers:
		var id := str(soldier.get("weapon", ""))
		var card: Dictionary = weapons.get(id, {})
		if int(card.get("ammo_per_soldier", 0)) <= 0:
			continue
		if not counts.has(id):
			counts[id] = 0
			order.append(id)
		counts[id] = int(counts[id]) + 1
	var best := ""
	var best_count := 0
	for id in order:
		if int(counts[id]) > best_count:
			best_count = int(counts[id])
			best = id
	return best if best != "" else ORDINARY_WEAPON


## Обычное оружие отряда для механик и HUD (никогда не пустое).
func ordinary_weapon() -> String:
	return _ordinary_weapon if _ordinary_weapon != "" else ORDINARY_WEAPON


## Максимум БК обычного оружия отряда: ammo_per_soldier карточки оружия × число
## бойцов, у которых это оружие ОСНОВНОЕ (поле weapon бойца). Считается ОДИН раз
## при инициализации отряда; числа — только в data/weapons/*.json.
func _compute_ammo_max(weapons: Dictionary) -> int:
	var card: Dictionary = weapons.get(ordinary_weapon(), {})
	var per_soldier := maxi(int(card.get("ammo_per_soldier", 0)), 0)
	if per_soldier <= 0:
		return 0
	var carriers := 0
	for soldier in _soldiers:
		if str(soldier.get("weapon", "")) == ordinary_weapon():
			carriers += 1
	return per_soldier * carriers


## Максимум БК обычного оружия отряда (HUD: ammo_max строки оружия).
func get_ammo_max() -> int:
	return _ammo_max


## Ключевые роли отряда из карточки (key_roles): порядок = приоритет при
## РАВЕНСТВЕ численности ролей в правиле потерь (infantry_pickup._pick_victim).
## Пусто — у отряда прежний случайный выбор жертвы.
func key_roles() -> Array:
	var raw: Variant = squad_def.get("key_roles", [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	var list: Array = raw
	return list


## Карточка оружия по id из data/weapons/ (пусто — карточки нет).
func weapon_card(weapon_id: String) -> Dictionary:
	return _weapon_cards.get(String(weapon_id), {})


## Включено ли оружие В ДАННЫХ (enabled карточки; нет карточки — true).
## Выключенное оружие (плейсхолдеры с нереализованным огнём) в подбор не идёт.
func is_weapon_card_enabled(weapon_id: String) -> bool:
	var card := weapon_card(weapon_id)
	if card.is_empty():
		return true
	return bool(card.get("enabled", true))


## Порядок гибели/передачи ролей: роли -> индексы бойцов построения.
func _build_loss_order(definition: Dictionary) -> void:
	_loss_order_indices.clear()
	loss_order = PackedStringArray()
	var raw: Variant = definition.get("loss_order", [])
	if typeof(raw) == TYPE_ARRAY and not (raw as Array).is_empty():
		for entry in raw:
			loss_order.append(str(entry))
	for role in loss_order:
		var found := -1
		for index in range(_soldiers.size()):
			if str(_soldiers[index].get("role", "")) == role:
				found = index
				break
		if found >= 0 and not _loss_order_indices.has(found):
			_loss_order_indices.append(found)
	# Добиваем бойцами, которых нет в списке (страховка от расхождения данных).
	for index in range(_soldiers.size()):
		if not _loss_order_indices.has(index):
			_loss_order_indices.append(index)


## Детерминированный seed (MECHANICS §1: одинаковый seed → одинаковый бой).
func _make_seed(id: String) -> int:
	var value := 1337
	for character in id:
		value = (value * 31 + character.unicode_at(0)) & 0x7FFFFFFF
	return value


## Позывной отряда: случайный из списка callsigns КАРТОЧКИ ОТРЯДА. БЕЗ
## ПОВТОРОВ на поле: имена, занятые другими отрядами (used), пропускаются —
## занятость считается по отрядам, которые есть на поле, поэтому после
## уничтожения или эвакуации отряда его позывной освобождается. Позывные других
## карточек (фракций) НЕ используются. Все имена карточки заняты — пустая строка
## (HUD покажет «КОМАНДИР»).
func _roll_callsign(used: Array = []) -> String:
	var raw: Variant = squad_def.get("callsigns", [])
	var own: Array = raw if typeof(raw) == TYPE_ARRAY else []
	var free: Array = []
	for entry in own:
		var candidate := String(entry)
		if candidate.is_empty() or used.has(candidate) or free.has(candidate):
			continue
		free.append(candidate)
	if free.is_empty():
		return ""
	return String(free[_rng.randi() % free.size()])


# ==========================================================================
# ТИК: ПОРЯДОК ВЫЗОВОВ МЕХАНИК СОХРАНЁН (см. Стадию 1)
# ==========================================================================

func _process(delta: float) -> void:
	tick_movement(delta)


## Тик ДВИЖЕНИЯ, ПОСТРОЕНИЯ И ВИЗУАЛА. В игре его зовёт _process; headless-тест
## (узел вне дерева сцены) — через tick_movement_if_needed ниже.
## МОРАЛЬ тикает ПЕРВОЙ: восстановление и смена состояния (прижат/отступает)
## должны примениться в этом же кадре, а отступление — успеть поставить путь.
func tick_movement(delta: float) -> void:
	if not _initialized:
		return
	morale.tick(self, delta)
	visuals.tick_marker(delta)
	if _has_order:
		_step_anchor(delta)
	formation.step_soldiers(self, delta)
	# Таймер стоянки — ДО расчёта видимости огнём: доля перехода после остановки
	# берётся из него в get_view_radius()/get_stealth_divisor().
	_update_stationary_time(delta)
	formation.tick_pickup_run(self, delta)
	formation.separate_soldiers(self)
	visuals.push_transforms(self)
	_update_world_visuals()


## Тик движения, если отряд ВНЕ дерева сцены (headless-тест): у такого узла
## _process не вызывается, поэтому движение продвигает сама машина огня —
## ровно в том же порядке, что и кадр игры (сначала движение, потом огонь).
func tick_movement_if_needed(delta: float) -> bool:
	if is_inside_tree():
		return false
	tick_movement(delta)
	return true


# ==========================================================================
# ПРИКАЗЫ
# ==========================================================================

## Приказ движения (ПКМ по земле). true — принят, false — отклонён (круг не
## пролезет: клетка цели blockMove или путь пуст). Забег за оружием отменяется.
## Стадия 4E: любой новый приказ движения снимает приказ атаки.
func order_move_to(point: Vector3) -> bool:
	if not _initialized:
		return false
	# ЭВАКУАЦИЯ: приказ игрока отменяет уход с поля.
	_cancel_evacuation_on_order()
	# МОРАЛЬ: отступающий (routed) отряд приказов игрока не выполняет.
	if not is_player_controllable():
		print("[МОРАЛЬ] '%s': приказ движения отклонён — отряд отступает" % squad_id)
		return false
	fire.clear_attack_order()
	formation.clear_visibility_slots()
	return _set_move_path(point, false, true)


## Стадия 4B: приказ атаки по назначенной цели. Отряд СТОИТ на месте (текущий
## приказ движения отменяется) и стреляет только по назначенной цели.
## attack_move=true (двойной ПКМ) — «МАКСИМАЛЬНАЯ МОЩЬ»: сближение по самому
## короткобойному оружию отряда (см. InfantryFire), при невидимой цели — к точке,
## откуда она видна, а по прибытии — перестроение по видимости (слепые бойцы
## получают слоты с чистой линией до цели).
func order_attack(target, attack_move: bool = false) -> bool:
	if not _initialized:
		return false
	# ЭВАКУАЦИЯ: приказ игрока отменяет уход с поля.
	_cancel_evacuation_on_order()
	# МОРАЛЬ: отступающий отряд приказов игрока не выполняет.
	if not is_player_controllable():
		print("[МОРАЛЬ] '%s': приказ атаки отклонён — отряд отступает" % squad_id)
		return false
	if target == null or not is_instance_valid(target):
		return false
	if not target.has_alive_soldiers():
		return false
	# Новый приказ атаки отменяет текущее движение (но НЕ очередь приказов).
	_cancel_movement("приказ атаки")
	# Слоты прошлого перестроения по видимости больше не действуют.
	formation.clear_visibility_slots()
	fire.set_attack_order(self, target, attack_move)
	if attack_move:
		print("[R1] '%s': приказ максимальной мощи по '%s'" % [squad_id, target.squad_id])
	else:
		print("[R1] '%s': приказ атаки по '%s'" % [squad_id, target.squad_id])
	return true


## Стадия 4C / МАКСИМАЛЬНАЯ МОЩЬ: шаг приказа — путь к ближайшей точке, откуда
## цель видна. Вызывает механика огня, пока линия до цели закрыта. Обычный шаг,
## путь по сетке с клиренсом круга (тот же порядок, что у приказа движения).
func order_attack_move(target) -> bool:
	if not _initialized:
		return false
	# МОРАЛЬ: отступающий отряд не сближается по приказу игрока.
	if not is_player_controllable():
		return false
	if target == null or not is_instance_valid(target):
		return false
	var point: Variant = _find_visible_point(target)
	if point == null:
		return false
	# allow_close=true: цель может стоять у стены — подходим настолько близко,
	# насколько позволяют реальные позиции бойцов (как финиш приказа движения).
	return _set_move_path(point, true, false)


## Запасной вариант attack-move: идти к ТОЧКЕ ПЕРЕД целью обычным путём, НЕ
## снимая приказ атаки. true — путь построен.
## Точка — не центр врага, а клетка перед ним со стороны своего отряда: круг не
## пытается занять место вражеского отделения (иначе поиск упирается в его
## бойцов/стену). allow_close=false — пусть цель сама прижмётся к своей
## ближайшей свободной клетке.
func order_attack_approach(target) -> bool:
	if not _initialized:
		return false
	# МОРАЛЬ: отступающий отряд не сближается по приказу игрока.
	if not is_player_controllable():
		return false
	if target == null or not is_instance_valid(target):
		return false
	var center: Vector3 = target.get_center()
	var dir := Vector3(_anchor.x - center.x, 0.0, _anchor.z - center.z)
	if dir.length_squared() < 0.000001:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var point := center + dir * (get_footprint_radius() + 1.5)
	return _set_move_path(point, false, false)


## Остановить движение, сохранив приказ атаки и очередь приказов.
func halt_movement(reason: String = "") -> void:
	_cancel_movement(reason)


## Общий код постановки пути (order_move_to и шаг attack-move).
## show_ping — показывать пинг точки приказа (у attack-move не показываем:
## точка вычислена, игрок её не кликал).
func _set_move_path(point: Vector3, allow_close: bool, show_ping: bool) -> bool:
	formation.cancel_pickup_run(self, "приказ движения")
	# Отряд снова идёт — слоты перестроения по видимости больше не действуют
	# (они назначаются ОДИН раз при прибытии приказа максимальной мощи).
	formation.clear_visibility_slots()
	var target := Vector3(point.x, 0.0, point.z)

	if grid != null and grid.is_block_move(grid.world_to_cell(target)):
		print("Приказ отклонён: клетка %s непроходима (blockMove)" % str(grid.world_to_cell(target)))
		return false

	var path := _build_path(target)
	if path.is_empty() and grid != null:
		# Запасной дешёвый путь для больших дистанций: «идти в сторону цели,
		# обходя углы». Нужен, когда основной поиск упёрся в бюджет времени.
		# Один и тот же запрос повторять нельзя: он уже не дал пути, а поиск
		# тяжёлый (иначе он вызывается почти каждый кадр).
		var from_cell: Vector2i = grid.world_to_cell(_anchor)
		var to_cell: Vector2i = grid.world_to_cell(target)
		if from_cell != _stepped_last_from or to_cell != _stepped_last_to:
			_stepped_last_from = from_cell
			_stepped_last_to = to_cell
			var cells := grid.find_path_stepped(from_cell, to_cell, get_footprint_radius())
			for cell in cells:
				path.append(grid.cell_center(cell))
	if path.is_empty():
		print("Приказ отклонён: круг отделения не пролезет к (%.1f, %.1f)" % [target.x, target.z])
		return false

	# Круг подтягивается к ближайшей точке, где он влезает (цель могла быть
	# вплотную к стене). allow_close — точка уже выбрана как клиренс-свободная
	# (attack-move): не откатываем её назад.
	var goal: Vector3 = path[path.size() - 1]
	if grid != null and not allow_close:
		var adjusted := grid.nearest_clearance_free_cell(
			grid.world_to_cell(target), get_footprint_radius())
		if adjusted != GridData.NO_CELL:
			goal = grid.cell_center(adjusted)

	_target = goal
	# Юнит-2: куда именно кликнул игрок — на финише центр дотягивается до стены
	# настолько, насколько позволяют реальные позиции бойцов.
	_request_point = target
	_path = path
	_path_index = 0
	_has_order = true
	_repath_failures = 0
	# Путь поставлен — запомненный неудачный запрос «пошагового обхода» больше
	# не актуален (позиция отряда изменится).
	_stepped_last_from = GridData.NO_CELL
	_stepped_last_to = GridData.NO_CELL
	# Бойцы жёстко привязаны к своим слотам внутри круга и едут вместе с ним:
	# заранее рассчитанных финальных мест больше нет.
	if show_ping:
		visuals.show_marker(_target)
	return true


## Стадия 4C: ближайшая к отряду точка, из которой цель видна. Сначала идём по
## прямой «отряд → цель» от ближнего конца, затем — расширяющийся поиск вокруг
## середины. null — такой точки рядом нет (приказ attack-move не выдаётся).
func _find_visible_point(target) -> Variant:
	var started := Time.get_ticks_usec()
	if grid == null:
		return _anchor
	var from_cell := grid.world_to_cell(_anchor)
	var to_cell := grid.world_to_cell(target.get_center())
	var delta := to_cell - from_cell
	var steps := maxi(absi(delta.x), absi(delta.y))
	if steps <= 0:
		return _anchor
	var probes := 0
	for step in range(1, mini(steps, VISIBLE_POINT_MAX_PROBES) + 1):
		if Time.get_ticks_usec() - started > VISIBLE_POINT_BUDGET_USEC:
			return null
		var cell := from_cell + Vector2i(
			roundi(float(delta.x) * float(step) / float(steps)),
			roundi(float(delta.y) * float(step) / float(steps)))
		if not grid.is_inside(cell):
			continue
		if not grid.is_clearance_free(cell, get_footprint_radius()):
			continue
		probes += 1
		var point := grid.cell_center(cell)
		# Дешёвый тест (один проход линии с кэшем): ближайший боец цели.
		var index: int = fire.nearest_alive_soldier_index(self, target, point)
		if index < 0 or not fire.is_soldier_visible_from(self, target, index, point):
			continue
		# Полная проверка — только подтверждение найденной клетки.
		if fire.is_visible_from(self, target, point):
			return point
	var mid := from_cell + Vector2i(delta.x / 2, delta.y / 2)
	for ring in range(1, VISIBLE_POINT_SEARCH_RINGS + 1):
		if Time.get_ticks_usec() - started > VISIBLE_POINT_BUDGET_USEC:
			return null
		var best := GridData.NO_CELL
		var best_distance := INF
		for cz in range(mid.y - ring, mid.y + ring + 1):
			for cx in range(mid.x - ring, mid.x + ring + 1):
				# Бюджет проверяется на КАЖДОЙ клетке, а не только на границе
				# кольца: одна проверка видимости клетки стоит ~80 мкс, и внутри
				# кольца их до (2·ring+1)² — кадр растягивался на десятки мс.
				if Time.get_ticks_usec() - started > VISIBLE_POINT_BUDGET_USEC:
					return null
				if absi(cx - mid.x) != ring and absi(cz - mid.y) != ring:
					continue
				var cell := Vector2i(cx, cz)
				if not grid.is_inside(cell):
					continue
				if not grid.is_clearance_free(cell, get_footprint_radius()):
					continue
				var point := grid.cell_center(cell)
				# Та же дешёвая предпроверка, что и в прямом проходе.
				var index: int = fire.nearest_alive_soldier_index(self, target, point)
				if index < 0 or not fire.is_soldier_visible_from(self, target, index, point):
					continue
				if not fire.is_visible_from(self, target, point):
					continue
				var distance := _flat_distance(_anchor, point)
				if distance < best_distance:
					best_distance = distance
					best = cell
		if best != GridData.NO_CELL:
			return grid.cell_center(best)
	return null


## Поставить приказ в очередь (Shift+ПКМ). Пинг точки играет СРАЗУ — игрок
## должен видеть, куда поставил приказ. Если отряд стоит — очередь стартует
## сразу (иначе первый Shift+ПКМ на месте ничего бы не делал).
## Стадия 4D: элемент {"kind": "attack", "target": <отряд>} выполняется после
## текущего приказа; недействительная цель при выполнении пропускается.
func queue_order(order: Dictionary) -> void:
	# ЭВАКУАЦИЯ: приказ игрока (в т.ч. в очередь) отменяет уход с поля.
	_cancel_evacuation_on_order()
	# МОРАЛЬ: отступающий отряд очередь не принимает — приказы игрока для него
	# недействительны до восстановления морали до 0.80.
	if not is_player_controllable():
		print("[МОРАЛЬ] '%s': приказ в очередь отклонён — отряд отступает" % squad_id)
		return
	order_queue.append(order)
	var kind := str(order.get("kind", "move"))
	if kind == "move":
		var point: Vector3 = order.get("point", Vector3.ZERO)
		visuals.show_marker(point)
	print("Очередь '%s': +%s (всего %d)" % [squad_id, kind, order_queue.size()])
	if is_stopped() and not _executing_queue:
		_executing_queue = true
		_execute_next_queued_order()
		_executing_queue = false


## Выполнить следующий приказ из очереди. true — что-то начало выполняться.
func _execute_next_queued_order() -> bool:
	while not order_queue.is_empty():
		var order: Dictionary = order_queue.pop_front()
		var kind := str(order.get("kind", "move"))
		if kind == "attack":
			var target: Variant = order.get("target")
			if target == null or not is_instance_valid(target) \
					or not target.has_alive_soldiers():
				continue
			if order_attack(target, bool(order.get("attack_move", false))):
				return true
			continue
		if kind != "move":
			continue
		var point: Vector3 = order.get("point", Vector3.ZERO)
		if order_move_to(point):
			return true
	return false


## СТОП (F / кнопка HUD): сброс пути, очереди, забега за оружием и приказа атаки.
func stop_all_orders() -> void:
	# ЭВАКУАЦИЯ: СТОП — приказ игрока, он снимает уход с поля.
	_cancel_evacuation_on_order()
	# МОРАЛЬ: СТОП не прерывает отступление (отступающий отряд не подчиняется
	# игроку, он сам идёт к цели отступления до восстановления морали).
	if not is_player_controllable():
		print("[МОРАЛЬ] '%s': СТОП отклонён — отряд отступает" % squad_id)
		return
	_has_order = false
	_path.clear()
	_path_index = 0
	_repath_cooldown = 0.0
	_repath_failures = 0
	_stepped_last_from = GridData.NO_CELL
	_stepped_last_to = GridData.NO_CELL
	visuals.hide_marker()
	order_queue.clear()
	formation.cancel_pickup_run(self, "СТОП")
	formation.clear_visibility_slots()
	fire.clear_attack_order()
	print("[СТОП] '%s': приказы движения сброшены" % squad_id)


## Снять текущее движение, не трогая очередь (приказ атаки).
func _cancel_movement(reason: String) -> void:
	_has_order = false
	_path.clear()
	_path_index = 0
	_repath_cooldown = 0.0
	visuals.hide_marker()
	formation.cancel_pickup_run(self, reason)


## После снятия приказа атаки: если отряд стоит, а в очереди есть приказы —
## берём следующий (то же поведение, что у _finish_order). Зовёт механика огня.
func resume_queued_orders() -> void:
	if order_queue.is_empty() or _executing_queue:
		return
	if not is_stopped():
		return
	_executing_queue = true
	_execute_next_queued_order()
	_executing_queue = false


## Идёт ли отряд (есть приказ движения).
func is_moving() -> bool:
	return _has_order


## Есть ли незавершённый забег за оружием (мир перерисовывается каждый кадр).
func has_pickup_runs() -> bool:
	return formation.has_runs()


## Стоит ли отряд (нет приказа движения и пути).
func is_stopped() -> bool:
	return not _has_order and _path.is_empty()


## Таймер стоянки для плавных переходов обзора и скрытности: в движении
## сбрасывается, в стойке растёт на delta. Зовётся из tick_movement.
func _update_stationary_time(delta: float) -> void:
	if is_moving():
		_stopped_time = 0.0
	else:
		_stopped_time += delta


## ОСТАВШИЕСЯ точки маршрута (от текущей до финиша) — для отрисовки движения.
func get_remaining_path_points() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for index in range(_path_index, _path.size()):
		result.append(_path[index])
	return result


## Очистить очередь приказов.
func clear_order_queue() -> void:
	order_queue.clear()


## МОРАЛЬ: переход в отступление — отменить текущие приказы движения и атаки,
## очистить очередь приказов. Зовёт механика морали (infantry_morale).
func cancel_orders_for_rout() -> void:
	_has_order = false
	_path.clear()
	_path_index = 0
	_repath_cooldown = 0.0
	_repath_failures = 0
	_stepped_last_from = GridData.NO_CELL
	_stepped_last_to = GridData.NO_CELL
	visuals.hide_marker()
	order_queue.clear()
	formation.cancel_pickup_run(self, "отступление")
	formation.clear_visibility_slots()
	fire.clear_attack_order()


# ==========================================================================
# МОРАЛЬ (расчёт — infantry_morale.gd; здесь тонкие обёртки и гейты приказов)
# ==========================================================================

## ЭВАКУАЦИЯ: любой приказ игрока (движение/атака/СТОП/спринт/очередь) снимает
## уход с поля — отряд остаётся в бою и снова подчиняется игроку. Зовётся в
## НАЧАЛЕ гейтов приказов, ДО проверки управляемости: снятие эвакуации не должно
## зависеть от того, примет ли отряд сам приказ.
func _cancel_evacuation_on_order() -> void:
	if morale.is_evacuating():
		morale.cancel_evacuation(self)


## Подчиняется ли отряд приказам игрока. МОРАЛЬ: отступающий (routed) отряд —
## нет, пока мораль не восстановится до 0.80 от максимума.
func is_player_controllable() -> bool:
	return _initialized and not morale.is_routed()


func is_routed() -> bool:
	return morale.is_routed()


func is_pinned() -> bool:
	return morale.is_pinned()


## Текущее состояние отряда для HUD: доля, очки, максимум, подпись, спринт.
func get_morale_state() -> Dictionary:
	return {
		"fraction": morale.fraction(),
		"points": morale.current(),
		"max": morale.maximum(),
		"state": morale.state(),
		"label": morale.state_label(),
		"sprinting": morale.is_sprinting(),
		"sprint_left": morale.sprint_time_left(),
		"sprint_cooldown": morale.sprint_cooldown_left(),
	}


## МОРАЛЬ: доступен ли спринт отряду (есть путь либо отряд отступает).
func sprint_available() -> bool:
	return morale.sprint_available(self)


## МОРАЛЬ: запустить спринт отряда. true — спринт начался (строка в лог).
## ЭВАКУАЦИЯ: спринт — приказ игрока, он снимает уход с поля (отряд остаётся в
## бою и ускоряется по текущему пути).
func start_sprint() -> bool:
	_cancel_evacuation_on_order()
	return morale.start_sprint(self)


## ЭВАКУАЦИЯ (кнопка «ЭВАК»): отряд уходит к СВОЕМУ краю карты и по прибытии
## покидает поле. Цель — БЛИЖАЙШАЯ к отряду точка кромки СВОЕЙ стороны: сторону
## края выбирает контроллер отрядов по стороне отряда (squad_edge_point: у отряда
## игрока — own_edge_side карты, у вражеского — enemy_edge_side), а геометрию
## кромки знает узел краёв. Зашитых направлений краёв в отряде нет.
## Цель отодвигается ВНУТРЬ карты ровно настолько, чтобы ЦЕНТР круга довёл круг до
## кромки вплотную: отступ от кромки = радиус круга (запаса +1.0 нет — иначе
## отряд встал бы, не коснувшись кромки). Клетка цели при этом остаётся ВНУТРИ
## сетки: отступ меньше одной клетки берём как одну клетку (клетка ровно на краю —
## вне сетки, is_block_move счёл бы её непроходимой, и путь не встал бы никогда).
## Размер карты — от контроллера (map_size). Если контроллер точки не дал —
## ЗАПАСНОЙ вариант как был: точка у юга карты на расстоянии радиуса + 1.0.
## true — эвакуация началась (отряд принял приказ и уходит к краю).
func start_evacuation() -> bool:
	var side := 0.0
	if squad_controller != null and is_instance_valid(squad_controller) \
			and squad_controller.has_method("map_size"):
		side = float(squad_controller.map_size())
	if side <= 0.0 and grid != null:
		side = maxf(float(grid.width), float(grid.height)) * grid.cell_size
	# Отступ внутрь карты: радиус круга, но не меньше клетки сетки (см. выше).
	var cell := grid.cell_size if grid != null else 0.0
	var margin := maxf(get_footprint_radius(), cell)
	var target := Vector3(_anchor.x, 0.0, maxf(side - (get_footprint_radius() + 1.0), 0.0))
	if squad_controller != null and is_instance_valid(squad_controller) \
			and squad_controller.has_method("squad_edge_point"):
		var edge: Vector3 = squad_controller.squad_edge_point(self, margin)
		if edge != Vector3.INF:
			target = Vector3(edge.x, 0.0, edge.z)
	return morale.start_evacuation(self, target)


## ЭВАКУАЦИЯ: снять приказ эвакуации (любой приказ игрока отменяет уход с поля).
func cancel_evacuation() -> void:
	morale.cancel_evacuation(self)


## ЭВАКУАЦИЯ: идёт ли уход с поля по приказу игрока.
func is_evacuating() -> bool:
	return morale.is_evacuating()


## ЭВАКУАЦИЯ: стоянка у края истекла — отряд пора удалить с поля. Прибытием
## считается КАСАНИЕ кромки кругом отряда (механика морали считает расстояние до
## кромки), а не «путь поставлен и отряд не идёт».
func evacuation_finished() -> bool:
	return morale.evacuation_finished()


## МОРАЛЬ: множитель точности от низкой морали (1.0 — эффектов нет).
func morale_accuracy_multiplier() -> float:
	return morale.accuracy_multiplier()


## МОРАЛЬ: множитель случайной паузы между очередями от низкой морали.
func morale_pause_multiplier() -> float:
	return morale.pause_multiplier()


## МОРАЛЬ: прижат ли отряд-цель настолько, что стреляющие по нему получают
## штраф точности (pinned или routed). САМО ЧИСЛО штрафа — константа механики
## огня (infantry_fire.PINNED_TARGET_PENALTY): одна на все стволы.
func morale_target_penalized() -> bool:
	return morale.is_target_penalized()


## МОРАЛЬ: попадание по этому отряду — минус morale_damage_on_hit оружия
## стрелявшего (очки считает механика морали).
func note_morale_hit(damage: float) -> void:
	morale.note_hit(damage)


## МОРАЛЬ: промах по этому отряду — минус половина попадания тем же оружием.
func note_morale_miss(damage: float) -> void:
	morale.note_miss(damage)


## МОРАЛЬ: путь к цели отступления ставит механика морали — в обход гейта
## приказов игрока (отступающий отряд сам себе ставит путь).
func order_retreat_move(point: Vector3) -> bool:
	if not _initialized:
		return false
	fire.clear_attack_order()
	formation.clear_visibility_slots()
	return _set_move_path(point, false, false)


## ЗАГЛУШКА НА БУДУЩЕЕ: ближайший офицер для цели отступления. Офицеров в игре
## нет, поэтому всегда null — правило выбора цели отступления переходит к п. 2
## (ближайший союзный отряд в радиусе видимости).
func nearest_officer():
	return null


# ==========================================================================
# ПУТЬ И ДВИЖЕНИЕ (адаптация Squad: круг обходит препятствия)
# ==========================================================================

## Путь ЦЕНТРА круга + сглаживание. Клиренс = радиус круга.
func _build_path(target: Vector3) -> Array[Vector3]:
	var waypoints: Array[Vector3] = []
	if grid == null:
		waypoints.append(target)
		return waypoints

	var from_cell := grid.world_to_cell(_anchor)
	var to_cell := grid.world_to_cell(target)
	var cells := grid.find_path_with_clearance(from_cell, to_cell, get_footprint_radius())
	if cells.is_empty():
		return waypoints

	var points: Array[Vector3] = []
	for cell in cells:
		points.append(grid.cell_center(cell))

	# «Пошаговый обход» — уже ПЛОТНАЯ цепочка клеток, клиренс каждой проверен
	# поиском. Сглаживание по ней стоило бы O(n²) полных проходов линии (на
	# 400 м это ~1 с), а выигрыш нулевой: шаг 1 клетка = 1 м. Поэтому такой
	# путь берём как есть.
	if grid.last_search_kind == "пошаговый обход":
		return points

	# Сглаживание: пропускаем точки, если центр круга проходит по прямой с тем
	# же клиренсом.
	var current := _anchor
	var index := 0
	while index < points.size():
		var chosen := index
		for probe in range(points.size() - 1, index - 1, -1):
			if probe == index:
				chosen = index
				break
			if grid.clearance_line_clear(current, points[probe], get_footprint_radius()):
				chosen = probe
				break
		waypoints.append(points[chosen])
		current = points[chosen]
		index = chosen + 1
	return waypoints


## Перестроить путь к текущей цели (_target) тем же поиском с клиренсом
## актуального радиуса круга, что ставит приказ движения (_build_path).
## true — новый путь поставлен. Неудача — правило _repath_failures: приказ НЕ
## снимаем, повторяем с растущей паузой.
func _repath() -> bool:
	var rebuilt := _build_path(_target)
	if not rebuilt.is_empty():
		_path = rebuilt
		_path_index = 0
		_repath_failures = 0
		_repath_cooldown = 0.3
		return true
	_repath_failures += 1
	_repath_cooldown = minf(0.3 * pow(2.0, _repath_failures), 2.4)
	return false


func _step_anchor(delta: float) -> void:
	if _path.is_empty() or _path_index >= _path.size():
		_finish_order()
		return

	var waypoint := _path[_path_index]
	var to_waypoint := waypoint - _anchor
	to_waypoint.y = 0.0
	var distance := to_waypoint.length()
	# Юнит-2: последний участок пути — центру разрешено подойти к препятствию
	# вплотную (на всю длину шага), если реальные бойцы стену не задевают.
	var is_final_leg := _path_index >= _path.size() - 1

	if distance <= ARRIVAL_EPSILON:
		_path_index += 1
		if _path_index >= _path.size():
			_anchor = _target
			_approach_wall()
			_finish_order()
		return

	var direction := to_waypoint / distance
	# ЯКОРЬ НЕ ЖДЁТ ОТСТАВШИХ: центр круга идёт с полной скоростью всегда.
	# Догон — забота бойца (множители в InfantryFormation.step_soldiers и телепорт
	# на слот, если боец застрял вне круга дольше OUT_OF_CIRCLE_TELEPORT_S).

	# ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: круга доворота здесь больше нет, слоты бойцов
	# жёстко закреплены за кругом и не поворачиваются. Запоминаем только
	# направление движения — в него смотрят бойцы в стойке без назначенной цели.
	_last_move_dir = direction

	var allow_close := is_final_leg and distance <= get_footprint_radius() + get_effective_move_speed() * delta
	var next_anchor := _steer_step(direction, minf(get_effective_move_speed() * delta, distance), allow_close)
	if next_anchor.is_equal_approx(_anchor):
		# На последнем участке круг не может шагнуть по клиренсу — дотягиваем
		# центр до стены по реальным позициям бойцов.
		if is_final_leg:
			var before := _flat_distance(_anchor, _request_point)
			_approach_wall()
			if _flat_distance(_anchor, _request_point) < before - 0.001:
				return
		# Круг никуда не может шагнуть без задевания: перестраиваем путь.
		_repath_cooldown -= delta
		if _repath_cooldown <= 0.0:
			_repath()
		return

	_anchor = next_anchor


## Шаг центра круга с локальным рулением: пробуем направление к путевой точке,
## затем отклонения в стороны, чтобы круг плавно огибал угол стены.
## Инвариант: принятая позиция клиренс-свободна; исключение — последний участок
## (allow_close), где проверяются РЕАЛЬНЫЕ позиции бойцов (Юнит-2).
func _steer_step(direction: Vector3, length: float, allow_close: bool = false) -> Vector3:
	if grid == null or length <= 0.0:
		return _anchor + direction * length
	for angle_deg in STEER_ANGLES:
		var dir := direction
		if not is_zero_approx(angle_deg):
			dir = direction.rotated(Vector3.UP, deg_to_rad(angle_deg))
		var candidate := _anchor + dir * length
		if grid.is_clearance_free(grid.world_to_cell(candidate), get_footprint_radius()):
			return candidate
		if allow_close and formation.formation_clear_of_walls(self, candidate):
			return candidate
	return _anchor


## Юнит-2: дотянуть центр отряда к точке приказа, пока реальные бойцы не
## упрутся в геометрию стен. Круг при этом может «свисать» над стеной — это и
## есть требуемое поведение: видимого зазора между бойцами и стеной нет.
## Двигается только центр; слоты (и бойцы) едут вместе с ним, инвариант
## «боец внутри круга» не нарушается.
func _approach_wall() -> void:
	if grid == null:
		return
	var goal := Vector3(_request_point.x, 0.0, _request_point.z)
	var to_goal := goal - _anchor
	to_goal.y = 0.0
	var distance := to_goal.length()
	if distance <= APPROACH_STEP:
		return
	var direction := to_goal / distance
	var travelled := 0.0
	while travelled < distance:
		var step_len := minf(APPROACH_STEP, distance - travelled)
		var candidate := _anchor + direction * (travelled + step_len)
		if not formation.formation_clear_of_walls(self, candidate):
			break
		travelled += step_len
	if travelled <= 0.0:
		return
	_anchor = _anchor + direction * travelled


func _finish_order() -> void:
	_has_order = false
	_path.clear()
	_path_index = 0
	visuals.hide_marker()
	# Дошли до конца — берём следующий приказ из очереди (Shift).
	if not order_queue.is_empty() and not _executing_queue:
		_executing_queue = true
		_execute_next_queued_order()
		_executing_queue = false


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ==========================================================================
# ДОСТУП МЕХАНИКАМ (короткие методы; в приватные поля механики не лезут)
# ==========================================================================

## RNG отряда: ОДИН на отряд, порядок вызовов — часть детерминизма боя.
func rng() -> RandomNumberGenerator:
	return _rng


func squad_initialized() -> bool:
	return _initialized


## Центр круга отряда (он же позиция узла-якоря).
func squad_anchor() -> Vector3:
	return _anchor


## ОТРЯД НЕ ИМЕЕТ НАПРАВЛЕНИЯ: слоты бойцов считаются без поворота (yaw = 0),
## поэтому функция всегда возвращает 0 — оставлена для механик и совместимости.
func formation_yaw() -> float:
	return 0.0


## Куда смотрят бойцы в стойке без назначенной цели: центр отряда-цели приказа
## атаки, иначе — направление последнего движения. Бойцы разворачиваются сами.
func stand_facing_yaw() -> float:
	var target = fire.get_target_squad()
	if target != null and is_instance_valid(target):
		var to_target: Vector3 = target.get_center() - _anchor
		to_target.y = 0.0
		if to_target.length_squared() > 0.000001:
			return InfantryFormation.yaw_from_direction(to_target.normalized())
	return InfantryFormation.yaw_from_direction(_last_move_dir)


## Позиции бойцов (ЖИВОЙ массив: механика правит его на месте).
func squad_positions() -> PackedVector3Array:
	return _positions


func set_squad_positions(value: PackedVector3Array) -> void:
	_positions = value


## Повороты бойцов (ЖИВОЙ массив).
func squad_facings() -> PackedFloat32Array:
	return _facings


func set_squad_facings(value: PackedFloat32Array) -> void:
	_facings = value


## Словари бойцов (ЖИВОЙ массив: HP, оружие, роли правятся на месте).
func soldiers_data() -> Array[Dictionary]:
	return _soldiers


func loss_order_indices() -> Array[int]:
	return _loss_order_indices


func alive_soldier_indices() -> Array[int]:
	return _alive_indices()


func grid_data() -> GridData:
	return grid


# ==========================================================================
# РЕЖИМЫ СТРОЯ (data/combat.json formation_modes — «ПЛОТНЫЙ СТРОЙ»/«РАЗОЙТИСЬ»)
# ==========================================================================

func get_formation_mode() -> String:
	return _formation_mode


## Сменить режим строя. false — режим неизвестен (нет карточки в данных) или уже
## включён. Иначе паттерн строится заново (formation.rebuild), слоты перестроения
## по видимости сбрасываются (они привязаны к прежней геометрии), HUD обновляется
## через state_changed.
func set_formation_mode(mode: String) -> bool:
	if DataLoader.formation_mode(mode).is_empty():
		return false
	if mode == _formation_mode:
		return false
	_formation_mode = mode
	formation.rebuild(self)
	formation.clear_visibility_slots()
	# Отряд на ходу: путь построен под прежний радиус круга — перестраиваем его
	# к той же цели новым радиусом тем же поиском, что и приказ движения.
	# Неудача — обычное правило _repath_failures: приказ не снимается, повтор с
	# растущей паузой (как при неудачной перестройке пути).
	if _has_order and not _path.is_empty() and _path_index < _path.size():
		_repath()
	state_changed.emit()
	return true


## Множитель дистанции между бойцами текущего режима (1.0 — плотный строй).
func formation_spacing_scale() -> float:
	return float(DataLoader.formation_mode(_formation_mode).get(
		"spacing_scale", 1.0))


## Множитель РАДИУСА КРУГА отряда текущего режима (1.0 — плотный строй,
## 1.41 — «разойтись»): базовый радиус плотного строя × этот множитель.
func formation_radius_scale() -> float:
	return float(DataLoader.formation_mode(_formation_mode).get(
		"radius_scale", 1.0))


## Множитель скорости отряда текущего режима (якорь и бойцы).
func formation_speed_multiplier() -> float:
	return float(DataLoader.formation_mode(_formation_mode).get(
		"speed_multiplier", 1.0))


## Множитель ВХОДЯЩЕГО урона от попаданий в текущем режиме строя.
func formation_incoming_damage_multiplier() -> float:
	return float(DataLoader.formation_mode(_formation_mode).get(
		"incoming_damage_multiplier", 1.0))


## Подпись режима для HUD (label карточки режима).
func get_formation_mode_label() -> String:
	return String(DataLoader.formation_mode(_formation_mode).get(
		"label", "ПЛОТНЫЙ СТРОЙ"))


## id ВТОРОГО режима строя (dense ↔ dispersed); "" — другого режима в данных нет.
func get_other_formation_mode() -> String:
	for id in DataLoader.formation_modes().keys():
		if String(id) != _formation_mode:
			return String(id)
	return ""


func get_move_speed() -> float:
	return _move_speed


## МОРАЛЬ: скорость отряда с множителем состояния — спринт ×2, прижат/отступает
## ×0.1, норма ×1 (числа множителей — в infantry_morale.gd). СТРОЙ: поверх —
## множитель режима строя (formation_modes.speed_multiplier). Якорь и бойцы идут
## этой скоростью.
func get_effective_move_speed() -> float:
	return _move_speed * morale.speed_multiplier() * formation_speed_multiplier()


## Доля плавного перехода после остановки: 0 — отряд только что встал,
## 1 — переход завершён. ramp_s <= 0 — перехода нет, сразу 1.0.
func stationary_fraction(ramp_s: float) -> float:
	if ramp_s <= 0.0:
		return 1.0
	return clampf(_stopped_time / ramp_s, 0.0, 1.0)


## Текущий обзор отряда, м: в движении — _view_radius_moving, после остановки за
## _view_ramp_s плавно возвращается к _view_radius (обзор в стойке).
func get_view_radius() -> float:
	return lerpf(_view_radius_moving, _view_radius, stationary_fraction(_view_ramp_s))


## Делитель дистанции обнаружения отряда противником: 1 в движении, после
## остановки за _stealth_ramp_s плавно приходит к _stealth_max (в стойке). Чем
## больше делитель, тем на меньшей дистанции противник замечает отряд.
func get_stealth_divisor() -> float:
	return lerpf(1.0, _stealth_max, stationary_fraction(_stealth_ramp_s))


func get_accent_color() -> Color:
	return _accent


## Seed паттерна построения (детерминированный, от squad_id и имени узла).
func formation_seed() -> int:
	return _make_seed(squad_id + "|" + name)


func flat_distance(a: Vector3, b: Vector3) -> float:
	return _flat_distance(a, b)


# ==========================================================================
# ОБЁРТКИ МЕХАНИК (HUD / директор / контроллер / тест)
# ==========================================================================

## R1: ЕДИНАЯ ТОЧКА ВХОДА машины огня (InfantryFire). В игре зовёт
## CombatDirector._process(delta), в headless-тесте — сам тест.
func tick_fire(delta: float, enemies: Array) -> void:
	fire.tick_fire(self, delta, enemies)


## МАКСИМАЛЬНАЯ МОЩЬ: перестроение по видимости (зовёт механика огня ОДИН раз при
## прибытии). Бойцы, которым линия до цели закрыта, получают слоты, из которых
## линия до ближайшего живого бойца цели чиста; слот занимает один боец.
func reform_by_visibility(target) -> void:
	formation.reform_by_visibility(self, target, fire)


## Урон отделению (InfantryPickup): жертва, HP, гибель, роли, подбор оружия.
## СТРОЙ: входящий урон попаданий умножается на множитель текущего режима строя
## (formation_modes.incoming_damage_multiplier — «разойтись» снижает урон).
## МОРАЛЬ: гибель бойца снижает мораль отряда на morale_loss_per_death карточки
## ОТРЯДА — смерть отмечает InfantryPickup (поле died), очки снимает механика
## морали. Здесь, а не в pickup: шкала морали — система этого отряда.
func apply_damage(amount: float) -> Dictionary:
	var result: Dictionary = pickup.apply_damage(
		self, amount * formation_incoming_damage_multiplier())
	if bool(result.get("died", false)):
		morale.note_death()
	return result


## Урон КОНКРЕТНОМУ бойцу по индексу (волна взрыва, осколки): множитель строя
## сюда НЕ применяется — его уже учёл вызывающий эффект. Гибель бойца, как и в
## apply_damage, снижает мораль отряда на morale_loss_per_death.
func apply_damage_at(index: int, amount: float) -> Dictionary:
	var result: Dictionary = pickup.apply_damage_at(self, index, amount)
	if bool(result.get("died", false)):
		morale.note_death()
	return result


## Отряд получил попадание (флаг для режима «ответный огонь»).
func note_took_hit() -> void:
	fire.note_took_hit()


## Учесть гибель бойца в сводке боя (роли в порядке ФАКТИЧЕСКОЙ гибели).
func note_death(role: String) -> void:
	fire.note_death(role)


## Начать забег бойца за оружием погибшего.
func start_pickup_run(index: int, point: Vector3) -> void:
	formation.start_run(self, index, point)


## Немедленно обновить картинку бойцов (консольный apply_damage не ждёт кадра).
func refresh_visual_transforms() -> void:
	visuals.push_transforms(self)


## Текущий режим огня отряда.
func get_fire_policy() -> FirePolicy.Mode:
	return fire.get_fire_policy()


## R1: индекс режима в порядке BattleHUD.FIRE_MODES = ["НЕ СТРЕЛЯТЬ",
## "ОТВЕТНЫЙ ОГОНЬ", "ОГОНЬ БЕЗ ПРИКАЗА"] → HOLD/RETURN/FIRE_AT_WILL.
## Enum FirePolicy идёт в другом порядке (FIRE_AT_WILL=0), поэтому перевод явный.
func fire_mode_hud_index() -> int:
	return fire.fire_mode_hud_index()


## Обратный перевод: индекс HUD (0/1/2) → FirePolicy.Mode.
static func fire_mode_from_hud_index(index: int) -> FirePolicy.Mode:
	match index:
		0:
			return FirePolicy.Mode.HOLD_FIRE
		1:
			return FirePolicy.Mode.RETURN_FIRE
		_:
			return FirePolicy.Mode.FIRE_AT_WILL


## Переключить режим огня отряда. HOLD полностью блокирует стрельбу.
func set_fire_policy(mode: FirePolicy.Mode) -> void:
	if fire.get_fire_policy() == mode:
		return
	fire.set_fire_policy(mode)
	print("[ОГОНЬ R1] '%s': режим → %s" % [squad_id, FirePolicy.label(mode)])


## Вкл/выкл ТИП ОРУЖИЯ отряда по id (любое оружие отряда) — клик по плитке оружия.
## Состояние: набор ВЫКЛЮЧЕННЫХ типов (словарь id -> true), начально пуст.
## true — состояние изменилось (и испущен state_changed).
func set_weapon_enabled(weapon_id: String, value: bool) -> bool:
	var key := String(weapon_id)
	if key == "":
		return false
	if value:
		if not _disabled_weapons.has(key):
			return false
		_disabled_weapons.erase(key)
	else:
		if _disabled_weapons.has(key):
			return false
		_disabled_weapons[key] = true
	state_changed.emit()
	return true


## Включён ли ТИП ОРУЖИЯ отряда (false — тип выключен игроком).
func is_weapon_enabled(weapon_id: String) -> bool:
	return not _disabled_weapons.has(String(weapon_id))


## ТЕСТ: список выключенных id оружия.
func get_disabled_weapons() -> Array:
	return _disabled_weapons.keys()


## Вкл/выкл бойца (HUD кликает по плиткам ростера).
func set_soldier_enabled(index: int, value: bool) -> void:
	if index < 0 or index >= _soldiers.size():
		return
	var soldier: Dictionary = _soldiers[index]
	if not bool(soldier.get("alive", false)):
		return
	if bool(soldier.get("enabled", true)) == value:
		return
	soldier["enabled"] = value
	state_changed.emit()


## Реальный остаток общего пула БК отряда (HUD показывает его).
func get_ammo_pool() -> int:
	return fire.get_ammo_pool()


## Остаток ЛИЧНОГО БК оружия отряда (оружие с полем own_ammo в карточке); 0 —
## у оружия личного БК нет. Счётчик на id оружия, не на бойца. Гранатомётные
## стволы (AG-71, M200, РПГ-7) живут в своих циклах GrenadeFire — по weapon_id.
func get_own_ammo(id: String) -> int:
	if fire.has_grenade_launcher_id(id):
		return fire.grenade_ammo_of(id)
	return fire.get_own_ammo(id)


## РПГ-7: выбрать тип ракеты ствола weapon_id. false — ствола/типа нет.
func set_selected_rocket(weapon_id: String, rocket_id: String) -> bool:
	return fire.set_selected_rocket(weapon_id, rocket_id)


## РПГ-7: выбранный тип ракеты ствола weapon_id; "" — авто/ствола нет.
func get_selected_rocket(weapon_id: String) -> String:
	return fire.get_selected_rocket(weapon_id)


## РПГ-7: записи боезапаса по типам ракет ствола weapon_id для HUD/меню;
## [] — ствола нет или у него нет боезапаса по типам.
func rocket_entries(weapon_id: String) -> Array:
	return fire.rocket_entries(weapon_id)


## ПУЛЕМЁТ: текущий режим отряда ("long"/"short"); "" — пулемёта у отряда нет.
func get_mg_fire_mode() -> String:
	return fire.get_mg_fire_mode()


## ПУЛЕМЁТ: переключить режим. false — у отряда нет пулемёта или такого режима.
func set_mg_fire_mode(mode: String) -> bool:
	var changed: bool = fire.set_mg_fire_mode(mode)
	if changed:
		print("[ОГОНЬ MG] '%s': режим → %s" % [squad_id, fire.get_mg_fire_mode()])
	return changed


## ПУЛЕМЁТ: состояние ленты/запаса/перезарядки пулемёта ОТРЯДА для HUD.
func get_mg_state() -> Dictionary:
	return fire.get_mg_state()


## ПУЛЕМЁТ (ТЕСТ): пристрелка носителя в пунктах.
func get_mg_ranging() -> float:
	return fire.get_mg_ranging()


## ПУЛЕМЁТ (ТЕСТ): размеры завершённых очередей.
func get_mg_burst_sizes() -> Array:
	return fire.get_mg_burst_sizes()


## ПУЛЕМЁТ (ТЕСТ): поставить ленту/запас, снять флаг перезарядки.
func debug_set_mg_belt(belt: int, spare: int) -> void:
	fire.debug_set_mg_belt(belt, spare)


## Сводка огня — для теста и лога боя.
func get_fire_summary() -> Dictionary:
	return fire.get_fire_summary()


## Роли в порядке ФАКТИЧЕСКОЙ гибели бойцов.
func get_death_log() -> Array:
	return fire.get_death_log()


## Суммарный ТЕКУЩИЙ HP отряда, БЕЗ округления. Нужен самопроверке R1:
## критерий «суммарная убыль HP == попадания × урон» требует точного значения,
## а get_soldier_states() отдаёт HP целым для HUD.
func get_total_hp() -> float:
	var total := 0.0
	for soldier in _soldiers:
		total += float(soldier.get("hp", 0.0))
	return total


## Есть ли в отряде хоть один живой боец (для выбора цели врагом).
func has_alive_soldiers() -> bool:
	return not _alive_indices().is_empty()


## Живые индексы бойцов.
func _alive_indices() -> Array[int]:
	var result: Array[int] = []
	for index in range(_soldiers.size()):
		if _is_alive(index):
			result.append(index)
	return result


## Живой ли боец.
func _is_alive(index: int) -> bool:
	if index < 0 or index >= _soldiers.size():
		return false
	return bool(_soldiers[index].get("alive", false))


## Позиция бойца по индексу (для линий видимости и визуала выстрела).
func soldier_position(index: int) -> Vector3:
	if index < 0 or index >= _positions.size():
		return _anchor
	return _positions[index]


## Живой ли боец по индексу (публичный доступ для чужого отряда).
func soldier_alive(index: int) -> bool:
	return _is_alive(index)


## Время боя отряда, с (для самопроверки тайминга в тесте).
func get_combat_time() -> float:
	return fire.get_combat_time()


## Момент ПЕРВОГО выстрела отряда, с; -1 — выстрелов не было (тест R1).
func get_first_shot_time() -> float:
	return fire.get_first_shot_time()


## Разброс моментов ПЕРВЫХ ОЧЕРЕДЕЙ стрелков отряда, с (max − min).
## 0.0 — стрелков меньше двух (разброса нет по определению). Нужен критерию D:
## против одновременного залпа каждая первая очередь имеет свою задержку.
func get_first_burst_spread() -> float:
	return fire.get_first_burst_spread()


## ТЕСТ: моменты первых очередей каждого стрелка (по индексу бойца), -1 — не стрелял.
func get_first_burst_times() -> Array:
	return fire.get_first_burst_times()


## ТЕСТ: принудительно поставить бойца в точку (выравнивание строя в
## headless-самопроверке — паттерн расстановки случаен по seed отряда).
func force_soldier_position(index: int, point: Vector3) -> void:
	if index < 0 or index >= _positions.size():
		return
	_positions[index] = formation.clamp_into_circle(self, Vector3(point.x, 0.0, point.z))


# ==========================================================================
# ПУБЛИЧНЫЙ API ДЛЯ КОНТРОЛЛЕРА И HUD
# ==========================================================================

func set_selected(value: bool) -> void:
	if _selected == value:
		return
	_selected = value
	visuals.refresh_colors(self)


func is_selected() -> bool:
	return _selected


func get_center() -> Vector3:
	return _anchor


func get_footprint_radius() -> float:
	return _footprint_base * formation_radius_scale()


func get_callsign() -> String:
	return callsign


func get_soldier_count() -> int:
	return _soldiers.size()


func get_soldier_positions() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for position in _positions:
		result.append(position)
	return result


## Снимок состояния бойцов для HUD (роль, оружие, HP каждого бойца).
func get_soldier_states() -> Array:
	var result: Array = []
	for index in range(_soldiers.size()):
		var soldier: Dictionary = _soldiers[index]
		var role_id := str(soldier.get("role", ""))
		result.append({
			"role": pickup.role_label(role_id, self),
			"role_id": role_id,
			"name": str(soldier.get("name", "")),
			"weapon": pickup.primary_weapon_id(soldier),
			# ОБЩАЯ роль бойца (key_role из карточки бойца; пусто — роль как есть):
			# нужна правилу потерь, чтобы mg_gunner_1 и mg_gunner_2 считались одной
			# ролью "mg_gunner" (как lat_1..lat_3 — ролью "lat").
			"key_role": str(soldier.get("key_role", "")),
			"hp": int(round(float(soldier.get("hp", 0.0)))),
			"max_hp": int(round(float(soldier.get("max_hp", 0.0)))),
			"alive": bool(soldier.get("alive", true)),
			"enabled": bool(soldier.get("enabled", true)),
		})
	return result


## Данные для нижней полосы HUD — тот же формат, что у прежней заглушки:
## soldiers[] с ролью/HP, morale/xp, weapons[] с БК. HP/max_hp/alive — из
## реального состояния бойцов; оружие — WeaponDisplay.for_squad по текущему
## оружию живых бойцов.
func get_ui_data() -> Dictionary:
	var states := get_soldier_states()

	var weapon_ids: Array = []
	for index in range(states.size()):
		var state: Dictionary = states[index]
		if not bool(state.get("alive", false)):
			continue
		var weapon_id := String(state.get("weapon", ""))
		if weapon_id != "":
			weapon_ids.append(weapon_id)
		# ВТОРОЕ оружие живого бойца (список "weapons" карточки; AG-71 у сержанта).
		# get_soldier_states() отдаёт только основное оружие, поэтому список берём
		# из ростера отряда. Дубли id схлопывает WeaponDisplay.for_squad().
		if index < _soldiers.size():
			var soldier_weapons: Variant = _soldiers[index].get("weapons", [])
			if soldier_weapons is Array:
				for entry in soldier_weapons:
					var extra_id := String(entry)
					if extra_id != "":
						weapon_ids.append(extra_id)

	# МОРАЛЬ: ОДНА шкала на отряд — ТЕКУЩАЯ мораль из механики (infantry_morale),
	# а не максимум из карточки. Число очков и доля идут в HUD.
	var morale_state := get_morale_state()

	var weapons_state: Array = []
	for weapon in WeaponDisplay.for_squad(weapon_ids):
		var state: Dictionary = {"id": String(weapon["id"])}
		# R1: НАСТОЯЩЕЕ состояние типа оружия в отряде (клик по плитке HUD).
		# Единый источник правды для поля "enabled" плитки: карточка оружия даёт
		# только «оружие отключено в данных», игрок выключает тип на отряде.
		state["enabled"] = is_weapon_enabled(String(weapon["id"]))
		if String(weapon["kind"]) == WeaponDisplay.MG_KIND:
			var belt := int(weapon["belt_capacity"])
			var mode := String(weapon["default_fire_mode"])
			# R1: РЕАЛЬНОЕ состояние пулемёта отряда (лента, запас, режим,
			# перезарядка) — из машины огня, а не из карточки оружия.
			if fire.has_mg():
				var mg: Dictionary = fire.get_mg_state()
				state["in_belt"] = int(mg.get("belt", belt))
				state["spare"] = int(mg.get("spare", belt * int(weapon["spare_belts"])))
				var live_mode := String(mg.get("mode", mode))
				state["mode"] = live_mode if live_mode != "" else "long"
				state["reloading"] = bool(mg.get("reloading", false))
				state["reload_progress"] = float(mg.get("reload_progress", 0.0))
			else:
				state["in_belt"] = belt
				state["spare"] = belt * int(weapon["spare_belts"])
				state["mode"] = mode if mode != "" else "long"
		else:
			# R1: винтовочный БК — РЕАЛЬНЫЙ остаток общего пула отряда.
			# ОРУЖИЕ С ЛИЧНЫМ БК (own_ammo карточки): у него СВОЙ счётчик и свой
			# максимум — общий пул автоматов не трогается.
			var weapon_id := String(weapon["id"])
			# ГРАНАТОМЁТНЫЕ СТВОЛЫ (AG-71, M200, РПГ-7): БК — из их циклов GrenadeFire
			# по weapon_id, а не из общего пула винтовок. Максимум — сумма
			# get_ammo_max() ствола (default_loadout или own_ammo карточки).
			if fire.has_grenade_launcher_id(weapon_id):
				state["ammo"] = fire.grenade_ammo_of(weapon_id)
				var grenade_max := 0
				for launcher in fire.grenade_launchers:
					if String(launcher._weapon_id) == weapon_id:
						grenade_max += launcher.get_ammo_max()
				state["ammo_max"] = grenade_max
				state["own_ammo"] = true
			elif fire.has_own_ammo(weapon_id):
				state["ammo"] = fire.get_own_ammo(weapon_id)
				state["ammo_max"] = fire.get_own_ammo_max(weapon_id)
				state["own_ammo"] = true
			else:
				state["ammo"] = fire.get_ammo_pool()
				# Максимум БК — расчёт из карточки ОРУЖИЯ (ammo_per_soldier × число
				# бойцов, у которых это оружие основное), а не поле карточки отряда.
				state["ammo_max"] = get_ammo_max()
		weapons_state.append(state)

	return {
		"squad_id": squad_id,
		"squad_type": squad_type,
		"callsign": callsign,
		"soldiers": states,
		"morale": float(morale_state["fraction"]),
		"morale_points": float(morale_state["points"]),
		"morale_max": float(morale_state["max"]),
		"morale_state": int(morale_state["state"]),
		"morale_label": String(morale_state["label"]),
		"sprint_available": sprint_available(),
		"sprint_left": float(morale_state["sprint_left"]),
		"sprint_cooldown": float(morale_state["sprint_cooldown"]),
		"xp": float(squad_def.get("xp", 0.0)),
		"weapons": weapons_state,
		# R1: режим огня для синхронизации индикатора HUD. Индексы HUD
		# (BattleHUD.FIRE_MODES): 0 «НЕ СТРЕЛЯТЬ» = HOLD, 1 «ОТВЕТНЫЙ ОГОНЬ» =
		# RETURN, 2 «ОГОНЬ БЕЗ ПРИКАЗА» = FIRE_AT_WILL. Порядок enum FirePolicy
		# ДРУГОЙ (FIRE_AT_WILL=0), поэтому переводим явно.
		"fire_mode": fire_mode_hud_index(),
		"stats": {
			"armor": int(squad_def.get("armor", 0)),
			"move_speed": float(squad_def.get("move_speed", 0.0)),
			"view_radius": get_view_radius(),
		},
	}


# ==========================================================================
# ВИЗУАЛ (мир)
# ==========================================================================

## Визуальные обновления мира. Юнит-2: контура-круга на земле больше нет,
## отдельной мировой геометрии у отряда не осталось — бойцы держатся MultiMesh.
func _update_world_visuals() -> void:
	pass


func _color_from_array(value: Variant, fallback: Color) -> Color:
	if typeof(value) != TYPE_ARRAY:
		return fallback
	var list: Array = value
	if list.size() < 3:
		return fallback
	return Color(float(list[0]), float(list[1]), float(list[2]), 1.0)
