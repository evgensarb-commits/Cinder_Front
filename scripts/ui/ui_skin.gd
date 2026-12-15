class_name UISkin
extends RefCounted
## Единый визуальный скин Cinder Front: автоподхват Terminus (кириллица) и угловые скобки рамок.

const THEME_PATH := "res://assets/theme/cinder_theme.tres"
const CORNER_SCRIPT_PATH := "res://scripts/ui/ui_corner.gd"
const SCANLINES_SHADER := "res://assets/shaders/ui_scanlines.gdshader"
const FONT_CANDIDATES := [
	"res://assets/fonts/terminus.ttf",
	"res://assets/fonts/Terminus.ttf",
	"res://assets/fonts/7fonts.ru_TerminusTTF-4.49.3.ttf",
	"res://assets/fonts/profont_rus.ttf",
]
const TOOLTIP_BG := Color(0.023529, 0.137255, 0.058824, 1.0) # #06230f
const TOOLTIP_BORDER := Color(0.4, 1.0, 0.6, 1.0) # #66ff99

## Один общий материал на весь UI (v8): сканы не должны плодиться при
## пересоздании панелей/боксов.
static var _scanline_material: ShaderMaterial = null


## v8: наложить динамические скан-линии на Control (панель/бокс/кнопку/карту).
## Дочерится ColorRect на весь rect, мышь не ловит; материал общий.
static func add_scanlines(ctrl: Control) -> void:
	if ctrl == null or ctrl.has_node("Scanlines"):
		return
	if _scanline_material == null:
		var shader := load(SCANLINES_SHADER) as Shader
		if shader == null:
			return
		_scanline_material = ShaderMaterial.new()
		_scanline_material.shader = shader
	var rect := ColorRect.new()
	rect.name = "Scanlines"
	rect.color = Color(1.0, 1.0, 1.0, 1.0)
	rect.material = _scanline_material
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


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
	if panel.get_script() == null:
		var corner_script = load(CORNER_SCRIPT_PATH)
		if corner_script != null:
			panel.set_script(corner_script)
	if panel.has_method("setup_corners"):
		panel.setup_corners()
