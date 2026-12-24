class_name UISkin
extends RefCounted
## Единый визуальный скин Cinder Front: автоподхват Terminus (кириллица) и угловые скобки рамок.

const THEME_PATH := "res://assets/theme/cinder_theme.tres"
const CORNER_SCRIPT_PATH := "res://scripts/ui/ui_corner.gd"
const SCANLINES_SHADER := "res://assets/shaders/ui_scanlines.gdshader"
const ROSTER_BG_SHADER := "res://assets/shaders/roster_bg.gdshader"
const FONT_CANDIDATES := [
	"res://assets/fonts/terminus.ttf",
	"res://assets/fonts/Terminus.ttf",
	"res://assets/fonts/7fonts.ru_TerminusTTF-4.49.3.ttf",
	"res://assets/fonts/profont_rus.ttf",
]
const TOOLTIP_BG := Color(0.023529, 0.137255, 0.058824, 1.0) # #06230f
const TOOLTIP_BORDER := Color(0.4, 1.0, 0.6, 1.0) # #66ff99

## Один общий материал на весь UI (v8/v10): сканы не должны плодиться при
## пересоздании панелей/боксов. noise_tex 4x256 создаётся один раз на процесс.
const SCANLINE_STRENGTH_DEFAULT := 0.30
static var _scanline_material: ShaderMaterial = null
static var _scanline_noise: NoiseTexture2D = null
static var _scanline_strength := SCANLINE_STRENGTH_DEFAULT
## Один общий материал процедурного фона ростера (roster_bg.gdshader) на процесс:
## экраны ростера используют его совместно; анимируется шейдер сам, по TIME.
static var _roster_bg_material: ShaderMaterial = null


## v10: наложить зелёные additive-скан-линии на Control (только топ-панели).
## Дочерится ColorRect на весь rect, мышь не ловит; материал/текстура общие.
static func add_scanlines(ctrl: Control) -> void:
	if ctrl == null or ctrl.has_node("Scanlines"):
		return
	_ensure_scanline_material()
	if _scanline_material == null:
		return
	var rect := ColorRect.new()
	rect.name = "Scanlines"
	rect.color = Color(1.0, 1.0, 1.0, 1.0)
	rect.material = _scanline_material
	rect.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Фон полноэкранных экранов ростера: дочерний ColorRect «RosterBg» на весь rect
## с непрозрачным процедурным шейдером roster_bg.gdshader (мышь не ловит),
## первым ребёнком ctrl — под всей остальной разметкой. Материал общий на процесс.
static func add_roster_background(ctrl: Control) -> void:
	if ctrl == null or ctrl.has_node("RosterBg"):
		return
	if _roster_bg_material == null:
		var shader := load(ROSTER_BG_SHADER) as Shader
		if shader == null:
			return
		_roster_bg_material = ShaderMaterial.new()
		_roster_bg_material.shader = shader
	var rect := ColorRect.new()
	rect.name = "RosterBg"
	rect.color = Color(1.0, 1.0, 1.0, 1.0)
	rect.material = _roster_bg_material
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ctrl.move_child(rect, 0)


## v10: сила сканов (0.0 = выключить полностью). Для замеров/слабого железа.
static func set_scanlines_strength(value: float) -> void:
	_scanline_strength = clampf(value, 0.0, 1.0)
	if _scanline_material != null:
		_scanline_material.set_shader_parameter("strength", _scanline_strength)


static func _ensure_scanline_material() -> void:
	if _scanline_material != null:
		return
	var shader := load(SCANLINES_SHADER) as Shader
	if shader == null:
		return
	if _scanline_noise == null:
		var fnl := FastNoiseLite.new()
		fnl.frequency = 0.35
		_scanline_noise = NoiseTexture2D.new()
		_scanline_noise.width = 4
		_scanline_noise.height = 256
		_scanline_noise.seamless = true
		_scanline_noise.generate_mipmaps = false
		_scanline_noise.noise = fnl
	_scanline_material = ShaderMaterial.new()
	_scanline_material.shader = shader
	_scanline_material.set_shader_parameter("noise_tex", _scanline_noise)
	_scanline_material.set_shader_parameter("strength", _scanline_strength)


static func apply_font(theme: Theme) -> void:
	if theme == null:
		return
	for font_path in FONT_CANDIDATES:
		if not FileAccess.file_exists(font_path):
			continue
		var font = load(font_path)
		if font is Font:
			theme.default_font = font
			break
	theme.default_font_size = 16
	theme.set_font_size("font_size", "Button", 18)


static func decorate(root: Control) -> void:
	if root == null:
		return
	if root.theme == null:
		root.theme = load(THEME_PATH)
	apply_font(root.theme)
	_ensure_tooltip_style(root.theme)
	_decorate_panels(root)


static func _ensure_tooltip_style(theme: Theme) -> void:
	if theme == null:
		return
	if theme.has_stylebox("panel", "TooltipPanel"):
		return
	var style := StyleBoxFlat.new()
	style.bg_color = TOOLTIP_BG
	style.border_color = TOOLTIP_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	style.content_margin_left = 8.0
	style.content_margin_top = 6.0
	style.content_margin_right = 8.0
	style.content_margin_bottom = 6.0
	theme.set_stylebox("panel", "TooltipPanel", style)


static func _decorate_panels(node: Node) -> void:
	if node is Panel or node is PanelContainer:
		_decorate_panel(node as Control)
	for child in node.get_children():
		_decorate_panels(child)


static func _decorate_panel(panel: Control) -> void:
	# Экраны, которым уголки рамок не нужны (редактор ростера, окно выбора юнита),
	# помечают панели meta "no_corners" до UISkin.decorate(): такие панели
	# пропускаем целиком — скрипт уголков не ставим и setup_corners не зовём.
	if panel.get_meta("no_corners", false) == true:
		return
	if panel.get_script() == null:
		var corner_script = load(CORNER_SCRIPT_PATH)
		if corner_script != null:
			panel.set_script(corner_script)
	if panel.has_method("setup_corners"):
		panel.setup_corners()
