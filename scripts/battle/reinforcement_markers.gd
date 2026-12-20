class_name ReinforcementMarkers
extends Control
## UI-4/UI-5 + Юнит-1: 2D-маркеры отрядов поверх мира.
##
## Рисуются в экранных координатах, поэтому размер не зависит от зума:
## 3D-бойцы на дальнем плане (камера ~700 м) — лишь несколько пикселей,
## а маркер остаётся читаемым и кликабельным на любом удалении.
## Слой — CanvasLayer 9 (под HUD 10, над постом 5). Мышь не ловит:
## клики обрабатывает ReinforcementController.
##
## API отряда (InfantrySquad) — тот же, что был у прежней заглушки:
## get_center(), get_footprint_radius(), get_callsign().
##
## UI-5:
##   • вокруг отряда — КВАДРАТНАЯ рамка «углами» как в System Shock 2
##     (тонкая двойная линия: толстый внешний + мягкий внутренний уголок);
##     ЦВЕТ ПО КОМАНДЕ: свой отряд — зелёная, при выделении — заметно
##     ярче-зелёная; вражеский — красная, при выделении — ярко-красная;
##     наведение — светлее (только для НЕвыделенных отрядов);
##   • выделение не кружком, а прямоугольной рамкой ЛКМ (drag): зелёная
##     полупрозрачная заливка + рамка #66ff99 + уголки.
##   • ТЕЛА бойцов при выделении НЕ перекрашиваются: они всегда в цветах из
##     данных отряда (см. InfantryVisual.refresh_colors).
##
## МОРАЛЬ: состояние отряда (норма / прижат / отступает) видно ПО РАМКЕ на поле
## (цвет уголков) и КОРОТКОЙ ПОДПИСЬЮ под тактическим знаком. Показывается для
## выделенных отрядов и для того, на кого наведена мышь (в игре — hovered, в
## панели состава — ui_hovered): остальные отряды подписи не получают. Подпись
## берётся из данных отряда (get_morale_state().label) — здесь чисел нет.

const C_FRAME := Color(0.4, 1.0, 0.6, 0.95)
const C_FRAME_HOVER := Color(0.72, 1.0, 0.8, 1.0)
## R1: выделенный отряд красится ПО КОМАНДЕ, а не одним жёлтым цветом:
## свой — ярче-зелёная рамка, враг — ярко-красная. Тела бойцов при этом
## не перекрашиваются (всегда цвет из данных отряда).
const C_SELECTED_OWN := Color(0.62, 1.0, 0.78, 1.0)      # выделенный свой: ярче-зелёная
const C_SELECTED_OWN_SOFT := Color(0.62, 1.0, 0.78, 0.45)
const C_SELECTED_ENEMY := Color(1.0, 0.45, 0.36, 1.0)    # выделенный враг: ярко-красная
const C_SELECTED_ENEMY_SOFT := Color(1.0, 0.45, 0.36, 0.45)
const C_BOX_FILL := Color(0.207843, 1.0, 0.435294, 0.20)
const C_BOX_BORDER := Color(0.4, 1.0, 0.6, 0.95)
const C_LABEL_BG := Color(0.02, 0.09, 0.04, 0.72)
## R1: вражеский отряд (squad.team == "enemy") — тревожно-красный (README §6).
const C_ENEMY := Color(1.0, 0.333333, 0.2, 1.0)        # #ff5533
const C_ENEMY_HOVER := Color(1.0, 0.51, 0.4, 1.0)
const C_ENEMY_SOFT := Color(1.0, 0.333333, 0.2, 0.45)

## МОРАЛЬ: цвета состояния отряда на поле (рамка-уголки и подпись под знаком).
## НОРМА — цвет команды (как раньше), ПРИЖАТ — жёлто-тревожный, ОТСТУПАЕТ —
## тёмно-красный. Состояние видно и в панели, и на поле — одна подпись.
const C_STATE_PINNED := Color(1.0, 0.78, 0.2, 1.0)      # прижат
const C_STATE_ROUTED := Color(1.0, 0.2, 0.15, 1.0)      # отступает

var controller: Node = null
var _font: Font = null
var _selection_active := false
var _selection_rect := Rect2()
## РАЗВОРОТ СТРОЯ (зажатая ПКМ): точки будущих центров отрядов на земле.
## Пусто/active = false — превью не рисуется.
var _deploy_points: Array = []
var _deploy_active := false

## МОРАЛЬ: состояния отряда — те же числа, что у InfantryMorale (STATE_*):
## 0 норма, 1 прижат, 2 отступает. Здесь только имена для цвета рамки.
const STATE_NORMAL := 0
const STATE_PINNED := 1
const STATE_ROUTED := 2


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


## РАЗВОРОТ СТРОЯ: точки будущих центров отрядов (МИРОВЫЕ, XZ) при зажатой ПКМ.
## points — точки на земле: первая — точка нажатия, далее — центры по линии строя.
## active = false — превью убрать. Как у set_selection_box: только запоминаем и
## просим перерисовку, вся отрисовка — в _draw.
func set_deploy_preview(points: Array, active: bool) -> void:
	_deploy_points = points
	_deploy_active = active
	queue_redraw()


func _process(_delta: float) -> void:
	if controller == null or DevFlags.no_logic():
		return
	if controller.get_squads().is_empty() and not _selection_active and not _deploy_active:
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
		# R1: враг — тревожно-красный (README §6), свои — как было (зелёные).
		var is_enemy := String(squad.team) == "enemy"
		var col := C_FRAME
		if is_sel:
			# R1: выделенный — цвет по команде (свой ярче-зелёный, враг ярко-красный).
			col = C_SELECTED_ENEMY if is_enemy else C_SELECTED_OWN
		elif is_enemy:
			col = C_ENEMY
		# ПОДСВЕТКА (обе стороны): наведение в ИГРЕ (hovered) и наведение на плитку
		# панели состава (is_ui_hovered) дают ОДИН эффект — яркую рамку.
		if not is_sel and (squad == hovered or controller.is_ui_hovered(squad)):
			if is_enemy:
				col = C_ENEMY_HOVER
			else:
				col = C_FRAME_HOVER
		# МОРАЛЬ: состояние отряда красит рамку поверх цвета команды (прижат —
		# жёлтый, отступает — тёмно-красный), чтобы состояние читалось на поле.
		var morale_state: Dictionary = _morale_state(squad)
		var state := int(morale_state.get("state", 0))
		if state == STATE_ROUTED:
			col = C_STATE_ROUTED
		elif state == STATE_PINNED:
			col = C_STATE_PINNED
		_draw_bracket_frame(frame, col, is_sel, is_enemy)
		_draw_tactical_sign(frame, col, is_sel, squad)
		# МОРАЛЬ: подпись состояния — ТОЛЬКО для выделенных и наведённых отрядов.
		if is_sel or squad == hovered or controller.is_ui_hovered(squad):
			_draw_state_label(frame, String(morale_state.get("label", "")), col)
	# Рамка выделения рисуется поверх маркеров (под HUD).
	if _selection_active:
		_draw_selection_box(_selection_rect)
	# РАЗВОРОТ СТРОЯ: превью будущих центров — поверх всего (видно и без отрядов).
	if _deploy_active:
		_draw_deploy_preview()


## МОРАЛЬ: состояние отряда из его данных (get_morale_state): доля, очки,
## максимум, состояние, подпись. Пустой словарь — данных нет (мок/заглушка).
func _morale_state(squad) -> Dictionary:
	if squad == null or not is_instance_valid(squad):
		return {}
	if not squad.has_method("get_morale_state"):
		return {}
	return squad.get_morale_state()


## МОРАЛЬ: короткая подпись состояния ПОД тактическим знаком (ромбом). Рисуется
## только для выделенных и наведённых отрядов (решает _draw).
func _draw_state_label(frame: Rect2, text: String, col: Color) -> void:
	if text == "":
		return
	var font_size := 8
	var text_size: Vector2 = _font.get_string_size(
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pos := Vector2(frame.get_center().x - text_size.x * 0.5, frame.end.y + 11.0)
	var shadow := Color(0.02, 0.09, 0.04, 0.85)
	for offset in [Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0)]:
		draw_string(_font, pos + offset, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow)
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


## Квадратная рамка «углами» (System Shock 2): 4 L-образных уголка.
## Двойная линия: толстый внешний + мягкий внутренний (как рамки HUD).
## R1: вражеский отряд — мягкий внутренний уголок тоже тревожно-красный;
## у выделенного мягкий уголок берётся по команде (ярко-красный/ярче-зелёный).
func _draw_bracket_frame(rect: Rect2, col: Color, selected: bool,
		is_enemy: bool = false) -> void:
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
	var soft := Color(col.r, col.g, col.b, 0.42)
	if selected:
		# R1: мягкий внутренний уголок выделенного — по команде, как и рамка.
		soft = C_SELECTED_ENEMY_SOFT if is_enemy else C_SELECTED_OWN_SOFT
	elif is_enemy:
		soft = C_ENEMY_SOFT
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


## Тактический знак Шварцвальденской армии над отрядом: РОМБ (пустой внутри),
## обозначение мотострелкового отделения; над верхней вершиной — позывной
## отряда (из списка, закреплён за отрядом), БЕЗ фона, с отступом от знака.
## Подписей «ОТДЕЛЕНИЕ» нет. Знак рисуется НАД отрядом, рамка-уголки начинается
## ниже знака.
## Ромб равносторонний (диагонали равны, ширина = высота), пустой внутри.
const SIGN_HALF_W := 15.0
const SIGN_HALF_H := 15.0
const SIGN_GAP := 5.0
## Зазор между нижней точкой текста позывного и верхней вершиной ромба:
## имя не должно пересекаться со знаком.
const CALLSIGN_GAP := 12.0

func _draw_tactical_sign(frame: Rect2, col: Color, selected: bool, squad) -> void:
	var cx := frame.get_center().x
	var sign_h := SIGN_HALF_H * 2.0
	var top := frame.position.y - SIGN_GAP - sign_h
	var cy := top + SIGN_HALF_H
	var points := PackedVector2Array([
		Vector2(cx, top),
		Vector2(cx + SIGN_HALF_W, cy),
		Vector2(cx, top + sign_h),
		Vector2(cx - SIGN_HALF_W, cy),
		Vector2(cx, top),
	])
	# Пустой внутри ромб: только контур (тёмная подложка для контраста + цвет).
	draw_polyline(points, Color(0.02, 0.09, 0.04, 0.9), 4.0 if not selected else 4.5, true)
	draw_polyline(points, col, 2.0 if not selected else 2.5, true)
	# Позывной над верхней вершиной — БЕЗ фона, с зазором до знака.
	var callsign := ""
	if squad != null and is_instance_valid(squad) and squad.has_method("get_callsign"):
		callsign = String(squad.get_callsign())
	if callsign != "":
		var font_size := 9
		var text_size: Vector2 = _font.get_string_size(callsign, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var pos := Vector2(cx - text_size.x * 0.5, top - CALLSIGN_GAP)
		# Тень-обводка (не фон): смещённый тёмный текст под основным.
		var shadow := Color(0.02, 0.09, 0.04, 0.85)
		for offset in [Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0)]:
			draw_string(_font, pos + offset, callsign, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow)
		draw_string(_font, pos, callsign, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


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


## РАЗВОРОТ СТРОЯ (зажатая ПКМ): кружки будущих центров отрядов по линии строя.
## Точки — МИРОВЫЕ (XZ), в экран переводит контроллер (world_to_canvas); кружки
## ТОНКИЕ, БЕЗ ЗАЛИВКИ — как кружки превью постановки отряда. Первая точка —
## точка нажатия: рисуется ярче, остальные — тем же цветом мягче.
func _draw_deploy_preview() -> void:
	if _deploy_points.is_empty():
		return
	for index in range(_deploy_points.size()):
		var point: Vector3 = _deploy_points[index]
		var c: Vector2 = controller.world_to_canvas(point)
		if c == Vector2.INF:
			continue
		# Радиус кружка — по проекции реального радиуса круга отряда, но не
		# меньше читаемого минимума (на дальнем зуме круг — пара пикселей).
		var radius := 5.0
		var edge: Vector2 = controller.world_to_canvas(point + Vector3(1.0, 0.0, 0.0))
		if edge != Vector2.INF:
			radius = clampf((edge - c).length(), 5.0, 60.0)
		var col := C_FRAME if index == 0 else Color(C_FRAME.r, C_FRAME.g, C_FRAME.b, 0.7)
		draw_arc(c, radius, 0.0, TAU, 32, col, 1.0, true)
		# Точка нажатия — перекрестие, чтобы центр строя читался однозначно.
		if index == 0:
			var tick := radius * 0.6
			draw_line(c - Vector2(tick, 0.0), c + Vector2(tick, 0.0), col, 1.0)
			draw_line(c - Vector2(0.0, tick), c + Vector2(0.0, tick), col, 1.0)
