class_name SelectionController
extends Node

## Выделение и приказы (docs/CAMERA.md, «Контролы»).
##
## ЛКМ:
##   - зажать и потянуть → рамка; отряд выделяется, если попал в рамку;
##   - короткий клик → выбор по стрелке-метке над отрядом, затем по кругу-площади
##     под отрядом, затем по экранной проекции бойца.
## ПКМ: приказ движения (камера НЕ вращается).
##
## Pick — служебный, разрешён MECHANICS §2e. На бойцах нет физики (CONCEPT §7).
## Камера находится автоматически (sibling "Camera"), экспорт — необязательный override.

signal squad_selected(squad: Squad)
## INF-3 UI: изменился состав группы выделенных отрядов.
signal selection_group_changed(squads: Array[Squad])
## Приказ отдан/изменён — Alt-оверлей и панель обновляют маршруты.
signal order_changed(squad: Squad)

@export var camera_override: Camera3D
## Группа, в которой лежат отделения (Squad добавляет себя сам).
@export var squads_group: StringName = &"squads"
## Сторона игрока: выделять можно ТОЛЬКО отряды этой стороны.
## Раньше pick-функции не проверяли team — врага можно было выделить как своего.
@export var player_team: String = "player"
## Порог в пикселях, после которого клик считается рамкой.
@export var drag_threshold: float = 6.0
## Радиус попадания по экранной проекции бойца, px.
@export var screen_pick_radius: float = 36.0
## Радиус попадания по стрелке-метке отряда, px.
@export var arrow_pick_radius: float = 46.0
@export_flags_3d_physics var pick_mask: int = 1
@export var max_ray_length: float = 2000.0
## Время двойного клика, с (ПКМ дважды по врагу = сближение).
@export var double_click_time: float = 0.35
## Радиус двойного клика, px.
@export var double_click_radius: float = 24.0

var _camera: Camera3D
var _selected: Squad
var _selection_box: SelectionBox
var _press_position: Vector2 = Vector2.ZERO
var _pressing: bool = false
var _dragging: bool = false
## Время и позиция последнего ПКМ — определение двойного клика.
var _last_right_click_time: float = -10.0
var _last_right_click_position: Vector2 = Vector2(-9999, -9999)
## Эффект прицела при приказе атаки (ставится из TestPolygon).
var aim_fx: AimFx
## Текущее состояние курсора: false — обычный, true — «враг под курсором».
var _enemy_cursor_active: bool = false
var _enemy_cursor_texture: ImageTexture
var _arrow_cursor_texture: ImageTexture
## POLY-1: курсор «можно войти в здание».
var _enter_cursor_texture: ImageTexture
var _enter_cursor_active: bool = false
## Реестр укрытий — для определения здания под курсором. Ставится из TestPolygon.
var cover_field: CoverField
## Здание под курсором (для отладки/тестов).
var hovered_building: CoverPlace


func _ready() -> void:
	_camera = camera_override
	if _camera == null:
		_camera = get_node_or_null("../Camera") as Camera3D
	if _camera == null:
		_camera = get_viewport().get_camera_3d()

	var layer := CanvasLayer.new()
	layer.name = "SelectionOverlay"
	layer.layer = 5
	add_child(layer)
	_selection_box = SelectionBox.new()
	_selection_box.name = "SelectionBox"
	layer.add_child(_selection_box)

	_enemy_cursor_texture = ImageTexture.create_from_image(_make_enemy_cursor_image())
	_arrow_cursor_texture = ImageTexture.create_from_image(_make_arrow_cursor_image())
	_enter_cursor_texture = ImageTexture.create_from_image(_make_enter_cursor_image())


## Индикация под курсором. Приоритет: враг → «можно войти в здание» → стрелка.
func _process(_delta: float) -> void:
	if _camera == null:
		return
	var mouse := get_viewport().get_mouse_position()

	var over_enemy := _enemy_at(mouse) != null
	var over_building := false
	hovered_building = null
	if not over_enemy:
		# Здание показываем только когда выбран СВОЙ отряд и в него можно войти.
		hovered_building = _building_under_cursor(mouse)
		over_building = hovered_building != null \
			and _selected != null and is_instance_valid(_selected) \
			and _selected.team == player_team \
			and cover_field != null \
			and cover_field.can_enter(hovered_building, _selected)

	if over_enemy == _enemy_cursor_active and over_building == _enter_cursor_active:
		return
	_enemy_cursor_active = over_enemy
	_enter_cursor_active = over_building

	if over_enemy:
		Input.set_custom_mouse_cursor(_enemy_cursor_texture, Input.CURSOR_ARROW, Vector2(16, 16))
	elif over_building:
		Input.set_custom_mouse_cursor(_enter_cursor_texture, Input.CURSOR_ARROW, Vector2(16, 16))
	else:
		Input.set_custom_mouse_cursor(_arrow_cursor_texture, Input.CURSOR_ARROW, Vector2(2, 2))


## Здание под экранной точкой (по мировой точке на земле/крыше).
func _building_under_cursor(screen_position: Vector2) -> CoverPlace:
	if cover_field == null:
		return null
	var ground: Variant = _pick_ground(screen_position)
	if ground == null:
		return null
	return cover_field.building_at(ground as Vector3)


## Курсор «можно войти в здание»: зелёная стрелка внутрь квадрата (дверь).
func _make_enter_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var green := Color(0.35, 1.0, 0.45, 1.0)
	# Квадрат-здание.
	for i in range(8, 24):
		image.set_pixel(i, 8, green)
		image.set_pixel(i, 23, green)
		image.set_pixel(8, i, green)
		image.set_pixel(23, i, green)
	# Стрелка внутрь (вниз), от верхней кромки к центру.
	for i in range(4):
		var y := 11 + i
		image.set_pixel(16 - i, y, green)
		image.set_pixel(16 + i, y, green)
	# Древко стрелки.
	for y in range(9, 16):
		image.set_pixel(16, y, green)
	return image


## Курсор-прицел для наведения на врага: красное перекрестие в кольце.
func _make_enemy_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var red := Color(1.0, 0.25, 0.2, 1.0)
	var centre := size / 2
	# Кольцо.
	for y in range(size):
		for x in range(size):
			var dx := float(x - centre)
			var dy := float(y - centre)
			var distance := sqrt(dx * dx + dy * dy)
			if distance >= 8.0 and distance <= 10.0:
				image.set_pixel(x, y, red)
	# Перекрестие (разрыв в центре, чтобы не мешать клику).
	for i in range(3, 7):
		image.set_pixel(centre, centre - i, red)
		image.set_pixel(centre, centre + i, red)
		image.set_pixel(centre - i, centre, red)
		image.set_pixel(centre + i, centre, red)
	return image


## Обычная стрелка-курсор (возврат после наведения на врага).
func _make_arrow_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var white := Color(1.0, 1.0, 1.0, 1.0)
	var outline := Color(0.0, 0.0, 0.0, 1.0)
	# Простая стрелка: треугольник вершиной в (2,2).
	for y in range(2, 18):
		for x in range(2, y + 1):
			if x >= 2:
				image.set_pixel(x, y, outline)
	for y in range(3, 16):
		for x in range(3, y):
			image.set_pixel(x, y, white)
	return image


func _unhandled_input(event: InputEvent) -> void:
	# КНОПКА F — СТОП: сброс всех приказов выбранного отряда (просьба автора).
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_F and key_event.pressed and not key_event.echo:
			if _selected != null and is_instance_valid(_selected):
				_selected.stop_all_orders()
				_notify_order_changed()
				get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_begin_drag(button.position)
			else:
				_end_drag(button.position)
			get_viewport().set_input_as_handled()
			return
		if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			if _handle_order(button.position):
				get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and _pressing:
		var motion := event as InputEventMouseMotion
		if not _dragging and motion.position.distance_to(_press_position) > drag_threshold:
			_dragging = true
		if _dragging:
			_selection_box.show_box(_press_position, motion.position)
			get_viewport().set_input_as_handled()


## Список выделенных отрядов (INF-3 UI: мультивыбор рамкой).
## При одиночном выделении содержит один элемент.
var _selected_list: Array[Squad] = []


func get_selected() -> Squad:
	return _selected


## Все выделенные отряды.
func get_selected_squads() -> Array[Squad]:
	return _selected_list.duplicate()


## Выделить РОВНО ОДИН отряд (сбрасывает группу).
## Нужно клику по плитке отряда в режиме группы.
func select_single(squad: Squad) -> void:
	_set_selected(squad)


## Вражеское отделение под курсором (для линии дистанции, INF-1 UI).
## Возвращает null, если курсор не над врагом.
func get_hovered_enemy() -> Squad:
	if not is_inside_tree():
		return null
	var mouse := get_viewport().get_mouse_position()
	return _enemy_at(mouse)


## Вражеское отделение под указанной экранной точкой.
func get_enemy_at(screen_position: Vector2) -> Squad:
	return _enemy_at(screen_position)


# --- рамка/клик ---

func _begin_drag(position: Vector2) -> void:
	_pressing = true
	_dragging = false
	_press_position = position


func _end_drag(position: Vector2) -> void:
	if not _pressing:
		return
	_pressing = false
	if _dragging:
		_dragging = false
		_selection_box.hide_box()
		var rect := Rect2(_press_position, Vector2.ZERO).expand(position).abs()
		var found := _squads_in_rect(rect)
		if found.size() > 1:
			# Несколько отрядов → режим группы (плитки отрядов на панели).
			_set_selected_group(found, found[0])
		else:
			_set_selected(found[0] if not found.is_empty() else null)
		return
	# Короткий клик — выбор по стрелке/кругу/бойцу.
	_set_selected(_squad_at_point_click(_press_position))


## Отряд, попавший в рамку: центр круга или любой боец внутри прямоугольника.
## Отряд, попавший в рамку (ближайший к центру) — для одиночного выбора.
## Только свои: вражеские отделения не выделяются.
func _squad_in_rect(rect: Rect2) -> Squad:
	var list := _squads_in_rect(rect)
	if list.is_empty():
		return null
	# Ближайший к центру рамки — «главный».
	var rect_center := rect.get_center()
	var best: Squad = list[0]
	var best_distance := INF
	for squad in list:
		var center_point := squad.get_footprint_center()
		var distance := INF
		if _can_see(center_point):
			distance = _project(center_point).distance_to(rect_center)
		if distance < best_distance:
			best_distance = distance
			best = squad
	return best


## ВСЕ свои отряды, попавшие в рамку (INF-3 UI: мультивыбор).
func _squads_in_rect(rect: Rect2) -> Array[Squad]:
	var result: Array[Squad] = []
	if rect.size.x < 2.0 and rect.size.y < 2.0:
		return result
	if _camera == null:
		return result
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if not _is_selectable(squad):
			continue
		var hit := false
		for soldier_position in squad.get_soldier_positions():
			var chest: Vector3 = soldier_position + Vector3(0.0, 0.9, 0.0)
			if not _can_see(chest):
				continue
			if rect.has_point(_project(chest)):
				hit = true
				break
		if not hit:
			var center := squad.get_footprint_center()
			if _can_see(center) and rect.has_point(_project(center)):
				hit = true
		if hit:
			result.append(squad)
	return result


## Можно ли выделить это отделение (только своя сторона).
func _is_selectable(squad: Squad) -> bool:
	return squad != null and squad.team == player_team


## Клик: стрелка над отрядом → круг под отрядом → проекция бойца.
func _squad_at_point_click(screen_position: Vector2) -> Squad:
	var by_arrow := _squad_by_arrow(screen_position)
	if by_arrow != null:
		return by_arrow
	var ground: Variant = _pick_ground(screen_position)
	if ground != null:
		var by_circle := _squad_by_circle(ground)
		if by_circle != null:
			return by_circle
	return _squad_by_soldier(screen_position)


## Клик по стрелке-метке (символ отряда над отделением).
func _squad_by_arrow(screen_position: Vector2) -> Squad:
	var best: Squad
	var best_distance := INF
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if not _is_selectable(squad):
			continue
		var arrow_point := squad.get_arrow_world_position()
		if not _can_see(arrow_point):
			continue
		var distance := _project(arrow_point).distance_to(screen_position)
		if distance <= arrow_pick_radius and distance < best_distance:
			best_distance = distance
			best = squad
	return best


## Клик внутри круга-площади отряда (круг = площадь построения).
func _squad_by_circle(ground_point: Vector3) -> Squad:
	var best: Squad
	var best_distance := INF
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if not _is_selectable(squad):
			continue
		var center := squad.get_footprint_center()
		var delta := Vector2(center.x - ground_point.x, center.z - ground_point.z)
		var distance := delta.length()
		if distance <= squad.get_footprint_radius() and distance < best_distance:
			best_distance = distance
			best = squad
	return best


## Клик по экранной проекции бойца (запасной вариант).
func _squad_by_soldier(screen_position: Vector2) -> Squad:
	var best: Squad
	var best_distance := screen_pick_radius
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if not _is_selectable(squad):
			continue
		for soldier_position in squad.get_soldier_positions():
			var chest: Vector3 = soldier_position + Vector3(0.0, 0.9, 0.0)
			if not _can_see(chest):
				continue
			var distance := _project(chest).distance_to(screen_position)
			if distance < best_distance:
				best_distance = distance
				best = squad
	return best


## Видна ли точка камерой (не за спиной).
func _can_see(world_point: Vector3) -> bool:
	if _camera == null:
		return false
	return not _camera.is_position_behind(world_point)


## Проекция мира на экран (проверяй _can_see до вызова).
func _project(world_point: Vector3) -> Vector2:
	return _camera.unproject_position(world_point)


func _set_selected(squad: Squad) -> void:
	# ВАЖНО: ранний выход по «тот же отряд» допустим ТОЛЬКО когда группа уже
	# сброшена. Иначе клик по главному отряду в режиме группы не снимал бы
	# выделение остальных — а это прямое требование автора.
	if _selected == squad and _selected_list.size() <= 1:
		return
	for entry in _selected_list:
		if entry != null and is_instance_valid(entry):
			entry.set_selected(false)
	_selected = squad
	# Одиночное выделение: список из одного элемента (или пустой).
	_selected_list.clear()
	if _selected != null:
		_selected.set_selected(true)
		_selected_list.append(_selected)
		print("Выделено отделение '%s' (%d бойцов)" % [_selected.squad_id, _selected.soldier_count()])
	else:
		print("Выделение снято")
	squad_selected.emit(_selected)
	selection_group_changed.emit(_selected_list.duplicate())


## Выделить ГРУППУ отрядов (рамка по нескольким).
## primary — отряд, который считается главным для панелей.
func _set_selected_group(list: Array[Squad], primary: Squad) -> void:
	for entry in _selected_list:
		if entry != null and is_instance_valid(entry):
			entry.set_selected(false)
	_selected_list = list.duplicate()
	_selected = primary
	for entry in _selected_list:
		if entry != null and is_instance_valid(entry):
			entry.set_selected(true)
	if _selected != null:
		print("Выделено отрядов: %d (главный '%s')" % [
			_selected_list.size(), _selected.squad_id])
	else:
		print("Выделение снято")
	squad_selected.emit(_selected)
	selection_group_changed.emit(_selected_list.duplicate())


# --- приказ ---

## ПКМ = контекстный приказ (M2.5):
##   - по СВОЕМУ отряду  → движение к нему (как к точке);
##   - по ВРАЖЕСКОМУ      → встать на месте и открыть огонь по указанной цели;
##   - двойной ПКМ по врагу → сблизиться на эффективную дистанцию и огонь;
##   - по земле           → движение;
## Shift + ПКМ           → приказ в ОЧЕРЕДЬ, а не сразу.
func _handle_order(screen_position: Vector2) -> bool:
	if _selected == null:
		return false

	var now := Time.get_ticks_msec() / 1000.0
	var is_double := (now - _last_right_click_time) <= double_click_time \
		and _last_right_click_position.distance_to(screen_position) <= double_click_radius
	_last_right_click_time = now
	_last_right_click_position = screen_position

	var queued := Input.is_physical_key_pressed(KEY_SHIFT)

	# 1) Клик по ВРАГУ — приказ атаки (одинарный/двойной).
	var enemy := _enemy_at(screen_position)
	if enemy != null:
		if queued:
			_selected.queue_order({
				"kind": "attack",
				"target": enemy,
				"close": is_double
			})
			_play_aim_fx(enemy)
			print("Приказ в очередь: атака '%s' (%s)" % [
				enemy.squad_id, "сближение" if is_double else "на месте"])
			return true
		var ok := _selected.order_attack_close(enemy) if is_double \
			else _selected.order_attack_hold(enemy)
		if not ok:
			return false
		# Прицел вокруг круга врага: 2 раза разъезжается-съезжается за 1 с.
		_play_aim_fx(enemy)
		_notify_order_changed()
		return true

	# 2) Клик по земле/своему — движение.
	var point: Variant = _pick_ground(screen_position)
	if point == null:
		return false
	var target: Vector3 = point
	if queued:
		_selected.queue_order({"kind": "move", "point": target})
		print("Приказ в очередь: движение (%.1f, %.1f)" % [target.x, target.z])
		_notify_order_changed()
		return true
	if not _selected.order_move_to(target):
		print("Приказ не выполнен: цель (%.1f, %.1f)" % [target.x, target.z])
		return false
	print("Приказ движения '%s' -> (%.1f, %.1f)" % [_selected.squad_id, target.x, target.z])
	_notify_order_changed()
	return true


func _notify_order_changed() -> void:
	order_changed.emit(_selected)


## Проиграть анимацию прицела вокруг круга вражеского отряда.
func _play_aim_fx(enemy: Squad) -> void:
	if aim_fx == null or enemy == null:
		return
	aim_fx.play(enemy.get_footprint_center(), enemy.get_footprint_radius())


## Вражеский отряд под курсором (для приказа атаки).
func _enemy_at(screen_position: Vector2) -> Squad:
	var best: Squad
	var best_distance := INF
	# Сначала стрелка/круг врага — они крупнее и точнее.
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if squad == null or squad.team == player_team:
			continue
		if squad.alive_count() <= 0:
			continue
		var arrow_point := squad.get_arrow_world_position()
		if _can_see(arrow_point):
			var distance := _project(arrow_point).distance_to(screen_position)
			if distance <= arrow_pick_radius and distance < best_distance:
				best_distance = distance
				best = squad
	if best != null:
		return best
	# Затем по кругу под врагом.
	var ground: Variant = _pick_ground(screen_position)
	if ground == null:
		return null
	var point: Vector3 = ground
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if squad == null or squad.team == player_team:
			continue
		if squad.alive_count() <= 0:
			continue
		var center := squad.get_footprint_center()
		var delta := Vector2(center.x - point.x, center.z - point.z)
		if delta.length() <= squad.get_footprint_radius() and delta.length() < best_distance:
			best_distance = delta.length()
			best = squad
	if best != null:
		return best
	# И по экранной проекции бойцов.
	best_distance = screen_pick_radius
	for node in get_tree().get_nodes_in_group(squads_group):
		var squad := node as Squad
		if squad == null or squad.team == player_team:
			continue
		if squad.alive_count() <= 0:
			continue
		for soldier_position in squad.get_soldier_positions():
			var chest: Vector3 = soldier_position + Vector3(0.0, 0.9, 0.0)
			if not _can_see(chest):
				continue
			var distance := _project(chest).distance_to(screen_position)
			if distance < best_distance:
				best_distance = distance
				best = squad
	return best


## Точка на земле/геометрии под курсором. Возвращает Vector3 или null.
func _pick_ground(screen_position: Vector2) -> Variant:
	if _camera == null:
		return null
	var world := get_viewport().get_world_3d()
	if world == null:
		return null
	var space := world.direct_space_state
	if space == null:
		return null
	var from := _camera.project_ray_origin(screen_position)
	var to := from + _camera.project_ray_normal(screen_position) * max_ray_length
	var query := PhysicsRayQueryParameters3D.create(from, to, pick_mask)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return null
	return hit["position"]
