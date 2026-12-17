class_name WeaponBlockView
extends HBoxContainer
## Б3 «Блок оружия» (README §5.3) — вид нижней панели отряда.
##
## Строится кодом по снимку WeaponBlockModel; сцена не нужна. Кликов нет:
## взаимодействие (вкл/выкл, режимы) — отдельная задача Б4.
##
## Стиль battle_hud.gd: полупрозрачный фон-градиент, тонкие рамки, угловые
## скобки, моно-подписи. Один бокс = одно оружие; имя белым, счётчик БК
## ВНУТРИ бокса. Все числа/имена/текст БК приходят из модели; здесь только
## геометрия, палитра (дефолты PAL_*) и ASCII-подписи «AMMO» / «MG L» / «MG S».
##
## Состояния (README §5.3):
##   БК > 0      — заливка пропорциональна БК;
##   БК = 0      — серый бокс с белым контуром;
##   перезарядка — заливка растёт 0→1 по reload_t модели (своего таймера нет);
##   выключено   — серый тусклый, без контура.
## MG — один бокс; индикатор режима: long → «MG L», short → «MG S».

const BOX_NAME := "WeaponBox"

## Геометрия вида в пикселях (настройки отрисовки, не баланс).
@export var box_width: float = 150.0
@export var box_min_height: float = 64.0
@export var inset: float = 4.0
@export var gauge_height: float = 3.0
@export var corner_arm: float = 10.0
@export var name_font_size: int = 9
@export var mode_font_size: int = 7
@export var ammo_font_size: int = 12
@export var caption_font_size: int = 6

# Палитра: дефолты = PAL_* из scripts/ui/battle_hud.gd.
@export var color_main: Color = Color(0.207843, 1.0, 0.435294, 1.0)      # PAL_MAIN
@export var color_dim: Color = Color(0.090196, 0.501961, 0.227451, 1.0)  # PAL_DIM
@export var color_frame: Color = Color(0.4, 1.0, 0.6, 1.0)               # PAL_FRAME
@export var color_text: Color = Color(0.8, 1.0, 0.866667, 1.0)           # PAL_TEXT
@export var color_dead: Color = Color(0.415686, 0.415686, 0.415686, 1.0) # PAL_DEAD
@export var color_white: Color = Color(1.0, 1.0, 1.0, 1.0)

# Полупрозрачный градиент бокса (bg_top → bg_bottom) из battle_hud.gd.
@export var bg_top: Color = Color(0.016, 0.086, 0.039, 0.42)
@export var bg_bottom: Color = Color(0.09, 0.5, 0.23, 0.52)

var _model: WeaponBlockModel = null
var _boxes: Array = []


func _ready() -> void:
	_apply_container()


## Построить боксы по модели (повторный вызов пересобирает вид).
func build(model: WeaponBlockModel) -> void:
	_model = model
	_apply_container()
	_clear_boxes()
	refresh()


## Обновить состояния боксов по текущему снимку модели.
func refresh() -> void:
	var data: Array = []
	if _model != null:
		data = _model.blocks()
	_sync_boxes(data.size())
	var style := _make_style()
	for i in data.size():
		var box = _boxes[i]
		box.apply(data[i], style)


func _apply_container() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 0)


func _clear_boxes() -> void:
	for box in _boxes:
		if is_instance_valid(box):
			remove_child(box)
			box.queue_free()
	_boxes.clear()


func _sync_boxes(count: int) -> void:
	while _boxes.size() > count:
		var box = _boxes.pop_back()
		if is_instance_valid(box):
			remove_child(box)
			box.queue_free()
	while _boxes.size() < count:
		var box := WeaponBox.new()
		box.name = "%s_%d" % [BOX_NAME, _boxes.size()]
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.custom_minimum_size = Vector2(box_width, box_min_height)
		box.size_flags_horizontal = Control.SIZE_FILL
		box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		add_child(box)
		_boxes.append(box)


func _make_style() -> Dictionary:
	return {
		"main": color_main,
		"dim": color_dim,
		"frame": color_frame,
		"text": color_text,
		"dead": color_dead,
		"white": color_white,
		"bg_top": bg_top,
		"bg_bottom": bg_bottom,
		"inset": inset,
		"gauge_h": gauge_height,
		"corner_arm": corner_arm,
		"name_font": name_font_size,
		"mode_font": mode_font_size,
		"ammo_font": ammo_font_size,
		"caption_font": caption_font_size,
	}


## Один бокс оружия. В _draw — только подписи/рамки/заливка; состояние
## (цвета, доля заливки, тексты) вычисляется в apply() из снимка модели.
class WeaponBox extends Control:
	const CAPTION_AMMO := "AMMO"
	const MODE_PREFIX := "MG "
	const MODE_LONG := "L"
	const MODE_SHORT := "S"

	var _style: Dictionary = {}
	var _name_text := ""
	var _ammo_text := ""
	var _mode_text := ""
	var _bg_top := Color.TRANSPARENT
	var _bg_bottom := Color.TRANSPARENT
	var _name_color := Color.WHITE
	var _mode_color := Color.WHITE
	var _ammo_color := Color.WHITE
	var _caption_color := Color.WHITE
	var _frame_color := Color.TRANSPARENT
	var _outline_color := Color.WHITE
	var _track_color := Color.TRANSPARENT
	var _fill_color := Color.WHITE
	var _fill := 0.0
	var _show_fill := false
	var _show_frame := false
	var _show_outline := false

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func apply(block: Dictionary, style: Dictionary) -> void:
		_style = style
		_name_text = String(block.get("name", ""))
		_ammo_text = String(block.get("ammo_text", ""))
		var kind := String(block.get("kind", ""))
		_mode_text = _mode_label(kind, String(block.get("fire_mode", "")))

		var enabled := bool(block.get("enabled", true))
		var reloading := bool(block.get("is_reloading", false)) and enabled
		var ammo_now := int(block.get("ammo_now", 0))
		var ammo_max := int(block.get("ammo_max", 0))
		var empty := ammo_now <= 0 and not reloading
		var off := not enabled

		var main: Color = style["main"]
		var dim: Color = style["dim"]
		var frame: Color = style["frame"]
		var text: Color = style["text"]
		var dead: Color = style["dead"]
		var white: Color = style["white"]
		var style_bg_top: Color = style["bg_top"]
		var style_bg_bottom: Color = style["bg_bottom"]

		_frame_color = frame
		_outline_color = white
		_fill_color = _fade(white, 0.85)
		_fill = 0.0
		_show_fill = false
		_show_frame = false
		_show_outline = false

		if off:
			# Выключено: серый, тусклый, без контура.
			_bg_top = _fade(dead, style_bg_top.a)
			_bg_bottom = _fade(dead, style_bg_bottom.a)
			_name_color = _fade(text, 0.35)
			_mode_color = _fade(text, 0.30)
			_ammo_color = _fade(text, 0.35)
			_caption_color = _fade(text, 0.25)
			_track_color = _fade(dead, 0.25)
		elif empty:
			# БК = 0: серый бокс с белым контуром.
			_bg_top = _fade(dead, style_bg_top.a)
			_bg_bottom = _fade(dead, style_bg_bottom.a)
			_name_color = white
			_mode_color = _fade(dim, 0.9)
			_ammo_color = white
			_caption_color = _fade(dim, 0.9)
			_track_color = _fade(dead, 0.35)
			_show_outline = true
		else:
			# БК > 0 или перезарядка: заливка по модели.
			_bg_top = style_bg_top
			_bg_bottom = style_bg_bottom
			_name_color = white
			_mode_color = main
			_ammo_color = white if reloading else main
			_caption_color = _fade(dim, 0.9)
			_track_color = _fade(dim, 0.5)
			_show_frame = true
			_show_fill = true
			if reloading:
				_fill = clampf(float(block.get("reload_t", 0.0)), 0.0, 1.0)
			elif ammo_max > 0:
				_fill = clampf(float(ammo_now) / float(ammo_max), 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 0.0 or h <= 0.0 or _style.is_empty():
			return
		var pad := float(_style["inset"])
		var name_font := int(_style["name_font"])
		var mode_font := int(_style["mode_font"])
		var ammo_font := int(_style["ammo_font"])
		var caption_font := int(_style["caption_font"])
		var gauge_h := float(_style["gauge_h"])
		var inner_w := maxf(w - pad * 2.0, 0.0)
		var font := get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font

		# Полупрозрачный фон с вертикальным градиентом.
		draw_polygon(
			PackedVector2Array([
				Vector2(0.0, 0.0), Vector2(w, 0.0),
				Vector2(w, h), Vector2(0.0, h),
			]),
			PackedColorArray([_bg_top, _bg_top, _bg_bottom, _bg_bottom])
		)

		# Шкала БК: заполнение = доля БК или прогресс перезарядки из модели.
		var ammo_baseline := h - pad
		var gauge_y := ammo_baseline - float(ammo_font) - gauge_h - 2.0
		var track := Rect2(pad, gauge_y, inner_w, gauge_h)
		draw_rect(track, _track_color)
		if _show_fill and _fill > 0.0:
			draw_rect(
				Rect2(track.position, Vector2(track.size.x * _fill, gauge_h)),
				_fill_color
			)

		# Рамки: тонкий контур + угловые скобки; у пустого — белый контур.
		if _show_frame:
			draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), _frame_color, false, 1.0)
			_draw_corners(w, h, float(_style["corner_arm"]))
		if _show_outline:
			draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), _outline_color, false, 1.0)

		# Подписи (String только ASCII; имена/числа — из модели).
		draw_string(
			font, Vector2(pad, pad + float(name_font)), _name_text,
			HORIZONTAL_ALIGNMENT_LEFT, inner_w, name_font, _name_color
		)
		if not _mode_text.is_empty():
			draw_string(
				font, Vector2(pad, pad + float(mode_font)), _mode_text,
				HORIZONTAL_ALIGNMENT_RIGHT, inner_w, mode_font, _mode_color
			)
		draw_string(
			font, Vector2(pad, ammo_baseline), CAPTION_AMMO,
			HORIZONTAL_ALIGNMENT_LEFT, inner_w, caption_font, _caption_color
		)
		draw_string(
			font, Vector2(pad, ammo_baseline), _ammo_text,
			HORIZONTAL_ALIGNMENT_RIGHT, inner_w, ammo_font, _ammo_color
		)

	func _draw_corners(w: float, h: float, arm: float) -> void:
		for corner in [
			Vector2(0.0, 0.0), Vector2(w, 0.0),
			Vector2(0.0, h), Vector2(w, h),
		]:
			var dx := 1.0 if corner.x <= 0.0 else -1.0
			var dy := 1.0 if corner.y <= 0.0 else -1.0
			draw_line(corner, corner + Vector2(arm * dx, 0.0), _frame_color, 1.0)
			draw_line(corner, corner + Vector2(0.0, arm * dy), _frame_color, 1.0)

	## Индикатор режима MG: long → «MG L», short → «MG S»; иначе пусто.
	static func _mode_label(kind: String, mode: String) -> String:
		if kind != "mg":
			return ""
		if mode == "long":
			return MODE_PREFIX + MODE_LONG
		if mode == "short":
			return MODE_PREFIX + MODE_SHORT
		return ""

	static func _fade(color: Color, alpha_scale: float) -> Color:
		return Color(color.r, color.g, color.b, color.a * alpha_scale)