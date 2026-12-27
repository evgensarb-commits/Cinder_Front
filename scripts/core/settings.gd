extends Node
## Autoload Settings — пользовательские настройки Cinder Front.
## Читает/пишет settings.cfg; применяет масштаб рендера 3D, режим окна и
## сглаживание 3D (MSAA/TAA). Рендерер (Forward+ / Compatibility) задаётся
## только при запуске игры — смена требует перезапуска (см. _apply_renderer).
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

## Рендерер нельзя сменить в работающей игре: метод задаётся при запуске
## (rendering/renderer/rendering_method или аргумент --rendering-method).
const RENDERER_FORWARD_PLUS := "forward_plus"
const RENDERER_COMPATIBILITY := "gl_compatibility"
## По просьбе автора по умолчанию — современный Forward+ (Vulkan).
const RENDERER_DEFAULT := RENDERER_FORWARD_PLUS

## Сглаживание 3D (пункты OptionButton «СГЛАЖИВАНИЕ»): MSAA 2×/4×/8× и TAA.
## AA_OFF — отдельное значение «Выкл», в список пунктов AA_ITEMS не входит.
const AA_ITEMS := ["msaa2", "msaa4", "msaa8", "taa"]
const AA_OFF := "off"
const AA_DEFAULT := "msaa4"

## renderer в пресетах — справочно: apply_preset() рендерер НЕ меняет (его
## смена требует перезапуска), find_matching_preset() renderer не сравнивает.
const PRESET_NAMES := ["potato", "low", "medium", "high", "ultra"]
const PRESETS := {
	"potato": {"render_scale": 0.25, "shadows": "off", "renderer": RENDERER_COMPATIBILITY, "anti_aliasing": AA_OFF},
	"low": {"render_scale": 0.4, "shadows": "low", "renderer": RENDERER_FORWARD_PLUS, "anti_aliasing": "msaa2"},
	"medium": {"render_scale": 0.5, "shadows": "low", "renderer": RENDERER_FORWARD_PLUS, "anti_aliasing": AA_DEFAULT},
	"high": {"render_scale": 0.75, "shadows": "high", "renderer": RENDERER_FORWARD_PLUS, "anti_aliasing": AA_DEFAULT},
	"ultra": {"render_scale": 1.0, "shadows": "high", "renderer": RENDERER_FORWARD_PLUS, "anti_aliasing": "msaa8"},
}

var render_scale: float = RENDER_SCALE_DEFAULT
var shadows: String = SHADOWS_DEFAULT
## Рендерер из настроек (применяется перезапуском игры).
var renderer: String = RENDERER_DEFAULT
## Сглаживание 3D: "msaa2" / "msaa4" / "msaa8" / "taa" / "off".
var anti_aliasing: String = AA_DEFAULT
var fog: bool = false
var vignette: bool = false
var scanlines: bool = false
var chromatic: bool = false
var vertex_snap: bool = false
## Размер окна в оконном режиме (см. RESOLUTIONS).
var window_width: int = WINDOW_WIDTH_DEFAULT
var window_height: int = WINDOW_HEIGHT_DEFAULT
## Эксклюзивный полноэкранный режим (WINDOW_MODE_EXCLUSIVE_FULLSCREEN).
var exclusive_fullscreen: bool = false
## v14: "modern" (по умолчанию) или "legacy". Меняется live, сохраняется как
## остальные настройки; HUD слушает сигнал ui_mode_changed.
var ui_mode: String = UI_MODE_DEFAULT

## Рендерер, с которым фактически запущена игра (forward_plus / gl_compatibility).
var _active_renderer: String = RENDERER_DEFAULT
## Предохранитель от повторного перезапуска в одном процессе.
static var _restarting := false

signal ui_mode_changed(mode: String)


## Загружает настройки и применяет их; apply() также сверяет рендерер с методом
## запуска и при несовпадении перезапускает игру (см. _apply_renderer).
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
	renderer = _normalize_renderer(str(cfg.get_value("video", "renderer", RENDERER_DEFAULT)))
	anti_aliasing = _normalize_aa(str(cfg.get_value("video", "anti_aliasing", AA_DEFAULT)))
	fog = bool(cfg.get_value("video", "fog", false))
	vignette = bool(cfg.get_value("video", "vignette", false))
	scanlines = bool(cfg.get_value("video", "scanlines", false))
	chromatic = bool(cfg.get_value("video", "chromatic", false))
	vertex_snap = bool(cfg.get_value("video", "vertex_snap", false))
	window_width = int(cfg.get_value("video", "window_width", WINDOW_WIDTH_DEFAULT))
	window_height = int(cfg.get_value("video", "window_height", WINDOW_HEIGHT_DEFAULT))
	exclusive_fullscreen = bool(cfg.get_value("video", "exclusive_fullscreen", false))
	ui_mode = _normalize_ui_mode(str(cfg.get_value("video", "ui_mode", UI_MODE_DEFAULT)))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("video", "shadows", shadows)
	cfg.set_value("video", "renderer", renderer)
	cfg.set_value("video", "anti_aliasing", anti_aliasing)
	cfg.set_value("video", "fog", fog)
	cfg.set_value("video", "vignette", vignette)
	cfg.set_value("video", "scanlines", scanlines)
	cfg.set_value("video", "chromatic", chromatic)
	cfg.set_value("video", "vertex_snap", vertex_snap)
	cfg.set_value("video", "window_width", window_width)
	cfg.set_value("video", "window_height", window_height)
	cfg.set_value("video", "exclusive_fullscreen", exclusive_fullscreen)
	cfg.set_value("video", "ui_mode", ui_mode)
	# Основная запись — в папку игры; в экспортированной сборке res://
	# только для чтения, поэтому падаем на user:// без ошибки.
	if cfg.save(CONFIG_PATH_RES) != OK:
		cfg.save(CONFIG_PATH_USER)


## Применяет настройки. restart_renderer = false — для немедленных правок окна
## (разрешение/fullscreen): смена рендерера подтверждается на «Применить».
func apply(restart_renderer: bool = true) -> void:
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
	if restart_renderer:
		_apply_renderer()


## Рендерер задаётся только при запуске. Если выбранный в настройках метод не
## совпадает с фактическим методом запуска — перезапускаем игру с аргументом
## --rendering-method. В headless-режиме (тесты/сервер) не перезапускаем.
## ВАЖНО: --rendering-method НЕ меняет project setting (main.cpp 4.7.2), поэтому
## фактический метод читаем у RenderingServer, а не из ProjectSettings.
func _apply_renderer() -> void:
	var method := str(RenderingServer.get_current_rendering_method())
	_active_renderer = _normalize_renderer(method)
	if DisplayServer.get_name() == "headless":
		return
	var wanted := RENDERER_COMPATIBILITY if renderer == RENDERER_COMPATIBILITY else RENDERER_FORWARD_PLUS
	if method != wanted and not _restarting:
		_restart_with_renderer(wanted)


## Рендерер, с которым фактически запущена игра (forward_plus / gl_compatibility).
## Нужен окну настроек для подтверждения перезапуска.
func get_active_renderer() -> String:
	return _active_renderer


## Перезапускает игру с указанным рендерером: новый процесс стартует с тем же
## путём проекта и аргументом --rendering-method, текущий завершается.
func _restart_with_renderer(method: String) -> void:
	if _restarting:
		return
	_restarting = true
	# Запуск и выход — отложенно, чтобы текущий кадр/_ready завершились штатно.
	_launch_process.call_deferred(method)


## Запускает новый процесс игры и завершает текущий. Если запуск не удался,
## игру не закрываем — иначе она просто пропадёт без перезапуска.
func _launch_process(method: String) -> void:
	var args := PackedStringArray([
		"--path", ProjectSettings.globalize_path("res://"),
		"--rendering-method", method,
	])
	for user_arg in OS.get_cmdline_user_args():
		args.append(user_arg)
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid < 0:
		_restarting = false
		push_error("Settings: не удалось перезапустить игру для смены рендерера")
		return
	get_tree().quit()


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


## Сглаживание 3D для указанного Viewport: MSAA (msaa2/4/8), TAA или «Выкл»
## (off). FXAA (screen_space_aa) не используем — всегда выключен.
func apply_viewport_aa(viewport: Viewport) -> void:
	if viewport == null:
		return
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	match _normalize_aa(anti_aliasing):
		"msaa2":
			viewport.msaa_3d = Viewport.MSAA_2X
		"msaa4":
			viewport.msaa_3d = Viewport.MSAA_4X
		"msaa8":
			viewport.msaa_3d = Viewport.MSAA_8X
		"taa":
			viewport.use_taa = true


func apply_preset(preset_name: String) -> bool:
	if not PRESETS.has(preset_name):
		return false
	var preset: Dictionary = PRESETS[preset_name]
	render_scale = float(preset["render_scale"])
	shadows = String(preset["shadows"])
	# renderer пресет НЕ меняет: смена рендерера требует перезапуска игры.
	anti_aliasing = _normalize_aa(String(preset["anti_aliasing"]))
	return true


func get_preset_names() -> Array:
	return PRESET_NAMES.duplicate()


func find_matching_preset() -> String:
	for preset_name in PRESET_NAMES:
		var preset: Dictionary = PRESETS[preset_name]
		if (
			is_equal_approx(float(preset["render_scale"]), render_scale)
			and String(preset["shadows"]) == shadows
			and String(preset["anti_aliasing"]) == anti_aliasing
		):
			return preset_name
	return ""


func _normalize_renderer(value: String) -> String:
	return RENDERER_COMPATIBILITY if value == RENDERER_COMPATIBILITY else RENDERER_FORWARD_PLUS


func _normalize_aa(value: String) -> String:
	if value == AA_OFF or AA_ITEMS.has(value):
		return value
	return AA_DEFAULT


func _normalize_shadows(value: String) -> String:
	if value == SHADOWS_HIGH:
		return SHADOWS_HIGH
	if value == SHADOWS_OFF:
		return SHADOWS_OFF
	return SHADOWS_LOW
