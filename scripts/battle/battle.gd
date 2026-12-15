extends Node3D
## Бой (MAP-1): рельеф + FreeCameraRig + HUD (UI-2, отдельная сцена).
## POST-BLIT: 3D-мир целиком рендерится в SubViewport (WorldViewport),
## а в главный viewport он попадает блитом через PostRect (CanvasLayer 5)
## с шейдером post_process_blit.gdshader (uniform viewport_texture, БЕЗ
## hint_screen_texture). UI (HUD, CanvasLayer 10) рисуется ПОВЕРХ поста и
## постом не затрагивается. Внутреннее меню (пауза) и журнал живут в BattleHUD.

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
	if map_dir == "":
		push_warning("Battle: карты не найдены в res://maps/")
		return
	terrain.load_map(map_dir)

	# Камера: фокус на центре карты. Публичный API FreeCameraRig (place_focus)
	# вместо прежней записи приватных полей и вызова _apply_transform().
	var center := Vector3(terrain.map_size * 0.5, 0.0, terrain.map_size * 0.5)
	center.y = terrain.height_at(center.x, center.z)

	_camera_rig = camera as FreeCameraRig
	if _camera_rig != null:
		_camera_rig.map_rect = Rect2(0.0, 0.0, terrain.map_size, terrain.map_size)
		_camera_rig.place_focus(center, 700.0, 0.0, 18.0)
		_camera_rig.make_current()

	_apply_video_settings()

	# POST-BLIT: привязываем текстуру мира к шейдеру один раз (ресурс стабилен).
	if post_rect != null:
		post_rect.call("bind_viewport", world_viewport.get_texture())

	if hud != null:
		var meta_dict: Dictionary = MapMeta.load_meta(map_dir)
		var map_name := String(meta_dict.get("name", "—"))
		# CLEAN-1/FLAT-1: у Terrain есть только map_size; путь карты известен
		# здесь, поэтому HUD получает его параметром (без чтения полей Terrain).
		hud.setup(map_name, terrain.map_size, map_dir)
		# Камера боя живёт в WorldViewport (не в root viewport) — передаём явно.
		hud.set_camera(camera)

	# CPU-GPU-SPLIT: аддитивные dev-флаги диагностики (дефолт — ничего не делает).
	_apply_dev_flags()

	# UI-4: вызов подкреплений — тестовый отряд для выделения и проверки UI.
	_setup_reinforcements()


## UI-4: контроллер «ВЫЗОВ ПОДКРЕПЛЕНИЙ» (пауза → круг под курсором → ЛКМ →
## дружественный тестовый отряд squad_nsr_rifle). Данные — из data/*.json.
func _setup_reinforcements() -> void:
	if hud == null or camera == null or world_viewport == null:
		return
	_reinforcements = ReinforcementController.new()
	_reinforcements.name = "Reinforcements"
	add_child(_reinforcements)
	_reinforcements.setup(self, camera, world_viewport, hud, terrain.map_size)
	hud.set_reinforcement_controller(_reinforcements)


## UI-4: перерисовать мир вне движения камеры (круг под курсором, спавн/выделение
## отряда). При включённом throttle — UPDATE_ONCE; при выключенном мир и так
## UPDATE_ALWAYS. Работает и на паузе (рендер не останавливается).
func request_world_redraw() -> void:
	if world_viewport == null or DevFlags.no_world():
		return
	if _throttle_enabled():
		world_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## CPU-GPU-SPLIT + PERF-60-AUDIT + PERF-4: аддитивные dev-флаги диагностики.
## Дефолт: WORLD_THROTTLE включён (Settings.world_throttle=true), остальные
## флаги выключены — поведение = c08900d + throttle. Все действия выполняются
## ПОСЛЕ place_focus и привязки поста; камера стоит на стартовой позиции.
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

	# --- PERF-4: WORLD_THROTTLE по умолчанию ON (Settings.world_throttle) ---
	# Мир (WorldViewport) перерисовывается только при движении камеры
	# (сигнал FreeCameraRig.view_changed, порог 2 см / 0.03°). В покое FPS ~40
	# вместо ~28. Dev-флаг CINDER_NO_THROTTLE / --no-throttle принудительно
	# выключает throttle (UPDATE_ALWAYS, поведение c08900d) для замеров.
	if world_viewport != null and not DevFlags.no_world():
		if _throttle_enabled():
			if _camera_rig != null and not _camera_rig.view_changed.is_connected(_on_camera_view_changed):
				_camera_rig.view_changed.connect(_on_camera_view_changed)
			# Стартовый кадр: UPDATE_ALWAYS на первый кадр, затем UPDATE_ONCE.
			# Так пост-блит гарантированно читает уже отрендеренную текстуру
			# (иначе возможен чёрный стартовый кадр).
			world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			_arm_throttle_after_first_frame()
			applied.append("world_throttle=ON(UPDATE_ONCE)")
		else:
			world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			applied.append("world_throttle=OFF(UPDATE_ALWAYS)")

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


## PERF-4: WORLD_THROTTLE — мир перерисовывается только при изменении вида
## камеры (сигнал FreeCameraRig.view_changed, порог 2 см / 0.03°). В покое
## WorldViewport не рендерится, но кадр остаётся видимым (последний).
func _on_camera_view_changed() -> void:
	if _throttle_enabled() and not DevFlags.no_world() and world_viewport != null:
		world_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## PERF-4: throttle включён, если Settings.world_throttle (дефолт true) и не
## задан force-off dev-флаг CINDER_NO_THROTTLE / --no-throttle.
func _throttle_enabled() -> bool:
	if DevFlags.no_throttle():
		return false
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		return bool(settings.world_throttle)
	return true


## PERF-4: стартовый кадр рисуем в UPDATE_ALWAYS (мир гарантированно виден
## в первом кадре — не чёрный старт), затем переводим WorldViewport в
## UPDATE_ONCE (throttle). Вызывается из _apply_dev_flags() в _ready.
## Ждём process_frame (а не frame_post_draw): сигнал process_frame работает
## и в headless, поэтому режим ONCE выставляется в любом запуске.
func _arm_throttle_after_first_frame() -> void:
	await get_tree().process_frame
	if not is_inside_tree() or world_viewport == null:
		return
	if _throttle_enabled() and not DevFlags.no_world():
		world_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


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
