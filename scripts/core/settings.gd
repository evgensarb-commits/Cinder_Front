extends Node
## Autoload Settings — пользовательские настройки Cinder Front.
## Читает/пишет user://settings.cfg и применяет масштаб рендера 3D.
## color_grading и film_grain обязательны по визиону и здесь не хранятся.

const FONT_MAIN := ""

const CONFIG_PATH := "user://settings.cfg"
const RENDER_SCALE_MIN := 0.25
const RENDER_SCALE_MAX := 1.0
const RENDER_SCALE_DEFAULT := 0.5
const SHADOWS_LOW := "low"
const SHADOWS_HIGH := "high"
const SHADOWS_DEFAULT := SHADOWS_LOW

const PRESET_NAMES := ["potato", "low", "medium", "high", "ultra"]
const PRESETS := {
	"potato": {"render_scale": 0.25, "shadows": "low"},
	"low": {"render_scale": 0.4, "shadows": "low"},
	"medium": {"render_scale": 0.5, "shadows": "low"},
	"high": {"render_scale": 0.75, "shadows": "high"},
	"ultra": {"render_scale": 1.0, "shadows": "high"},
}

var render_scale: float = RENDER_SCALE_DEFAULT
var shadows: String = SHADOWS_DEFAULT
var vignette: bool = false
var scanlines: bool = false
var chromatic: bool = false
var vertex_snap: bool = false


func _ready() -> void:
	load_settings()
	apply()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	render_scale = clampf(
		float(cfg.get_value("video", "render_scale", RENDER_SCALE_DEFAULT)),
		RENDER_SCALE_MIN,
		RENDER_SCALE_MAX
	)
	shadows = _normalize_shadows(str(cfg.get_value("video", "shadows", SHADOWS_DEFAULT)))
	vignette = bool(cfg.get_value("video", "vignette", false))
	scanlines = bool(cfg.get_value("video", "scanlines", false))
	chromatic = bool(cfg.get_value("video", "chromatic", false))
	vertex_snap = bool(cfg.get_value("video", "vertex_snap", false))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("video", "shadows", shadows)
	cfg.set_value("video", "vignette", vignette)
	cfg.set_value("video", "scanlines", scanlines)
	cfg.set_value("video", "chromatic", chromatic)
	cfg.set_value("video", "vertex_snap", vertex_snap)
	cfg.save(CONFIG_PATH)


func apply() -> void:
	var viewport := get_viewport()
	if viewport != null:
		viewport.scaling_3d_scale = render_scale
	# Автолоад PostProcess может инициализироваться позже — применяем отложенно.
	_apply_post_process.call_deferred()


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
	return SHADOWS_HIGH if value == SHADOWS_HIGH else SHADOWS_LOW
