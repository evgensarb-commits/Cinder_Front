class_name IconButton
extends Control
## UI-8 (bottom UI v2): квадратная кнопка-иконка для правого блока действий.
##
## Тонкая рамка #35ff6f, иконка рисуется _draw() по центру (линии 2 px).
## Состояния: обычное, hover (рамка #66ff99), нажатие (короткая вспышка
## яркости), неактивна (35% alpha). Тултип — штатный Control.tooltip_text
## (тема HUD: фон #06230f, рамка #66ff99).
##
## Перерисовка _draw только при смене состояния (set_*, hover, вспышка),
## НЕ каждый кадр. Вспышка гасится в _process, пока не закончится.

signal pressed

enum Kind { FIRE, STOP, MG, DIG }

const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)   # #35ff6f
const C_HOVER := Color(0.4, 1.0, 0.6, 1.0)            # #66ff99
const C_TEXT := Color(0.8, 1.0, 0.866667, 1.0)
const FLASH_TIME := 0.12
const DISABLED_ALPHA := 0.35

var kind: Kind = Kind.FIRE:
	set(value):
		kind = value
		_refresh_tooltip()
		queue_redraw()
var enabled := true:
	set(value):
		enabled = value
		_refresh_tooltip()
		queue_redraw()
## Длительный toggle-статус (MG длинные/короткие, ОКОПАТЬСЯ).
var toggled := false:
	set(value):
		toggled = value
		_refresh_tooltip()
		queue_redraw()
## Режим огня: 0 = не стрелять, 1 = ответный, 2 = без приказа (индекс FIRE_MODES).
var fire_mode := 1:
	set(value):
		fire_mode = value
		_refresh_tooltip()
		queue_redraw()

var _hover := false
var _flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	set_process(false)
	_refresh_tooltip()


func _on_mouse_entered() -> void:
	_hover = true
	queue_redraw()


func _on_mouse_exited() -> void:
	_hover = false
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_flash = FLASH_TIME
		set_process(true)
		queue_redraw()
		pressed.emit()
		accept_event()


func _process(delta: float) -> void:
	_flash = maxf(_flash - delta, 0.0)
	if _flash <= 0.0:
		set_process(false)
	queue_redraw()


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


func _fire_mode_title() -> String:
	match fire_mode:
		0:
			return "НЕ СТРЕЛЯТЬ"
		2:
			return "ОГОНЬ БЕЗ ПРИКАЗА"
		_:
			return "ОТВЕТНЫЙ ОГОНЬ"


# ============================================================================
# ОТРИСОВКА
# ============================================================================

func _draw() -> void:
	var s := minf(size.x, size.y)
	if s < 12.0:
		return
	var alpha := DISABLED_ALPHA if not enabled else 1.0
	var frame_col := C_HOVER if (_hover and enabled) else C_MAIN
	frame_col.a *= alpha
	var icon_col := C_MAIN
	icon_col.a *= alpha
	if _flash > 0.0:
		var k := _flash / FLASH_TIME
		icon_col = icon_col.lerp(Color(0.95, 1.0, 0.97, icon_col.a), k)
	# Рамка: внешняя + внутренняя тонкая (двойная линия в стиле HUD).
	draw_rect(Rect2(0.0, 0.0, size.x, size.y), frame_col, false, 1.0)
	if _hover and enabled:
		draw_rect(Rect2(2.0, 2.0, size.x - 4.0, size.y - 4.0), Color(frame_col.r, frame_col.g, frame_col.b, 0.35), false, 1.0)
	var center := size * 0.5
	match kind:
		Kind.FIRE:
			_draw_fire(center, s, icon_col)
		Kind.STOP:
			_draw_stop(center, s, icon_col)
		Kind.MG:
			_draw_mg(center, s, icon_col)
		Kind.DIG:
			_draw_dig(center, s, icon_col)


func _draw_fire(c: Vector2, s: float, col: Color) -> void:
	var cross := s * 0.24
	match fire_mode:
		2:
			# Без приказа: прицел (окружность + крест) + 3 расходящихся луча.
			_draw_crosshair(c, cross, col)
			for i in 3:
				var angle := deg_to_rad(-150.0 + 30.0 * float(i))
				var from := c + Vector2(cos(angle), sin(angle)) * cross * 1.15
				var to := c + Vector2(cos(angle), sin(angle)) * s * 0.44
				draw_line(from, to, col, 2.0)
		1:
			# Ответный огонь: U-образная стрелка возврата.
			var r := s * 0.22
			var pts := PackedVector2Array([
				c + Vector2(-r, -r * 0.55),
				c + Vector2(-r, r * 0.5),
				c + Vector2(0.0, r * 0.95),
				c + Vector2(r, r * 0.5),
				c + Vector2(r, -r * 0.55),
			])
			draw_polyline(pts, col, 2.0, true)
			# Наконечник стрелки у левого верхнего конца.
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-r, -r * 1.15),
				c + Vector2(-r - s * 0.13, -r * 0.55),
				c + Vector2(-r + s * 0.13, -r * 0.55),
			]), col)
		_:
			# Не стрелять: прицел + диагональная перечёркивающая линия.
			_draw_crosshair(c, cross, col)
			var d := s * 0.34
			draw_line(c + Vector2(-d, -d), c + Vector2(d, d), col, 2.0)


func _draw_crosshair(c: Vector2, radius: float, col: Color) -> void:
	draw_arc(c, radius, 0.0, TAU, 20, col, 2.0, true)
	draw_line(c + Vector2(-radius * 1.35, 0.0), c + Vector2(radius * 1.35, 0.0), col, 2.0)
	draw_line(c + Vector2(0.0, -radius * 1.35), c + Vector2(0.0, radius * 1.35), col, 2.0)


func _draw_stop(c: Vector2, s: float, col: Color) -> void:
	var side := s * 0.4
	draw_rect(Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side)), col, true)


func _draw_mg(c: Vector2, s: float, col: Color) -> void:
	# Лента: N патронов (прямоугольники 6x14), соединённые верхней линией.
	var count := 6 if toggled else 3
	var bullet_w := s * 0.075
	var bullet_h := s * 0.22
	var step := bullet_w * 1.8
	var total := step * float(count - 1)
	var start := c + Vector2(-total * 0.5, -bullet_h * 0.1)
	for i in count:
		var x := start.x + step * float(i)
		draw_rect(Rect2(x - bullet_w * 0.5, start.y, bullet_w, bullet_h), col, false, 2.0)
	draw_line(
		start + Vector2(-bullet_w * 0.5, 0.0),
		start + Vector2(total + bullet_w * 0.5, 0.0),
		col, 2.0
	)


func _draw_dig(c: Vector2, s: float, col: Color) -> void:
	# Лопата: вертикальный черенок + T-рукоять + трапеция лезвия.
	var top := c.y - s * 0.30
	var bottom := c.y + s * 0.12
	draw_line(Vector2(c.x, top), Vector2(c.x, bottom), col, 2.0)
	draw_line(Vector2(c.x - s * 0.11, top), Vector2(c.x + s * 0.11, top), col, 2.0)
	# T-рукоять (короткие стойки вниз).
	draw_line(Vector2(c.x - s * 0.11, top), Vector2(c.x - s * 0.11, top + s * 0.06), col, 2.0)
	draw_line(Vector2(c.x + s * 0.11, top), Vector2(c.x + s * 0.11, top + s * 0.06), col, 2.0)
	# Лезвие-трапеция.
	var bw := s * 0.17
	var bh := s * 0.18
	draw_colored_polygon(PackedVector2Array([
		Vector2(c.x - bw * 0.55, bottom),
		Vector2(c.x + bw * 0.55, bottom),
		Vector2(c.x + bw, bottom + bh),
		Vector2(c.x - bw, bottom + bh),
	]), col)