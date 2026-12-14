extends Node3D

## M1 + M2 — тестовый полигон «пустыня» (CONCEPT.md §14, TESTS.md).
##
## Задача узла: собрать карту в рабочее состояние.
## 1) сетка из data/grid.json (M2.0: 1 м, квадрат) и разметка по авторским объектам;
## 2) debug-оверлей сетки (F3, по нажатию) и троттлированный оверлей LOS (F2);
## 3) отделение игрока (data/squads.json) + статичная цель-заглушка (data/target_dummy.json);
## 4) оружие/БК из data/weapons.json, бой через CombatDirector (M2.1–M2.4);
## 5) HUD-панель отряда и счётчик FPS.
##
## Ссылки на дочерние узлы НЕ хранятся как NodePath-экспорты в .tscn: при инстанцировании
## сцены из кода свойства-узлы резолвятся ненадёжно. Ищем по имени, экспорт — необязательный
## override из инспектора.

const GRID_OBSTACLE_GROUP := &"grid_obstacles"
const SQUAD_GROUP := &"squads"
const SUPPLY_GROUP := &"supply_points"

@export var grid: GridData
@export var grid_config_path: String = "res://data/grid.json"
@export var squad_definition_id: String = "squad_nsr_rifle"
## INF-3: шаблон вражеских мишеней — 5 бойцов, все с SG-71, HP-пул 25.
@export var dummy_definition_id: String = "squad_dummy_5"
@export var target_definition_id: String = "target_dummy"
@export var weapon_definition_id: String = "sg71"
@export var supply_definition_id: String = "supply_depot"
## Необязательные override'ы (пусто — ищем по имени дочернего узла).
@export var grid_overlay_override: GridOverlay
@export var los_overlay_override: LosOverlay
@export var alt_overlay_override: AltOverlay
@export var squad_root_override: Node3D
@export var hud_override: DebugHUD
@export var squad_panel_override: SquadPanel
@export var selection_override: SelectionController

var _grid_overlay: GridOverlay
var _los_overlay: LosOverlay
var _alt_overlay: AltOverlay
var _squad_root: Node3D
var _hud: DebugHUD
var _squad_panel: SquadPanel
var _selection: SelectionController
var _combat: CombatDirector
var _tracer: TracerFx
var _muzzle: MuzzleFlashFx
var _aim_fx: AimFx
var _combat_log: CombatLog
var _inspector: CombatInspector
var _target_line: TargetLine
var _roster_bar: SquadRosterBar
## INF-3 UI: правая панель особых действий.
var _action_panel: SquadActionPanel
var _squad: Squad
var _target: Squad
## POLY-1: укрытия, дорожка дистанций, буря, радиация.
var _cover_field: CoverField
var _cover_park: CoverPark
var _range_track: RangeTrack
var _storm: StormField
var _radiation: RadiationSystem
## Последняя мировая точка курсора (для Alt-круга).
var _cursor_world: Vector3 = Vector3.ZERO
var _alt_down: bool = false


func _ready() -> void:
	_grid_overlay = grid_overlay_override if grid_overlay_override != null \
		else (get_node_or_null("GridOverlay") as GridOverlay)
	_los_overlay = los_overlay_override if los_overlay_override != null \
		else (get_node_or_null("LosOverlay") as LosOverlay)
	_alt_overlay = alt_overlay_override if alt_overlay_override != null \
		else (get_node_or_null("AltOverlay") as AltOverlay)
	_squad_root = squad_root_override if squad_root_override != null \
		else (get_node_or_null("SquadRoot") as Node3D)
	_hud = hud_override if hud_override != null \
		else (get_node_or_null("HUD") as DebugHUD)
	_squad_panel = squad_panel_override if squad_panel_override != null \
		else (get_node_or_null("SquadPanel") as SquadPanel)
	_selection = selection_override if selection_override != null \
		else (get_node_or_null("SelectionController") as SelectionController)

	_apply_grid_config()
	_build_grid()
	# Прогрев клиренс-сетки на загрузке карты: на 0.5 м (409 600 клеток) полная
	# сборка стоит ~70 мс, и лучше заплатить это здесь, чем при первом приказе игрока.
	_prewarm_clearance()
	_build_overlays()

	# INF-1: файловый лог боя. По умолчанию ВЫКЛ (перф-прогоны без накладных).
	_combat_log = CombatLog.new()
	_combat_log.path = "user://combat_log.txt"

	_spawn_combat()
	_build_poly1()
	_bind_panel()
	_build_inspector()
	_build_target_line()
	_build_roster_bar()
	_build_action_panel()
	_update_status()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_ALT:
			# Alt зажат — режим разведки (заменяет F2 по просьбе автора).
			# key.echo обязателен к игнорированию: Godot повторяет событие для
			# зажатой клавиши, и каждое такое повторение перестраивало круг заново —
			# из-за этого LOS «зависал на 1/10» и никогда не дорисовывался.
			if key.echo:
				return
			_alt_down = key.pressed
			_set_alt_mode(key.pressed)
			get_viewport().set_input_as_handled()
			return
		if not key.pressed or key.echo:
			return
		match key.keycode:
			KEY_F4:
				# INF-1: окно алгоритма стрельбы.
				if _inspector != null:
					_inspector.set_squad(_selection.get_selected() if _selection != null else _squad)
					_inspector.toggle()
				get_viewport().set_input_as_handled()
			KEY_F2:
				# F2 больше не отдельный LOS-оверлей: показываем подсказку про Alt.
				print("[ПОДСКАЗКА] LOS теперь по удержанию Alt (круг под курсором + маршруты).")
				get_viewport().set_input_as_handled()
			KEY_F3:
				_toggle_grid_overlay()
				# POLY-1.2: дуги защиты направленных укрытий в debug-слое.
				if _cover_park != null:
					_cover_park.toggle_arcs()
				get_viewport().set_input_as_handled()
			KEY_F6:
				# POLY-1.1: разметка дистанций на земле.
				if _range_track != null:
					var shown := _range_track.toggle_markers()
					print("[ДОРОЖКА] разметка дистанций: %s" % ("ВКЛ" if shown else "ВЫКЛ"))
				get_viewport().set_input_as_handled()
			KEY_F1:
				if _hud != null:
					_hud.toggle_help()
				get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and _alt_down:
		# В Alt-режиме круг следует за курсором.
		var motion := event as InputEventMouseMotion
		var ground: Variant = _pick_ground_at(motion.position)
		if ground != null:
			_cursor_world = ground
			if _alt_overlay != null:
				_alt_overlay.set_cursor(_cursor_world)


## Включить/выключить Alt-режим разведки.
## Автор: «при нажатии Alt без выбранного отряда должен отрисовываться LOS из точки,
## на которой в момент нажатия клавиши стоит курсор». Значит:
##   есть выделенный отряд → круг от него; нет → от точки курсора в момент нажатия.
func _set_alt_mode(active: bool) -> void:
	if _alt_overlay == null:
		return
	if active:
		var selected: Squad = _selection.get_selected() if _selection != null else null
		if selected != null and selected.team == "player":
			_alt_overlay.set_anchor_squad(selected)
		else:
			# Запоминаем точку под курсором ИМЕННО в момент нажатия Alt.
			var ground: Variant = _pick_ground_at(get_viewport().get_mouse_position())
			if ground != null:
				_cursor_world = ground
			_alt_overlay.set_anchor_squad(null)
			_alt_overlay.set_cursor(_cursor_world)
	_alt_overlay.set_active(active)
	_update_status()


## Доступы для тест-сцен и самопроверки.
func get_squad() -> Squad:
	return _squad


func get_target() -> Squad:
	return _target


func get_combat_director() -> CombatDirector:
	return _combat


func get_tracer_fx() -> TracerFx:
	return _tracer


func get_aim_fx() -> AimFx:
	return _aim_fx


func get_grid_overlay() -> GridOverlay:
	return _grid_overlay


func get_los_overlay() -> LosOverlay:
	return _los_overlay


func get_alt_overlay() -> AltOverlay:
	return _alt_overlay


func get_squad_panel() -> SquadPanel:
	return _squad_panel


func get_selection_controller() -> SelectionController:
	return _selection


## INF-1 UI: линия дистанции до наведённого врага.
func get_target_line() -> TargetLine:
	return _target_line


## INF-1 UI: нижняя панель состава и БК.
func get_roster_bar() -> SquadRosterBar:
	return _roster_bar


## INF-3 UI: правая панель особых действий.
func get_action_panel() -> SquadActionPanel:
	return _action_panel


## INF-1 UI: окно алгоритма стрельбы.
func get_inspector() -> CombatInspector:
	return _inspector


## INF-1: файловый лог боя.
func get_combat_log() -> CombatLog:
	return _combat_log


## Размер клетки берётся из data/grid.json (M2.0: числа в данных, не в коде).
func _apply_grid_config() -> void:
	if grid == null:
		push_error("TestPolygon: GridData не назначен")
		return
	var config := DataLoader.load_grid_config(grid_config_path)
	if config.is_empty():
		push_warning("TestPolygon: %s не загрузился, размеры сетки из сцены" % grid_config_path)
		return
	grid.apply_config(config)


## Разметка сетки: каждый авторский объект из группы штампует свои клетки.
func _build_grid() -> void:
	if grid == null:
		push_error("TestPolygon: GridData не назначен — сетка не создана")
		return
	grid.clear()
	var stamped := 0
	for node in get_tree().get_nodes_in_group(GRID_OBSTACLE_GROUP):
		var obstacle := node as GridObstacle
		if obstacle == null:
			continue
		obstacle.stamp_grid(grid)
		stamped += 1
	print("TestPolygon: %s; объектов размечено: %d" % [grid.summary(), stamped])


func _build_overlays() -> void:
	if _grid_overlay != null:
		if _grid_overlay.grid == null:
			_grid_overlay.grid = grid
		_grid_overlay.rebuild()
		_grid_overlay.set_enabled(false)
	if _los_overlay != null:
		if _los_overlay.grid == null:
			_los_overlay.grid = grid
		_los_overlay.set_enabled(false)
	if _alt_overlay != null:
		_alt_overlay.grid = grid


## Сетка теперь чанковая: маска клиренса строится лениво в окне маршрута,
## поэтому прогрев на загрузке не нужен (и не занимает кадр загрузки).
func _prewarm_clearance() -> void:
	pass


## Мировая точка под экранной позицией (для Alt-круга).
func _pick_ground_at(screen_position: Vector2) -> Variant:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return null
	var world := get_viewport().get_world_3d()
	if world == null:
		return null
	var space := world.direct_space_state
	if space == null:
		return null
	var from := camera.project_ray_origin(screen_position)
	var to := from + camera.project_ray_normal(screen_position) * 2000.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return null
	return hit["position"]


## POLY-1: собрать полигон — укрытия, дорожку дистанций, бурю, радиацию.
##
## Порядок важен: сначала реестр укрытий (его читают отряды), потом парк
## (регистрирует объекты), потом дорожка (создаёт мишени), потом буря.
func _build_poly1() -> void:
	var cover_defs := DataLoader.load_covers()
	_cover_field = CoverField.new()
	_cover_field.name = "CoverField"
	_cover_field.setup(cover_defs)
	add_child(_cover_field)

	# Парк укрытий: +400 м по X от стрелковой дорожки.
	_cover_park = CoverPark.new()
	_cover_park.name = "CoverPark"
	_cover_park.park_center = Vector3(400.0, 0.0, 0.0)
	add_child(_cover_park)
	_cover_park.build(grid, _cover_field)

	# Дорожка дистанций: пять мишеней по оси +Z.
	_range_track = RangeTrack.new()
	_range_track.name = "RangeTrack"
	_range_track.own_position = Vector3.ZERO
	_range_track.grid = grid
	add_child(_range_track)
	_range_track.build(_make_range_target)

	# Одна мишень с РХБЗ — для проверки иммунитета (POLY-1.6).
	var immune := _range_track.target_named("E_650")
	if immune != null:
		immune.has_rhbz = true

	# Буря: одна, кочующая, пишет в smokeDensity.
	var storm_def := _cover_field.get_def("storm")
	if storm_def != null:
		_storm = StormField.new()
		_storm.name = "StormField"
		add_child(_storm)
		_storm.setup(storm_def, grid, Vector3(-900.0, 0.0, -500.0), 800.0, 200.0)

	# Радиация: тик 1 раз в секунду по всем отрядам.
	_radiation = RadiationSystem.new()
	_radiation.name = "RadiationSystem"
	_radiation.cover_field = _cover_field
	_radiation.storm_field = _storm
	add_child(_radiation)

	# Отряды получают ссылки на укрытия и бурю.
	for node in get_tree().get_nodes_in_group(SQUAD_GROUP):
		var squad := node as Squad
		if squad == null:
			continue
		squad.cover_field = _cover_field
		squad.storm_field = _storm
		if squad.combat_log == null:
			squad.combat_log = _combat_log

	# POLY-1: контроллер выбора знает про здания — курсор «можно войти».
	if _selection != null:
		_selection.cover_field = _cover_field

	print("POLY-1: %s" % _cover_park.summary())
	print("POLY-1: %s" % _range_track.summary())
	print("POLY-1: укрытий в реестре %d, типов %d" % [
		_cover_field.places.size(), _cover_field.definitions.size()])


## Фабрика мишени для дорожки: 5 бойцов, все с SG-71 (INF-3).
func _make_range_target(node_name: String, team: String) -> Squad:
	var soldiers := DataLoader.load_soldiers()
	var squads := DataLoader.load_squads()
	var weapons := DataLoader.load_weapons()
	var definition: Dictionary = squads.get(dummy_definition_id, {})
	if definition.is_empty():
		definition = squads.get(squad_definition_id, {})
	return _spawn_squad_from(definition, soldiers, node_name, team, weapons)


## Доступы для тестов/инспектора.
func get_cover_field() -> CoverField:
	return _cover_field


func get_cover_park() -> CoverPark:
	return _cover_park


func get_range_track() -> RangeTrack:
	return _range_track


func get_storm() -> StormField:
	return _storm


func get_radiation() -> RadiationSystem:
	return _radiation


## Спавн боевой пары INF-1: отделение игрока + вражеское отделение.
## Враг — та же модель отделения, но без ИИ (не стреляет, не двигается сам).
func _spawn_combat() -> void:
	var soldiers := DataLoader.load_soldiers()
	var squads := DataLoader.load_squads()
	var weapons := DataLoader.load_weapons()
	var targets := DataLoader.load_targets()

	_squad = _spawn_squad_from(squads.get(squad_definition_id, {}), soldiers,
		"squad_%s" % squad_definition_id, "player", weapons)

	# Вражеское отделение — INF-3: 5 бойцов, все с SG-71, смертные (HP-пул 25).
	_target = _spawn_squad_from(squads.get(dummy_definition_id, {}), soldiers,
		"target_enemy", "enemy", weapons)
	if _target != null:
		# Враг стоит на месте: без ИИ (INF-1 НЕ ДЕЛАЕТ ИИ противника).
		_target.relocate(Vector3(-6.0, 0.0, -40.0))
		_target.manual_target = null

	# Боевой директор: обнаружение → цель в кэше.
	_combat = CombatDirector.new()
	_combat.name = "CombatDirector"
	_combat.grid = grid
	add_child(_combat)
	if _squad != null:
		_combat.register_squad(_squad)
	if _target != null:
		_combat.register_squad(_target)

	# Косметика: трассеры + дульные вспышки (INF-1.5), пулы на MultiMesh.
	_tracer = TracerFx.new()
	_tracer.name = "TracerFx"
	add_child(_tracer)

	_muzzle = MuzzleFlashFx.new()
	_muzzle.name = "MuzzleFlashFx"
	add_child(_muzzle)

	if _squad != null:
		_squad.tracer_fx = _tracer
		_squad.muzzle_fx = _muzzle
		# Лог по умолчанию ВЫКЛ (перф-прогоны). Включается в инспекторе (F4).
		_squad.combat_log = _combat_log
		_squad.verbose_combat_log = false
	if _target != null:
		_target.tracer_fx = _tracer
		_target.muzzle_fx = _muzzle
		_target.combat_log = _combat_log
		_target.verbose_combat_log = false

	# Анимация прицела при приказе атаки (M2.6).
	_aim_fx = AimFx.new()
	_aim_fx.name = "AimFx"
	add_child(_aim_fx)
	if _selection != null:
		_selection.aim_fx = _aim_fx

	# Точка пополнения БК (M2.3) — из data/structures.json.
	_spawn_supply()

	if _los_overlay != null:
		_los_overlay.squad = _squad


func _spawn_squad_from(
		definition: Dictionary,
		soldier_pool: Dictionary,
		node_name: String,
		team: String,
		weapons: Dictionary
	) -> Squad:
	if definition.is_empty():
		push_error("TestPolygon: нет данных отделения '%s'" % node_name)
		return null
	var squad := Squad.new()
	squad.name = node_name
	var parent: Node = _squad_root if _squad_root != null else self
	parent.add_child(squad)
	squad.grid = grid
	squad.team = team
	squad.setup(definition, soldier_pool)

	# INF-1: группы оружия собираются из ОРУЖИЯ БОЙЦОВ отделения.
	# Одно оружие = одна группа; в INF-1 активна только rifles (SG-71).
	var weapon_defs: Array = []
	var seen: Dictionary = {}
	for soldier_def in squad.soldier_defs:
		var raw: Variant = (soldier_def as Dictionary).get("weapons", [])
		if typeof(raw) != TYPE_ARRAY:
			continue
		for entry in raw:
			var id := str(entry)
			if id.is_empty() or seen.has(id):
				continue
			seen[id] = true
			if weapons.has(id):
				weapon_defs.append(weapons[id])
	squad.setup_weapon_groups(weapon_defs)
	squad.unit_kind = str(definition.get("unit_kind", "infantry"))
	squad.add_to_group(SQUAD_GROUP)

	var group_names: Array[String] = []
	for key in squad.weapon_groups.keys():
		group_names.append(str(key))
	print("TestPolygon: заспавнено '%s' (%d бойцов, групп оружия %d: %s, стрелков SG-71: %d)" % [
		squad.squad_id, squad.soldier_count(), squad.weapon_groups.size(),
		", ".join(group_names), squad.get_rifle_count()
	])
	return squad


## Строение снабжения (M2.3): supply-куб у базы. Числа — из data/structures.json.
func _spawn_supply() -> void:
	var structures := DataLoader.load_structures()
	var definition: Dictionary = structures.get(supply_definition_id, {})
	if definition.is_empty():
		push_warning("TestPolygon: нет строительства '%s' в data/structures.json"
			% supply_definition_id)
		return
	var supply := SupplyPoint.new()
	supply.name = "SupplyDepot"
	# Ставим рядом с базой-кубом у края карты.
	supply.position = Vector3(-14.0, 0.0, -62.0)
	supply.apply_config(definition)
	supply.add_to_group(SUPPLY_GROUP)
	add_child(supply)

	# Визуальный placeholder: небольшой ящик.
	var mesh := BoxMesh.new()
	mesh.size = Vector3(4.0, 2.0, 4.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.46, 0.44, 0.34)
	mesh.material = material
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	mesh_instance.mesh = mesh
	supply.add_child(mesh_instance)
	print("TestPolygon: строение снабжения '%s' (радиус %.1f м, %.0f патр/с)" % [
		supply.structure_id, supply.supply_radius, supply.ammo_per_second
	])


func _bind_panel() -> void:
	if _squad_panel == null:
		push_warning("TestPolygon: узел SquadPanel не найден")
		return
	if _selection != null:
		_selection.squad_selected.connect(_on_squad_selected)
	_squad_panel.set_squad(null)


func _on_squad_selected(squad: Squad) -> void:
	if _squad_panel != null:
		_squad_panel.set_squad(squad)
	# INF-1: инспектор боя и нижняя панель следуют за выбранным отрядом.
	if _inspector != null:
		_inspector.set_squad(squad if squad != null else _squad)
	# INF-3 UI: правая панель действий.
	if _action_panel != null:
		_action_panel.set_squad(squad)
	if _roster_bar != null:
		# null → панель скрывается (видна только при выбранном отряде).
		_roster_bar.set_squad(squad)


## INF-3 UI: изменился состав группы выделенных отрядов.
## Один отряд → плитки бойцов; несколько → плитки отрядов.
func _on_selection_group_changed(list: Array[Squad]) -> void:
	if _roster_bar == null:
		return
	if list.size() > 1:
		_roster_bar.set_squads(list)
		# Панель действий работает с главным отрядом группы.
		if _action_panel != null:
			_action_panel.set_squad(list[0])
	else:
		_roster_bar.set_squad(list[0] if not list.is_empty() else null)


## INF-1.6: окно алгоритма стрельбы (F4).
func _build_inspector() -> void:
	_inspector = CombatInspector.new()
	_inspector.name = "CombatInspector"
	add_child(_inspector)
	_inspector.set_squad(_squad)


## INF-1 UI: линия «свой отряд → враг» при наведении (белая/красная + дистанция).
func _build_target_line() -> void:
	_target_line = TargetLine.new()
	_target_line.name = "TargetLine"
	_target_line.selection = _selection
	_target_line.grid = grid
	add_child(_target_line)


## INF-1 UI: нижняя панель — состав отряда и счётчики БК с анимацией.
func _build_roster_bar() -> void:
	_roster_bar = SquadRosterBar.new()
	_roster_bar.name = "SquadRosterBar"
	# Имена оружия берём из данных, а не из кода.
	var weapons := DataLoader.load_weapons()
	var names: Dictionary = {}
	for weapon_id in weapons.keys():
		var definition: Variant = weapons[weapon_id]
		if typeof(definition) == TYPE_DICTIONARY:
			names[weapon_id] = str((definition as Dictionary).get("name", weapon_id))
	_roster_bar.weapon_names = names
	# INF-3 UI: контроллер нужен для клика по плитке отряда в режиме группы.
	_roster_bar.selection = _selection
	add_child(_roster_bar)
	# По просьбе автора: панель появляется ТОЛЬКО при выборе отряда.
	_roster_bar.set_squad(null)
	# Мультивыбор рамкой → плитки отрядов вместо бойцов.
	if _selection != null:
		_selection.selection_group_changed.connect(_on_selection_group_changed)


## INF-3 UI: правая панель особых действий (окапывание, режим пулемёта, стоп).
func _build_action_panel() -> void:
	_action_panel = SquadActionPanel.new()
	_action_panel.name = "SquadActionPanel"
	add_child(_action_panel)
	_action_panel.set_squad(null)


func _toggle_grid_overlay() -> void:
	if _grid_overlay == null:
		return
	if _grid_overlay.toggle():
		_grid_overlay.rebuild()
	_update_status()








func _update_status() -> void:
	if _hud == null:
		return
	var parts: Array[String] = []
	if _grid_overlay != null and _grid_overlay.visible:
		parts.append("сетка ВКЛ (F3)")
	else:
		parts.append("сетка ВЫКЛ (F3)")
	if _alt_overlay != null and _alt_overlay.is_active():
		parts.append("ALT: круг ЛОС + маршруты")
	else:
		parts.append("Alt — разведка (круг ЛОС + маршруты)")
	if _squad != null and _squad.weapon != null:
		parts.append("режим огня: %s" % FirePolicy.label(_squad.fire_mode))
	_hud.set_status(" · ".join(parts))
