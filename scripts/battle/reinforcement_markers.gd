class_name ReinforcementMarkers
extends Control
## UI-4: 2D-маркеры тестовых отрядов поверх мира (стрелка + подпись).
##
## Рисуются в экранных координатах, поэтому размер не зависит от зума:
## 3D-бойцы на дальнем плане (камера ~700 м) — лишь несколько пикселей,
## а маркер остаётся читаемым и кликабельным на любом удалении.
## Слой — CanvasLayer 9 (под HUD 10, над постом 5). Мышь не ловит:
## клики обрабатывает ReinforcementController (hit-test по маркеру/кругу).

var controller: Node = null
var _font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = load("res://assets/fonts/terminus.ttf") as Font
	if _font == null:
		_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	if controller == null or DevFlags.no_logic():
		return
	if controller.get_squads().is_empty():
		return
	queue_redraw()


func _draw() -> void:
	if controller == null:
		return
	var selected = controller.get_selected_squad()
	for squad in controller.get_squads():
		if squad == null or not is_instance_valid(squad):
			continue
		var anchor: Vector3 = squad.get_center() + Vector3(0.0, 1.0, 0.0)
		var screen: Vector2 = controller.world_to_canvas(anchor)
		if screen == Vector2.INF:
			continue
		if screen.x < -60.0 or screen.y < -60.0 or screen.x > size.x + 60.0 or screen.y > size.y + 60.0:
			continue
		var is_sel: bool = squad == selected
		var col := Color(1.0, 0.86, 0.25, 1.0) if is_sel else Color(0.4, 1.0, 0.6, 0.95)
		# Круг-площадь отряда в экранных координатах: 3D-кольцо на дальнем зуме
		# (камера ~700 м) меньше пикселя, поэтому дублируем его 2D-эллипсом —
		# читаемо и кликабельно на любом удалении.
		_draw_footprint_ellipse(squad, col)
		# Стрелка остриём вниз — к центру отряда на земле.
		var tip := screen + Vector2(0.0, -10.0)
		draw_colored_polygon(
			PackedVector2Array([tip, tip + Vector2(-6.0, -11.0), tip + Vector2(6.0, -11.0)]), col
		)
		draw_line(tip + Vector2(0.0, -11.0), tip + Vector2(0.0, -19.0), col, 1.5)
		# Подпись с тёмной подложкой (читаема на светлом небе и песке).
		var text := "ОТДЕЛЕНИЕ" if not is_sel else "ОТДЕЛЕНИЕ · ВЫДЕЛЕНО"
		var font_size := 9
		var text_size: Vector2 = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var pos := Vector2(screen.x - text_size.x * 0.5, tip.y - 23.0)
		draw_rect(
			Rect2(pos + Vector2(-3.0, -text_size.y + 2.0), text_size + Vector2(6.0, 4.0)),
			Color(0.02, 0.09, 0.04, 0.72)
		)
		draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


## Экранный эллипс, соответствующий кругу-площади отряда на земле (y=0).
## Радиус — тот же visual_radius, что у превью-круга и hit-test'а: на дальнем
## зуме круг не сжимается в точку (реальные 3.85 м на 700 м — ~6 px).
func _draw_footprint_ellipse(squad, col: Color) -> void:
	var center_w: Vector3 = squad.get_center()
	var radius: float = controller.visual_radius(squad)
	var c: Vector2 = controller.world_to_canvas(center_w)
	if c == Vector2.INF:
		return
	var ex: Vector2 = controller.world_to_canvas(center_w + Vector3(radius, 0.0, 0.0)) - c
	var ez: Vector2 = controller.world_to_canvas(center_w + Vector3(0.0, 0.0, radius)) - c
	if ex == Vector2.INF or ez == Vector2.INF:
		return
	if ex.length() < 0.5 and ez.length() < 0.5:
		return
	var points := PackedVector2Array()
	var segments := 40
	for i in range(segments + 1):
		var t := TAU * float(i) / float(segments)
		points.append(c + ex * cos(t) + ez * sin(t))
	draw_polyline(points, Color(col.r, col.g, col.b, 0.8), 1.5, true)
