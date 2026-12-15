class_name ReinforcementMarkers
extends Control
## UI-4/UI-5: 2D-маркеры тестовых отрядов поверх мира.
##
## Рисуются в экранных координатах, поэтому размер не зависит от зума:
## 3D-бойцы на дальнем плане (камера ~700 м) — лишь несколько пикселей,
## а маркер остаётся читаемым и кликабельным на любом удалении.
## Слой — CanvasLayer 9 (под HUD 10, над постом 5). Мышь не ловит:
## клики обрабатывает ReinforcementController.
##
## UI-5:
##   • вокруг отряда — КВАДРАТНАЯ рамка «углами» как в System Shock 2
##     (тонкая двойная линия: толстый внешний + мягкий внутренний уголок);
##     выделенный отряд — янтарная, наведение — светлее, обычный — зелёная;
##   • выделение не кружком, а прямоугольной рамкой ЛКМ (drag): зелёная
##     полупрозрачная заливка + рамка #66ff99 + уголки.

const C_FRAME := Color(0.4, 1.0, 0.6, 0.95)
const C_FRAME_HOVER := Color(0.72, 1.0, 0.8, 1.0)
const C_SELECTED := Color(1.0, 0.86, 0.25, 1.0)
const C_SELECTED_SOFT := Color(1.0, 0.86, 0.25, 0.45)
const C_BOX_FILL := Color(0.207843, 1.0, 0.435294, 0.20)
const C_BOX_BORDER := Color(0.4, 1.0, 0.6, 0.95)
const C_LABEL_BG := Color(0.02, 0.09, 0.04, 0.72)

var controller: Node = null
var _font: Font = null
var _selection_active := false
var _selection_rect := Rect2()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = load("res://assets/fonts/terminus.ttf") as Font
	if _font == null:
		_font = ThemeDB.fallback_font


## UI-5: рамка выделения при зажатой ЛКМ (координаты canvas HUD).
func set_selection_box(rect: Rect2, active: bool) -> void:
	_selection_rect = rect
	_selection_active = active
	queue_redraw()


func _process(_delta: float) -> void:
	if controller == null or DevFlags.no_logic():
		return
	if controller.get_squads().is_empty() and not _selection_active:
		return
	queue_redraw()


func _draw() -> void:
	if controller == null:
		return
	var selected_list: Array = controller.get_selected_squads()
	var hovered = controller.get_hovered_squad()
	for squad in controller.get_squads():
		if squad == null or not is_instance_valid(squad):
			continue
		var frame: Rect2 = controller.squad_frame_rect(squad)
		if frame.size.x <= 0.0:
			continue
		if frame.end.x < -60.0 or frame.end.y < -60.0 or frame.position.x > size.x + 60.0 or frame.position.y > size.y + 60.0:
			continue
		var is_sel: bool = selected_list.has(squad)
		var col := C_SELECTED if is_sel else C_FRAME
		if not is_sel and squad == hovered:
			col = C_FRAME_HOVER
		_draw_bracket_frame(frame, col, is_sel)
		_draw_tactical_sign(frame, col, is_sel, squad)
	# Рамка выделения рисуется поверх маркеров (под HUD).
	if _selection_active:
		_draw_selection_box(_selection_rect)


## Квадратная рамка «углами» (System Shock 2): 4 L-образных уголка.
## Двойная линия: толстый внешний + мягкий внутренний (как рамки HUD).
func _draw_bracket_frame(rect: Rect2, col: Color, selected: bool) -> void:
	if rect.size.x < 8.0 or rect.size.y < 8.0:
		return
	var arm := clampf(minf(rect.size.x, rect.size.y) * 0.34, 9.0, 42.0)
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x
	var y1 := rect.end.y
	var thick := 2.0 if selected else 1.5
	# Внешние уголки.
	draw_line(Vector2(x0, y0), Vector2(x0 + arm, y0), col, thick)
	draw_line(Vector2(x0, y0), Vector2(x0, y0 + arm), col, thick)
	draw_line(Vector2(x1, y0), Vector2(x1 - arm, y0), col, thick)
	draw_line(Vector2(x1, y0), Vector2(x1, y0 + arm), col, thick)
	draw_line(Vector2(x0, y1), Vector2(x0 + arm, y1), col, thick)
	draw_line(Vector2(x0, y1), Vector2(x0, y1 - arm), col, thick)
	draw_line(Vector2(x1, y1), Vector2(x1 - arm, y1), col, thick)
	draw_line(Vector2(x1, y1), Vector2(x1, y1 - arm), col, thick)
	# Внутренний мягкий уголок (смещён внутрь на 4 px, короче на 6 px).
	var inset := 4.0
	var iarm := maxf(arm - 6.0, 4.0)
	var soft := C_SELECTED_SOFT if selected else Color(col.r, col.g, col.b, 0.42)
	var ix0 := x0 + inset
	var iy0 := y0 + inset
	var ix1 := x1 - inset
	var iy1 := y1 - inset
	draw_line(Vector2(ix0, iy0), Vector2(ix0 + iarm, iy0), soft, 1.0)
	draw_line(Vector2(ix0, iy0), Vector2(ix0, iy0 + iarm), soft, 1.0)
	draw_line(Vector2(ix1, iy0), Vector2(ix1 - iarm, iy0), soft, 1.0)
	draw_line(Vector2(ix1, iy0), Vector2(ix1, iy0 + iarm), soft, 1.0)
	draw_line(Vector2(ix0, iy1), Vector2(ix0 + iarm, iy1), soft, 1.0)
	draw_line(Vector2(ix0, iy1), Vector2(ix0, iy1 - iarm), soft, 1.0)
	draw_line(Vector2(ix1, iy1), Vector2(ix1 - iarm, iy1), soft, 1.0)
	draw_line(Vector2(ix1, iy1), Vector2(ix1, iy1 - iarm), soft, 1.0)


## Тактический знак Шварцвальденской армии над отрядом: треугольник вершиной
## ВНИЗ с черепом внутри (мотострелковое отделение); над верхней гранью —
## позывной отряда (из списка, закреплён за отрядом). Подписей «ОТДЕЛЕНИЕ»
## больше нет. Знак рисуется НАД отрядом, верхней гранью к позывному:
## рамка-уголки начинается ниже знака, чтобы они не перекрывались.
const SIGN_HALF_W := 15.0
const SIGN_H := 27.0
const SIGN_GAP := 5.0

func _draw_tactical_sign(frame: Rect2, col: Color, selected: bool, squad) -> void:
	var cx := frame.get_center().x
	var top := frame.position.y - SIGN_GAP - SIGN_H
	var half_w := SIGN_HALF_W
	var sign_h := SIGN_H
	var tip := Vector2(cx, top + sign_h)
	var left := Vector2(cx - half_w, top)
	var right := Vector2(cx + half_w, top)
	# Тёмная подложка треугольника + заливка цветом состояния (полупрозрачно).
	draw_colored_polygon(PackedVector2Array([left, right, tip]), Color(0.02, 0.09, 0.04, 0.82))
	draw_colored_polygon(
		PackedVector2Array([left, right, tip]), Color(col.r, col.g, col.b, 0.18)
	)
	draw_polyline(PackedVector2Array([left, right, tip, left]), col, 1.5 if not selected else 2.0, true)
	# Череп внутри треугольника.
	_draw_skull(Vector2(cx, top + 12.0), col, selected)
	# Позывной над верхней (смотрящей вверх) гранью — НАД знаком.
	var callsign := ""
	if squad != null and is_instance_valid(squad) and squad.has_method("get_callsign"):
		callsign = String(squad.get_callsign())
	if callsign != "":
		var font_size := 9
		var text_size: Vector2 = _font.get_string_size(callsign, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var pos := Vector2(cx - text_size.x * 0.5, top - 5.0)
		draw_rect(
			Rect2(pos + Vector2(-3.0, -text_size.y + 2.0), text_size + Vector2(6.0, 4.0)),
			C_LABEL_BG
		)
		draw_string(_font, pos, callsign, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


## Череп: черепная коробка, челюсть, глазницы, нос, зубы. Размер ~15×14 px.
func _draw_skull(center: Vector2, col: Color, selected: bool) -> void:
	var dark := Color(0.02, 0.09, 0.04, 0.95)
	var r := 5.2
	# Черепная коробка.
	draw_circle(center + Vector2(0.0, -1.2), r, col)
	# Челюсть (уже коробки).
	draw_rect(Rect2(center.x - 2.6, center.y + 2.2, 5.2, 3.6), col)
	# Глазницы.
	draw_circle(center + Vector2(-2.1, -1.0), 1.75, dark)
	draw_circle(center + Vector2(2.1, -1.0), 1.75, dark)
	# Нос (треугольник).
	draw_colored_polygon(
		PackedVector2Array([
			center + Vector2(0.0, 0.6),
			center + Vector2(-1.1, 2.3),
			center + Vector2(1.1, 2.3),
		]), dark
	)
	# Зубы (вертикальные прорези в челюсти).
	for i in range(-1, 2):
		draw_line(
			center + Vector2(float(i) * 1.5, 3.0),
			center + Vector2(float(i) * 1.5, 5.3),
			dark, 0.9
		)


## Зелёная полупрозрачная рамка выделения (зажатая ЛКМ): заливка + контур +
## уголки (в стиле HUD/System Shock).
func _draw_selection_box(rect: Rect2) -> void:
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	draw_rect(rect, C_BOX_FILL, true)
	draw_rect(rect, C_BOX_BORDER, false, 1.5)
	# Внутренний тонкий контур (мягкая двойная линия).
	if rect.size.x > 10.0 and rect.size.y > 10.0:
		var inner := rect.grow(-3.0)
		draw_rect(inner, Color(C_BOX_BORDER.r, C_BOX_BORDER.g, C_BOX_BORDER.b, 0.35), false, 1.0)
	# Уголки рамки — чуть толще, чтобы читались на светлом фоне.
	var arm := clampf(minf(rect.size.x, rect.size.y) * 0.3, 8.0, 24.0)
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x
	var y1 := rect.end.y
	draw_line(Vector2(x0, y0), Vector2(x0 + arm, y0), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x0, y0), Vector2(x0, y0 + arm), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x1, y0), Vector2(x1 - arm, y0), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x1, y0), Vector2(x1, y0 + arm), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x0, y1), Vector2(x0 + arm, y1), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x0, y1), Vector2(x0, y1 - arm), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x1, y1), Vector2(x1 - arm, y1), C_BOX_BORDER, 2.5)
	draw_line(Vector2(x1, y1), Vector2(x1, y1 - arm), C_BOX_BORDER, 2.5)
