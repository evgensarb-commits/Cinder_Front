# > SUPERSEDED by README и решением R1 (огонь = пер-выстрел, без пакетов/компрессии) от 2026-12. Временная база под пер-выстрел — НЕ удалять, переписать под per-shot. Актуальная спецификация — README.md.
class_name SquadRosterBar
extends Control

## INF-3 UI — НИЖНЯЯ ПАНЕЛЬ ОТРЯДА / ГРУППЫ ОТРЯДОВ.
##
## Требования автора:
##   · высота = 10 % экрана, ширина = весь экран;
##   · появляется ТОЛЬКО когда есть выделение;
##   · один отряд → плитки БОЙЦОВ (от 1 до 15, прокрутка при переполнении);
##   · несколько отрядов → плитки ОТРЯДОВ вместо бойцов;
##   · клик по плитке отряда в режиме группы → сбрасывает группу, выделяет один;
##   · клик по индикатору БК → отключает ЭТОТ тип оружия (для отладки стрельбы).
##
## Всё рисуется одним CanvasItem через _draw() — один draw call.
## Числа боезапаса берутся из WeaponGroup, а не из полей напрямую: у пулемёта
## патроны лежат в current_belt, а не в ammo_pool.

## Высота панели как доля экрана (10 %).
@export var height_ratio: float = 0.10
## Ширина панели как доля экрана. 85 % — правые 15 % занимает панель действий,
## иначе панели перекрывались бы в правом нижнем углу.
@export var width_ratio: float = 0.85
## Высота строки БК как доля ВЫСОТЫ ПАНЕЛИ.
@export var ammo_row_ratio: float = 0.42
## Минимальная высота панели, px (на маленьких окнах).
@export var min_height: float = 84.0
## Цвет фона панели.
@export var background_color: Color = Color(0.05, 0.06, 0.05, 0.92)
## Цвет рамки.
@export var border_color: Color = Color(0.42, 0.58, 0.38, 0.85)
## Цвет текста.
@export var text_color: Color = Color(0.88, 0.92, 0.84, 1.0)
## Цвет приглушённого текста.
@export var dim_color: Color = Color(0.55, 0.60, 0.54, 1.0)
## Цвет живого бойца.
@export var alive_color: Color = Color(0.36, 0.48, 0.30, 1.0)
## Цвет погибшего бойца.
@export var dead_color: Color = Color(0.26, 0.16, 0.16, 1.0)
## Цвет патронов.
@export var ammo_color: Color = Color(0.92, 0.78, 0.32, 1.0)
## Цвет пустого слота.
@export var empty_color: Color = Color(0.20, 0.21, 0.19, 1.0)
## Цвет отключённого оружия.
@export var disabled_color: Color = Color(0.55, 0.25, 0.22, 1.0)
## Цвет выделенной плитки.
@export var highlight_color: Color = Color(0.75, 0.90, 0.55, 1.0)
## Частота обновления, Гц.
@export var refresh_hz: float = 15.0

## Выбранный отряд (когда выделение одиночное).
var squad: Squad
## Выделенная группа отрядов (когда выделение множественное).
var squads: Array[Squad] = []
## weapon_id -> отображаемое имя (из data/weapons.json).
var weapon_names: Dictionary = {}
## Контроллер выделения — нужен для клика по плитке отряда.
var selection: SelectionController

## Сглаженный уровень магазина 0…1 (для анимации заполнения).
var _mag_level: float = 1.0
var _last_subpacket_index: int = 0
var _last_subpackets_total: int = 0
## Вспышка «магазин пополнен» (0…1, гаснет).
var _refill_flash: float = 0.0
## Таймер обновления.
var _elapsed: float = 0.0
## Прямоугольники плиток отрядов (для клика): {rect, squad}.
var _squad_tiles: Array[Dictionary] = []
## Прямоугольники индикаторов БК (для клика): {rect, group}.
var _ammo_rects: Array[Dictionary] = []
## Фактическая высота панели, px.
var _panel_height: float = 84.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	anchor_top = 1.0
	anchor_bottom = 1.0
	anchor_left = 0.0
	anchor_right = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	_update_geometry()
	# Панель видна ТОЛЬКО когда есть выделение.
	visible = false


## Пересчитать высоту и ширину панели от размера экрана.
func _update_geometry() -> void:
	if _updating_geometry:
		return
	_updating_geometry = true
	var screen := get_viewport_rect().size
	if screen.y < 10.0:
		screen.y = 1080.0
	if screen.x < 10.0:
		screen.x = 1920.0
	_panel_height = maxf(screen.y * height_ratio, min_height)
	# Оставляем правые 15 % панели действий — иначе перекрытие.
	var panel_width := screen.x * clampf(width_ratio, 0.5, 1.0)
	offset_left = 0.0
	offset_right = panel_width
	offset_top = -_panel_height
	offset_bottom = 0.0
	# ВАЖНО: задаём size явно — при anchors size не обновляется до layout-прохода,
	# а _draw() уже вызывается и рисует в старых границах.
	size = Vector2(panel_width, _panel_height)
	_updating_geometry = false


## Защита от рекурсии: _update_geometry() выставляет size, это снова шлёт
## NOTIFICATION_RESIZED, и без флага получался бесконечный цикл (stack overflow).
var _updating_geometry: bool = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and not _updating_geometry:
		_update_geometry()
		queue_redraw()


## Одиночное выделение.
func set_squad(value: Squad) -> void:
	squad = value
	squads.clear()
	if value != null and is_instance_valid(value):
		squads.append(value)
	_mag_level = 1.0
	_last_subpacket_index = 0
	_last_subpackets_total = 0
	_refill_flash = 0.0
	visible = value != null and is_instance_valid(value)
	_update_geometry()
	queue_redraw()


## Множественное выделение (рамка по нескольким отрядам).
func set_squads(value: Array[Squad]) -> void:
	squads = value.duplicate()
	squad = squads[0] if squads.size() == 1 else null
	_mag_level = 1.0
	_last_subpacket_index = 0
	_last_subpackets_total = 0
	_refill_flash = 0.0
	visible = not squads.is_empty()
	_update_geometry()
	queue_redraw()


## Сколько отрядов выделено.
func selected_count() -> int:
	return squads.size()


## Режим группы: несколько отрядов → плитки отрядов вместо бойцов.
func is_group_mode() -> bool:
	return squads.size() > 1


func _process(delta: float) -> void:
	if not visible:
		return
	if _refill_flash > 0.0:
		_refill_flash = maxf(_refill_flash - delta * 3.0, 0.0)
		queue_redraw()

	_elapsed += delta
	if _elapsed < 1.0 / maxf(refresh_hz, 1.0):
		return
	var step := _elapsed
	_elapsed = 0.0
	_animate(step)
	queue_redraw()


## Анимация магазина: следит за подпакетами и подтягивает уровень.
func _animate(delta: float) -> void:
	var group := _anim_group()
	if group == null:
		return
	var count := maxi(_barrel_count_of(group), 1)
	var index := group.subpacket_index
	var target := 1.0 - float(index) / float(count)
	if index < _last_subpacket_index or group.subpackets_total < _last_subpackets_total:
		_refill_flash = 1.0
		target = 1.0
	_last_subpacket_index = index
	_last_subpackets_total = group.subpackets_total
	_mag_level = lerpf(_mag_level, target, clampf(delta * 12.0, 0.0, 1.0))


## Группа, чей магазин анимируется (винтовки выбранного отряда).
func _anim_group() -> WeaponGroup:
	if squad == null or not is_instance_valid(squad):
		return null
	return squad.rifles


## Число живых стволов для группы (N).
func _barrel_count_of(group: WeaponGroup) -> int:
	if group == null:
		return 0
	if group.last_barrel_count > 0:
		return group.last_barrel_count
	if squad == null:
		return 0
	if group.group_id == "rifles":
		return squad.get_rifle_count()
	return 0


# ============================================================================
# РИСОВАНИЕ
# ============================================================================

func _draw() -> void:
	var width := size.x
	if width < 10.0:
		width = get_viewport_rect().size.x
	var height := _panel_height
	var font := ThemeDB.fallback_font

	# Фон и рамка.
	draw_rect(Rect2(0.0, 0.0, width, height), background_color, true)
	draw_line(Vector2(0.0, 0.5), Vector2(width, 0.5), border_color, 2.0)

	if squads.is_empty():
		draw_string(font, Vector2(14.0, height * 0.55), "Отряд не выбран",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, dim_color)
		return

	_squad_tiles.clear()
	_ammo_rects.clear()

	if is_group_mode():
		_draw_group_row(font, width, height)
		return

	# Одиночный отряд: строка БК сверху, плитки бойцов снизу.
	var ammo_height := height * ammo_row_ratio
	_draw_ammo_row(font, width, ammo_height)
	_draw_roster(font, width, height, ammo_height)


# ---------------------------------------------------------------- группа

## Режим группы: плитки ОТРЯДОВ вместо бойцов.
## Клик по плитке → сброс группы, выделение одного отряда.
func _draw_group_row(font: Font, width: float, height: float) -> void:
	var count := squads.size()
	var gap := 6.0
	var tile_width := minf(200.0, (width - gap * float(count + 1)) / float(count))
	var tile_height := height - 24.0
	var top := 16.0

	draw_string(font, Vector2(10.0, 12.0),
		"ГРУППА: %d отрядов — клик по плитке выделит один" % count,
		HORIZONTAL_ALIGNMENT_LEFT, width - 20.0, 11, dim_color)

	for index in range(count):
		var entry: Squad = squads[index]
		if entry == null or not is_instance_valid(entry):
			continue
		var x := gap + float(index) * (tile_width + gap)
		var rect := Rect2(x, top, tile_width, tile_height)
		_squad_tiles.append({"rect": rect, "squad": entry})

		var alive := entry.alive_count()
		var total := entry.soldier_count()
		var damaged := alive < total
		# Фон плитки: тусклее, если отряд потрёпан.
		var bg := alive_color if not damaged else Color(0.34, 0.36, 0.26, 1.0)
		draw_rect(rect, bg, true)
		draw_rect(rect, border_color, false, 1.5)
		# Полоска здоровья слева.
		var ratio := 0.0
		if entry.hp_max > 0.0:
			ratio = clampf(entry.hp_pool / entry.hp_max, 0.0, 1.0)
		draw_rect(Rect2(rect.position.x, rect.position.y, 3.0,
			rect.size.y * ratio), Color(0.55, 0.85, 0.45), true)

		draw_string(font, rect.position + Vector2(10.0, 18.0), entry.squad_id,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 14.0, 12, text_color)
		draw_string(font, rect.position + Vector2(10.0, 36.0),
			"%d / %d бойцов" % [alive, total],
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 14.0, 10, dim_color)
		if entry.suppression >= 30.0:
			draw_string(font, rect.position + Vector2(10.0, 52.0),
				CombatMath.suppression_label(entry.suppression),
				HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 14.0, 9,
				Color(0.95, 0.60, 0.30))


# ---------------------------------------------------------------- БК

func _draw_ammo_row(font: Font, width: float, ammo_height: float) -> void:
	var groups: Array[WeaponGroup] = []
	if squad != null and is_instance_valid(squad):
		for key in squad.weapon_groups.keys():
			var group: WeaponGroup = squad.weapon_groups[key]
			if group != null:
				groups.append(group)
	if groups.is_empty():
		return

	var column_width := width / float(groups.size())
	for index in range(groups.size()):
		var group := groups[index]
		var x := column_width * float(index) + 8.0
		var widget_width := column_width - 16.0
		var rect := Rect2(x, 4.0, widget_width, ammo_height - 8.0)
		# Прямоугольник для клика: отключение оружия.
		if group.enabled:
			_ammo_rects.append({"rect": rect, "group": group})
		_draw_weapon_widget(font, group, rect)


func _draw_weapon_widget(font: Font, group: WeaponGroup, rect: Rect2) -> void:
	var active := group.is_active()
	var known := group.enabled
	var weapon_label := str(weapon_names.get(group.weapon_id, group.weapon_name))
	var title_color := text_color if active else dim_color
	var x := rect.position.x
	var y := rect.position.y
	var widget_width := rect.size.x

	# Отключённое игроком оружие — красная рамка и пометка «ВЫКЛ».
	if known and group.user_disabled:
		draw_rect(rect, Color(disabled_color.r, disabled_color.g,
			disabled_color.b, 0.18), true)
		draw_rect(rect, disabled_color, false, 1.5)

	# Заголовок: имя оружия.
	draw_string(font, Vector2(x, y + 10.0), weapon_label,
		HORIZONTAL_ALIGNMENT_LEFT, widget_width, 11, title_color)

	# Числа БК справа. Спрашиваем у группы: у пулемёта патроны в ленте.
	# Показываем ПЛАВНЫЙ счётчик (дробный, убывает по ходу очереди).
	var ammo_text := "%d/%d" % [int(round(group.rounds_displayed())),
		group.ammo_max_total()]
	if known and group.user_disabled:
		ammo_text = "ВЫКЛ"
	elif not known:
		ammo_text = "—"
	draw_string(font, Vector2(x, y + 10.0), ammo_text,
		HORIZONTAL_ALIGNMENT_RIGHT, widget_width, 10,
		ammo_color if active else dim_color)

	var bar_rect := Rect2(x, y + 15.0, widget_width, rect.size.y - 17.0)
	match group.group_id:
		"rifles":
			_draw_magazine(bar_rect, group, active)
		"mg":
			_draw_belt(bar_rect, group, active, font)
		"rpg":
			_draw_carrots(bar_rect, group, active)
		_:
			_draw_tubes(bar_rect, group, active)


## Магазин: сегменты по числу подпакетов в цикле.
func _draw_magazine(rect: Rect2, group: WeaponGroup, active: bool) -> void:
	var count := maxi(group.last_barrel_count, 8)
	var gap := 2.0
	var cell_width := (rect.size.x - gap * float(count - 1)) / float(count)
	var level := _mag_level if group.group_id == "rifles" else 1.0
	var filled := int(round(level * float(count)))

	for index in range(count):
		var cell := Rect2(
			rect.position.x + float(index) * (cell_width + gap),
			rect.position.y + rect.size.y * 0.15,
			cell_width,
			rect.size.y * 0.62)
		var colour := empty_color
		if index < filled:
			colour = ammo_color if active else dim_color
		# Вспышка при пополнении — светлее.
		if _refill_flash > 0.0 and index < filled:
			colour = colour.lerp(Color(1.0, 1.0, 0.85), _refill_flash * 0.6)
		draw_rect(cell, colour, true)
	draw_rect(rect, border_color, false, 1.5)


## Лента: два ряда патронов, заполнение по ПЛАВНОМУ счётчику.
## Ромбики-«складку» убрал по указанию автора — они читались как артефакт.
func _draw_belt(rect: Rect2, group: WeaponGroup, active: bool, font: Font) -> void:
	var count := 48
	var gap := 1.0
	var cell_width := (rect.size.x - gap * float(count - 1)) / float(count)
	var total := group.ammo_max_total()
	# ПЛАВНЫЙ счётчик: дробное значение, убывает по ходу очереди.
	var ratio := 0.0
	if total > 0:
		ratio = clampf(group.rounds_displayed() / float(total), 0.0, 1.0)
	var filled := int(round(ratio * float(count)))
	var reloading := group.state == WeaponGroup.State.RELOADING

	for index in range(count):
		var x := rect.position.x + float(index) * (cell_width + gap)
		var colour := empty_color
		if index < filled:
			colour = ammo_color if active else dim_color
		# Верхний ряд.
		draw_rect(Rect2(x, rect.position.y + rect.size.y * 0.14,
			cell_width, rect.size.y * 0.30), colour, true)
		# Нижний ряд.
		draw_rect(Rect2(x, rect.position.y + rect.size.y * 0.56,
			cell_width, rect.size.y * 0.30), colour, true)

	draw_rect(rect, border_color, false, 1.5)

	if reloading:
		draw_string(font, Vector2(rect.position.x, rect.position.y
			+ rect.size.y - 1.0), "ПЕРЕЗАРЯДКА %.1f" % group.reload_timer,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, 9, Color(1.0, 0.45, 0.35))
	elif group.enabled:
		draw_string(font, Vector2(rect.position.x, rect.position.y
			+ rect.size.y - 1.0), group.fire_mode_label().to_upper(),
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, 9, dim_color)


## «Морковка» РПГ: несколько ракет.
func _draw_carrots(rect: Rect2, group: WeaponGroup, active: bool) -> void:
	var count := 4
	var gap := 8.0
	var slot_width := (rect.size.x - gap * float(count - 1)) / float(count)
	var ratio := 0.0
	if group.ammo_max_total() > 0:
		ratio = clampf(float(group.rounds_ready()) / float(group.ammo_max_total()),
			0.0, 1.0)
	var filled := int(round(ratio * float(count)))
	for index in range(count):
		var body := Rect2(
			rect.position.x + float(index) * (slot_width + gap),
			rect.position.y + rect.size.y * 0.25,
			slot_width * 0.72, rect.size.y * 0.42)
		draw_rect(body, ammo_color if (index < filled and active) else empty_color, true)
		# Нос ракеты — треугольник.
		var tip := PackedVector2Array([
			Vector2(body.position.x + body.size.x, body.position.y),
			Vector2(body.position.x + body.size.x + slot_width * 0.22,
				body.position.y + body.size.y * 0.5),
			Vector2(body.position.x + body.size.x, body.position.y + body.size.y),
		])
		draw_colored_polygon(tip,
			ammo_color if (index < filled and active) else empty_color)
	draw_rect(rect, border_color, false, 1.5)


## Подствольные заряды: короткие трубки.
func _draw_tubes(rect: Rect2, group: WeaponGroup, active: bool) -> void:
	var count := 4
	var gap := 6.0
	var slot_width := (rect.size.x - gap * float(count - 1)) / float(count)
	var ratio := 0.0
	if group.ammo_max_total() > 0:
		ratio = clampf(float(group.rounds_ready()) / float(group.ammo_max_total()),
			0.0, 1.0)
	var filled := int(round(ratio * float(count)))
	for index in range(count):
		var tube := Rect2(
			rect.position.x + float(index) * (slot_width + gap),
			rect.position.y + rect.size.y * 0.3,
			slot_width * 0.8, rect.size.y * 0.34)
		draw_rect(tube, ammo_color if (index < filled and active) else empty_color, true)
	draw_rect(rect, border_color, false, 1.5)


# ---------------------------------------------------------------- бойцы

## Плитки бойцов: от 1 до 15. Прокрутка не нужна — плитки сжимаются.
func _draw_roster(font: Font, width: float, _height: float,
		ammo_height: float) -> void:
	if squad == null or not is_instance_valid(squad):
		return
	var positions := squad.get_soldier_positions()
	var count := positions.size()
	if count <= 0:
		return

	var gap := 4.0
	var tile_width := (width - gap * float(count + 1)) / float(count)
	# Минимальная ширина плитки: если не влезает — рисуем только верхнюю строку.
	var top := ammo_height + 2.0
	var tile_height := _panel_height - top - 4.0
	var health := squad.health_values()
	var roles := squad.soldier_roles()

	for index in range(count):
		var x := gap + float(index) * (tile_width + gap)
		var rect := Rect2(x, top, tile_width, tile_height)
		var alive := index < health.size() and health[index] > 0.0
		draw_rect(rect, alive_color if alive else dead_color, true)
		draw_rect(rect, border_color, false, 1.0)

		var role_text := str(roles[index]) if index < roles.size() else "боец"
		var role_upper := role_text.to_upper()
		# Шрифт мельче при большом числе бойцов.
		var font_size := 11 if count <= 10 else 9
		draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 13.0),
			role_upper, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8.0, font_size,
			text_color if alive else dim_color)

		# Оружие бойца.
		var weapon_text := squad.soldier_weapon_label(index)
		draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 27.0),
			weapon_text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8.0,
			font_size - 1, dim_color)

		# Полоска здоровья.
		var hp_ratio := 0.0
		if index < health.size():
			hp_ratio = clampf(health[index], 0.0, 1.0)
		draw_rect(Rect2(rect.position.x + 2.0, rect.position.y + rect.size.y - 5.0,
			(rect.size.x - 4.0) * hp_ratio, 3.0),
			Color(0.55, 0.85, 0.45) if alive else dead_color, true)


# ============================================================================
# КЛИКИ
# ============================================================================

## Клик по панели: плитка отряда в режиме группы ИЛИ индикатор БК.
func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return
	var point := button.position

	# 1) Режим группы: клик по плитке отряда → выделить только его.
	if is_group_mode():
		for entry in _squad_tiles:
			var rect: Rect2 = entry.get("rect")
			if rect.has_point(point):
				var target: Squad = entry.get("squad")
				if selection != null and target != null:
					selection.select_single(target)
					get_viewport().set_input_as_handled()
				return
		return

	# 2) Клик по индикатору БК → отключить/включить ЭТОТ тип оружия.
	for entry in _ammo_rects:
		var rect: Rect2 = entry.get("rect")
		if rect.has_point(point):
			var group: WeaponGroup = entry.get("group")
			if group != null:
				var active := group.toggle_user_disabled()
				print("[ОРУЖИЕ] %s: %s" % [
					group.weapon_name, "ВКЛ" if active else "ВЫКЛ"])
				queue_redraw()
				get_viewport().set_input_as_handled()
			return