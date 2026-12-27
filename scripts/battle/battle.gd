extends Node3D
## Бой (MAP-1): рельеф + FreeCameraRig + HUD (UI-2, отдельная сцена).
## POST-BLIT: 3D-мир целиком рендерится в SubViewport (WorldViewport),
## а в главный viewport он попадает блитом через PostRect (CanvasLayer 5)
## с шейдером post_process_blit.gdshader (uniform viewport_texture, БЕЗ
## hint_screen_texture). UI (HUD, CanvasLayer 10) рисуется ПОВЕРХ поста и
## постом не затрагивается. Внутреннее меню (пауза) и журнал живут в BattleHUD.
## Сглаживание 3D-мира (MSAA/TAA) — Settings.anti_aliasing, применяется
## к WorldViewport через Settings.apply_viewport_aa().

@onready var world_viewport: SubViewport = $WorldViewport
@onready var world_env: WorldEnvironment = $WorldViewport/WorldEnvironment
@onready var terrain: Node3D = $WorldViewport/Terrain
@onready var camera: Camera3D = $WorldViewport/RTSCamera
@onready var sun: DirectionalLight3D = $WorldViewport/Sun
@onready var fill_light: DirectionalLight3D = $WorldViewport/FillLight
@onready var post_rect: ColorRect = $PostLayer/PostRect
@onready var hud: BattleHUD = $HUD

var _camera_rig: FreeCameraRig = null
var _global_post_was_visible := true
## UI-4: «ВЫЗОВ ПОДКРЕПЛЕНИЙ» — тестовый дружественный отряд (выделение/UI).
var _reinforcements: ReinforcementController = null
## R1: директор боя — реестр отрядов, раздаёт каждому tick_fire и владеет ShotFx.
var _combat_director: CombatDirector = null
## Юнит-1: сетка карты (пути с клиренсом круга отделения, blockMove).
var _grid: GridData = null
## Юнит-1: стены-заглушки на карте (размечают сетку).
var _test_walls: TestWalls = null
## КРАЯ КАРТЫ: полосы своего и вражеского края на земле (только рисунок).
var _map_edges: MapEdges = null
## КАМ-СТАРТ: стартовый вид камеры — ОДИН для всех карт (как на большой 2000×2000:
## центр карты, дистанция 700 м, наклон 18°, yaw 0°). Дистанция масштабируется
## внутри FreeCameraRig.place_focus (startup_distance_scale), поэтому она не
## зависит от размера карты.
const CAM_START_DISTANCE := 700.0
const CAM_START_YAW := 0.0
const CAM_START_PITCH := 18.0


func _ready() -> void:
	sun.rotation_degrees = Vector3(-38.0, 40.0, 0.0)
	fill_light.rotation_degrees = Vector3(-30.0, 130.0, 0.0)

	# Автолоад PostProcess (layer=100) — экранный пост для меню. В бою он не
	# нужен: пост идёт блитом SubViewport.texture ниже UI. Прячем и вернём при
	# выходе из боя (см. _exit_tree).
	_disable_global_post()

	# Размер WorldViewport следит за окном (render_scale из Settings, дефолт 1.0).
	_apply_render_scale()
	# get_viewport() == get_window() (корневой Window — это Viewport), поэтому
	# подписываемся один раз на size_changed окна.
	get_window().size_changed.connect(_apply_render_scale)

	var map_dir := MapSelection.selected_map_dir
	if map_dir == "" or not FileAccess.file_exists(map_dir.path_join("map_meta.json")):
		map_dir = _find_first_map()
	if map_dir != "":
		terrain.load_map(map_dir)
	else:
		push_warning("Battle: карты не найдены в res://maps/ — размер карты берём из сетки")

	# Размер карты: из рельефа (карта загружена выше); для случая «карты нет» —
	# из сетки (см. ниже).
	var map_size := float(terrain.map_size)

	# Юнит-1: сетка и стены-заглушки существуют ВСЕГДА — в том числе когда
	# карта не найдена. Сетка строится ПО РАЗМЕРУ ТЕКУЩЕЙ КАРТЫ (клетка 1 м):
	# иначе на карте 500×500 сетка 2000×2000 из data/grid.json уходила бы далеко
	# за край карты, и её клетки вне карты считались бы проходимыми.
	_setup_grid_and_walls(map_size, map_dir)

	if map_dir == "" and _grid != null:
		map_size = float(_grid.width) * _grid.cell_size

	# Камера: фокус на центре карты. Публичный API FreeCameraRig (place_focus)
	# вместо прежней записи приватных полей и вызова _apply_transform().
	# КАМ-СТАРТ (фикс «на маленькой карте старт у стенок»): старт ОДИНАКОВ по доле
	# карты для любой карты — центр карты (0.5 × map_size по X и Z), дистанция
	# 700 м и наклон 18°, как на большой 2000×2000 (там это центр 1000,1000).
	# map_rect уже выставлен по размеру карты (строкой выше), поэтому clamp
	# place_focus не сдвигает центр, а дистанция 700 НЕ зависит от map_rect —
	# FreeCameraRig.place_focus только масштабирует её startup_distance_scale.
	var center := Vector3(map_size * 0.5, 0.0, map_size * 0.5)
	center.y = terrain.height_at(center.x, center.z)

	_camera_rig = camera as FreeCameraRig
	if _camera_rig != null:
		_camera_rig.map_rect = Rect2(0.0, 0.0, map_size, map_size)
		_camera_rig.place_focus(center, CAM_START_DISTANCE, CAM_START_YAW, CAM_START_PITCH)
		_camera_rig.make_current()
		# Фактический старт камеры — в лог (проверка «как на большой карте»):
		# фокус, дистанция после масштаба startup_distance_scale и наклон.
		print("Battle: старт камеры — карта %.0f м, фокус (%.1f, %.1f, %.1f), дистанция %.1f м (запрошено %.1f), наклон %.1f°, yaw %.1f°" % [
			map_size, _camera_rig.get_focus_position().x, _camera_rig.get_focus_position().y,
			_camera_rig.get_focus_position().z, _camera_rig.get_distance(),
			CAM_START_DISTANCE, CAM_START_PITCH, CAM_START_YAW])

	_apply_video_settings()
	# Сглаживание 3D-мира (MSAA/TAA) из Settings.anti_aliasing — после setup
	# сцены; dev-флаги ниже (subview_low) могут отключить его для диагностики.
	Settings.apply_viewport_aa(world_viewport)

	# POST-BLIT: привязываем текстуру мира к шейдеру один раз (ресурс стабилен).
	if post_rect != null:
		post_rect.call("bind_viewport", world_viewport.get_texture())

	if hud != null:
		var map_name := "—"
		if map_dir != "":
			map_name = String(MapMeta.load_meta(map_dir).get("name", "—"))
		# CLEAN-1/FLAT-1: у Terrain есть только map_size; путь карты известен
		# здесь, поэтому HUD получает его параметром (без чтения полей Terrain).
		hud.setup(map_name, map_size, map_dir)
		# Камера боя живёт в WorldViewport (не в root viewport) — передаём явно.
		hud.set_camera(camera)

	# CPU-GPU-SPLIT: аддитивные dev-флаги диагностики (дефолт — ничего не делает).
	_apply_dev_flags()

	# UI-4: вызов подкреплений — тестовый отряд для выделения и проверки UI.
	_setup_reinforcements()

	# R1: директор боя ПОСЛЕ подкреплений — он получает сетку и вьюпорт мира,
	# а контроллер подкреплений — ссылку на директора (регистрация отрядов).
	_setup_combat_director()


## R1: директор боя. Единственная логика — раздать отрядам врагов и продвинуть
## tick_fire; визуал (ShotFx) директор создаёт сам в дочернем узле world_viewport.
func _setup_combat_director() -> void:
	_combat_director = CombatDirector.new()
	_combat_director.name = "CombatDirector"
	_combat_director.set_world_viewport(world_viewport)
	# R1: сетка нужна отрядам для видимости (blockSight); отряды без своей
	# сетки получают её от директора при регистрации.
	_combat_director.set_grid(_grid)
	add_child(_combat_director)
	if _reinforcements != null:
		_reinforcements.set_combat_director(_combat_director)
	print("R1: CombatDirector готов (сетка %s, вьюпорт %s)" % [
		"есть" if _grid != null else "нет",
		"есть" if world_viewport != null else "нет"])


## Юнит-1: сетка карты + стены-заглушки + разметка сетки по узлам группы
## "grid_obstacles". Работает и без карты.
##
## map_size — сторона ТЕКУЩЕЙ карты, м. Клетка остаётся 1 м (cell_size из
## data/grid.json), поэтому размер сетки в клетках = размер карты в метрах:
## на 2000×2000 это прежние 2000×2000, на 500×500 — 500×500. Данные
## (data/grid.json) не трогаются: они задают шаг и origin, а размер карты —
## свойство карты, а не сетки.
##
## map_dir — папка загруженной карты: стены теперь данные карты (map.json в этой
## папке), поэтому строитель стен получает путь до входа в дерево (его _ready
## строит стены сразу).
func _setup_grid_and_walls(map_size: float, map_dir: String) -> void:
	_grid = GridData.new()
	var config := DataLoader.load_grid_config()
	if not config.is_empty():
		_grid.apply_config(config)
	var cell := maxf(_grid.cell_size, 0.001)
	var side := maxi(int(round(map_size / cell)), 1)
	_grid.width = side
	_grid.height = side

	# Стены живут в мире боя (внутри WorldViewport), чтобы попадать в кадр.
	# Геометрия стен — данные карты (map.json), поэтому путь к карте задаётся ДО
	# входа узла в дерево: его _ready строит стены по этой папке.
	_test_walls = TestWalls.new()
	_test_walls.name = "TestWalls"
	_test_walls.map_dir = map_dir
	world_viewport.add_child(_test_walls)
	# _ready дочернего узла уже построил стены; вызов идемпотентен.
	_test_walls.build()

	# КРАЯ КАРТЫ: полосы своего (красно-чёрные) и вражеского (сине-белые) края на
	# земле. Стороны — данные карты (own_edge_side / enemy_edge_side в map.json),
	# размер — размер карты. Только рисунок: сетку не размечает, физики нет.
	_map_edges = MapEdges.new()
	_map_edges.name = "MapEdges"
	_map_edges.map_dir = map_dir
	_map_edges.map_size = map_size
	world_viewport.add_child(_map_edges)
	# _ready дочернего узла уже построил полосы; вызов идемпотентен.
	_map_edges.build()

	# Разметка по группе "grid_obstacles". Стены дополнительно
	# размечаются напрямую: узлы созданы кодом, и на момент разметки они могут
	# быть ещё не проиндексированы в группе. Двойная разметка идемпотентна —
	# те же клетки получают то же значение.
	var stamped: Array[Node] = []
	for node in get_tree().get_nodes_in_group("grid_obstacles"):
		var obstacle := node as GridObstacle
		if obstacle == null:
			continue
		obstacle.stamp_grid(_grid)
		if not stamped.has(obstacle):
			stamped.append(obstacle)
	for child in _test_walls.get_children():
		var wall := child as GridObstacle
		if wall == null:
			continue
		wall.stamp_grid(_grid)
		if not stamped.has(wall):
			stamped.append(wall)
	print("Юнит-1: %s; объектов размечено: %d" % [_grid.summary(), stamped.size()])
	print("Battle: карта '%s' — %.0f×%.0f м (size_m), сетка %d×%d клеток по %.2f м" % [
		MapSelection.selected_map_dir if MapSelection.selected_map_dir != "" else "первая в res://maps",
		map_size, map_size, _grid.width, _grid.height, _grid.cell_size])


## UI-4: контроллер «ВЫЗОВ ПОДКРЕПЛЕНИЙ» (пауза → круг под курсором → ЛКМ →
## дружественное отделение squad_nsr_rifle). Данные — из data/*.json.
## Юнит-1: контроллер получает СЕТКУ карты — по ней отряд обходит препятствия.
func _setup_reinforcements() -> void:
	if hud == null or camera == null or world_viewport == null:
		return
	_reinforcements = ReinforcementController.new()
	_reinforcements.name = "Reinforcements"
	add_child(_reinforcements)
	_reinforcements.setup(self, camera, world_viewport, hud, _map_extent(), _grid)
	hud.set_reinforcement_controller(_reinforcements)


## Юнит-1: размер карты для спавна/границ — из рельефа, а если карты нет,
## из сетки. ВАЖНО: не max() — иначе при карте меньше сетки отряд можно было бы
## поставить за краем размеченной области, и приказы бы отклонялись.
func _map_extent() -> float:
	var map_dir := MapSelection.selected_map_dir
	if map_dir != "" and FileAccess.file_exists(map_dir.path_join("map_meta.json")):
		return float(terrain.map_size)
	if _grid != null:
		return float(_grid.width) * _grid.cell_size
	return float(terrain.map_size)


## UI-4: мир рисуется КАЖДЫЙ кадр (render_target_update_mode = UPDATE_ALWAYS),
## отдельная перерисовка не нужна. Метод оставлен как безопасный no-op: его
## вызывают контроллер подкреплений и HUD.
func request_world_redraw() -> void:
	pass


## CPU-GPU-SPLIT + PERF-60-AUDIT + PERF-4: аддитивные dev-флаги диагностики.
## Дефолт: ничего не делает — поведение как в обычной игре. Все действия
## выполняются ПОСЛЕ place_focus и привязки поста; камера стоит на стартовой
## позиции.
func _apply_dev_flags() -> void:
	# --- CPU-GPU-SPLIT (существующие) ---
	if DevFlags.no_world() and world_viewport != null:
		world_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if DevFlags.no_hud() and hud != null:
		hud.visible = false

	# --- PERF-60-AUDIT: окно / vsync / max_fps (только runtime, project.godot не трогаем) ---
	var win := get_window()
	var applied: Array[String] = []
	var skipped: Array[String] = []
	if DevFlags.exclusive() and win != null:
		win.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		applied.append("window.mode=EXCLUSIVE_FULLSCREEN")
	if DevFlags.borderless() and win != null:
		win.mode = Window.MODE_FULLSCREEN
		applied.append("window.mode=FULLSCREEN")
	# Предел кадров по умолчанию не задан (project.godot: без run/max_fps); 60 ставит только dev-флаг CINDER_MAXFPS60.
	if DevFlags.no_vsync():
		# У Window в 4.7.2 нет свойства vsync_mode — через DisplayServer.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		applied.append("vsync=DISABLED,max_fps=0")
	if DevFlags.maxfps60():
		Engine.max_fps = 60
		applied.append("max_fps=60")

	# --- PERF-60-AUDIT: SubViewport (low) ---
	if DevFlags.subview_low() and world_viewport != null:
		for pair in [
			["msaa_3d", Viewport.MSAA_DISABLED],
			["screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED],
			["use_debanding", false],
			["use_occlusion_culling", false],
			["use_hdr_2d", false],
		]:
			if _try_set(world_viewport, String(pair[0]), pair[1]):
				applied.append("world_viewport." + String(pair[0]))
			else:
				skipped.append("world_viewport." + String(pair[0]))
		# hdr_mode в Godot 4.7.2 отсутствует (есть use_hdr_2d) — фиксируем.
		if not _try_set(world_viewport, "hdr_mode", 0):
			skipped.append("world_viewport.hdr_mode(нет в 4.7.2)")

	# --- PERF-60-AUDIT: Environment / sky / lights ---
	var env: Environment = world_env.environment if world_env != null else null
	if DevFlags.env_off():
		if world_env != null:
			world_env.environment = null
			applied.append("environment=null")
	elif env != null and DevFlags.sky_off():
		# Копия Environment, чтобы не мутировать общий sub_resource сцены
		# (и не терять ссылку на исходный Sky при teardown).
		env = env.duplicate()
		world_env.environment = env
		env.sky = null
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.background_color = Color(0.68, 0.65, 0.57, 1.0)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
		env.glow_enabled = false
		applied.append("sky=null,BG_CLEAR_COLOR,ambient=DISABLED")
	if DevFlags.lights_off():
		if sun != null:
			sun.visible = false
		if fill_light != null:
			fill_light.visible = false
		applied.append("lights.visible=false")

	# --- PERF-60-AUDIT: terrain ---
	if DevFlags.terrain_off() and terrain != null:
		terrain.visible = false
		applied.append("terrain.visible=false")
	if DevFlags.terrain_tex_off() and terrain != null:
		var mi := terrain.get("_mesh_instance") as MeshInstance3D
		var tmat := mi.material_override as StandardMaterial3D if mi != null else null
		if tmat != null:
			tmat.albedo_texture = null
			tmat.albedo_color = Color(0.54, 0.50, 0.38, 1.0)
			applied.append("terrain.albedo_texture=null")
		else:
			skipped.append("terrain.albedo_texture(нет материала)")

	# --- PERF-4: мир рисуется каждый кадр (троттлинг перерисовки удалён) ---
	# Раньше мир перерисовывался только при движении камеры; отряд двигается и
	# анимируется, поэтому ограничение перерисовки убрано совсем. no_world()
	# остаётся.
	if world_viewport != null and not DevFlags.no_world():
		world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		applied.append("world=UPDATE_ALWAYS")

	print("P60_FLAGS applied=%s skipped=%s window_mode=%d vsync=%d max_fps=%d win=%s content_scale=%s/%d" % [
		str(applied), str(skipped), win.mode if win != null else -1,
		DisplayServer.window_get_vsync_mode(), Engine.max_fps,
		str(win.size) if win != null else "?",
		str(win.content_scale_size) if win != null else "?",
		win.content_scale_mode if win != null else -1])


## Безопасная установка свойства: true, если свойство есть и установлено.
func _try_set(obj: Object, prop: String, value: Variant) -> bool:
	if obj == null:
		return false
	for p in obj.get_property_list():
		if String(p["name"]) == prop:
			obj.set(prop, value)
			return true
	return false


func _exit_tree() -> void:
	# Возвращаем экранный пост меню (автолоад), если мы его прятали.
	if _global_post_was_visible:
		var global_post := get_node_or_null("/root/PostProcess")
		if global_post != null:
			global_post.visible = true


func _disable_global_post() -> void:
	var global_post := get_node_or_null("/root/PostProcess")
	if global_post == null:
		return
	_global_post_was_visible = global_post.visible
	global_post.visible = false


## POST-BLIT: размер 3D-вьюпорта = размер окна в ПИКСЕЛЯХ (× render_scale).
## render_scale = 1.0 по умолчанию (FLAT-1): мир рендерится в полном разрешении
## и блитится 1:1. Настройка остаётся для очень слабого железа.
## ВАЖНО: get_viewport().get_visible_rect() — это canvas-единицы (1152×648 при
## stretch canvas_items), а SubViewport.size — пиксели. Поэтому берём
## get_window().size (реальный размер окна в пикселях, в fullscreen 1920×1080).
func _apply_render_scale() -> void:
	var scale := 1.0
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		scale = float(settings.render_scale)
	scale = clampf(scale, 0.25, 1.0)
	var screen := Vector2(get_window().size)
	if screen.x < 16.0 or screen.y < 16.0:
		screen = Vector2(1920.0, 1080.0)
	world_viewport.size = Vector2i(
		maxi(int(round(screen.x * scale)), 16),
		maxi(int(round(screen.y * scale)), 16)
	)


## Ввод мыши (колесо/СКМ/движение) камера читает в _unhandled_input ВНУТРИ
## WorldViewport. SubViewport без SubViewportContainer события сам не получает —
## пробрасываем их вручную из _unhandled_input (после GUI: клики по кнопкам
## HUD камеру не дёргают). Клавиши (WASD/Shift/Q/E) читаются через глобальный
## Input и в пробросе не нуждаются.
func _unhandled_input(event: InputEvent) -> void:
	if world_viewport == null or get_tree().paused:
		return
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		world_viewport.push_input(event)


## PERF-1, шаг 4: тени и туман — НАСТРОЙКИ, а не «навсегда выключено».
## shadows:
##   "low"  (по умолчанию) — как в README: ограниченный набор кастеров +
##          blob-тени для пехоты. Directional shadow map НЕ включается:
##          на Intel HD 4400 сам shadow-pass стоит ~12.8 мс/кадр даже без
##          кастеров (замерено PERF-1). Юнитов пока нет — blob-тени
##          появятся вместе с ними; рельеф в low тени не пишет.
##   "high" — полные динамические тени: shadow map (4 сплита, 1500 м),
##          рельеф тоже кастер. Стоимость ~+13 мс на целевом железе.
##   "off"  — тени выключены полностью.
## fog: отдельный тумблер Settings.fog (по умолчанию выкл.).
## anti_aliasing: MSAA/TAA 3D-мира (Settings.apply_viewport_aa).
func _apply_video_settings() -> void:
	var shadows := "low"
	var fog := false
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		shadows = String(settings.shadows)
		fog = bool(settings.fog)

	var use_shadow_map := shadows == "high"
	sun.shadow_enabled = use_shadow_map
	if use_shadow_map:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 1500.0
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 250.0
	# FLAT-1: рельеф — один PlaneMesh; shaded (PER_PIXEL) он только при
	# shadows == "high" (см. Terrain._build), поэтому cast_shadow не нужен.

	var env: Environment = world_env.environment
	if env != null:
		env.fog_enabled = fog

	# Сглаживание 3D-мира (MSAA/TAA) — повторно на «Применить» из настроек.
	Settings.apply_viewport_aa(world_viewport)


## Убрано по отзыву: дальнего грунта за краем карты больше нет — карта
## обрывается, и за ней только пыльная дымка неба (см. sky_dunes.gdshader).


func _find_first_map() -> String:
	var dirs := DirAccess.get_directories_at("res://maps")
	dirs.sort()
	for dir_name in dirs:
		var path := "res://maps".path_join(dir_name)
		if FileAccess.file_exists(path.path_join("map_meta.json")):
			return path
	return ""
