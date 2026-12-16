extends Node
## Autoload Settings — пользовательские настройки Cinder Front.
## Читает/пишет settings.cfg и применяет масштаб рендера 3D и режим окна.
## Основной путь — res://settings.cfg (папка игры, в dev-режиме writable),
## при невозможности записи — fallback на user://settings.cfg.
## color_grading и film_grain обязательны по визиону и здесь не хранятся.

const FONT_MAIN := ""

const CONFIG_PATH_RES := "res://settings.cfg"
const CONFIG_PATH_USER := "user://settings.cfg"
## Псевдоним основного пути (совместимость со старым именем).
const CONFIG_PATH := CONFIG_PATH_RES

## Доступные разрешения окна (OptionButton «Разрешение» в настройках).
const RESOLUTIONS := [
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]
const WINDOW_WIDTH_DEFAULT := 1920
const WINDOW_HEIGHT_DEFAULT := 1080

const RENDER_SCALE_MIN := 0.25
const RENDER_SCALE_MAX := 1.0
const RENDER_SCALE_DEFAULT := 1.0
const SHADOWS_LOW := "low"
const SHADOWS_HIGH := "high"
const SHADOWS_OFF := "off"
const SHADOWS_DEFAULT := SHADOWS_LOW
## v14: режим нижнего UI. modern — новый (4 панели), legacy — раскладка v13.
const UI_MODE_MODERN := "modern"
const UI_MODE_LEGACY := "legacy"
const UI_MODE_DEFAULT := UI_MODE_MODERN

const PRESET_NAMES := ["potato", "low", "medium", "high", "ultra"]
const PRESETS := {
	"potato": {"render_scale": 0.25, "shadows": "off"},
	"low": {"render_scale": 0.4, "shadows": "low"},
	"medium": {"render_scale": 0.5, "shadows": "low"},
	"high": {"render_scale": 0.75, "shadows": "high"},
	"ultra": {"render_scale": 1.0, "shadows": "high"},
}

var render_scale: float = RENDER_SCALE_DEFAULT
var shadows: String = SHADOWS_DEFAULT
var fog: bool = false
var vignette: bool = false
var scanlines: bool = false
var chromatic: bool = false
var vertex_snap: bool = false
## PERF-4: WORLD_THROTTLE по умолчанию ВКЛ — мир (WorldViewport) перерисовывается
## только при движении камеры (в покое FPS ~40 вместо ~28). Тумблер — в настройках
## («Оптимизация мира (throttle)»). Dev-флаг CINDER_NO_THROTTLE / --no-throttle
## принудительно выключает throttle для замеров (см. battle.gd).
var world_throttle: bool = true
## Размер окна в оконном режиме (см. RESOLUTIONS).
var window_width: int = WINDOW_WIDTH_DEFAULT
var window_height: int = WINDOW_HEIGHT_DEFAULT
## Эксклюзивный полноэкранный режим (WINDOW_MODE_EXCLUSIVE_FULLSCREEN).
var exclusive_fullscreen: bool = false
## v14: "modern" (по умолчанию) или "legacy". Меняется live, сохраняется как
## остальные настройки; HUD слушает сигнал ui_mode_changed.
var ui_mode: String = UI_MODE_DEFAULT

signal ui_mode_changed(mode: String)


func _ready() -> void:
	load_settings()
	apply()


func _normalize_ui_mode(value: String) -> String:
	return UI_MODE_LEGACY if value == UI_MODE_LEGACY else UI_MODE_MODERN


## v14: переключение режима нижнего UI "на лету" (HUD слушает сигнал).
## Персист — как у остальных настроек: через save_settings() на «Применить».
func set_ui_mode(value: String) -> void:
	var normalized := _normalize_ui_mode(value)
	if normalized == ui_mode:
		return
	ui_mode = normalized
	ui_mode_changed.emit(ui_mode)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var loaded := false
	# Сначала настройки рядом с игрой (res://), затем fallback user://.
	for path in [CONFIG_PATH_RES, CONFIG_PATH_USER]:
		if cfg.load(path) == OK:
			loaded = true
			break
	if not loaded:
		return
	render_scale = clampf(
		float(cfg.get_value("video", "render_scale", RENDER_SCALE_DEFAULT)),
		RENDER_SCALE_MIN,
		RENDER_SCALE_MAX
	)
	shadows = _normalize_shadows(str(cfg.get_value("video", "shadows", SHADOWS_DEFAULT)))
	fog = bool(cfg.get_value("video", "fog", false))
	vignette = bool(cfg.get_value("video", "vignette", false))
	scanlines = bool(cfg.get_value("video", "scanlines", false))
	chromatic = bool(cfg.get_value("video", "chromatic", false))
	vertex_snap = bool(cfg.get_value("video", "vertex_snap", false))
	world_throttle = bool(cfg.get_value("video", "world_throttle", true))
	window_width = int(cfg.get_value("video", "window_width", WINDOW_WIDTH_DEFAULT))
	window_height = int(cfg.get_value("video", "window_height", WINDOW_HEIGHT_DEFAULT))
	exclusive_fullscreen = bool(cfg.get_value("video", "exclusive_fullscreen", false))
	ui_mode = _normalize_ui_mode(str(cfg.get_value("video", "ui_mode", UI_MODE_DEFAULT)))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("video", "shadows", shadows)
	cfg.set_value("video", "fog", fog)
	cfg.set_value("video", "vignette", vignette)
	cfg.set_value("video", "scanlines", scanlines)
	cfg.set_value("video", "chromatic", chromatic)
	cfg.set_value("video", "vertex_snap", vertex_snap)
	cfg.set_value("video", "world_throttle", world_throttle)
	cfg.set_value("video", "window_width", window_width)
	cfg.set_value("video", "window_height", window_height)
	cfg.set_value("video", "exclusive_fullscreen", exclusive_fullscreen)
	cfg.set_value("video", "ui_mode", ui_mode)
	# Основная запись — в папку игры; в экспортированной сборке res://
	# только для чтения, поэтому падаем на user:// без ошибки.
	if cfg.save(CONFIG_PATH_RES) != OK:
		cfg.save(CONFIG_PATH_USER)


func apply() -> void:
	_apply_window_mode()
	# PERF-1: Viewport.scaling_3d_scale < 1.0 в gl_compatibility/ANGLE на Intel HD
	# стоит +35…42 мс/кадр (замерено на минимальной сцене: 0.5 → 49.6 мс против
	# 7.3 мс при 1.0). Поэтому 3D-масштаб через scaling_3d_scale НЕ применяем,
	# а внутреннее разрешение 3D задаёт бой через SubViewport (stretch_shrink)
	# по render_scale; UI при этом остаётся в полном разрешении.
	var viewport := get_viewport()
	if viewport != null:
		viewport.scaling_3d_scale = 1.0
	# Автолоад PostProcess может инициализироваться позже — применяем отложенно.
	_apply_post_process.call_deferred()


## Применяет режим окна: оконный (с размером и центрированием) либо
## эксклюзивный fullscreen. В headless DisplayServer окно не трогаем.
func _apply_window_mode() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window_size := Vector2i(maxi(window_width, 320), maxi(window_height, 240))
	if exclusive_fullscreen:
		# На Windows размер выставляем до и после смены режима: при переходе
		# в эксклюзивный fullscreen система может сбросить размер окна.
		DisplayServer.window_set_size(window_size)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		DisplayServer.window_set_size(window_size)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(window_size)
	_center_window(window_size)


## Центрирует окно на текущем мониторе.
func _center_window(window_size: Vector2i) -> void:
	var screen := DisplayServer.window_get_current_screen()
	var screen_size := DisplayServer.screen_get_size(screen)
	var screen_pos := DisplayServer.screen_get_position(screen)
	DisplayServer.window_set_position(screen_pos + (screen_size - window_size) / 2)


func _apply_post_process() -> void:
	var post_process := get_node_or_null("/root/PostProcess")
	if post_process == null:
		return
	var target: Node = post_process
	if not target.has_method("apply_from_settings"):
		target = post_process.get_node_or_null("PostProcessRect")
	if target != null and target.has_method("apply_from_settings"):
		target.apply_from_settings(self)


func apply_preset(preset_name: String) -> bool:
	if not PRESETS.has(preset_name):
		return false
	var preset: Dictionary = PRESETS[preset_name]
	render_scale = float(preset["render_scale"])
	shadows = String(preset["shadows"])
	return true


func get_preset_names() -> Array:
	return PRESET_NAMES.duplicate()


func find_matching_preset() -> String:
	for preset_name in PRESET_NAMES:
		var preset: Dictionary = PRESETS[preset_name]
		if (
			is_equal_approx(float(preset["render_scale"]), render_scale)
			and String(preset["shadows"]) == shadows
		):
			return preset_name
	return ""


func _normalize_shadows(value: String) -> String:
	if value == SHADOWS_HIGH:
		return SHADOWS_HIGH
	if value == SHADOWS_OFF:
		return SHADOWS_OFF
	return SHADOWS_LOW
