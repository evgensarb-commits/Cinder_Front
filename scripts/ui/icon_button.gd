class_name IconButton
extends Control
## UI-9 (bottom UI v4): квадратная кнопка-предмет 2×2 сокета в правой сетке.
##
## Рамка — ui_skin-стиль (#35ff6f 1px, фон #06230f; hover #66ff99).
## Иконка — TextureRect по центру (70% стороны), PNG грузится ОДИН РАЗ в _ready
## из res://assets/ui/icons/icon_<name>.png: FileAccess.get_file_as_bytes →
## Image.load_png_from_buffer → resize(64,64, INTERPOLATE_NEAREST) →
## ImageTexture; texture_filter = NEAREST, CanvasItemMaterial blend_add (чёрный
## фон PNG исчезает). _draw иконок/текстовых кнопок НЕТ.
##
## МОРАЛЬ: исключение — кнопка СПРИНТА (Kind.SPRINT): подходящей иконки в
## assets/ui/icons/ нет, новая не рисуется, поэтому берётся существующая
## (icon_stop) и ПОДПИСЫВАЕТСЯ текстом «СПРИНТ» — подпись рисует _draw поверх
## иконки.
##
## Состояния: hover — modulate 1.25 + тултип; нажатие — вспышка modulate 1.6
## на 80 мс; неактивна — alpha 0.35. Перерисовки по кадрам нет (кроме вспышки).
##
## МОРАЛЬ: кнопка СПРИНТА (Kind.SPRINT) — текстовая: подходящей иконки в
## assets/ui/icons/ нет, поэтому новая не рисуется — берётся существующая
## icon_stop и подписывается текстом «СПРИНТ» (текст рисуется поверх иконки в
## _draw). Тултип показывает остаток спринта или паузы.
##
## ЭВАКУАЦИЯ: кнопка «ЭВАК» (Kind.EVAC) сделана ТЕМ ЖЕ способом, что спринт —
## иконки эвакуации в проекте нет, берётся icon_stop и подписывается «ЭВАК».

signal pressed

enum Kind { FIRE, STOP, MG, DIG, SPRINT, EVAC }

const ICON_DIR := "res://assets/ui/icons/"
const ICON_RES := 64
## v8: без кропа/стретча. Целая картинка 1024→64 (ровно /16, NEAREST);
## TextureRect квадрат 64 screen-px (32 если кнопка <72 screen-px), по центру.
const ICON_SCREEN_SIZE := 64.0
const ICON_SCREEN_SIZE_SMALL := 32.0
const SMALL_BUTTON_SCREEN := 72.0
const FLASH_TIME := 0.08
const HOVER_MODULATE := 1.25
const FLASH_MODULATE := 1.6
const DISABLED_ALPHA := 0.35

## Кэш текстур: каждая PNG грузится один раз на процесс.
static var _texture_cache: Dictionary = {}

var kind: Kind = Kind.FIRE:
	set(value):
		kind = value
		_refresh_tooltip()
var enabled := true:
	set(value):
		enabled = value
		_apply_state()
		_refresh_tooltip()
var toggled := false:
	set(value):
		toggled = value
		_refresh_tooltip()
## Режим огня: 0 = не стрелять, 1 = ответный, 2 = без приказа (индекс FIRE_MODES).
var fire_mode := 1:
	set(value):
		fire_mode = value
		_refresh_tooltip()
## Имя иконки без префикса: "fire_free", "stop", "mg_long", "dig"…
var icon_name := "":
	set(value):
		icon_name = value
		if _icon_rect != null:
			_set_texture(_texture_for(value))
## МОРАЛЬ: текстовая подпись поверх иконки (кнопка СПРИНТА). Пусто — не рисуем.
## Подпись — дочерний Label (рисуется ПОВЕРХ иконки), а не _draw.
var caption := "":
	set(value):
		caption = value
		if _caption_label != null:
			_caption_label.text = value
			_caption_label.visible = value != ""
## МОРАЛЬ: остаток спринта/паузы для подсказки кнопки (с).
var sprint_seconds := 0.0:
	set(value):
		sprint_seconds = value
		_refresh_tooltip()

var _frame: Panel = null
var _icon_rect: TextureRect = null
## МОРАЛЬ: подпись кнопки СПРИНТА (Label поверх иконки).
var _caption_label: Label = null
var _hover := false
var _flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	_build_children()
	set_process(false)
	_apply_state()
	_refresh_tooltip()


func _build_children() -> void:
	_frame = Panel.new()
	_frame.name = "Frame"
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.023529, 0.137255, 0.058824, 1.0)  # #06230f
	style.border_color = Color(0.207843, 1.0, 0.435294, 1.0)   # #35ff6f
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	_frame.add_theme_stylebox_override("panel", style)
	add_child(_frame)

	_icon_rect = TextureRect.new()
	_icon_rect.name = "Icon"
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_icon_rect.material = mat
	add_child(_icon_rect)
	if icon_name != "":
		_set_texture(_texture_for(icon_name))

	# МОРАЛЬ: подпись поверх иконки — Label добавляется ПОСЛЕ TextureRect, поэтому
	# рисуется выше; иконка у кнопки спринта чужая (icon_stop), текст её поясняет.
	_caption_label = Label.new()
	_caption_label.name = "Caption"
	_caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_caption_label.add_theme_font_size_override("font_size", 9)
	_caption_label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.866667, 1.0))
	_caption_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_caption_label.add_theme_constant_override("outline_size", 4)
	_caption_label.text = caption
	_caption_label.visible = caption != ""
	add_child(_caption_label)


func _set_texture(texture: Texture2D) -> void:
	if _icon_rect == null:
		return
	_icon_rect.texture = texture
	_icon_rect.visible = texture != null


## МОРАЛЬ: подпись кнопки спринта выравнивается по размеру кнопки (размер задаёт
## SocketGrid при раскладке). Зовётся из _layout_icon при каждом изменении
## размера — отдельного Layout-прохода кнопке не нужно.
func _apply_caption_layout() -> void:
	if _caption_label == null:
		return
	_caption_label.position = Vector2.ZERO
	_caption_label.size = size


func _layout_icon() -> void:
	if _icon_rect == null:
		return
	_apply_caption_layout()
	var side := minf(size.x, size.y)
	var screen_per_canvas := 1.0
	var window := get_window()
	var vp := get_viewport()
	if window != null and vp != null and vp.get_visible_rect().size.x > 0.0:
		screen_per_canvas = float(window.size.x) / vp.get_visible_rect().size.x
	var button_screen := side * screen_per_canvas
	var target_screen := (
		ICON_SCREEN_SIZE if button_screen >= SMALL_BUTTON_SCREEN
		else ICON_SCREEN_SIZE_SMALL
	)
	var icon_side := minf(target_screen / maxf(screen_per_canvas, 0.001), side)
	var offset := (size - Vector2(icon_side, icon_side)) * 0.5
	_icon_rect.position = offset
	_icon_rect.size = Vector2(icon_side, icon_side)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_icon()


func _process(delta: float) -> void:
	_flash = maxf(_flash - delta, 0.0)
	_apply_state()
	if _flash <= 0.0:
		set_process(false)


func _on_mouse_entered() -> void:
	_hover = true
	_apply_state()


func _on_mouse_exited() -> void:
	_hover = false
	_apply_state()


func _gui_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_flash = FLASH_TIME
		set_process(true)
		_apply_state()
		pressed.emit()
		accept_event()


## Применить modulate/alpha кнопки и рамки без перерисовки _draw.
func _apply_state() -> void:
	if _frame != null:
		var style := _frame.get_theme_stylebox("panel") as StyleBoxFlat
		if style != null:
			var border := Color(0.4, 1.0, 0.6, 1.0) if (_hover and enabled) else Color(0.207843, 1.0, 0.435294, 1.0)
			style.border_color = border
	if _icon_rect == null:
		return
	if not enabled:
		_icon_rect.modulate = Color(1.0, 1.0, 1.0, 1.0)
		modulate = Color(1.0, 1.0, 1.0, DISABLED_ALPHA)
		return
	modulate = Color(1.0, 1.0, 1.0, 1.0)
	if _flash > 0.0:
		_icon_rect.modulate = Color(FLASH_MODULATE, FLASH_MODULATE, FLASH_MODULATE, 1.0)
	elif _hover:
		_icon_rect.modulate = Color(HOVER_MODULATE, HOVER_MODULATE, HOVER_MODULATE, 1.0)
	else:
		_icon_rect.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _refresh_tooltip() -> void:
	match kind:
		Kind.FIRE:
			tooltip_text = "Режим огня: %s\nКлик — следующий режим." % _fire_mode_title()
		Kind.STOP:
			tooltip_text = "СТОП: сбросить приказы отряда (F)."
		Kind.MG:
			if not enabled:
				tooltip_text = "Пулемёт: у отряда нет пулемёта."
			else:
				tooltip_text = "Пулемёт: %s очереди.\nКлик — переключить." % (
					"длинные" if toggled else "короткие"
				)
		Kind.DIG:
			tooltip_text = "ОКОПАТЬСЯ: отряд окапывается на позиции.\nКлик — переключить."
		Kind.SPRINT:
			if not enabled:
				tooltip_text = "СПРИНТ: %s" % _sprint_status_text()
			elif sprint_seconds > 0.0:
				tooltip_text = "СПРИНТ: осталось %.1f с." % sprint_seconds
			else:
				tooltip_text = "СПРИНТ: ускорить отряд по текущему пути (Z)."
		Kind.EVAC:
			tooltip_text = "ЭВАК: отряд уходит к своему краю карты и покидает поле."


## МОРАЛЬ: причина недоступности спринта и остаток паузы (для подсказки).
func _sprint_status_text() -> String:
	if sprint_seconds > 0.0:
		return "пауза, осталось %.0f с." % sprint_seconds
	return "нет пути (прикажите движение) или отряд не отступает."


## МОРАЛЬ: подпись кнопки СПРИНТА поверх иконки (иконки «спринт» в проекте нет).
## Подпись — дочерний Label (см. _build_children), выравнивается по размеру
## кнопки в _apply_caption_layout.
func _fire_mode_title() -> String:
	match fire_mode:
		0:
			return "НЕ СТРЕЛЯТЬ"
		2:
			return "ОГОНЬ БЕЗ ПРИКАЗА"
		_:
			return "ОТВЕТНЫЙ ОГОНЬ"


## Загрузка PNG один раз на процесс (кэш), resize 64×64 nearest.
static func _texture_for(name: String) -> ImageTexture:
	if name == "":
		return null
	if _texture_cache.has(name):
		return _texture_cache[name]
	var path := ICON_DIR + "icon_" + name + ".png"
	var texture: ImageTexture = null
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		var image := Image.new()
		if image.load_png_from_buffer(bytes) == OK:
			# v8: НЕ кропаем и НЕ растягиваем глиф — только целая картинка
			# 1024→64 (ровно /16) nearest. Чёрные поля невидимы при additive.
			image.resize(ICON_RES, ICON_RES, Image.INTERPOLATE_NEAREST)
			texture = ImageTexture.create_from_image(image)
	_texture_cache[name] = texture
	return texture