class_name ReinforcementController
extends Node
## UI-4/UI-5 + Юнит-1: «ВЫЗОВ ПОДКРЕПЛЕНИЙ» — вызов отряда из каталога всех
## отрядов игры (НСР и Пропатрия) для выделения, приказов движения и проверки
## нижней панели HUD.
##
## Поток:
##   1) кнопка «ВЫЗОВ ПОДКРЕПЛЕНИЙ» (HUD, верх-право) → begin_placement();
##   2) игра на паузе (get_tree().paused = true), курсор — стрелка,
##      под курсором на земле (y=0) круг-превью (TorusMesh + диск);
##   3) ЛКМ — выбранный отряд из каталога появляется в точке круга, пауза снимается,
##      отряд сразу выделяется (нижняя полоса UI-3 показывает его данные);
##      ПКМ / Esc — отмена.
##
## Юнит-1 — приказы:
##   • ПКМ по земле — приказ движения (order_move_to): отряд идёт строем,
##     круг обходит стены по сетке (клиренс радиуса круга);
##   • Shift+ПКМ — очередь точек (queue_order), отряд проходит их по очереди;
##   • F — СТОП (stop_all_orders): путь и очередь сбрасываются;
##   • кнопка СТОП в HUD — то же для выбранного отряда (см. battle_hud._on_stop).
##   Земля под курсором — математическое пересечение луча камеры с плоскостью
##   y=0 (_ground_point_at); физический raycast в бою НЕ используется.
##
## UI-5 (выделение и курсор в бою):
##   • курсор в игре — СВОЙ (не системный): стрелка в мире; зелёные «уголки»
##     при наведении на отряд; стрелка в режиме вызова; над кнопками HUD —
##     системный «палец» (mouse_default_cursor_shape в battle_hud.gd);
##   • ЛКМ зажать и потянуть — зелёная полупрозрачная рамка выделения; при
##     отпускании выделяются ВСЕ отряды, попавшие в рамку (мультивыбор);
##     короткий клик — выбор одного отряда (по рамке-уголкам или кругу);
##   • вокруг отряда — квадратная рамка «углами» как в System Shock 2
##     (2D, экранные координаты, видна на любом зуме).
##
## Данные — из карточек отряда (один отряд = один файл) и data/weapons.json.
##
## МОРАЛЬ (scripts/units/infantry_morale.gd): отряд хранит шкалу морали; попадание
## снижает её на morale_damage_on_hit оружия стрелявшего, промах — на половину,
## гибель бойца — на morale_loss_per_death; восстановление — morale_regen_per_sec
## очков в секунду, когда по отряду не стреляют. Состояния по доле от максимума:
## > 0.80 норма, 0.31–0.80 дебафы точности/пауз (максимум при ≤ 0.25),
## 0.05–0.30 ПРИЖАТ (скорость ×0.1),
## < 0.05 ОТСТУПАЕТ. Контроллер отдаёт отряду список отрядов поля и размер карты
## (all_squads/map_size — выбор цели отступления) и командует СПРИНТОМ группы
## (кнопка панели действий и клавиша Z, sprint_selected).
## Данные — из карточек отряда (один отряд = один файл) и data/weapons.json.

## ПОДСВЕТКА (обе стороны): сменился отряд под курсором В ИГРЕ — HUD подсвечивает
## его плитку в панели состава (режим группы). null — наведение ушло с отряда.
signal hovered_squad_changed(squad)

const SQUAD_DEF_ID := "squad_nsr_rifle"
## R1 — ВТОРАЯ КНОПКА: вражеский отряд — пехотное отделение Пропатрии
## (карточка data/propatria/infantry/rifle_squad.json), team="enemy" приходит
## из def.team карточки.
const ENEMY_SQUAD_DEF_ID := "propatria_rifle_squad"
const ENEMY_DATA_DIR := "res://data/propatria/infantry"
## Кто ставится следующей кнопкой вызова.
const SIDE_PLAYER := 0
const SIDE_ENEMY := 1
## Порог, после которого нажатие ЛКМ считается рамкой выделения (px).
const DRAG_THRESHOLD := 6.0
## Стадия 4C: страховочный интервал двойного ПКМ, мс. Штатный признак —
## флаг InputEventMouseButton.double_click (системный интервал движка).
const DOUBLE_CLICK_MS := 400
## Приказ движения: сколько колец клеток вокруг точки клика перебирать, если
## ближайшая клиренс-свободная клетка занята другим отрядом/назначенной точкой.
const NEAREST_FREE_RINGS := 12
## Превью-круг на дальнем зуме не меньше этого углового размера (м):
## радиус = clamp(max(footprint, dist * factor), footprint, max).
const PREVIEW_DISTANCE_FACTOR := 0.045
const PREVIEW_MAX_RADIUS := 40.0
## Экранная рамка-уголки: половина стороны не меньше/не больше этих px.
const FRAME_MIN_HALF := 16.0
const FRAME_MAX_HALF := 130.0
const FRAME_PADDING := 1.25

var _battle: Node = null
var _camera: Camera3D = null
var _world_viewport: SubViewport = null
var _hud: BattleHUD = null
var _map_size := 2000.0
## КРАЯ КАРТЫ: узел полос краёв (MapEdges, группа "map_edges"). Поле публичное —
## узел создаётся в battle.gd и кладётся в WorldViewport; контроллер его НЕ
## ищет по дереву сам, а берёт через own_edge_point() по группе.
var map_edges: Node = null

var _squad_def: Dictionary = {}
var _footprint_radius := InfantrySquad.DEFAULT_FOOTPRINT_RADIUS

## R1: карточка вражеского отряда (data/propatria/infantry/rifle_squad.json).
var _enemy_squad_def: Dictionary = {}
## ВЫЗОВ: очередь вызова на сторону — КАТАЛОГ всех отрядов игры: массив
## {"definition": Dictionary, "label": String} (карточка — глубокая копия с полем
## "team" стороны; label — название для суб-меню вызова). Заполняется в
## _init_deploy_queues() из DataLoader.load_squads(): НСР (с подпапками), затем
## Пропатрия. Ростер в очереди временно не участвует, лимита вызовов нет:
## отряд после вызова из очереди НЕ удаляется.
var _deploy_queue: Dictionary = {SIDE_PLAYER: [], SIDE_ENEMY: []}
## ВЫЗОВ: позиция «следующего» элемента очереди. Всегда 0 — записи не расходуются.
var _deploy_next: Dictionary = {SIDE_PLAYER: 0, SIDE_ENEMY: 0}
## ВЫЗОВ: индекс записи очереди, которую поставит следующий спавн стороны;
## ставит deploy_at (выбранная запись swap-ом переставляется на позицию
## _deploy_next). Записи при спавне не удаляются.
var _deploy_index: Dictionary = {SIDE_PLAYER: 0, SIDE_ENEMY: 0}
## Какая сторона ставится сейчас (SIDE_PLAYER/SIDE_ENEMY) — переключает кнопка.
var _side := SIDE_PLAYER
## R1: директор боя — каждый заспавненный отряд регистрируется в нём.
var _director: CombatDirector = null

var _squads_root: Node3D = null
var _squads: Array[InfantrySquad] = []
var _selected: InfantrySquad = null
var _selected_list: Array[InfantrySquad] = []
## Юнит-1: сетка карты — передаётся в каждый отряд (обход препятствий).
var _grid: GridData = null

var _placing := false
var _paused_by_placement := false
var _mouse_canvas := Vector2.ZERO
var _preview: Node3D = null
var _preview_disc: MeshInstance3D = null
var _preview_ring: MeshInstance3D = null
var _arrow_cursor: ImageTexture = null
var _hover_cursor: ImageTexture = null
## Текущее состояние курсора: "arrow" | "hover" | "placement".
var _cursor_state := ""
var _hovered: InfantrySquad = null
## ПОДСВЕТКА (обе стороны): отряд, наведённый мышью в ПАНЕЛИ СОСТАВА HUD.
## Не то же самое, что _hovered (наведение в игре): маркеры учитывают оба.
var _ui_hovered: InfantrySquad = null

var _markers_layer: CanvasLayer = null
var _markers: ReinforcementMarkers = null

## UI-5: рамка выделения при зажатой ЛКМ (координаты canvas HUD).
var _pressing := false
var _dragging := false
var _press_pos := Vector2.ZERO
var _drag_pos := Vector2.ZERO

## Стадия 2: счётчик СОЗДАННЫХ отрядов — имена не повторяют имена удалённых
## (нельзя брать _squads.size(): после удаления счётчик поехал бы назад).
var _spawn_count := 0
## Стадия 4: двойной ПКМ — время и позиция последнего ПКМ по врагу.
var _last_right_click_ms := 0
var _last_right_click_pos := Vector2.ZERO
var _last_right_click_squad: InfantrySquad = null
## Стадия 4A: третий курсор — тревожно-красные «уголки» над врагом.
var _hover_enemy_cursor: ImageTexture = null

## РАЗВОРОТ СТРОЯ И ПЛОТНОСТЬ (зажатая ПКМ по земле при выделении ≥2 своих):
## пока ПКМ зажата, приказ НЕ отдаётся — мышь задаёт угол строя и шаг ряда.
var _rmb_active := false
## Точка нажатия ПКМ (canvas HUD) — начало отсчёта угла и расстояния.
var _rmb_press_pos := Vector2.ZERO
## Мировая точка нажатия (XZ): угол считается от неё, приказ — в неё.
var _rmb_press_world := Vector3.ZERO
## Читается ли земля под точкой нажатия (иначе угол/шаг не трогаем).
var _rmb_has_world := false
## Очередь приказов (Shift при нажатии).
var _rmb_queue := false
## Режим плотности (Ctrl ЗАЖАТ прямо сейчас): шаг ряда вместо угла. Пересчитывается
## на каждом обновлении тяги по фактическому состоянию клавиши, поэтому Ctrl можно
## нажать/отпустить посреди тяги — режим переключится сразу.
var _rmb_density_mode := false
## Угол поворота строя, рад: 0 — ряд перпендикулярен направлению движения.
var _rmb_angle := 0.0
## Шаг ряда между центрами отрядов, м.
var _rmb_spacing := 0.0
## Время нажатия ПКМ (мс) — короткий клик отдаёт приказ как раньше.
var _rmb_press_ms := 0

## РАЗВОРОТ СТРОЯ: порог «мышь не отходила» (px) и время короткого клика, с.
## Те же числа, что у рамки выделения (DRAG_THRESHOLD) и двойного ПКМ.
const RMB_CLICK_MS := 300
## Предел шага ряда между центрами, м: минимум — плотное построение (круги
## вплотную = 2 × радиус), максимум — из ТЗ.
const RMB_SPACING_MAX := 100.0
## Полкруга — предел нормализации угла строя, рад.
const RMB_HALF_TURN := PI
## РАЗВОРОТ СТРОЯ: допуск сравнения при ЯВНО заданном шаге ряда. Точки ряда
## стоят РОВНО на шаг друг от друга, и строгое «<» из-за округления отвергало бы
## соседнюю позицию — шаг молча удваивался бы.
const SEPARATION_EPSILON := 0.001


func _ready() -> void:
	# Ввод/обновление маркеров должны работать и на паузе (режим вызова).
	process_mode = Node.PROCESS_MODE_ALWAYS


## Вызывается из battle.gd после загрузки карты и HUD.
## grid — сетка карты (может быть null: тогда отряд ходит напрямую к цели).
func setup(
		battle: Node,
		camera: Camera3D,
		world_viewport: SubViewport,
		hud: BattleHUD,
		map_size: float,
		grid: GridData = null
	) -> void:
	_battle = battle
	_camera = camera
	_world_viewport = world_viewport
	_hud = hud
	_map_size = maxf(map_size, 1.0)
	_grid = grid

	_squad_def = DataLoader.load_squads().get(SQUAD_DEF_ID, {})
	if _squad_def.is_empty():
		push_warning("[ЮНИТ-1] нет отделения '%s' в %s" % [
			SQUAD_DEF_ID, DataLoader.SQUAD_DATA_DIR])
	else:
		_footprint_radius = InfantrySquad.compute_footprint_radius(
			_squad_def, _soldier_count())

	# R1: вражеский отряд — СВОИ файлы Пропатрии (DataLoader.load_squads()
	# принимает папку). team="enemy" приходит из def.team внутри InfantrySquad.
	_enemy_squad_def = DataLoader.load_squads(ENEMY_DATA_DIR).get(ENEMY_SQUAD_DEF_ID, {})
	if _enemy_squad_def.is_empty():
		push_warning("[R1] нет вражеского отделения '%s' в %s" % [
			ENEMY_SQUAD_DEF_ID, ENEMY_DATA_DIR])

	_squads_root = Node3D.new()
	_squads_root.name = "Reinforcements"
	_world_viewport.add_child(_squads_root)
	_build_preview()
	_build_markers()
	_arrow_cursor = ImageTexture.create_from_image(_make_arrow_cursor_image())
	_hover_cursor = ImageTexture.create_from_image(_make_hover_cursor_image())
	# Стадия 4A: третий курсор — те же «уголки», но тревожно-красные (#ff5533).
	_hover_enemy_cursor = ImageTexture.create_from_image(_make_hover_enemy_cursor_image())
	# UI-5: в бою свой курсор-стрелка (не системный); дальше он динамический.
	_set_cursor_state("arrow")
	print("[ЮНИТ-1] готов: отряд '%s' (%d бойцов), радиус круга %.2f м, сетка %s" % [
		SQUAD_DEF_ID, _soldier_count(), _footprint_radius,
		"есть" if _grid != null else "нет"])
	print("[R1] вражеский отряд '%s' (%d бойцов): %s" % [
		ENEMY_SQUAD_DEF_ID, _enemy_soldier_count(),
		"загружен" if not _enemy_squad_def.is_empty() else "НЕТ ДАННЫХ"])
	_init_deploy_queues()


## Названия отрядов по id карточки — ТЕ ЖЕ, что на экране сборки армии
## (scripts/ui/roster_setup.gd: SQUAD_TITLES). Названия — контент автора,
## в этой задаче новые не придумываются.
const SQUAD_TITLES := {
	"squad_nsr_rifle": "Стрелковое отделение НСР",
	"rec_mot_aufklarer": "Mot.-Aufklärer",
	"propatria_rifle_squad": "Пехотное отделение Пропатрии",
}


## ВЫЗОВ: подпись отряда в списке вызова — просто «<название>» (вызов безлимитный,
## нумерация экземпляров не нужна). Названия — из SQUAD_TITLES; id без названия
## показывается как есть.
func _deploy_label(definition: Dictionary) -> String:
	var base_id := String(definition.get("id", ""))
	return String(SQUAD_TITLES.get(base_id, base_id))


## ВЫЗОВ: построить очередь вызова каждой стороны из КАТАЛОГА всех отрядов игры:
## НСР (DataLoader.load_squads(), включая подпапки), затем Пропатрия
## (DataLoader.load_squads(ENEMY_DATA_DIR)). Карточка — ГЛУБОКАЯ копия с полем
## "team" стороны ("player"/"enemy"). Ростер временно не участвует; лимита
## вызовов нет — записи из очереди не удаляются.
## Порядок: НСР первыми; штатное стрелковое отделение НСР — первым в меню
## (get_directories() на этой машине отдаёт подпапки по алфавиту, и без этого
## Mot.-Aufklärer вставал бы раньше стрелков).
func _init_deploy_queues() -> void:
	for side in [SIDE_PLAYER, SIDE_ENEMY]:
		var queue: Array = []
		var team := "player" if side == SIDE_PLAYER else "enemy"
		for catalog in [
				DataLoader.load_squads(),
				DataLoader.load_squads(ENEMY_DATA_DIR),
			]:
			var ids: Array = (catalog as Dictionary).keys()
			if (catalog as Dictionary).has(SQUAD_DEF_ID):
				ids.erase(SQUAD_DEF_ID)
				ids.push_front(SQUAD_DEF_ID)
			for id in ids:
				var raw: Variant = (catalog as Dictionary).get(id, {})
				if typeof(raw) != TYPE_DICTIONARY:
					continue
				var definition: Dictionary = (raw as Dictionary).duplicate(true)
				definition["team"] = team
				queue.append({
					"definition": definition,
					"label": _deploy_label(definition),
				})
		_deploy_queue[side] = queue
		_deploy_next[side] = 0
		_deploy_index[side] = 0
		print("[ВЫЗОВ] сторона %s: %d типов отрядов" % [
			"игрок" if side == SIDE_PLAYER else "враг", queue.size()])


func _process(_delta: float) -> void:
	# Стадия 2: уничтоженный отряд СРАЗУ уходит с поля (проверка каждый кадр).
	process_wiped_squads()
	# UI-5: страховка от «зависшей» рамки выделения. Событие «отпущена ЛКМ» может
	# до нас не дойти: его съедает панель HUD или оверлей журнала/паузы
	# (MOUSE_FILTER_STOP), а при потере фокуса окна (Alt+Tab) оно не приходит
	# вовсе. Поэтому сверяемся с ФАКТИЧЕСКИМ состоянием кнопки: если ЛКМ уже не
	# зажата — закрываем тягу не позже следующего кадра. Узел работает в
	# PROCESS_MODE_ALWAYS, значит страховка срабатывает и на паузе.
	if _pressing and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_end_drag(_mouse_canvas)
	# РАЗВОРОТ СТРОЯ: та же страховка для ПКМ. Событие «отпущена ПКМ» может не
	# дойти (его съедает панель HUD/оверлей, при потере фокуса окна его нет) —
	# тогда тяга закрылась бы навсегда. Сверяемся с фактическим состоянием кнопки.
	if _rmb_active and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		# На паузе приказ не отдаём (то же правило, что у ветки ПКМ) — только
		# закрываем тягу и убираем превью.
		if get_tree().paused:
			cancel_formation_drag()
		else:
			_finish_formation_drag(_mouse_canvas)
	# UI-5: курсор следует за камерой/мышью и вне движения мыши (камера едет
	# W/колесом — наведённый отряд меняется). В режиме вызова и на паузе
	# (меню/журнал) состояние курсора не трогаем.
	if _placing or _pressing:
		return
	if get_tree().paused:
		return
	if _hover_cursor == null:
		return
	var mouse := get_viewport().get_mouse_position()
	if mouse.x < 0.0 or mouse.y < 0.0:
		return
	if _hud != null and (_hud.is_modal_open() or _hud.is_mouse_over_hud(mouse)):
		_set_hovered(null)
		_set_cursor_state("arrow")
		return
	_update_hover_cursor(mouse)


## ПОДСВЕТКА (обе стороны): единая точка смены наведённого В ИГРЕ отряда.
## Дополнительно оповещает HUD (hovered_squad_changed) — панель состава
## подсвечивает плитку этого отряда в режиме группы.
func _set_hovered(squad: InfantrySquad) -> void:
	if _hovered == squad:
		return
	_hovered = squad
	hovered_squad_changed.emit(squad)


## Стадия 2: удалить с поля отряды, в которых не осталось живых бойцов.
## ЭВАКУАЦИЯ: тем же путём уходит отряд, завершивший стоянку у своего края
## (InfantrySquad.evacuation_finished) — бойцы живы, но отряд покинул поле.
## Возвращает число удалённых за вызов. Порядок для каждого отряда:
## (1) снять выделение и закрыть панель HUD, убрать из списка выделенных;
## (2) сбросить наведение; (3) снять с учёта директора; (4) queue_free узла;
## (5) убрать из _squads. Имена новых отрядов не повторяют имена удалённых —
## нумерация идёт по отдельному счётчику созданных отрядов.
func process_wiped_squads() -> int:
	var removed := 0
	for index in range(_squads.size() - 1, -1, -1):
		var squad := _squads[index]
		if squad == null or not is_instance_valid(squad):
			_squads.remove_at(index)
			continue
		var evacuated := squad.evacuation_finished()
		if squad.has_alive_soldiers() and not evacuated:
			continue
		# (1) выделение и панель
		var was_selected := squad == _selected
		var was_in_selection := _selected_list.has(squad)
		_selected_list.erase(squad)
		if was_selected:
			_selected = null
			if _hud != null:
				_hud.clear_squad_data()
		if was_selected and not _selected_list.is_empty():
			_selected = _selected_list[0]
			if _hud != null and is_instance_valid(_selected):
				# Главный отряд выделения СМЕНИЛСЯ — панель строится заново.
				_hud.show_squad_data(_selected.get_ui_data())
		elif was_in_selection and _hud != null \
				and _selected != null and is_instance_valid(_selected):
			# ПАНЕЛЬ СОСТАВА: группа уменьшилась (погиб не главный отряд) — плиток
			# стало меньше; при переходе «группа → один отряд» панель пересоберётся.
			_hud.update_squad_data(_selected.get_ui_data())
		# (2) наведение
		if _hovered == squad:
			_set_hovered(null)
		if _ui_hovered == squad:
			set_ui_hovered_squad(null)
		# (3) учёт директора (ДО queue_free — сигнал round_fired отключается)
		if _director != null:
			_director.unregister_squad(squad)
		# HUD не должен держать подписку на удаляемый отряд.
		if _hud != null:
			_hud.unwatch_squad(squad)
		# (4) узел отряда и (5) список
		_squads.remove_at(index)
		if evacuated:
			print("[МОРАЛЬ] отряд '%s' эвакуирован — удалён с поля" % squad.squad_id)
		else:
			print("[СТАДИЯ 2] отряд '%s' уничтожен — удалён с поля" % squad.squad_id)
		squad.queue_free()
		removed += 1
	return removed


## Юнит-1: есть ли отряд, который сейчас движется (приказ или забег за оружием).
## Чистка данных: число бойцов — размер ростера "soldiers" карточки отряда.
func _soldier_count() -> int:
	if _squad_def.get("soldiers") is Array:
		return (_squad_def["soldiers"] as Array).size()
	return 0


# ============================================================================
# ПРЕВЬЮ-КРУГ И 2D-МАРКЕРЫ
# ============================================================================

## R1: цвет превью-круга по стороне. Дружественный — зелёный (как был),
## вражеский — тревожно-красный.
const PREVIEW_COLOR_PLAYER := Color(0.4, 1.0, 0.6, 0.95)
const PREVIEW_COLOR_ENEMY := Color(1.0, 0.333333, 0.2, 0.95)
const PREVIEW_DISC_ALPHA_PLAYER := 0.14
const PREVIEW_DISC_ALPHA_ENEMY := 0.18

func _refresh_preview_color() -> void:
	var ring_col := PREVIEW_COLOR_ENEMY if _side == SIDE_ENEMY else PREVIEW_COLOR_PLAYER
	if _preview_ring != null:
		var ring_mat := _preview_ring.material_override as StandardMaterial3D
		if ring_mat != null:
			ring_mat.albedo_color = ring_col
	if _preview_disc != null:
		var disc_mat := _preview_disc.material_override as StandardMaterial3D
		if disc_mat != null:
			var disc := PREVIEW_COLOR_ENEMY if _side == SIDE_ENEMY else PREVIEW_COLOR_PLAYER
			disc.a = PREVIEW_DISC_ALPHA_ENEMY if _side == SIDE_ENEMY \
				else PREVIEW_DISC_ALPHA_PLAYER
			disc_mat.albedo_color = disc


func _build_preview() -> void:
	_preview = Node3D.new()
	_preview.name = "ReinforcementPreview"
	_preview.visible = false
	_squads_root.add_child(_preview)

	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 1.0
	disc_mesh.bottom_radius = 1.0
	disc_mesh.height = 0.02
	disc_mesh.radial_segments = 48
	disc_mesh.rings = 1
	var disc_mat := StandardMaterial3D.new()
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc_mat.albedo_color = Color(0.207843, 1.0, 0.435294, 0.14)
	_preview_disc = MeshInstance3D.new()
	_preview_disc.name = "PreviewDisc"
	_preview_disc.mesh = disc_mesh
	_preview_disc.material_override = disc_mat
	_preview_disc.position = Vector3(0.0, 0.03, 0.0)
	_preview_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.add_child(_preview_disc)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.90
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 64
	ring_mesh.ring_segments = 4
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.albedo_color = Color(0.4, 1.0, 0.6, 0.95)
	_preview_ring = MeshInstance3D.new()
	_preview_ring.name = "PreviewRing"
	_preview_ring.mesh = ring_mesh
	_preview_ring.material_override = ring_mat
	_preview_ring.position = Vector3(0.0, 0.07, 0.0)
	_preview_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.add_child(_preview_ring)


func _build_markers() -> void:
	_markers_layer = CanvasLayer.new()
	_markers_layer.name = "ReinforcementMarkersLayer"
	_markers_layer.layer = 9  # под HUD (10), над постом (5)
	_markers_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_battle.add_child(_markers_layer)
	_markers = ReinforcementMarkers.new()
	_markers.name = "Markers"
	_markers.controller = self
	_markers.process_mode = Node.PROCESS_MODE_ALWAYS
	_markers_layer.add_child(_markers)
	_markers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ============================================================================
# ПУБЛИЧНЫЙ API (HUD / battle)
# ============================================================================

func is_placing() -> bool:
	return _placing


# --- R1: ВРАЖЕСКИЙ ВЫЗОВ И ДИРЕКТОР ----------------------------------------

## R1: директор боя (ставит battle.gd). Каждый спавн регистрируется в нём.
func set_combat_director(director: CombatDirector) -> void:
	_director = director


## R1: какая сторона ставится (SIDE_PLAYER/SIDE_ENEMY).
func get_side() -> int:
	return _side


## ВЫЗОВ: переключить сторону вызова (только выбор стороны, режим вызова не
## меняется; begin_player_placement/begin_enemy_placement ниже зовут begin_placement).
func set_side(side: int) -> void:
	_side = SIDE_ENEMY if side == SIDE_ENEMY else SIDE_PLAYER


## ВЫЗОВ: есть ли у стороны отряды в каталоге. Лимита вызовов нет — очередь не
## расходуется, пока в каталоге есть карточки.
func has_deployable(side: int) -> bool:
	var queue: Array = _deploy_queue.get(side, [])
	return not queue.is_empty()


## ВЫЗОВ: сколько типов отрядов в каталоге стороны (вызовы очередь не расходуют).
func pending_count(side: int) -> int:
	var queue: Array = _deploy_queue.get(side, [])
	return queue.size()


## ВЫЗОВ: можно ли войти в режим вызова стороны (в каталоге есть отряд).
func can_begin_placement(side: int) -> bool:
	return has_deployable(side)


## ВЫЗОВ: список отрядов стороны для суб-меню вызова —
## [{"queue_index": int, "label": String}, ...] по порядку очереди. Вызовы
## записи НЕ удаляют, поэтому возвращаются ВСЕ записи каталога.
func pending_entries(side: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var queue: Array = _deploy_queue.get(side, [])
	for index in range(queue.size()):
		var entry: Variant = queue[index]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		result.append({
			"queue_index": index,
			"label": String((entry as Dictionary).get("label", "")),
		})
	return result


## ВЫЗОВ: выбрать ИМЕННО отряд с индексом queue_index очереди стороны для
## следующего спавна. false — такого индекса нет. Спавна здесь НЕТ: выбранная
## запись переставляется на позицию _deploy_next[side] (swap внутри очереди),
## её позиция запоминается в _deploy_index — при спавне по ЛКМ (_spawn_squad)
## берётся именно она. Запись НЕ удаляется и не расходуется: тот же индекс можно
## выбирать снова без лимита. Сторона ставится ДО begin_placement: её читает
## _spawn_squad. Возвращает результат begin_placement() — true, если режим
## вызова начался.
func deploy_at(side: int, queue_index: int) -> bool:
	var queue: Array = _deploy_queue.get(side, [])
	if queue_index < 0 or queue_index >= queue.size():
		return false
	var next: int = int(_deploy_next.get(side, 0))
	if queue_index != next:
		var chosen: Variant = queue[queue_index]
		queue[queue_index] = queue[next]
		queue[next] = chosen
	_deploy_index[side] = next
	set_side(side)
	return begin_placement()


## ВЫЗОВ: карточка, которую поставит следующий спавн стороны ({} — нет).
func _next_deploy_definition(side: int) -> Dictionary:
	var queue: Array = _deploy_queue.get(side, [])
	var index: int = int(_deploy_index.get(side, 0))
	if index < 0 or index >= queue.size():
		return {}
	var entry: Variant = queue[index]
	if typeof(entry) != TYPE_DICTIONARY:
		return {}
	var raw: Variant = (entry as Dictionary).get("definition", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	return raw as Dictionary


## Команда, которой можно отдавать приказы: только своей стороне.
func _is_player_squad(squad) -> bool:
	return squad != null and is_instance_valid(squad) and String(squad.team) == "player"


## R1: режим вызова ВРАГА — та же механика (пауза, круг-превью, ЛКМ-спавн).
func begin_enemy_placement() -> bool:
	_side = SIDE_ENEMY
	return begin_placement()


## R1: обычный режим вызова (дружественный отряд).
func begin_player_placement() -> bool:
	_side = SIDE_PLAYER
	return begin_placement()


## R1: переключить режим вызова врага (кнопка HUD).
func toggle_enemy_placement() -> void:
	if _placing and _side == SIDE_ENEMY:
		cancel_placement()
	else:
		if _placing:
			cancel_placement()
		begin_enemy_placement()


## Число бойцов вражеского отделения (для лога/превью).
func _enemy_soldier_count() -> int:
	if _enemy_squad_def.get("soldiers") is Array:
		return (_enemy_squad_def["soldiers"] as Array).size()
	return 0


# --- R1: ДЕЙСТВИЯ НАД ВЫБРАННЫМ ОТРЯДОМ (HUD) -------------------------------

## R1: вкл/выкл бойца выбранного отряда (клик по плитке ростера).
## Возвращает true, если состояние изменено.
## ТЕСТОВОЕ ПРАВИЛО (на время испытаний): действие работает для ВЫБРАННОГО отряда
## ЛЮБОЙ стороны — игрок может выключать бойцов и врагу. Приказы (движение, СТОП,
## спринт, эвакуация, режим огня) по-прежнему только своей стороне.
## false — отряд не выбран (или ссылка на него недействительна).
func set_selected_soldier_enabled(index: int, value: bool) -> bool:
	if _selected == null or not is_instance_valid(_selected):
		return false
	_selected.set_soldier_enabled(index, value)
	refresh_selected_ui()
	return true


## R1: вкл/выкл ТИП ОРУЖИЯ выбранного отряда (клик по плитке оружия в HUD).
## true — состояние изменено. false — отряд не выбран (или ссылка на него
## недействительна) либо состояние не изменилось (повторный клик с тем же
## значением).
## ТЕСТОВОЕ ПРАВИЛО (на время испытаний): действие работает для ВЫБРАННОГО отряда
## ЛЮБОЙ стороны — игрок может выключать оружие и врагу. Приказы по-прежнему
## только своей стороне (как set_selected_soldier_enabled).
func set_selected_weapon_enabled(weapon_id: String, value: bool) -> bool:
	if _selected == null or not is_instance_valid(_selected):
		return false
	if not _selected.set_weapon_enabled(weapon_id, value):
		return false
	refresh_selected_ui()
	return true


## R1: переключить режим огня выделенных отрядов по индексу HUD (0/1/2).
## ГРУППОВОЕ действие: режим получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны
## (обход _selected_list, чужие пропускаются через _is_player_squad). true —
## режим изменился хотя бы у одного отряда.
func set_selected_fire_mode(index: int) -> bool:
	var applied := false
	for squad in _player_selected_squads():
		var mode: FirePolicy.Mode = InfantrySquad.fire_mode_from_hud_index(index)
		squad.set_fire_policy(mode)
		applied = true
	if applied:
		refresh_selected_ui()
	return applied


## R1: индекс режима огня выбранного отряда для индикатора HUD (0/1/2), -1 — нет.
func get_selected_fire_mode() -> int:
	if _selected == null or not is_instance_valid(_selected):
		return -1
	return _selected.fire_mode_hud_index()


## ПУЛЕМЁТ: переключить режим пулемёта ВЫДЕЛЕННЫХ отрядов ("long"/"short").
## ГРУППОВОЕ действие: режим получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны.
## true — режим изменился хотя бы у одного отряда (у остальных может не быть
## карточки mg71 — это не ошибка).
func set_selected_mg_mode(mode: String) -> bool:
	var applied := false
	for squad in _player_selected_squads():
		if squad.set_mg_fire_mode(mode):
			applied = true
	if applied:
		refresh_selected_ui()
	return applied


## ПУЛЕМЁТ: текущий режим выбранного отряда ("long"/"short"); "" — нет пулемёта.
func get_selected_mg_mode() -> String:
	if _selected == null or not is_instance_valid(_selected):
		return ""
	return _selected.get_mg_fire_mode()


## РПГ-7: выбрать тип ракеты ВЫДЕЛЕННЫМ отрядам СВОЕЙ стороны (обход
## _player_selected_squads; врагу нельзя — как прочие приказы). true — выбор
## применён хотя бы одному отряду. Панель HUD обновляется после действия.
func set_selected_rocket(weapon_id: String, rocket_id: String) -> bool:
	var applied := false
	for squad in _player_selected_squads():
		if squad.set_selected_rocket(weapon_id, rocket_id):
			applied = true
	refresh_selected_ui()
	return applied


## РПГ-7: записи боезапаса по типам ракет ствола weapon_id ВЫБРАННОГО отряда
## для меню HUD; [] — отряда/ствола/боезапаса по типам нет.
func selected_rocket_entries(weapon_id: String) -> Array:
	if _selected == null or not is_instance_valid(_selected):
		return []
	return _selected.rocket_entries(weapon_id)


## РПГ-7: выбранный тип ракеты ствола weapon_id ВЫБРАННОГО отряда; "" — авто.
func selected_rocket(weapon_id: String) -> String:
	if _selected == null or not is_instance_valid(_selected):
		return ""
	return _selected.get_selected_rocket(weapon_id)


## СТРОЙ: переключить режим строя ВЫДЕЛЕННЫХ отрядов СВОЕЙ стороны ("dense" /
## "dispersed"). ГРУППОВОЕ действие: режим получает КАЖДЫЙ выделенный отряд
## СВОЕЙ стороны (обход _player_selected_squads; врагу нельзя — как прочие
## приказы). true — режим сменился хотя бы у одного отряда.
func set_selected_formation_mode(mode: String) -> bool:
	var applied := false
	for squad in _player_selected_squads():
		if squad.set_formation_mode(mode):
			applied = true
	if applied:
		refresh_selected_ui()
	return applied


## СТРОЙ: текущий режим выбранного отряда ("dense"/"dispersed"); "" — нет отряда.
func selected_formation_mode() -> String:
	if _selected == null or not is_instance_valid(_selected):
		return ""
	return _selected.get_formation_mode()


## СТРОЙ: переключить режим ВЫБРАННОГО отряда на ВТОРОЙ (dense ↔ dispersed).
## false — отряд не выбран или в данных нет второго режима строя.
func toggle_selected_formation_mode() -> bool:
	if _selected == null or not is_instance_valid(_selected):
		return false
	var next := _selected.get_other_formation_mode()
	if next.is_empty():
		return false
	return set_selected_formation_mode(next)


## СТРОЙ: подпись текущего режима выбранного отряда из данных; "" — нет отряда.
func selected_formation_mode_label() -> String:
	if _selected == null or not is_instance_valid(_selected):
		return ""
	return _selected.get_formation_mode_label()


func get_squads() -> Array:
	return _squads


## МОРАЛЬ: все отряды поля — для выбора цели ОТСТУПЛЕНИЯ (ближайший союзник в
## радиусе видимости, ближайший противник). Отряды берут список отсюда.
func all_squads() -> Array:
	return _squads


## МОРАЛЬ: сторона карты, м — нужна отступающему отряду для выбора края карты.
func map_size() -> float:
	return _map_size


## ЭВАКУАЦИЯ: мировая точка СЕРЕДИНЫ СВОЕГО края карты (та же сторона, что
## рисуется полосой своего края) — цель ухода с поля. Сторону и координату знает
## узел краёв (MapEdges.own_edge_point, сторона из own_edge_side карты). Узел
## ищется ТОЛЬКО по группе "map_edges" (в _ready MapEdges её ставит) — по дереву
## контроллер ничего не обходит. Узла нет или точка не определена — Vector3.INF:
## вызывающий берёт запасной вариант.
func own_edge_point() -> Vector3:
	if map_edges == null or not is_instance_valid(map_edges):
		var tree := get_tree()
		if tree != null:
			map_edges = tree.get_first_node_in_group("map_edges")
	if map_edges == null or not is_instance_valid(map_edges):
		return Vector3.INF
	if not map_edges.has_method("own_edge_point"):
		return Vector3.INF
	return map_edges.own_edge_point()


## ЭВАКУАЦИЯ / ОТСТУПЛЕНИЕ: точка кромки СВОЕЙ СТОРОНЫ карты, ближайшая к точке
## point: enemy = false — свой край (own_edge_side карты), true — вражеский
## (enemy_edge_side). inset — отступ от кромки ВНУТРЬ карты, м (0 — точка ровно на
## линии полосы). Сторону и геометрию кромки знает узел краёв
## (MapEdges.nearest_edge_point); узел ищется ТОЛЬКО по группе "map_edges".
## Vector3.INF — узла краёв нет или точка не определена: вызывающий берёт
## запасной вариант.
func edge_point_for(point: Vector3, enemy: bool, inset: float = 0.0) -> Vector3:
	if map_edges == null or not is_instance_valid(map_edges):
		var tree := get_tree()
		if tree != null:
			map_edges = tree.get_first_node_in_group("map_edges")
	if map_edges == null or not is_instance_valid(map_edges):
		return Vector3.INF
	if not map_edges.has_method("nearest_edge_point"):
		return Vector3.INF
	return map_edges.nearest_edge_point(point, enemy, inset)


## ЭВАКУАЦИЯ / ОТСТУПЛЕНИЕ: ближайшая к ОТРЯДУ точка кромки ЕГО СТОРОНЫ карты.
## Признак стороны — team отряда: "player" → свой край (own_edge_side карты),
## "enemy" → вражеский (enemy_edge_side). Отряду точку отдают отряд и механика
## морали, поэтому сторону края выбирает ЗДЕСЬ контроллер — захардкоженных
## направлений краёв у них нет. inset — отступ от кромки внутрь карты, м.
## Vector3.INF — узла краёв нет/точка не определена (вызывающий берёт запасной
## вариант).
func squad_edge_point(squad, inset: float = 0.0) -> Vector3:
	if squad == null or not is_instance_valid(squad):
		return Vector3.INF
	if not squad.has_method("get_center"):
		return Vector3.INF
	return edge_point_for(squad.get_center(), String(squad.team) == "enemy", inset)


func get_selected_squad() -> InfantrySquad:
	return _selected


func get_selected_squads() -> Array:
	return _selected_list.duplicate()


## ПАНЕЛЬ СОСТАВА (режим «группа»): сводка по КАЖДОМУ выделенному отряду для
## плиток-отрядов HUD. hp_total — сумма HP ЖИВЫХ бойцов, hp_max — сумма max_hp
## ВСЕХ бойцов; источник — get_ui_data() отряда (HUD в отряды сам не лезет).
func get_selected_squads_summary() -> Array:
	var result: Array = []
	for squad in _selected_list:
		if squad == null or not is_instance_valid(squad):
			continue
		var data: Dictionary = squad.get_ui_data()
		var states: Array = data.get("soldiers", [])
		var hp_total := 0
		var hp_max := 0
		var alive := 0
		for state in states:
			if not (state is Dictionary):
				continue
			hp_max += int((state as Dictionary).get("max_hp", 0))
			if bool((state as Dictionary).get("alive", true)):
				alive += 1
				hp_total += int((state as Dictionary).get("hp", 0))
		result.append({
			"callsign": String(data.get("callsign", "")),
			"squad_id": String(data.get("squad_id", "")),
			"alive": alive,
			"max": states.size(),
			"hp_total": hp_total,
			"hp_max": hp_max,
			# МОРАЛЬ: состояние отряда — короткой подписью на плитке группы.
			"morale_label": String(data.get("morale_label", "")),
		})
	return result


## UI-5: отряд под курсором (для подсветки рамки-уголков).
func get_hovered_squad() -> InfantrySquad:
	return _hovered


## ПОДСВЕТКА (обе стороны): отряд, наведённый МЫШЬЮ В ПАНЕЛИ СОСТАВА (плитка
## группы). Маркеры рисуют его рамку так же ярко, как при наведении в игре.
## null — наведение ушло с панели.
func set_ui_hovered_squad(squad: InfantrySquad) -> void:
	if _ui_hovered == squad:
		return
	_ui_hovered = squad
	if _markers != null and is_instance_valid(_markers):
		_markers.queue_redraw()


## ПОДСВЕТКА: наведён ли этот отряд мышью в панели состава (плитка группы).
func is_ui_hovered(squad) -> bool:
	return squad != null and squad == _ui_hovered


func is_dragging() -> bool:
	return _dragging


## Текущая рамка выделения (canvas HUD) или Rect2() если не тянем.
func get_drag_rect() -> Rect2:
	if not _dragging:
		return Rect2()
	return Rect2(_press_pos, Vector2.ZERO).expand(_drag_pos).abs()


## Переключить режим вызова (кнопка HUD).
func toggle_placement() -> void:
	if _placing:
		cancel_placement()
	else:
		begin_placement()


## Войти в режим вызова: пауза, курсор-стрелка, круг под курсором.
## ВЫЗОВ: в каталоге стороны нет отрядов или карточка выбранной записи пуста —
## режим не начинается.
func begin_placement() -> bool:
	if _placing:
		return true
	if not has_deployable(_side):
		return false
	if _next_deploy_definition(_side).is_empty():
		push_warning("[UI-4] данные отряда не загружены")
		return false
	if get_tree().paused:
		return false
	if _world_viewport == null or _camera == null:
		return false
	clear_selection()
	_reset_drag()
	# РАЗВОРОТ СТРОЯ: начало постановки отряда отменяет тягу ПКМ.
	cancel_formation_drag()
	_placing = true
	_set_hovered(null)
	_paused_by_placement = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_set_cursor_state("placement")
	_mouse_canvas = get_viewport().get_mouse_position()
	_refresh_preview_color()
	if _hud != null:
		_hud.set_placement_active(true)
	_update_preview(_mouse_canvas)
	print("[UI-4] режим вызова (%s): пауза; ЛКМ — поставить отряд, ПКМ / Esc — отмена" % [
		"враг" if _side == SIDE_ENEMY else "свой"])
	return true


## Выйти из режима вызова без спавна (ПКМ / Esc / повторная кнопка).
func cancel_placement() -> void:
	if not _placing:
		return
	_end_placement_state()
	print("[UI-4] вызов отменён")


func _end_placement_state() -> void:
	_placing = false
	if _preview != null:
		_preview.visible = false
	if _paused_by_placement:
		_paused_by_placement = false
		get_tree().paused = false
	if _hud != null:
		_hud.set_placement_active(false)
	# UI-5: после выхода из вызова — снова свой курсор-стрелка (не системный).
	_set_cursor_state("arrow")


func select_squad(squad: InfantrySquad) -> void:
	if squad == null:
		clear_selection()
		return
	var list: Array = [squad]
	select_squads(list, squad)


## UI-5: выделить группу отрядов (рамка ЛКМ). primary — главный для нижней
## полосы; остальные тоже подсвечиваются (Selected).
func select_squads(squads: Array, primary: InfantrySquad = null) -> void:
	# РАЗВОРОТ СТРОЯ: смена выделения (в т.ч. ЛКМ во время тяги ПКМ) отменяет
	# тягу — состав группы мог измениться, строй пересчитывать не по чему.
	cancel_formation_drag()
	var clean: Array = []
	for squad in squads:
		if squad != null and is_instance_valid(squad) and not clean.has(squad):
			clean.append(squad)
	var new_primary: InfantrySquad = primary
	if new_primary == null and not clean.is_empty():
		new_primary = clean[0]
	# Снимаем подсветку со старых, ставим новым.
	for old in _selected_list:
		if old != null and is_instance_valid(old) and not clean.has(old):
			old.set_selected(false)
	_selected_list.clear()
	for squad in clean:
		_selected_list.append(squad)
		squad.set_selected(true)
	_selected = new_primary
	if _selected == null:
		if _hud != null:
			_hud.clear_squad_data()
		print("[ЮНИТ-1] выделение снято")
	else:
		if _hud != null:
			# Выбор отряда — панель строится заново (полная пересборка).
			_hud.show_squad_data(_selected.get_ui_data())
		if _selected_list.size() > 1:
			print("[ЮНИТ-1] выделено отрядов: %d (главный '%s')" % [
				_selected_list.size(), _selected.squad_id])
		else:
			print("[ЮНИТ-1] выбран отряд '%s'" % _selected.squad_id)


func clear_selection() -> void:
	if _selected_list.is_empty() and _selected == null:
		return
	for old in _selected_list:
		if old != null and is_instance_valid(old):
			old.set_selected(false)
	_selected_list.clear()
	_selected = null
	if _hud != null:
		_hud.clear_squad_data()
	print("[ЮНИТ-1] выделение снято")


## Юнит-1: СТОП ВЫДЕЛЕННЫХ отрядов (кнопка HUD «СТОП» и клавиша F). true — приказ
## отдан хотя бы одному отряду.
## ГРУППОВОЕ действие: СТОП получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны
## (обход _selected_list, чужие пропускаются через _is_player_squad). Панель HUD
## после действия обновляется по главному отряду (refresh_selected_ui).
## СТОП — только своей стороне: врага можно выделить для просмотра, но
## командовать им нельзя (ничего не делаем, false).
func stop_selected() -> bool:
	var applied := false
	var enemy_selected := false
	for squad in _selected_list:
		if squad == null or not is_instance_valid(squad):
			continue
		if not _is_player_squad(squad):
			enemy_selected = true
			continue
		squad.stop_all_orders()
		applied = true
	if not applied and enemy_selected:
		print("[ЮНИТ-1] СТОП отклонён: выделен враг")
	if applied:
		refresh_selected_ui()
	return applied


## МОРАЛЬ: СПРИНТ выделенных отрядов (кнопка HUD «СПРИНТ» и клавиша Z).
## ГРУППОВОЕ действие: спринт получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны.
## Спринт применяется и к отступающему/прижатому отряду (на время спринта штраф
## pinned к скорости не действует); сам отряд решает, доступен ли спринт —
## InfantrySquad.start_sprint (нужен путь либо отступление). true — спринт
## начался хотя бы у одного отряда.
func sprint_selected() -> bool:
	var applied := false
	for squad in _player_selected_squads():
		if squad.start_sprint():
			applied = true
	if applied:
		refresh_selected_ui()
	return applied


## ЭВАКУАЦИЯ: ЭВАК выделенных отрядов (кнопка HUD «ЭВАК»).
## ГРУППОВОЕ действие: эвакуацию получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны.
## Цель — ближайшая точка СВОЕГО края карты: её считает сам отряд
## (InfantrySquad.start_evacuation), здесь только раздача приказа. true —
## эвакуация началась хотя бы у одного отряда.
func start_evacuation_selected() -> bool:
	var applied := false
	for squad in _player_selected_squads():
		if squad.start_evacuation():
			applied = true
	if applied:
		refresh_selected_ui()
	return applied


## МОРАЛЬ: состояние спринта выделенных отрядов для кнопки/клавиши: доступен ли
## (хотя бы одному), идёт ли и сколько осталось.
func get_sprint_state() -> Dictionary:
	var available := false
	var running := false
	var time_left := 0.0
	var cooldown := 0.0
	for squad in _player_selected_squads():
		if squad.sprint_available():
			available = true
		var state: Dictionary = squad.get_morale_state()
		if bool(state.get("sprinting", false)):
			running = true
			time_left = maxf(time_left, float(state.get("sprint_left", 0.0)))
		cooldown = maxf(cooldown, float(state.get("sprint_cooldown", 0.0)))
	return {
		"available": available,
		"running": running,
		"time_left": time_left,
		"cooldown": cooldown,
	}


## Свои выделенные отряды: обход _selected_list с отсечением чужих (_is_player_squad).
## Общий список для ГРУППОВЫХ кнопок панели (СТОП, режим огня, режим пулемёта).
func _player_selected_squads() -> Array:
	var own: Array = []
	for squad in _selected_list:
		if _is_player_squad(squad):
			own.append(squad)
	return own


## Стадия 2: отряд сообщил о своём уничтожении — убрать с поля СРАЗУ, не ожидая
## следующего кадра (headless-тест и консольный вызов apply_damage).
## Возвращает true, если отряд был удалён.
func remove_if_wiped(squad: InfantrySquad) -> bool:
	if squad == null or not is_instance_valid(squad):
		return false
	if squad.has_alive_soldiers():
		return false
	process_wiped_squads()
	return true


## Юнит-1: обновить данные нижней полосы HUD по текущему состоянию отряда
## (вызывается на signal state_changed — HP/состав/оружие изменились).
## PERF: state_changed идёт от КАЖДОГО попадания (apply_damage), поэтому здесь
## только ОБНОВЛЕНИЕ НА МЕСТЕ (update_squad_data), без пересборки узлов панели.
## Полная пересборка (show_squad_data) — только при ВЫБОРЕ отряда.
func refresh_selected_ui() -> void:
	if _hud == null or _selected == null or not is_instance_valid(_selected):
		return
	_hud.update_squad_data(_selected.get_ui_data())


## Проекция мира в координаты корневого viewport (canvas-единицы HUD).
## Vector2.INF — точка за камерой/вне мира.
func world_to_canvas(world: Vector3) -> Vector2:
	if _camera == null or _world_viewport == null:
		return Vector2.INF
	if _camera.is_position_behind(world):
		return Vector2.INF
	var root_size := get_viewport().get_visible_rect().size
	var vp_size := Vector2(_world_viewport.size)
	if root_size.x < 1.0 or root_size.y < 1.0 or vp_size.x < 1.0 or vp_size.y < 1.0:
		return Vector2.INF
	return _camera.unproject_position(world) * (root_size / vp_size)


# ============================================================================
# ВВОД (вызывается из BattleHUD._unhandled_input)
# ============================================================================

## true — событие обработано (HUD помечает input как handled).
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_mouse_canvas = motion.position
		if _placing:
			_update_preview(_mouse_canvas)
			return true
		# РАЗВОРОТ СТРОЯ: пока ПКМ зажата — мышь задаёт угол строя (без Ctrl)
		# либо шаг ряда (с Ctrl). Режим читается по ФАКТИЧЕСКОМУ состоянию Ctrl
		# внутри _update_formation_drag. Приказ ещё не отдан.
		if _rmb_active:
			_update_formation_drag(motion.position)
			return true
		if _pressing:
			# UI-5: зажатая ЛКМ → рамка выделения после порога.
			if not _dragging and motion.position.distance_to(_press_pos) > DRAG_THRESHOLD:
				_dragging = true
				_set_cursor_state("arrow")
			if _dragging:
				_drag_pos = motion.position
				_sync_selection_box()
			return true
		# Наведение: динамический курсор (стрелка ↔ зелёные уголки).
		_update_hover_cursor(motion.position)
		return false  # не съедаем движение — камера (СКМ) должна его видеть

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if _placing:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_mouse_canvas = mb.position
				var point: Variant = _ground_point_at(_mouse_canvas, _footprint_radius)
				if point != null:
					_finish_placement_at(point)
				else:
					print("[UI-4] под курсором нет земли — выберите место на карте")
				return true
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				cancel_placement()
				return true
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				return true
			return false
		# Клик по HUD (плитки бойцов, кнопки панели) не доходит до выбора:
		# иначе _squad_at() вернёт null и clear_selection() снимет выделение.
		if _hud != null and _hud.is_mouse_over_hud(mb.position):
			return false
		# Юнит-1: ПКМ по земле — приказ движения (Shift+ПКМ — очередь точек).
		# Режим размещения обработан выше (там ПКМ = отмена), поэтому сюда
		# попадаем только в игре. На паузе (меню/журнал) приказы не отдаём.
		# Стадия 4B/C: ПКМ по ВРАЖЕСКОМУ отряду — приказ атаки (Shift — в очередь,
		# двойной ПКМ — attack-move). Иначе — приказ движения по земле.
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if get_tree().paused:
				return false
			_mouse_canvas = mb.position
			if _hud != null and _hud.is_mouse_over_hud(mb.position):
				return false
			var enemy := _enemy_squad_at(mb.position)
			if enemy != null:
				return _issue_attack_order(enemy, mb.position, mb.shift_pressed,
					mb.double_click)
			# РАЗВОРОТ СТРОЯ: ПКМ по земле при выделении ≥2 своих отрядов —
			# приказ НЕ отдаём, начинаем тягу (угол строя / плотность).
			# Выделен один отряд — приказ сразу, как раньше.
			if _begin_formation_drag(mb.position, mb.shift_pressed):
				return true
			return _issue_move_order(mb.position, mb.shift_pressed)
		if mb.button_index == MOUSE_BUTTON_RIGHT and not mb.pressed:
			# РАЗВОРОТ СТРОЯ: отпускание ПКМ — отдать отложенный приказ.
			if _rmb_active:
				_mouse_canvas = mb.position
				return _finish_formation_drag(mb.position)
			return false
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_mouse_canvas = mb.position
				_begin_drag(mb.position)
				return true
			if _pressing:
				_mouse_canvas = mb.position
				_end_drag(mb.position)
				return true
		return false

	if event is InputEventKey:
		var key := event as InputEventKey
		# РАЗВОРОТ СТРОЯ: Ctrl нажат/отпущен ПОСРЕДИ тяги ПКМ — режим меняется
		# сразу, без движения мыши: пересчитываем тягу по текущей позиции курсора
		# (режим внутри читается из Input.is_key_pressed(KEY_CTRL)).
		if _rmb_active and key.keycode == KEY_CTRL:
			_update_formation_drag(get_viewport().get_mouse_position())
			return true
		# РАЗВОРОТ СТРОЯ: Esc отменяет тягу ПКМ (превью убрать, приказ не отдавать).
		if key.pressed and not key.echo and key.keycode == KEY_ESCAPE and _rmb_active:
			cancel_formation_drag()
			return true
		if _placing and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
			cancel_placement()
			return true
		# Юнит-1: F — СТОП: сброс пути, очереди и забега выбранного отряда.
		# СТОП — только своей стороне; врагом командовать нельзя.
		if not _placing and key.pressed and not key.echo and key.keycode == KEY_F:
			if _is_player_squad(_selected):
				stop_selected()
				return true
			if _selected != null and is_instance_valid(_selected):
				print("[ЮНИТ-1] СТОП отклонён: выделен враг")
		# МОРАЛЬ: Z — СПРИНТ выделенных отрядов (та же кнопка, что в панели
		# действий). Действие — на ВСЮ выделенную группу своих отрядов; врагу
		# спринт не отдаётся.
		if not _placing and key.pressed and not key.echo and key.keycode == KEY_Z:
			if _is_player_squad(_selected):
				if not sprint_selected():
					print("[МОРАЛЬ] спринт недоступен (нет пути, идёт спринт или пауза)")
				return true
			if _selected != null and is_instance_valid(_selected):
				print("[МОРАЛЬ] спринт отклонён: выделен враг")
	return false


## РАЗВОРОТ СТРОЯ И ПЛОТНОСТЬ (зажатая ПКМ по земле, выделено ≥2 своих отрядов):
## приказ НЕ отдаётся, пока ПКМ зажата. Мышь задаёт:
##   • без Ctrl — УГОЛ строя (ряд поворачивается относительно направления
##     «отряд → точка нажатия»);
##   • с Ctrl  — ШАГ ряда (плотность): расстояние от точки нажатия до мыши в
##     метрах, кламп [2 × радиус круга отряда … RMB_SPACING_MAX].
## РЕЖИМ НЕ ФИКСИРУЕТСЯ ЗДЕСЬ: он читается на каждом обновлении тяги по
## фактическому состоянию клавиши Ctrl (_update_formation_drag), поэтому Ctrl
## можно нажать/отпустить посреди тяги. Начальный угол 0, шаг не задан.
## true — тяга начата (выделенных своих ≥2, земля под курсором читается).
func _begin_formation_drag(mouse_canvas: Vector2, queue: bool) -> bool:
	var own := _player_selected_squads()
	if own.size() < 2:
		return false
	var point: Variant = _ground_point_at(mouse_canvas, 0.0)
	if point == null:
		# Земля не читается — не начинаем: приказ уйдёт как раньше, при отпускании.
		return false
	_rmb_active = true
	_rmb_press_pos = mouse_canvas
	var pressed_world: Vector3 = point
	_rmb_press_world = pressed_world
	_rmb_has_world = true
	_rmb_queue = queue
	_rmb_angle = 0.0
	# Шаг НЕ задаём: -1 = обычный шаг ряда (_spread_move_points). Явное значение
	# появится только в режиме плотности (Ctrl) — иначе короткий клик и тяга без
	# Ctrl дали бы разный шаг при одном и том же намерении игрока.
	_rmb_spacing = -1.0
	_rmb_press_ms = Time.get_ticks_msec()
	_sync_deploy_preview()
	return true


## РАЗВОРОТ СТРОЯ: мышь движется при зажатой ПКМ (и Ctrl нажат/отпущен посреди
## тяги — обработчик клавиши зовёт сюда же, с текущей позицией мыши).
## РЕЖИМ ЧИТАЕТСЯ ЗДЕСЬ по ФАКТИЧЕСКОМУ состоянию клавиши Ctrl
## (Input.is_key_pressed), а не по состоянию на момент нажатия ПКМ: игрок может
## переключаться посреди тяги.
##   • без Ctrl — угол строя: вектор «точка нажатия → мышь» в мире, повёрнутый
##     относительно направления «отряд → точка нажатия». Заданный ранее шаг при
##     этом СОХРАНЯЕТСЯ (поворот шаг не трогает);
##   • с Ctrl  — шаг ряда по расстоянию в метрах (кламп [2 × радиус …
##     RMB_SPACING_MAX]). Строй при этом НЕ поворачивается: _rmb_angle не меняем.
## Земля под мышью не читается — угол/шаг НЕ меняем (прежнее значение).
func _update_formation_drag(mouse_canvas: Vector2) -> void:
	if not _rmb_active or not _rmb_has_world:
		return
	var point: Variant = _ground_point_at(mouse_canvas, 0.0)
	if point == null:
		return
	var world: Vector3 = point
	var own := _player_selected_squads()
	if own.is_empty():
		return
	var from: Vector3 = own[0].get_center()
	var radius: float = own[0].get_footprint_radius()
	_rmb_density_mode = Input.is_key_pressed(KEY_CTRL)
	if _rmb_density_mode:
		# Плотность: расстояние от точки нажатия до мыши в метрах. Минимум —
		# круги вплотную (2 × радиус), максимум — RMB_SPACING_MAX.
		var distance := Vector2(world.x - _rmb_press_world.x,
			world.z - _rmb_press_world.z).length()
		_rmb_spacing = clampf(distance, radius * 2.0, RMB_SPACING_MAX)
	else:
		# Угол: направление «точка нажатия → мышь» относительно направления
		# «отряд → точка нажатия». Оба вектора — в плоскости XZ, угол берём в
		# соглашении Vector2(x, z).angle() = atan2(z, x).
		var drag := Vector2(world.x - _rmb_press_world.x, world.z - _rmb_press_world.z)
		var forward := Vector2(_rmb_press_world.x - from.x, _rmb_press_world.z - from.z)
		if drag.length_squared() > 0.000001 and forward.length_squared() > 0.000001:
			# Знак: в этом соглашении поворот на +Δφ в плоскости XZ соответствует
			# повороту вокруг +Y на −Δφ, поэтому берём разность «forward − drag» —
			# тогда _rmb_angle сразу равен повороту вокруг нормали земли и строй
			# следует за мышью, а не против неё.
			_rmb_angle = wrapf(forward.angle() - drag.angle(),
				-RMB_HALF_TURN, RMB_HALF_TURN)
	_sync_deploy_preview()


## РАЗВОРОТ СТРОЯ: отпущена ПКМ — отдать отложенный приказ с углом и шагом.
## Точка приказа — МИРОВАЯ ТОЧКА НАЖАТИЯ (не отпускания): строй поворачивается
## ВОКРУГ неё, отряд идёт туда, где игрок нажал. Короткий клик (мышь не отходила
## и время меньше RMB_CLICK_MS) — приказ как раньше: угол 0, обычный шаг.
## Превью убирается в любом случае.
func _finish_formation_drag(mouse_canvas: Vector2) -> bool:
	var queue := _rmb_queue
	var angle := _rmb_angle
	var spacing := _rmb_spacing
	var target := _rmb_press_world
	var short_click := (
		mouse_canvas.distance_to(_rmb_press_pos) <= DRAG_THRESHOLD
		and Time.get_ticks_msec() - _rmb_press_ms < RMB_CLICK_MS)
	_rmb_active = false
	_rmb_has_world = false
	_clear_deploy_preview()
	if short_click:
		angle = 0.0
		spacing = -1.0
	return _issue_move_order_at(target, queue, angle, spacing)


## РАЗВОРОТ СТРОЯ: отмена тяги (Esc, режим постановки отряда, выделение ушло):
## превью убрать, приказ не отдавать.
func cancel_formation_drag() -> void:
	if not _rmb_active:
		return
	_rmb_active = false
	_rmb_has_world = false
	_clear_deploy_preview()


## РАЗВОРОТ СТРОЯ: превью будущих центров отрядов — точки по линии строя вокруг
## ТОЧКИ НАЖАТИЯ. Считаются ТЕМ ЖЕ кодом, что и настоящий приказ
## (_spread_move_points), поэтому кружки совпадают с тем, куда отряды пойдут.
func _sync_deploy_preview() -> void:
	if _markers == null or not is_instance_valid(_markers):
		return
	if not _rmb_active or not _rmb_has_world:
		_markers.set_deploy_preview([], false)
		return
	var own := _player_selected_squads()
	if own.size() < 2:
		_markers.set_deploy_preview([], false)
		return
	var points: Array = _spread_move_points(
		own, _rmb_press_world, _rmb_angle, _rmb_spacing)
	var preview: Array = []
	for candidate in points:
		if candidate == null:
			continue
		var flat: Vector3 = candidate
		preview.append(Vector3(flat.x, 0.0, flat.z))
	_markers.set_deploy_preview(preview, not preview.is_empty())


func _clear_deploy_preview() -> void:
	if _markers != null and is_instance_valid(_markers):
		_markers.set_deploy_preview([], false)


## Юнит-1: приказ движения по точке под курсором. Shift — в очередь.
## Земля ищется математическим пересечением луча камеры с плоскостью y=0
## (_ground_point_at), физический raycast НЕ используется.
## Приказ получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны (как в приказе атаки);
## вражеские отряды в выделении приказ не получают.
## Группа не сбивается в кучу: точки приказа раскладываются рядом (см.
## _spread_move_points) — первый отряд идёт в точку клика, остальные получают
## точки перпендикулярно направлению движения.
func _issue_move_order(mouse_canvas: Vector2, queue: bool) -> bool:
	var point: Variant = _ground_point_at(mouse_canvas, 0.0)
	if point == null:
		return false
	var target: Vector3 = point
	return _issue_move_order_at(target, queue, 0.0, -1.0)


## РАЗВОРОТ СТРОЯ: приказ движения в ГОТОВУЮ мировую точку с углом строя и шагом
## ряда. angle_rad — поворот ряда от перпендикуляра к направлению движения;
## spacing < 0 — обычный шаг (1.5 × диаметр круга отряда). Остальное — как у
## _issue_move_order: приказ получает каждый выделенный свой отряд.
func _issue_move_order_at(target: Vector3, queue: bool, angle_rad: float,
		spacing: float) -> bool:
	var own: Array = []
	for squad in _selected_list:
		if _is_player_squad(squad):
			own.append(squad)
	if own.is_empty():
		if _selected != null and is_instance_valid(_selected):
			print("[ЮНИТ-1] приказ движения отклонён: выделен враг")
			return true
		return false
	var points: Array = _spread_move_points(own, target, angle_rad, spacing)
	var issued := 0
	# Отклонённые отряды с причиной: печатаем сводкой после раздачи приказов.
	var rejected: Array[String] = []
	for index in range(own.size()):
		var squad: InfantrySquad = own[index]
		var order_point: Variant = points[index]
		if order_point == null:
			# Свободного места рядом с точкой нет — этот отряд остаётся на месте.
			print("[ЮНИТ-1] '%s': приказ движения отклонён — рядом с точкой нет места" % [
				squad.squad_id])
			rejected.append("'%s': нет свободной точки рядом" % squad.squad_id)
			continue
		var flat: Vector3 = order_point
		if queue:
			squad.queue_order({"kind": "move", "point": flat})
		elif not squad.order_move_to(flat):
			print("[ЮНИТ-1] '%s': приказ движения отклонён" % squad.squad_id)
			rejected.append("'%s': точка (%.1f, %.1f) отклонена отрядом (нет пути)" % [
				squad.squad_id, flat.x, flat.z])
			continue
		issued += 1
		print("[ЮНИТ-1] '%s': приказ движения в (%.1f, %.1f)%s" % [
			squad.squad_id, flat.x, flat.z, " (в очередь)" if queue else ""])
	print("[ЮНИТ-1] приказ движения%s получили отрядов: %d из %d" % [
		" (в очередь)" if queue else "", issued, own.size()])
	if not rejected.is_empty():
		print("[ЮНИТ-1] приказ движения%s отклонён: %s" % [
			" (в очередь)" if queue else "", "; ".join(rejected)])
	return true


## Точки приказа для ГРУППЫ отрядов: ряд перпендикулярно направлению движения
## (от текущего центра первого отряда к точке клика; нулевой вектор — ось X мира).
## Шаг = 1.5 × диаметр круга отряда (get_footprint_radius() * 2.0 * 1.5). Порядок —
## поочерёдно в обе стороны от точки приказа: 0, +1, −1, +2, −2… — отряд берёт
## СВОЮ позицию ряда СТРОГО ПО ИНДЕКСУ в выделении (индекс 0 — точка приказа).
## Перебора «первой свободной позиции по ряду» НЕТ: иначе отряды менялись бы
## местами в строю при малейшем движении мыши.
##
## ЗАНЯТОСТЬ: точка годится не только когда клетка свободна по сетке, но и когда
## она не занята ДРУГИМ отрядом. Занятые центры — центры НЕВЫДЕЛЕННЫХ отрядов
## поля (выделенные сами уйдут с текущих мест, их центры в занятость не входят:
## иначе при повороте ряд проходил бы через позиции выделенных и точки «скакали»)
## плюс точки, УЖЕ назначенные в этом приказе. Точка занята, если расстояние от
## неё до занятого центра меньше 1.5 × диаметр круга отряда (радиус × 3.0) с
## допуском SEPARATION_EPSILON. Поэтому назначенные точки попарно разнесены не
## меньше чем на 1.5 × диаметр и не дублируются: у каждого отряда своя точка.
##
## Если СВОЯ точка отряда не годится (blockMove, круг не влезает по клиренсу,
## занята невыделенным отрядом или уже назначенной точкой) — сдвигается ТОЛЬКО
## эта точка: сначала ближайшая клиренс-свободная клетка от неё, затем, если та
## занята, поиск по расширяющимся кольцам вокруг НЕЁ (_nearest_free_move_point
## от точки ЭТОГО отряда, не от точки приказа). Соседние точки ряда не трогаются.
## null в результате — свободного места рядом с точкой отряда нет, отряд остаётся
## на месте. Проверки — только по сетке GridData и математике, без рейкастов и
## PhysicsServer.
##
## РАЗВОРОТ СТРОЯ: angle_rad — поворот ряда вокруг нормали земли, рад (0 — ряд
## перпендикулярен направлению движения, как было). spacing > 0 — шаг между
## центрами в ряду, м (зажатая ПКМ с Ctrl); spacing < 0 — обычный шаг
## (1.5 × диаметр круга отряда).
func _spread_move_points(squads: Array, target: Vector3, angle_rad: float = 0.0,
		spacing: float = -1.0) -> Array:
	var result: Array = []
	var first: InfantrySquad = squads[0]
	var step := first.get_footprint_radius() * 2.0 * 1.5
	if spacing > 0.0:
		step = spacing
	var origin: Vector3 = first.get_center()
	var direction := Vector3(target.x - origin.x, 0.0, target.z - origin.z)
	if direction.length_squared() < 0.000001:
		direction = Vector3(1.0, 0.0, 0.0)
	direction = direction.normalized()
	# Перпендикуляр к направлению движения: +side — вправо от курса, −side — влево.
	var side := Vector3(-direction.z, 0.0, direction.x)
	# РАЗВОРОТ СТРОЯ: ряд поворачивается на angle_rad вокруг нормали земли.
	if not is_zero_approx(angle_rad):
		side = side.rotated(Vector3.UP, angle_rad)
	# Занятые центры: центры НЕВЫДЕЛЕННЫХ отрядов поля + назначенные в этом приказе.
	var occupied: Array = _occupied_centers(squads)
	# Мера занятости — шаг ряда: обычный (1.5 × диаметр) или явный (плотность).
	# Допуск SEPARATION_EPSILON применяется всегда (_is_occupied), иначе соседние
	# точки ряда на расстоянии ровно в шаг браковались бы из-за округления.
	for index in range(squads.size()):
		var squad: InfantrySquad = squads[index]
		# СВОЯ позиция ряда строго по индексу отряда в выделении.
		var point := target + side * (_row_offset(index) * step)
		var assigned: Variant = _free_move_point(point, squad, occupied, step)
		if assigned == null:
			# Точка не годится — сдвигаем ТОЛЬКО её: ближайшая клиренс-свободная
			# клетка от неё, затем кольца вокруг неё же. Ряд не трогаем.
			assigned = _nearest_free_move_point(point, squad, occupied, step)
		if assigned != null:
			occupied.append(assigned)
		result.append(assigned)
	return result


## Позиция отряда в ряду по его индексу в выделении: 0, +1, −1, +2, −2… (шаг —
## step). Нулевой индекс — точка приказа (первый отряд идёт в точку клика).
static func _row_offset(index: int) -> float:
	if index <= 0:
		return 0.0
	var ring := float((index + 1) / 2)
	return ring if index % 2 == 1 else -ring


## Точка приказа для отряда: годится, если её клетка не blockMove, круг радиуса
## отряда влезает в неё (is_clearance_free) и точка не занята другим отрядом или
## уже назначенной точкой (см. _is_occupied). null — точка не годится, вызывающий
## сдвигает ТОЛЬКО эту точку (см. _nearest_free_move_point).
## separation — минимальное расстояние между центрами (шаг ряда: обычный или
## плотный); меньше нуля — обычная мера (радиус × 3.0).
func _free_move_point(point: Vector3, squad: InfantrySquad, occupied: Array,
		separation: float = -1.0) -> Variant:
	var flat := Vector3(point.x, 0.0, point.z)
	if _is_occupied(flat, squad, occupied, separation):
		return null
	if _grid == null:
		return flat
	var radius: float = squad.get_footprint_radius()
	var cell: Vector2i = _grid.world_to_cell(flat)
	if not _grid.is_block_move(cell) and _grid.is_clearance_free(cell, radius):
		return flat
	return null


## Ближайшая к точке ОТРЯДА клетка, где круг отряда влезает (клиренс) и которая
## не занята другим отрядом/назначенной точкой. Зовётся, когда СВОЯ позиция ряда
## не годится: сдвигается только эта точка, соседние точки ряда не трогаются.
## Сначала — как раньше, nearest_clearance_free_cell от исходной клетки; если она
## занята, ищем по расширяющимся кольцам клеток вокруг исходной. null — рядом
## такой клетки нет.
func _nearest_free_move_point(point: Vector3, squad: InfantrySquad, occupied: Array,
		separation: float = -1.0) -> Variant:
	var flat := Vector3(point.x, 0.0, point.z)
	if _grid == null:
		return null if _is_occupied(flat, squad, occupied, separation) else flat
	var radius: float = squad.get_footprint_radius()
	var cell: Vector2i = _grid.world_to_cell(flat)
	var adjusted: Vector2i = _grid.nearest_clearance_free_cell(cell, radius)
	if adjusted != GridData.NO_CELL:
		var candidate: Vector3 = _grid.cell_center(adjusted)
		if not _is_occupied(candidate, squad, occupied, separation):
			return candidate
	# Клетка занята отрядом/назначенной точкой — ищем по кольцам вокруг исходной.
	for ring in range(1, NEAREST_FREE_RINGS + 1):
		var best: Variant = null
		var best_distance := INF
		for cz in range(cell.y - ring, cell.y + ring + 1):
			for cx in range(cell.x - ring, cell.x + ring + 1):
				if absi(cx - cell.x) != ring and absi(cz - cell.y) != ring:
					continue
				var probe := Vector2i(cx, cz)
				if not _grid.is_inside(probe):
					continue
				if not _grid.is_clearance_free(probe, radius):
					continue
				var probe_point: Vector3 = _grid.cell_center(probe)
				if _is_occupied(probe_point, squad, occupied, separation):
					continue
				var distance := probe_point.distance_squared_to(flat)
				if distance < best_distance:
					best_distance = distance
					best = probe_point
		if best != null:
			return best
	return null


## Занятые центры: центры НЕВЫДЕЛЕННЫХ отрядов поля, плоские (y = 0) — расстояния
## считаются в плоскости XZ. Отряды из текущего выделения (selected, те же, кому
## сейчас раскладываются точки) в занятость НЕ входят: они сами уйдут с этих мест.
## Иначе при повороте строя ряд проходил бы через позиции выделенных отрядов,
## точки браковались бы, и отряды получали бы другие места — превью «скакало».
func _occupied_centers(selected: Array = []) -> Array:
	var centers: Array = []
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		if selected.has(squad):
			continue
		var center: Vector3 = squad.get_center()
		centers.append(Vector3(center.x, 0.0, center.z))
	return centers


## Занята ли точка: ближе 1.5 × диаметр круга отряда (радиус × 3.0) к занятому
## центру. Диаметр = get_footprint_radius() * 2.0 — та же мера, что шаг ряда.
## separation > 0 задаёт эту меру явно (шаг ряда: обычный или плотный строй).
## Сравнение идёт с допуском SEPARATION_EPSILON ВСЕГДА: точки ряда стоят РОВНО на
## шаг друг от друга, и строгое «<» из-за округления (радиус × 3.0 против
## радиус × 2 × 1.5) отвергало бы соседнюю позицию ряда — шаг молча удваивался бы.
func _is_occupied(point: Vector3, squad: InfantrySquad, occupied: Array,
		separation: float = -1.0) -> bool:
	if squad == null:
		return false
	var min_separation: float = (
		separation if separation > 0.0 else squad.get_footprint_radius() * 3.0)
	var tolerance: float = SEPARATION_EPSILON
	var flat := Vector3(point.x, 0.0, point.z)
	for center in occupied:
		var other: Vector3 = center
		if flat.distance_to(other) < min_separation - tolerance:
			return true
	return false


## Стадия 4B/C/D: ПКМ по вражескому отряду — приказ атаки.
##   • Shift — элемент очереди {"kind": "attack", "target": ...};
##   • двойной ПКМ (флаг double_click события либо ~6 px/400 мс) — «МАКСИМАЛЬНАЯ
##     МОЩЬ»: сближение по самому короткобойному оружию отряда, при невидимой
##     цели — к точке, откуда она видна, по прибытии — перестроение по видимости;
##   • обычный — отряд стоит и стреляет только по назначенной цели.
## Приказ получает КАЖДЫЙ выделенный отряд СВОЕЙ стороны (Стадия 4B: «каждый
## выделенный отряд получает приказ attack»); вражеские отряды в выделении
## приказ не получают — их выделяют только для просмотра состава.
func _issue_attack_order(enemy: InfantrySquad, mouse_canvas: Vector2, queue: bool,
		engine_double: bool = false) -> bool:
	if _selected == null or not is_instance_valid(_selected):
		return false
	var attack_move := false
	if not queue:
		attack_move = _is_double_right_click(mouse_canvas, enemy, engine_double)
	if queue:
		for squad in _selected_list:
			if not _is_player_squad(squad):
				continue
			squad.queue_order({"kind": "attack", "target": enemy})
		print("[R1] приказ атаки в очередь: '%s'" % enemy.squad_id)
		return true
	# Стадия 4B: приказ атаки получает КАЖДЫЙ выделенный отряд (отряд стоит и
	# стреляет только по назначенной цели). Чужие отряды пропускаются.
	for squad in _selected_list:
		if not _is_player_squad(squad):
			continue
		squad.order_attack(enemy, attack_move)
	# Печать самого приказа делает order_attack (в т.ч. «приказ максимальной мощи»).
	return true


## Двойной ПКМ: второй клик по ТОМУ ЖЕ врагу в пределах системного интервала
## двойного клика и рядом с первым (порог ~6 px, как DRAG_THRESHOLD).
## ОТКЛОНЕНИЕ ОТ БУКВЫ ТЗ: Input.get_double_click_time() в Godot 4.7.2 нет —
## системный интервал двойного клика движок отдаёт флагом
## InputEventMouseButton.double_click; его и используем как основной признак,
## а запомненные время/позиция — как дополнительную страховку (синтетические
## события без флага).
func _is_double_right_click(mouse_canvas: Vector2, enemy: InfantrySquad,
		engine_double: bool) -> bool:
	var now := Time.get_ticks_msec()
	var elapsed := now - _last_right_click_ms
	var near := mouse_canvas.distance_to(_last_right_click_pos) <= DRAG_THRESHOLD
	var same := _last_right_click_squad == enemy
	var is_double := same and near \
		and (engine_double or (_last_right_click_ms > 0 and elapsed <= DOUBLE_CLICK_MS))
	_last_right_click_ms = now
	_last_right_click_pos = mouse_canvas
	_last_right_click_squad = enemy
	return is_double


## Вражеский отряд под курсором (тот же способ, что и наведение: _squad_at).
func _enemy_squad_at(mouse_canvas: Vector2) -> InfantrySquad:
	var hit := _squad_at(mouse_canvas)
	if hit == null:
		return null
	if String(hit.team) != "enemy":
		return null
	return hit


# ============================================================================
# UI-5: РАМКА ВЫДЕЛЕНИЯ (drag-ЛКМ) И КУРСОР
# ============================================================================

func _begin_drag(position: Vector2) -> void:
	_pressing = true
	_dragging = false
	_press_pos = position
	_drag_pos = position
	_set_cursor_state("arrow")


func _end_drag(position: Vector2) -> void:
	if not _pressing:
		return
	_pressing = false
	_drag_pos = position
	if _dragging:
		_dragging = false
		var rect := Rect2(_press_pos, Vector2.ZERO).expand(position).abs()
		_clear_selection_box()
		var found := _squads_in_rect(rect)
		if found.is_empty():
			clear_selection()
		else:
			select_squads(found, found[0])
		_update_hover_cursor(position)
		return
	# Короткий клик — выбор одного отряда.
	_handle_click_select(_press_pos)
	_update_hover_cursor(position)


func _reset_drag() -> void:
	_pressing = false
	_dragging = false
	_clear_selection_box()


func _sync_selection_box() -> void:
	if _markers == null:
		return
	if _dragging:
		_markers.set_selection_box(get_drag_rect(), true)
	else:
		_markers.set_selection_box(Rect2(), false)


func _clear_selection_box() -> void:
	if _markers != null:
		_markers.set_selection_box(Rect2(), false)


## UI-5: отряды, попавшие в рамку ЛКМ. Рамка собирает ТОЛЬКО своих (как в Dawn
## of War): приказы и СТОП — только своей стороне. Врага можно выделить
## одиночным кликом для просмотра состава, но не рамкой и не командовать им.
func _squads_in_rect(rect: Rect2) -> Array:
	var found: Array = []
	if rect.size.x < 2.0 and rect.size.y < 2.0:
		return found
	for squad in _squads:
		if not _is_player_squad(squad):
			continue
		var frame := squad_frame_rect(squad)
		if frame.size.x <= 0.0:
			continue
		# Отряд попал в рамку: центр или рамка-уголки пересекаются с рамкой.
		if frame.has_point(rect.get_center()) or frame.intersects(rect) \
				or rect.has_point(frame.get_center()):
			found.append(squad)
	return found


func _handle_click_select(mouse_canvas: Vector2) -> void:
	var hit := _squad_at(mouse_canvas)
	if hit != null:
		select_squad(hit)
	else:
		clear_selection()


## Радиус круга-площади для клика/2D-маркера: на дальнем зуме (камера ~700 м)
## реальный круг ~3.65 м — меньше 6 px, поэтому экранный радиус не меньше
## dist * factor (как у превью-круга при выборе точки).
func visual_radius(squad: InfantrySquad) -> float:
	var dist := _camera.global_position.distance_to(squad.get_center()) if _camera != null else 0.0
	return clampf(
		maxf(squad.get_footprint_radius(), dist * PREVIEW_DISTANCE_FACTOR),
		squad.get_footprint_radius(), PREVIEW_MAX_RADIUS
	)


## UI-5: экранная квадратная рамка вокруг отряда (как в System Shock 2).
## Центр — над отрядом (y=1 м), половина стороны — по проекции visual_radius
## (минимум FRAME_MIN_HALF px, чтобы уголки читались на дальнем зуме).
func squad_frame_rect(squad: InfantrySquad) -> Rect2:
	if squad == null or not is_instance_valid(squad):
		return Rect2()
	var center_w := squad.get_center()
	var c := world_to_canvas(center_w + Vector3(0.0, 1.0, 0.0))
	if c == Vector2.INF:
		return Rect2()
	var radius := visual_radius(squad)
	var ex := world_to_canvas(center_w + Vector3(radius, 0.0, 0.0)) - c
	var ez := world_to_canvas(center_w + Vector3(0.0, 0.0, radius)) - c
	var half := clampf(maxf(ex.length(), ez.length()) * FRAME_PADDING, FRAME_MIN_HALF, FRAME_MAX_HALF)
	# На очень дальнем зуме радиус уже раздут visual_radius; вертикальный
	# размер на земле сжат перспективой — квадрат берём по большему измерению.
	return Rect2(c - Vector2(half, half), Vector2(half * 2.0, half * 2.0))


## Курсор в мире: обычная стрелка ↔ зелёные «уголки» над своим отрядом ↔
## тревожно-красные «уголки» над вражеским (Стадия 4A).
func _update_hover_cursor(mouse_canvas: Vector2) -> void:
	if _placing:
		_set_cursor_state("placement")
		return
	if _hud != null and _hud.is_mouse_over_hud(mouse_canvas):
		_set_hovered(null)
		_set_cursor_state("arrow")
		return
	_set_hovered(_squad_at_marker(mouse_canvas))
	if _hovered == null:
		_set_cursor_state("arrow")
	elif String(_hovered.team) == "enemy":
		_set_cursor_state("hover_enemy")
	else:
		_set_cursor_state("hover")


func _set_cursor_state(state: String) -> void:
	if state == _cursor_state:
		return
	if state == "hover" and _hover_cursor != null:
		_cursor_state = state
		Input.set_custom_mouse_cursor(_hover_cursor, Input.CURSOR_ARROW, Vector2(16.0, 16.0))
		return
	if state == "hover_enemy" and _hover_enemy_cursor != null:
		_cursor_state = state
		Input.set_custom_mouse_cursor(_hover_enemy_cursor, Input.CURSOR_ARROW, Vector2(16.0, 16.0))
		return
	if _arrow_cursor != null:
		_cursor_state = state
		Input.set_custom_mouse_cursor(_arrow_cursor, Input.CURSOR_ARROW, Vector2(2.0, 2.0))
	else:
		_cursor_state = state


## Отряд под курсором: 2D-рамка-уголки (как видит игрок) или круг на земле.
func _squad_at(mouse_canvas: Vector2) -> InfantrySquad:
	var by_frame := _squad_at_marker(mouse_canvas)
	if by_frame != null:
		return by_frame
	if _squads.is_empty():
		return null
	var ground: Variant = _ground_point_at(mouse_canvas, 0.0)
	if ground == null:
		return null
	var gp: Vector3 = ground
	var best: InfantrySquad = null
	var best_score := INF
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var center := squad.get_center()
		var delta := Vector2(center.x - gp.x, center.z - gp.z)
		var pick_radius := visual_radius(squad)
		if delta.length() <= pick_radius and delta.length() < best_score:
			best_score = delta.length()
			best = squad
	return best


## Отряд под курсором по экранной рамке-уголкам и тактическому знаку над ней
## (треугольник с черепом + позывной; зона ~16 px в стороны и ~58 px вверх).
func _squad_at_marker(mouse_canvas: Vector2) -> InfantrySquad:
	if _squads.is_empty():
		return null
	var best: InfantrySquad = null
	var best_dist := INF
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var frame := squad_frame_rect(squad)
		if frame.size.x <= 0.0:
			continue
		var sign_zone := Rect2(frame.get_center().x - 20.0, frame.position.y - 58.0, 40.0, 62.0)
		if frame.has_point(mouse_canvas) or sign_zone.has_point(mouse_canvas):
			var d := mouse_canvas.distance_to(frame.get_center())
			if d < best_dist:
				best_dist = d
				best = squad
	return best


# ============================================================================
# ПОСТАНОВКА И ВЫДЕЛЕНИЕ
# ============================================================================

func _update_preview(mouse_canvas: Vector2) -> void:
	if _preview == null:
		return
	var point: Variant = _ground_point_at(mouse_canvas, 0.0)
	if point == null:
		_preview.visible = false
		return
	var p: Vector3 = point
	var dist := _camera.global_position.distance_to(p)
	var radius := clampf(
		maxf(_footprint_radius, dist * PREVIEW_DISTANCE_FACTOR),
		_footprint_radius, PREVIEW_MAX_RADIUS
	)
	_preview.position = Vector3(p.x, 0.0, p.z)
	_preview.scale = Vector3(radius, 1.0, radius)
	_preview.visible = true


func _finish_placement_at(point: Vector3) -> void:
	_end_placement_state()
	var squad := _spawn_squad(point)
	if squad != null:
		select_squad(squad)
	_update_hover_cursor(_mouse_canvas)


## Юнит-1: спавн боевого отделения. Отряд получает СЕТКУ карты — по ней он
## строит путь с клиренсом своего круга.
## R1: сторона берётся из _side — у врага своя карточка отряда Пропатрии;
## team определяется в setup через def.team ("enemy").
## ВЫЗОВ: карточка берётся из КАТАЛОГА стороны (_deploy_queue) по индексу
## _deploy_index (его ставит deploy_at; по умолчанию 0). Запись НЕ удаляется и
## _deploy_next не сдвигается — один и тот же тип можно вызывать без лимита.
## В отряд уходит ГЛУБОКАЯ копия карточки: карточка очереди не мутируется.
## Превью/число бойцов/радиус круга остаются по штатным карточкам (см. setup):
## смена оружия в закачке число бойцов отряда не меняет.
func _spawn_squad(point: Vector3) -> InfantrySquad:
	var queue: Array = _deploy_queue.get(_side, [])
	var index: int = int(_deploy_index.get(_side, 0))
	if index < 0 or index >= queue.size():
		return null
	var entry: Variant = queue[index]
	if typeof(entry) != TYPE_DICTIONARY:
		return null
	var raw_definition: Variant = (entry as Dictionary).get("definition", {})
	if typeof(raw_definition) != TYPE_DICTIONARY:
		return null
	var definition: Dictionary = raw_definition
	if definition.is_empty():
		return null
	var margin := _footprint_radius
	var x := point.x
	var z := point.z
	if _map_size > margin * 2.0:
		x = clampf(x, margin, _map_size - margin)
		z = clampf(z, margin, _map_size - margin)
	else:
		x = clampf(x, 0.0, _map_size)
		z = clampf(z, 0.0, _map_size)
	var center := Vector3(x, 0.0, z)

	var squad := InfantrySquad.new()
	_spawn_count += 1
	squad.name = "Squad_%d" % _spawn_count
	_squads_root.add_child(squad)
	squad.setup(definition.duplicate(true), center, -1.0, _used_callsigns())
	squad.grid = _grid
	# МОРАЛЬ: отряду нужен список отрядов и размер карты для выбора цели
	# ОТСТУПЛЕНИЯ (союзники в радиусе видимости, края карты).
	squad.squad_controller = self
	# Юнит-1: HP/состав/оружие изменились — обновляем данные нижней полосы.
	squad.state_changed.connect(_on_squad_state_changed.bind(squad))
	_squads.append(squad)
	# R1: отряд попадает на учёт директора — тот раздаёт ему врагов и тикает огонь.
	if _director != null:
		_director.register_squad(squad)
	print("[ЮНИТ-1] создан отряд '%s' (%d бойцов, team=%s) в (%.1f, %.1f)" % [
		squad.squad_id, squad.get_soldier_count(), squad.team, x, z])
	return squad


## Занятые позывные отрядов на поле (без повторов): позывной каждого
## валидного узла в _squads, пустые строки пропускаются. Отряд уничтожен или
## эвакуирован — он удаляется из _squads (process_wiped_squads), и его позывной
## освобождается. Новый отряд на момент setup() в _squads ещё не добавлен.
func _used_callsigns() -> Array:
	var used: Array = []
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var callsign := String(squad.callsign)
		if callsign.is_empty() or used.has(callsign):
			continue
		used.append(callsign)
	return used


## Юнит-1: отряд сообщил об изменении состояния — обновить панель, если он
## главный в выделении.
func _on_squad_state_changed(squad: InfantrySquad) -> void:
	if squad != null and squad == _selected:
		refresh_selected_ui()


# ============================================================================
# ГЕОМЕТРИЯ
# ============================================================================

## Точка на земле (y=0) под экранной точкой (canvas-координаты HUD).
## Луч камеры WorldViewport: переводим canvas → пиксели SubViewport.
## null — курсор над небом/за горизонтом.
func _ground_point_at(mouse_canvas: Vector2, margin: float) -> Variant:
	if _camera == null or _world_viewport == null:
		return null
	var root_size := get_viewport().get_visible_rect().size
	var vp_size := Vector2(_world_viewport.size)
	if root_size.x < 1.0 or root_size.y < 1.0 or vp_size.x < 1.0 or vp_size.y < 1.0:
		return null
	var mouse_px := mouse_canvas * (vp_size / root_size)
	var origin := _camera.project_ray_origin(mouse_px)
	var dir := _camera.project_ray_normal(mouse_px)
	if absf(dir.y) < 0.0001:
		return null
	var t := -origin.y / dir.y
	if t <= 0.0:
		return null
	var point := origin + dir * t
	point.y = 0.0
	if _map_size > margin * 2.0:
		point.x = clampf(point.x, margin, _map_size - margin)
		point.z = clampf(point.z, margin, _map_size - margin)
	else:
		point.x = clampf(point.x, 0.0, _map_size)
		point.z = clampf(point.z, 0.0, _map_size)
	return point


# ============================================================================
# КУРСОРЫ (UI-5: свой курсор в игре, динамический)
# ============================================================================

## Обычная стрелка: белый треугольник с чёрным
## контуром, горячая точка (2, 2). Курсор мира по умолчанию и в режиме вызова.
func _make_arrow_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var white := Color(1.0, 1.0, 1.0, 1.0)
	var outline := Color(0.0, 0.0, 0.0, 1.0)
	for y in range(2, 18):
		for x in range(2, y + 1):
			image.set_pixel(x, y, outline)
	for y in range(3, 16):
		for x in range(3, y):
			image.set_pixel(x, y, white)
	return image


## Курсор «наведение на отряд»: зелёные уголки-скобки (как рамка System Shock 2)
## + центральная точка. Горячая точка — центр (16, 16).
func _make_hover_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var green := Color(0.4, 1.0, 0.6, 1.0)
	var dark := Color(0.0, 0.0, 0.0, 0.9)
	# Внешние уголки (с тёмной подложкой для читаемости на светлом песке).
	for corner in [Vector2i(4, 4), Vector2i(27, 4), Vector2i(4, 27), Vector2i(27, 27)]:
		var sx := 1 if corner.x < 16 else -1
		var sy := 1 if corner.y < 16 else -1
		for arm in range(0, 7):
			image.set_pixel(corner.x + sx * arm, corner.y, dark)
			image.set_pixel(corner.x, corner.y + sy * arm, dark)
		for arm in range(0, 6):
			image.set_pixel(corner.x + sx * arm, corner.y, green)
			image.set_pixel(corner.x, corner.y + sy * arm, green)
	# Центральная точка (2x2).
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			image.set_pixel(16 + dx, 16 + dy, green)
	return image


## Курсор «наведение на ВРАГА»: те же уголки-скобки, но тревожно-красные
## (#ff5533 — цвет рамки врага в reinforcement_markers.gd). Стадия 4A.
func _make_hover_enemy_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var red := Color(1.0, 0.333333, 0.2, 1.0)
	var dark := Color(0.0, 0.0, 0.0, 0.9)
	for corner in [Vector2i(4, 4), Vector2i(27, 4), Vector2i(4, 27), Vector2i(27, 27)]:
		var sx := 1 if corner.x < 16 else -1
		var sy := 1 if corner.y < 16 else -1
		for arm in range(0, 7):
			image.set_pixel(corner.x + sx * arm, corner.y, dark)
			image.set_pixel(corner.x, corner.y + sy * arm, dark)
		for arm in range(0, 6):
			image.set_pixel(corner.x + sx * arm, corner.y, red)
			image.set_pixel(corner.x, corner.y + sy * arm, red)
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			image.set_pixel(16 + dx, 16 + dy, red)
	return image


func _exit_tree() -> void:
	# Не оставить игру на паузе/с чужим курсором при выходе из сцены.
	Input.set_custom_mouse_cursor(null)
	if _placing:
		Input.set_custom_mouse_cursor(null)
		if _paused_by_placement:
			_paused_by_placement = false
			get_tree().paused = false
