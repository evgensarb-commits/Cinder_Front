class_name DevFlags
extends RefCounted
## CPU-GPU-SPLIT: аддитивные dev-флаги диагностики (env или CLI после `--`).
## Дефолт (ни одного флага) = поведение HEAD cca1d71, ничего не меняется.
##
## Флаги:
##   CINDER_NO_LOGIC / --no-logic          — no-op per-frame логика HUD и камеры
##                                           (мир/камера/пост рисуются как обычно);
##   CINDER_NO_HUD_LOGIC / --no-hud-logic  — no-op только _process HUD (sub-флаг);
##   CINDER_NO_CAM_LOGIC / --no-cam-logic  — no-op только _process/_physics_process
##                                           FreeCameraRig (sub-флаг);
##   CINDER_NO_WORLD / --no-world          — мир (WorldViewport) не рендерится:
##                                           пост-блит + HUD + презентация целы;
##   CINDER_NO_HUD / --no-hud              — HUD (CanvasLayer 10) скрыт: мир+пост целы;
##   CINDER_NO_POST / --no-post            — существующий флаг поста (passthrough,
##                                           обрабатывается в scripts/core/post_process.gd).
##
## Только чтение флагов; никакой логики рендера/симуляции здесь нет.

const FLAGS := {
	"no_logic": ["CINDER_NO_LOGIC", "--no-logic"],
	"no_hud_logic": ["CINDER_NO_HUD_LOGIC", "--no-hud-logic"],
	"no_cam_logic": ["CINDER_NO_CAM_LOGIC", "--no-cam-logic"],
	"no_world": ["CINDER_NO_WORLD", "--no-world"],
	"no_hud": ["CINDER_NO_HUD", "--no-hud"],
}

static var _cache: Dictionary = {}


## Значение флага (env=1 или CLI-аргумент). Кэшируется на процесс.
static func flag(key: String) -> bool:
	if _cache.has(key):
		return bool(_cache[key])
	var value := false
	if FLAGS.has(key):
		var pair: Array = FLAGS[key]
		if OS.get_environment(String(pair[0])) == "1":
			value = true
		else:
			for arg in OS.get_cmdline_user_args():
				if String(arg) == String(pair[1]):
					value = true
					break
	_cache[key] = value
	return value


## no-op всей per-frame логики (HUD + камера). GPU-нагрузка цела.
static func no_logic() -> bool:
	return flag("no_logic")


## no-op только _process HUD (sub-флаг для профилирования).
static func no_hud_logic() -> bool:
	return flag("no_hud_logic")


## no-op только _process/_physics_process камеры (sub-флаг для профилирования).
static func no_cam_logic() -> bool:
	return flag("no_cam_logic")


## Мир (WorldViewport) не рендерится; пост-блит/HUD/презентация целы.
static func no_world() -> bool:
	return flag("no_world")


## HUD скрыт; мир и пост целы.
static func no_hud() -> bool:
	return flag("no_hud")


## Сброс кэша (для тестов/перечитывания в одном процессе).
static func reset_cache() -> void:
	_cache.clear()
