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


## CPU-GPU-SPLIT: изоляция GPU-нагрузки. CINDER_NO_WORLD — мир не рендерится
## (PostRect блитит последний кадр, HUD и презентация целы); CINDER_NO_HUD —
## HUD скрыт (мир и пост целы). CINDER_NO_LOGIC инициализацию не трогает:
## камера уже стоит на месте (place_focus выше в _ready), no-op только в
## per-frame методах узлов (HUD/_process, FreeCameraRig/_process/_physics_process).
func _apply_dev_flags() -> void:
	if DevFlags.no_world() and world_viewport != null:
		world_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if DevFlags.no_hud() and hud != null:
		hud.visible = false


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
