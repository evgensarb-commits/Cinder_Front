class_name DevFlags
extends RefCounted
## PERF-60-AUDIT + CPU-GPU-SPLIT: аддитивные dev-флаги диагностики
## (env=1 или CLI-аргумент после `--`). Дефолт (ни одного флага) = HEAD c08900d,
## поведение не меняется. Флаги НЕ являются оптимизацией по умолчанию.
##
## CPU-GPU-SPLIT:
##   CINDER_NO_LOGIC / --no-logic          — no-op per-frame логика HUD и камеры;
##   CINDER_NO_HUD_LOGIC / --no-hud-logic  — no-op только _process HUD;
##   CINDER_NO_CAM_LOGIC / --no-cam-logic  — no-op только _process/_physics_process камеры;
##   CINDER_NO_WORLD / --no-world          — WorldViewport не рендерится;
##   CINDER_NO_HUD / --no-hud              — HUD скрыт;
##   CINDER_NO_POST / --no-post            — passthrough поста (post_process.gd).
## PERF-60-AUDIT:
##   CINDER_VSYNC_OFF / --no-vsync         — vsync disabled + max_fps=0;
##   CINDER_MAXFPS60 / --maxfps60          — max_fps=60;
##   CINDER_EXCLUSIVE / --exclusive        — Window.MODE_EXCLUSIVE_FULLSCREEN;
##   CINDER_BORDERLESS / --borderless      — Window.MODE_FULLSCREEN;
##   CINDER_SUBVIEW_LOW / --subview-low    — WorldViewport: hdr off, msaa off,
##                                           ssaa off, debanding off, occlusion off;
##   CINDER_ENV_OFF / --env-off            — WorldEnvironment.environment = null;
##   CINDER_SKY_OFF / --sky-off            — sky=null, BG_CLEAR_COLOR, ambient disabled, glow off;
##   CINDER_LIGHTS_OFF / --lights-off      — Sun/FillLight visible=false;
##   CINDER_TERRAIN_TEX_OFF / --terrain-tex-off — albedo_texture=null;
##   CINDER_TERRAIN_OFF / --terrain-off    — Terrain.visible=false;
##   CINDER_NO_THROTTLE / --no-throttle    — принудительно ВЫКЛЮЧИТЬ WORLD_THROTTLE
##                                           (throttle по умолчанию ON из Settings.world_throttle;
##                                           флаг — force-off для замеров/отладки);
##   CINDER_FAKE_SQUAD / --fake-squad      — UI-3: мок-отряд для визуальной оценки
##                                           нижней полосы (dev, НЕ реальный выбор отряда).
##
## Только чтение флагов; никакой логики рендера/симуляции здесь нет.

const FLAGS := {
	"no_logic": ["CINDER_NO_LOGIC", "--no-logic"],
	"no_hud_logic": ["CINDER_NO_HUD_LOGIC", "--no-hud-logic"],
	"no_cam_logic": ["CINDER_NO_CAM_LOGIC", "--no-cam-logic"],
	"no_world": ["CINDER_NO_WORLD", "--no-world"],
	"no_hud": ["CINDER_NO_HUD", "--no-hud"],
	"no_vsync": ["CINDER_VSYNC_OFF", "--no-vsync"],
	"maxfps60": ["CINDER_MAXFPS60", "--maxfps60"],
	"exclusive": ["CINDER_EXCLUSIVE", "--exclusive"],
	"borderless": ["CINDER_BORDERLESS", "--borderless"],
	"subview_low": ["CINDER_SUBVIEW_LOW", "--subview-low"],
	"env_off": ["CINDER_ENV_OFF", "--env-off"],
	"sky_off": ["CINDER_SKY_OFF", "--sky-off"],
	"lights_off": ["CINDER_LIGHTS_OFF", "--lights-off"],
	"terrain_tex_off": ["CINDER_TERRAIN_TEX_OFF", "--terrain-tex-off"],
	"terrain_off": ["CINDER_TERRAIN_OFF", "--terrain-off"],
	"no_throttle": ["CINDER_NO_THROTTLE", "--no-throttle"],
	"fake_squad": ["CINDER_FAKE_SQUAD", "--fake-squad"],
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


# --- CPU-GPU-SPLIT ---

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


# --- PERF-60-AUDIT ---

static func no_vsync() -> bool:
	return flag("no_vsync")


static func maxfps60() -> bool:
	return flag("maxfps60")


static func exclusive() -> bool:
	return flag("exclusive")


static func borderless() -> bool:
	return flag("borderless")


static func subview_low() -> bool:
	return flag("subview_low")


static func env_off() -> bool:
	return flag("env_off")


static func sky_off() -> bool:
	return flag("sky_off")


static func lights_off() -> bool:
	return flag("lights_off")


static func terrain_tex_off() -> bool:
	return flag("terrain_tex_off")


static func terrain_off() -> bool:
	return flag("terrain_off")


## PERF-4: принудительное ВЫКЛЮЧЕНИЕ WORLD_THROTTLE для замеров/отладки.
## Сам throttle по умолчанию ON из Settings.world_throttle (см. battle.gd).
static func no_throttle() -> bool:
	return flag("no_throttle")


## UI-3: мок-отряд для визуальной оценки нижней полосы (дефолт OFF).
## НЕ реальный выбор отряда: без флага панель скрыта (README §5.2).
static func fake_squad() -> bool:
	return flag("fake_squad")


## Сброс кэша (для тестов/перечитывания в одном процессе).
static func reset_cache() -> void:
	_cache.clear()
