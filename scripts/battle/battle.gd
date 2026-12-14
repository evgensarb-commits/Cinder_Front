extends Node3D
## Бой (MAP-1): рельеф + FreeCameraRig + HUD (UI-2, отдельная сцена).
## PERF-1: 3D рендерится в SubViewport (внутреннее разрешение = render_scale),
## HUD и пост-обработка — в root viewport в полном разрешении.
## Внутреннее меню (пауза) и журнал живут в BattleHUD.

@onready var view_layer: CanvasLayer = $ViewLayer
@onready var view_container: SubViewportContainer = $ViewLayer/ViewportContainer
@onready var viewport: SubViewport = $ViewLayer/ViewportContainer/Viewport
@onready var world_env: WorldEnvironment = $ViewLayer/ViewportContainer/Viewport/WorldEnvironment
@onready var terrain: Node3D = $ViewLayer/ViewportContainer/Viewport/Terrain
@onready var camera: Camera3D = $ViewLayer/ViewportContainer/Viewport/RTSCamera
@onready var sun: DirectionalLight3D = $ViewLayer/ViewportContainer/Viewport/Sun
@onready var fill_light: DirectionalLight3D = $ViewLayer/ViewportContainer/Viewport/FillLight
@onready var hud: BattleHUD = $HUD

var _camera_rig: FreeCameraRig = null
var _far_ground: MeshInstance3D = null


func _ready() -> void:
	sun.rotation_degrees = Vector3(-38.0, 40.0, 0.0)
	fill_light.rotation_degrees = Vector3(-30.0, 130.0, 0.0)
	_apply_render_scale()

	var map_dir := MapSelection.selected_map_dir
	if map_dir == "" or not FileAccess.file_exists(map_dir.path_join("map_meta.json")):
		map_dir = _find_first_map()
	if map_dir == "":
		push_warning("Battle: карты не найдены в res://maps/")
		return
	terrain.load_map(map_dir)

	# Камера: фокус на центре карты.
	# FreeCameraRig уже прошла _ready(), поэтому её приватное состояние
	# выставляем явно и применяем трансформ через call("_apply_transform")
	# (публичного метода в free_camera.gd нет, а менять камеру в PERF-1 нельзя).
	var center := Vector3(terrain.map_size * 0.5, 0.0, terrain.map_size * 0.5)
	center.y = terrain.height_at(center.x, center.z)

	_camera_rig = camera as FreeCameraRig
	if _camera_rig != null:
		_camera_rig.map_rect = Rect2(0.0, 0.0, terrain.map_size, terrain.map_size)
		_camera_rig.start_focus = center
		_camera_rig.start_distance = 700.0
		_camera_rig.start_pitch_deg = 18.0
		_camera_rig.start_yaw_deg = 0.0
		_camera_rig.set("_focus", center)
		_camera_rig.set("_distance", 700.0)
		_camera_rig.set("_target_distance", 700.0)
		_camera_rig.set("_pitch", deg_to_rad(18.0))
		_camera_rig.set("_yaw", 0.0)
		_camera_rig.set("_max_boom_length", 700.0)
		_camera_rig.set("_smoothed_boom", 700.0)
		_camera_rig.call("_apply_transform")
		_camera_rig.make_current()

	_apply_video_settings()
	_add_far_ground()

	if hud != null:
		var meta_dict: Dictionary = MapMeta.load_meta(map_dir)
		var map_name := String(meta_dict.get("name", "—"))
		# FLAT-1: у нового Terrain нет size_m/map_dir (только map_size),
		# поэтому в setup передаём null и досылаем поля явно.
		hud.setup(map_name, null)
		hud.set("_map_size", terrain.map_size)
		var minimap = hud.get("_minimap")
		if minimap != null:
			var thumb_path := map_dir.path_join("thumb.png")
			if ResourceLoader.exists(thumb_path):
				var tex = load(thumb_path)
				if tex is Texture2D:
					minimap.texture = tex
		# HUD живёт в root viewport, а камера — в SubViewport; подставляем явно
		# (нужно для маркера камеры на миникарте).
		hud.set("_camera", camera)


## PERF-1: внутреннее разрешение 3D = render_scale из Settings.
## 3D живёт в SubViewportContainer со stretch_shrink (целое 1..4), а HUD и
## пост-обработка — в root viewport в полном разрешении. Viewport.scaling_3d_scale
## не используется: в gl_compatibility/ANGLE он даёт +35…42 мс/кадр.
func _apply_render_scale() -> void:
	var scale := 1.0
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		scale = float(settings.render_scale)
	# FLAT-1: рендер в полном разрешении по умолчанию (render_scale = 1.0 → shrink 1).
	# Настройка render_scale остаётся для очень слабого железа:
	# 1.0 → 1; 0.5 → 2; 0.25 → 4; 0.4 → 3 (≈0.33); 0.75 → 1.
	var shrink := clampi(int(round(1.0 / maxf(scale, 0.25))), 1, 4)
	view_container.stretch_shrink = shrink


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


## PERF-1, шаг 5: дешёвый дальний грунт за краем карты (вайб бесконечной
## пустоши). Один плоский plane 16×16 км, unshaded, текстура 4×4 (градиент),
## без освещения и без normal-map — стоимость только филлрейт.
func _add_far_ground() -> void:
	if _far_ground != null and is_instance_valid(_far_ground):
		_far_ground.queue_free()
	var plane := PlaneMesh.new()
	plane.size = Vector2(16000.0, 16000.0)
	plane.subdivide_width = 0
	plane.subdivide_depth = 0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _make_far_ground_texture()
	mat.uv1_scale = Vector3(240.0, 240.0, 1.0)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_far_ground = MeshInstance3D.new()
	_far_ground.name = "FarGround"
	_far_ground.mesh = plane
	_far_ground.material_override = mat
	_far_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_far_ground.position = Vector3(terrain.map_size * 0.5, -0.6, terrain.map_size * 0.5)
	_far_ground.extra_cull_margin = 0.0
	viewport.add_child(_far_ground)


## Низкое разрешение 4×4: пыльно-жёлтый градиент + слабый шум (без картинок).
func _make_far_ground_texture() -> ImageTexture:
	var size := 4
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	var base := Color(0.42, 0.39, 0.30, 1.0)
	for y in size:
		for x in size:
			var n := 0.94 + 0.06 * float((x * 3 + y * 5) % 7) / 6.0
			img.set_pixel(x, y, Color(base.r * n, base.g * n, base.b * n, 1.0))
	return ImageTexture.create_from_image(img)


func _find_first_map() -> String:
	var dirs := DirAccess.get_directories_at("res://maps")
	dirs.sort()
	for dir_name in dirs:
		var path := "res://maps".path_join(dir_name)
		if FileAccess.file_exists(path.path_join("map_meta.json")):
			return path
	return ""
