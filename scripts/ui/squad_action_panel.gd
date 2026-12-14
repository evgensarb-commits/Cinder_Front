class_name SquadActionPanel
extends Control

## INF-3 UI — ПАНЕЛЬ ОСОБЫХ ДЕЙСТВИЙ ОТРЯДА (правая сторона).
##
## Требования автора:
##   · справа, ширина = 15 % экрана, высота = 15 % экрана;
##   · действия — ПЛИТКАМИ (сетка 2 колонки);
##   · при наведении на плитку — подробное описание, что она делает;
##   · сейчас: окопка и переключение режима пулемёта; дальше сюда добавятся
##     новые действия (достаточно добавить запись в _build_actions()).
##
## Всё рисуется через _draw() — один draw call. Наведение определяется
## по позиции мыши, без нод на плитку.

## Ширина панели как доля экрана.
@export var width_ratio: float = 0.15
## Высота панели как доля экрана.
@export var height_ratio: float = 0.15
## Отступ от правого края, px.
@export var margin_right: float = 12.0
## Отступ сверху, px.
@export var margin_top: float = 12.0
## Колонок в сетке плиток. 3 — чтобы 6 действий влезали в 15 % высоты.
@export var columns: int = 3

@export var background_color: Color = Color(0.05, 0.06, 0.05, 0.92)
@export var border_color: Color = Color(0.42, 0.58, 0.38, 0.85)
@export var text_color: Color = Color(0.88, 0.92, 0.84, 1.0)
@export var dim_color: Color = Color(0.55, 0.60, 0.54, 1.0)
@export var tile_color: Color = Color(0.16, 0.19, 0.15, 1.0)
@export var tile_hover_color: Color = Color(0.26, 0.33, 0.22, 1.0)
@export var tile_active_color: Color = Color(0.36, 0.48, 0.30, 1.0)
@export var tile_disabled_color: Color = Color(0.14, 0.14, 0.13, 1.0)
@export var accent_color: Color = Color(0.92, 0.78, 0.32, 1.0)

## Выбранный отряд (панель работает с ним).
var squad: Squad
## Прямоугольники плиток: {rect, id, label, enabled}.
var _tiles: Array[Dictionary] = []
## id плитки под курсором (или "").
var _hovered: String = ""
## Фактические размеры, px.
var _panel_rect: Rect2 = Rect2()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# НЕ используем anchors: Godot пересчитывает size в layout-проходе, а _draw()
	# вызывается раньше — панель рисовалась в старых (нулевых) границах и
	# выглядела обрезанной. Задаём position/size явно в _update_geometry().
	_update_geometry()
	visible = false
	set_process(true)


## Защита от рекурсии: _update_geometry() выставляет size, это снова шлёт
## NOTIFICATION_RESIZED, и без флага получался бесконечный цикл (stack overflow).
var _updating_geometry: bool = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and not _updating_geometry:
		_update_geometry()


func _update_geometry() -> void:
	if _updating_geometry:
		return
	_updating_geometry = true
	var screen := get_viewport_rect().size
	if screen.x < 10.0 or screen.y < 10.0:
		screen = Vector2(1600.0, 900.0)
	var panel_width := screen.x * width_ratio
	var panel_height := screen.y * height_ratio
	# Правый нижний угол, вплотную к кромкам.
	position = Vector2(screen.x - panel_width, screen.y - panel_height)
	size = Vector2(panel_width, panel_height)
	_panel_rect = Rect2(Vector2.ZERO, size)
	_updating_geometry = false
	queue_redraw()


func set_squad(value: Squad) -> void:
	squad = value
	visible = value != null and is_instance_valid(value)
	_update_geometry()
	queue_redraw()


func _process(_delta: float) -> void:
	if not visible:
		return
	var mouse := get_local_mouse_position()
	var previous := _hovered
	_hovered = ""
	for entry in _tiles:
		var rect: Rect2 = entry.get("rect")
		if rect.has_point(mouse):
			_hovered = str(entry.get("id", ""))
			break
	if _hovered != previous:
		queue_redraw()


# ============================================================================
# СПИСОК ДЕЙСТВИЙ
# ============================================================================

## Собрать список действий для текущего отряда.
## Каждое действие: id, label, hint (подробное описание), enabled.
## Чтобы добавить новое действие — дописать сюда запись и обработчик в _apply().
func _build_actions() -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if squad == null or not is_instance_valid(squad):
		return actions

	# --- ОКОПКА ---
	var digging := squad.is_digging()
	var place := squad.current_cover_place()
	var has_foxhole := place != null and place.def != null and place.def.id == "foxhole"
	var needs_more := has_foxhole and place.free_slots() < squad.alive_count()
	var dig_label := "ОКОПАТЬ"
	if digging:
		dig_label = "ОТМЕНИТЬ"
	elif needs_more:
		dig_label = "ДОКОПАТЬ"
	var dig_hint := "30 секунд. Слотов = живых бойцов. Движение прерывает окопку, огонь — нет. Защита как у мусора: баллистика ×0.85, фугас ×0.95. Окоп остаётся на карте после ухода."
	if digging:
		dig_hint = "Идёт окопка: %.0f%%. Нажмите, чтобы отменить." % (
			squad.dig_progress * 100.0)
	elif needs_more:
		dig_hint = "В окопе не хватает мест. 30 секунд добавят слотов по числу живых бойцов."
	actions.append({
		"id": "dig",
		"label": dig_label,
		"hint": dig_hint,
		"enabled": squad.alive_count() > 0,
		"active": digging,
	})

	# --- РЕЖИМЫ ОГНЯ (перенесено из левой панели отряда) ---
	for mode in FirePolicy.ORDER:
		# Короткие подписи: полные не влезают в плитку 15-процентной панели.
		var mode_label := "БЕЗ ПРИК."
		match mode:
			FirePolicy.Mode.RETURN_FIRE:
				mode_label = "ОТВЕТ."
			FirePolicy.Mode.HOLD_FIRE:
				mode_label = "НЕ СТРЕЛ."
		var mode_hint := ""
		match mode:
			FirePolicy.Mode.FIRE_AT_WILL:
				mode_hint = "Огонь без приказа: отделение само ищет цель в радиусе обзора и открывает огонь, как только цель видна."
			FirePolicy.Mode.RETURN_FIRE:
				mode_hint = "Ответный огонь: стрелять только по тем, кто уже обстрелял отделение. Память 8 секунд после последнего попадания."
			FirePolicy.Mode.HOLD_FIRE:
				mode_hint = "Не стрелять: полный запрет огня, включая ручной приказ по цели. Отделение только двигается."
		actions.append({
			"id": "fire_" + str(mode),
			"label": mode_label,
			"hint": mode_hint,
			"enabled": true,
			"active": squad.fire_mode == mode,
		})

	# --- РЕЖИМ ПУЛЕМЁТА ---
	var mg: WeaponGroup = squad.weapon_groups.get("mg")
	if mg != null and mg.enabled:
		var mode_hint := "Длинные очереди: 10 патронов за пакет, точность −20 пунктов, подавление 5. Лента 250 — ровно 25 пакетов."
		if mg.fire_mode == "short":
			mode_hint = "Короткие очереди: 5 патронов за пакет, точность +10 пунктов, подавление 2.5. Лента 250 — ровно 50 пакетов."
		actions.append({
			"id": "mg_mode",
			"label": "MG: " + mg.fire_mode_label().to_upper(),
			"hint": mode_hint,
			"enabled": true,
			"active": mg.fire_mode == "short",
		})

	# --- СТОП ---
	actions.append({
		"id": "stop",
		"label": "СТОП",
		"hint": "Сбросить все приказы: движение, ручную цель, очередь приказов, пристрелку. Автоматическая цель сохраняется — огонь возобновится по режиму.",
		"enabled": true,
		"active": false,
	})

	return actions


# ============================================================================
# РИСОВАНИЕ
# ============================================================================

func _draw() -> void:
	if squad == null or not is_instance_valid(squad):
		return
	var font := ThemeDB.fallback_font
	# Размер берём из size (задан в _update_geometry), а не из сохранённого rect:
	# так панель корректно реагирует на ресайз окна.
	var width := size.x
	var height := size.y
	if width < 10.0 or height < 10.0:
		return

	# Фон и рамка панели.
	draw_rect(Rect2(0.0, 0.0, width, height), background_color, true)
	draw_rect(Rect2(0.0, 0.0, width, height), border_color, false, 2.0)

	# Заголовок.
	draw_string(font, Vector2(8.0, 12.0), "ДЕЙСТВИЯ ОТРЯДА",
		HORIZONTAL_ALIGNMENT_LEFT, width - 16.0, 10, accent_color)
	draw_line(Vector2(6.0, 16.0), Vector2(width - 6.0, 16.0), border_color, 1.0)

	# Плитки.
	var actions := _build_actions()
	_tiles.clear()
	var top := 19.0
	var gap := 3.0
	# Колонок столько, чтобы все плитки влезли по высоте: минимум 2.
	var rows := int(ceil(float(actions.size()) / float(columns)))
	var tile_width := (width - gap * float(columns + 1)) / float(columns)
	var tile_height := (height - top - gap * float(rows + 1)) / float(maxi(rows, 1))
	# Ряды считаем по факту, плитки делят высоту поровну.
	rows = int(ceil(float(actions.size()) / float(columns)))
	tile_height = (height - top - gap * float(rows + 1)) / float(maxi(rows, 1))

	for index in range(actions.size()):
		var action: Dictionary = actions[index]
		var column := index % columns
		var row := index / columns
		var x := gap + float(column) * (tile_width + gap)
		var y := top + gap + float(row) * (tile_height + gap)
		var rect := Rect2(x, y, tile_width, tile_height)
		_tiles.append({
			"rect": rect,
			"id": str(action.get("id", "")),
			"label": str(action.get("label", "")),
			"enabled": bool(action.get("enabled", true)),
		})
		_draw_tile(font, rect, action, str(action.get("id", "")) == _hovered)

	# Подсказка внизу панели — для плитки под курсором.
	var hint := _hint_for(_hovered, actions)
	if not hint.is_empty():
		_draw_hint(font, width, height, hint)


## Одна плитка действия.
func _draw_tile(font: Font, rect: Rect2, action: Dictionary, hovered: bool) -> void:
	var enabled := bool(action.get("enabled", true))
	var active := bool(action.get("active", false))
	var colour := tile_color
	if not enabled:
		colour = tile_disabled_color
	elif hovered:
		colour = tile_hover_color
	elif active:
		colour = tile_active_color
	draw_rect(rect, colour, true)
	# Рамка: ярче при наведении, акцентная у включённого действия.
	var frame := accent_color if hovered else border_color
	if active:
		frame = accent_color
	draw_rect(rect, frame, false, 1.5 if not hovered else 2.5)

	# Метка действия — по центру, с переносом на две строки по «: ».
	var label := str(action.get("label", ""))
	var label_colour := text_color if enabled else dim_color
	var centre_y := rect.position.y + rect.size.y * 0.5
	var parts := label.split(": ")
	if parts.size() == 2:
		draw_string(font, Vector2(rect.position.x + 2.0, centre_y - 3.0),
			parts[0], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 4.0, 8, dim_color)
		draw_string(font, Vector2(rect.position.x + 2.0, centre_y + 9.0),
			parts[1], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 4.0, 9, label_colour)
	else:
		# Шрифт подбираем по длине: draw_string НЕ обрезает текст по ширине,
		# поэтому единственный способ уложить подпись — уменьшить кегль.
		var font_size := 9
		if label.length() > 7:
			font_size = 8
		if label.length() > 10:
			font_size = 7
		draw_string(font, Vector2(rect.position.x + 2.0, centre_y + 3.0),
			label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 4.0, font_size,
			label_colour)

	# Индикатор прогресса окопки — тонкая полоса внизу плитки.
	if str(action.get("id", "")) == "dig" and squad != null and squad.is_digging():
		var ratio := clampf(squad.dig_progress, 0.0, 1.0)
		draw_rect(Rect2(rect.position.x + 2.0, rect.position.y + rect.size.y - 4.0,
			(rect.size.x - 4.0) * ratio, 2.5), accent_color, true)


## Подробное описание действия под курсором.
##
## ВАЖНО: панель стоит ВНИЗУ, поэтому подсказка рисуется НАД ней (в области
## с отрицательным Y). Control не обрезает рисование по своим границам,
## так что подсказка видна поверх игрового поля.
func _draw_hint(font: Font, width: float, _height: float, hint: String) -> void:
	var box_height := 46.0
	var box := Rect2(0.0, -box_height - 4.0, width, box_height)
	draw_rect(box, Color(0.02, 0.03, 0.02, 0.96), true)
	draw_rect(box, accent_color, false, 1.0)
	# Перенос по словам: вручную, по 44 символа.
	var words := hint.split(" ")
	var lines: Array[String] = []
	var current := ""
	for word in words:
		if current.length() + word.length() + 1 > 44:
			lines.append(current)
			current = word
		else:
			current = word if current.is_empty() else current + " " + word
	if not current.is_empty():
		lines.append(current)
	for index in range(mini(lines.size(), 3)):
		draw_string(font, Vector2(box.position.x + 6.0,
			box.position.y + 14.0 + float(index) * 13.0), lines[index],
			HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 12.0, 9, text_color)


func _hint_for(id: String, actions: Array[Dictionary]) -> String:
	if id.is_empty():
		return ""
	for action in actions:
		if str(action.get("id", "")) == id:
			return str(action.get("hint", ""))
	return ""


# ============================================================================
# КЛИКИ
# ============================================================================

func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return
	for entry in _tiles:
		var rect: Rect2 = entry.get("rect")
		if rect.has_point(button.position):
			_apply(str(entry.get("id", "")))
			get_viewport().set_input_as_handled()
			queue_redraw()
			return


## Выполнить действие по id.
func _apply(id: String) -> void:
	if squad == null or not is_instance_valid(squad):
		return
	match id:
		"dig":
			if squad.is_digging():
				squad.cancel_digging("игрок")
				return
			var place := squad.current_cover_place()
			var needs_more := place != null and place.def != null \
				and place.def.id == "foxhole" and place.free_slots() < squad.alive_count()
			if needs_more:
				squad.start_digging_more()
			else:
				squad.start_digging()
		"mg_mode":
			var mg: WeaponGroup = squad.weapon_groups.get("mg")
			if mg != null:
				mg.toggle_fire_mode()
				print("[ПУЛЕМЁТ] режим → %s (точность %+.0f пт)" % [
					mg.fire_mode_label(), mg.accuracy_modifier()])
		"stop":
			squad.stop_all_orders()
		_:
			# Режимы огня: id вида "fire_0".
			if id.begins_with("fire_"):
				var mode_value := int(id.substr(5))
				squad.fire_mode = mode_value as FirePolicy.Mode
				print("[ОГОНЬ] режим → %s" % FirePolicy.label(squad.fire_mode))
			else:
				print("[ДЕЙСТВИЯ] неизвестное действие '%s'" % id)