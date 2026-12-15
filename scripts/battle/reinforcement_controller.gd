class_name ReinforcementController
extends Node
## UI-4/UI-5: «ВЫЗОВ ПОДКРЕПЛЕНИЙ» — тестовый дружественный отряд для
## выделения и проверки UI. НЕ геймплей: без ИИ, стрельбы, приказов, сетки и урона.
##
## Поток:
##   1) кнопка «ВЫЗОВ ПОДКРЕПЛЕНИЙ» (HUD, верх-право) → begin_placement();
##   2) игра на паузе (get_tree().paused = true), курсор — стрелка,
##      под курсором на земле (y=0) круг-превью (TorusMesh + диск);
##   3) ЛКМ — отряд squad_nsr_rifle появляется в точке круга, пауза снимается,
##      отряд сразу выделяется (нижняя полоса UI-3 показывает его данные);
##      ПКМ / Esc — отмена.
##
## UI-5 (выделение и курсор в бою):
##   • курсор в игре — СВОЙ (не системный): стрелка в мире; зелёные «уголки»
##     при наведении на отряд; стрелка в режиме вызова; над кнопками HUD —
##     системный «палец» (mouse_default_cursor_shape в battle_hud.gd);
##   • ЛКМ зажать и потянуть — зелёная полупрозрачная рамка выделения; при
##     отпускании выделяются ВСЕ отряды, попавшие в рамку (мультивыбор);
##     короткий клик — выбор одного отряда (по рамке-уголкам или кругу);
##   • вокруг отряда — квадратная рамка «углами» как в System Shock 2
##     (2D, экранные координаты, видна на любом зуме).
##
## Данные — из data/squads.json, data/soldiers.json, data/weapons.json.
## Выделение — только для этого тестового отряда (реальный выбор отряда
## в геймплее по-прежнему не реализован).

const SQUAD_DEF_ID := "squad_nsr_rifle"
## Порог, после которого нажатие ЛКМ считается рамкой выделения (px).
const DRAG_THRESHOLD := 6.0
## Превью-круг на дальнем зуме не меньше этого углового размера (м):
## радиус = clamp(max(footprint, dist * factor), footprint, max).
const PREVIEW_DISTANCE_FACTOR := 0.045
const PREVIEW_MAX_RADIUS := 40.0
## Экранная рамка-уголки: половина стороны не меньше/не больше этих px.
const FRAME_MIN_HALF := 16.0
const FRAME_MAX_HALF := 130.0
const FRAME_PADDING := 1.25

var _battle: Node = null
var _camera: Camera3D = null
var _world_viewport: SubViewport = null
var _hud: BattleHUD = null
var _map_size := 2000.0

var _squad_def: Dictionary = {}
var _soldiers_by_id: Dictionary = {}
var _weapons_by_id: Dictionary = {}
var _footprint_radius := ReinforcementSquad.DEFAULT_FOOTPRINT_RADIUS

var _squads_root: Node3D = null
var _squads: Array[ReinforcementSquad] = []
var _selected: ReinforcementSquad = null
var _selected_list: Array[ReinforcementSquad] = []

var _placing := false
var _paused_by_placement := false
var _mouse_canvas := Vector2.ZERO
var _preview: Node3D = null
var _preview_disc: MeshInstance3D = null
var _preview_ring: MeshInstance3D = null
var _arrow_cursor: ImageTexture = null
var _hover_cursor: ImageTexture = null
## Текущее состояние курсора: "arrow" | "hover" | "placement".
var _cursor_state := ""
var _hovered: ReinforcementSquad = null
var _markers_layer: CanvasLayer = null
var _markers: ReinforcementMarkers = null

## UI-5: рамка выделения при зажатой ЛКМ (координаты canvas HUD).
var _pressing := false
var _dragging := false
var _press_pos := Vector2.ZERO
var _drag_pos := Vector2.ZERO


func _ready() -> void:
	# Ввод/обновление маркеров должны работать и на паузе (режим вызова).
	process_mode = Node.PROCESS_MODE_ALWAYS


## Вызывается из battle.gd после загрузки карты и HUD.
func setup(
		battle: Node,
		camera: Camera3D,
		world_viewport: SubViewport,
		hud: BattleHUD,
		map_size: float
	) -> void:
	_battle = battle
	_camera = camera
	_world_viewport = world_viewport
	_hud = hud
	_map_size = maxf(map_size, 1.0)

	_squad_def = DataLoader.load_squads().get(SQUAD_DEF_ID, {})
	_soldiers_by_id = DataLoader.load_soldiers()
	_weapons_by_id = DataLoader.load_weapons()
	if _squad_def.is_empty():
		push_warning("[UI-4] нет отделения '%s' в data/squads.json" % SQUAD_DEF_ID)
	else:
		var count := 0
		if _squad_def.get("soldier_ids") is Array:
			count = (_squad_def["soldier_ids"] as Array).size()
		_footprint_radius = ReinforcementSquad.compute_footprint_radius(_squad_def, count)

	_squads_root = Node3D.new()
	_squads_root.name = "Reinforcements"
	_world_viewport.add_child(_squads_root)
	_build_preview()
	_build_markers()
	_arrow_cursor = ImageTexture.create_from_image(_make_arrow_cursor_image())
	_hover_cursor = ImageTexture.create_from_image(_make_hover_cursor_image())
	# UI-5: в бою свой курсор-стрелка (не системный); дальше он динамический.
	_set_cursor_state("arrow")
	print("[UI-4] готов: отряд '%s' (%d бойцов), радиус круга %.2f м" % [
		SQUAD_DEF_ID, _soldier_count(), _footprint_radius])


func _process(_delta: float) -> void:
	# UI-5: курсор следует за камерой/мышью и вне движения мыши (камера едет
	# W/колесом — наведённый отряд меняется). В режиме вызова и на паузе
	# (меню/журнал) состояние курсора не трогаем.
	if _placing or _pressing:
		return
	if get_tree().paused:
		return
	if _hover_cursor == null:
		return
	var mouse := get_viewport().get_mouse_position()
	if mouse.x < 0.0 or mouse.y < 0.0:
		return
	if _hud != null and (_hud.is_modal_open() or _hud.is_mouse_over_hud(mouse)):
		_hovered = null
		_set_cursor_state("arrow")
		return
	_update_hover_cursor(mouse)


func _soldier_count() -> int:
	if _squad_def.get("soldier_ids") is Array:
		return (_squad_def["soldier_ids"] as Array).size()
	return 0


# ============================================================================
# ПРЕВЬЮ-КРУГ И 2D-МАРКЕРЫ
# ============================================================================

func _build_preview() -> void:
	_preview = Node3D.new()
	_preview.name = "ReinforcementPreview"
	_preview.visible = false
	_squads_root.add_child(_preview)

	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 1.0
	disc_mesh.bottom_radius = 1.0
	disc_mesh.height = 0.02
	disc_mesh.radial_segments = 48
	disc_mesh.rings = 1
	var disc_mat := StandardMaterial3D.new()
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc_mat.albedo_color = Color(0.207843, 1.0, 0.435294, 0.14)
	_preview_disc = MeshInstance3D.new()
	_preview_disc.name = "PreviewDisc"
	_preview_disc.mesh = disc_mesh
	_preview_disc.material_override = disc_mat
	_preview_disc.position = Vector3(0.0, 0.03, 0.0)
	_preview_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.add_child(_preview_disc)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.90
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 64
	ring_mesh.ring_segments = 4
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.albedo_color = Color(0.4, 1.0, 0.6, 0.95)
	_preview_ring = MeshInstance3D.new()
	_preview_ring.name = "PreviewRing"
	_preview_ring.mesh = ring_mesh
	_preview_ring.material_override = ring_mat
	_preview_ring.position = Vector3(0.0, 0.07, 0.0)
	_preview_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.add_child(_preview_ring)


func _build_markers() -> void:
	_markers_layer = CanvasLayer.new()
	_markers_layer.name = "ReinforcementMarkersLayer"
	_markers_layer.layer = 9  # под HUD (10), над постом (5)
	_markers_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_battle.add_child(_markers_layer)
	_markers = ReinforcementMarkers.new()
	_markers.name = "Markers"
	_markers.controller = self
	_markers.process_mode = Node.PROCESS_MODE_ALWAYS
	_markers_layer.add_child(_markers)
	_markers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ============================================================================
# ПУБЛИЧНЫЙ API (HUD / battle)
# ============================================================================

func is_placing() -> bool:
	return _placing


func get_squads() -> Array:
	return _squads


func get_selected_squad() -> ReinforcementSquad:
	return _selected


func get_selected_squads() -> Array:
	return _selected_list.duplicate()


## UI-5: отряд под курсором (для подсветки рамки-уголков).
func get_hovered_squad() -> ReinforcementSquad:
	return _hovered


func is_dragging() -> bool:
	return _dragging


## Текущая рамка выделения (canvas HUD) или Rect2() если не тянем.
func get_drag_rect() -> Rect2:
	if not _dragging:
		return Rect2()
	return Rect2(_press_pos, Vector2.ZERO).expand(_drag_pos).abs()


## Переключить режим вызова (кнопка HUD).
func toggle_placement() -> void:
	if _placing:
		cancel_placement()
	else:
		begin_placement()


## Войти в режим вызова: пауза, курсор-стрелка, круг под курсором.
func begin_placement() -> bool:
	if _placing:
		return true
	if _squad_def.is_empty():
		push_warning("[UI-4] данные отряда не загружены")
		return false
	if get_tree().paused:
		return false
	if _world_viewport == null or _camera == null:
		return false
	clear_selection()
	_reset_drag()
	_placing = true
	_hovered = null
	_paused_by_placement = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_set_cursor_state("placement")
	_mouse_canvas = get_viewport().get_mouse_position()
	if _hud != null:
		_hud.set_placement_active(true)
	_update_preview(_mouse_canvas)
	print("[UI-4] режим вызова: пауза; ЛКМ — поставить отряд, ПКМ / Esc — отмена")
	return true


## Выйти из режима вызова без спавна (ПКМ / Esc / повторная кнопка).
func cancel_placement() -> void:
	if not _placing:
		return
	_end_placement_state()
	_request_redraw()
	print("[UI-4] вызов отменён")


func _end_placement_state() -> void:
	_placing = false
	if _preview != null:
		_preview.visible = false
	if _paused_by_placement:
		_paused_by_placement = false
		get_tree().paused = false
	if _hud != null:
		_hud.set_placement_active(false)
	# UI-5: после выхода из вызова — снова свой курсор-стрелка (не системный).
	_set_cursor_state("arrow")


func select_squad(squad: ReinforcementSquad) -> void:
	if squad == null:
		clear_selection()
		return
	var list: Array = [squad]
	select_squads(list, squad)


## UI-5: выделить группу отрядов (рамка ЛКМ). primary — главный для нижней
## полосы; остальные тоже подсвечиваются (Selected).
func select_squads(squads: Array, primary: ReinforcementSquad = null) -> void:
	var clean: Array = []
	for squad in squads:
		if squad != null and is_instance_valid(squad) and not clean.has(squad):
			clean.append(squad)
	var new_primary: ReinforcementSquad = primary
	if new_primary == null and not clean.is_empty():
		new_primary = clean[0]
	# Снимаем подсветку со старых, ставим новым.
	for old in _selected_list:
		if old != null and is_instance_valid(old) and not clean.has(old):
			old.set_selected(false)
	_selected_list.clear()
	for squad in clean:
		_selected_list.append(squad)
		squad.set_selected(true)
	_selected = new_primary
	if _selected == null:
		if _hud != null:
			_hud.clear_squad_data()
		print("[UI-4] выделение снято")
	else:
		if _hud != null:
			_hud.show_squad_data(_selected.get_ui_data())
		if _selected_list.size() > 1:
			print("[UI-4] выделено отрядов: %d (главный '%s')" % [
				_selected_list.size(), _selected.squad_id])
		else:
			print("[UI-4] выбран тестовый отряд '%s'" % _selected.squad_id)
	_request_redraw()


func clear_selection() -> void:
	if _selected_list.is_empty() and _selected == null:
		return
	for old in _selected_list:
		if old != null and is_instance_valid(old):
			old.set_selected(false)
	_selected_list.clear()
	_selected = null
	if _hud != null:
		_hud.clear_squad_data()
	print("[UI-4] выделение снято")
	_request_redraw()


## Проекция мира в координаты корневого viewport (canvas-единицы HUD).
## Vector2.INF — точка за камерой/вне мира.
func world_to_canvas(world: Vector3) -> Vector2:
	if _camera == null or _world_viewport == null:
		return Vector2.INF
	if _camera.is_position_behind(world):
		return Vector2.INF
	var root_size := get_viewport().get_visible_rect().size
	var vp_size := Vector2(_world_viewport.size)
	if root_size.x < 1.0 or root_size.y < 1.0 or vp_size.x < 1.0 or vp_size.y < 1.0:
		return Vector2.INF
	return _camera.unproject_position(world) * (root_size / vp_size)


# ============================================================================
# ВВОД (вызывается из BattleHUD._unhandled_input)
# ============================================================================

## true — событие обработано (HUD помечает input как handled).
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_mouse_canvas = motion.position
		if _placing:
			_update_preview(_mouse_canvas)
			return true
		if _pressing:
			# UI-5: зажатая ЛКМ → рамка выделения после порога.
			if not _dragging and motion.position.distance_to(_press_pos) > DRAG_THRESHOLD:
				_dragging = true
				_set_cursor_state("arrow")
			if _dragging:
				_drag_pos = motion.position
				_sync_selection_box()
			return true
		# Наведение: динамический курсор (стрелка ↔ зелёные уголки).
		_update_hover_cursor(motion.position)
		return false  # не съедаем движение — камера (СКМ) должна его видеть

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if _placing:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_mouse_canvas = mb.position
				var point: Variant = _ground_point_at(_mouse_canvas, _footprint_radius)
				if point != null:
					_finish_placement_at(point)
				else:
					print("[UI-4] под курсором нет земли — выберите место на карте")
				return true
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				cancel_placement()
				return true
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				return true
			return false
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_mouse_canvas = mb.position
				_begin_drag(mb.position)
				return true
			if _pressing:
				_mouse_canvas = mb.position
				_end_drag(mb.position)
				return true
		return false

	if event is InputEventKey:
		var key := event as InputEventKey
		if _placing and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
			cancel_placement()
			return true
	return false


# ============================================================================
# UI-5: РАМКА ВЫДЕЛЕНИЯ (drag-ЛКМ) И КУРСОР
# ============================================================================

func _begin_drag(position: Vector2) -> void:
	_pressing = true
	_dragging = false
	_press_pos = position
	_drag_pos = position
	_set_cursor_state("arrow")


func _end_drag(position: Vector2) -> void:
	if not _pressing:
		return
	_pressing = false
	_drag_pos = position
	if _dragging:
		_dragging = false
		var rect := Rect2(_press_pos, Vector2.ZERO).expand(position).abs()
		_clear_selection_box()
		var found := _squads_in_rect(rect)
		if found.is_empty():
			clear_selection()
		else:
			select_squads(found, found[0])
		_update_hover_cursor(position)
		_request_redraw()
		return
	# Короткий клик — выбор одного отряда.
	_handle_click_select(_press_pos)
	_update_hover_cursor(position)


func _reset_drag() -> void:
	_pressing = false
	_dragging = false
	_clear_selection_box()


func _sync_selection_box() -> void:
	if _markers == null:
		return
	if _dragging:
		_markers.set_selection_box(get_drag_rect(), true)
	else:
		_markers.set_selection_box(Rect2(), false)


func _clear_selection_box() -> void:
	if _markers != null:
		_markers.set_selection_box(Rect2(), false)


func _squads_in_rect(rect: Rect2) -> Array:
	var found: Array = []
	if rect.size.x < 2.0 and rect.size.y < 2.0:
		return found
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var frame := squad_frame_rect(squad)
		if frame.size.x <= 0.0:
			continue
		# Отряд попал в рамку: центр или рамка-уголки пересекаются с рамкой.
		if frame.has_point(rect.get_center()) or frame.intersects(rect) \
				or rect.has_point(frame.get_center()):
			found.append(squad)
	return found


func _handle_click_select(mouse_canvas: Vector2) -> void:
	var hit := _squad_at(mouse_canvas)
	if hit != null:
		select_squad(hit)
	else:
		clear_selection()


## Радиус круга-площади для клика/2D-маркера: на дальнем зуме (камера ~700 м)
## реальный круг ~3.65 м — меньше 6 px, поэтому экранный радиус не меньше
## dist * factor (как у превью-круга при выборе точки).
func visual_radius(squad: ReinforcementSquad) -> float:
	var dist := _camera.global_position.distance_to(squad.get_center()) if _camera != null else 0.0
	return clampf(
		maxf(squad.get_footprint_radius(), dist * PREVIEW_DISTANCE_FACTOR),
		squad.get_footprint_radius(), PREVIEW_MAX_RADIUS
	)


## UI-5: экранная квадратная рамка вокруг отряда (как в System Shock 2).
## Центр — над отрядом (y=1 м), половина стороны — по проекции visual_radius
## (минимум FRAME_MIN_HALF px, чтобы уголки читались на дальнем зуме).
func squad_frame_rect(squad: ReinforcementSquad) -> Rect2:
	if squad == null or not is_instance_valid(squad):
		return Rect2()
	var center_w := squad.get_center()
	var c := world_to_canvas(center_w + Vector3(0.0, 1.0, 0.0))
	if c == Vector2.INF:
		return Rect2()
	var radius := visual_radius(squad)
	var ex := world_to_canvas(center_w + Vector3(radius, 0.0, 0.0)) - c
	var ez := world_to_canvas(center_w + Vector3(0.0, 0.0, radius)) - c
	var half := clampf(maxf(ex.length(), ez.length()) * FRAME_PADDING, FRAME_MIN_HALF, FRAME_MAX_HALF)
	# На очень дальнем зуме радиус уже раздут visual_radius; вертикальный
	# размер на земле сжат перспективой — квадрат берём по большему измерению.
	return Rect2(c - Vector2(half, half), Vector2(half * 2.0, half * 2.0))


## Курсор в мире: обычная стрелка ↔ зелёные «уголки» над выделяемым отрядом.
func _update_hover_cursor(mouse_canvas: Vector2) -> void:
	if _placing:
		_set_cursor_state("placement")
		return
	if _hud != null and _hud.is_mouse_over_hud(mouse_canvas):
		_hovered = null
		_set_cursor_state("arrow")
		return
	_hovered = _squad_at_marker(mouse_canvas)
	_set_cursor_state("hover" if _hovered != null else "arrow")


func _set_cursor_state(state: String) -> void:
	if state == _cursor_state:
		return
	if state == "hover" and _hover_cursor != null:
		_cursor_state = state
		Input.set_custom_mouse_cursor(_hover_cursor, Input.CURSOR_ARROW, Vector2(16.0, 16.0))
		return
	if _arrow_cursor != null:
		_cursor_state = state
		Input.set_custom_mouse_cursor(_arrow_cursor, Input.CURSOR_ARROW, Vector2(2.0, 2.0))
	else:
		_cursor_state = state


## Отряд под курсором: 2D-рамка-уголки (как видит игрок) или круг на земле.
func _squad_at(mouse_canvas: Vector2) -> ReinforcementSquad:
	var by_frame := _squad_at_marker(mouse_canvas)
	if by_frame != null:
		return by_frame
	if _squads.is_empty():
		return null
	var ground: Variant = _ground_point_at(mouse_canvas, 0.0)
	if ground == null:
		return null
	var gp: Vector3 = ground
	var best: ReinforcementSquad = null
	var best_score := INF
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var center := squad.get_center()
		var delta := Vector2(center.x - gp.x, center.z - gp.z)
		var pick_radius := visual_radius(squad)
		if delta.length() <= pick_radius and delta.length() < best_score:
			best_score = delta.length()
			best = squad
	return best


## Отряд под курсором по экранной рамке-уголкам и тактическому знаку над ней
## (треугольник с черепом + позывной; зона ~16 px в стороны и ~58 px вверх).
func _squad_at_marker(mouse_canvas: Vector2) -> ReinforcementSquad:
	if _squads.is_empty():
		return null
	var best: ReinforcementSquad = null
	var best_dist := INF
	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var frame := squad_frame_rect(squad)
		if frame.size.x <= 0.0:
			continue
		var sign_zone := Rect2(frame.get_center().x - 20.0, frame.position.y - 58.0, 40.0, 62.0)
		if frame.has_point(mouse_canvas) or sign_zone.has_point(mouse_canvas):
			var d := mouse_canvas.distance_to(frame.get_center())
			if d < best_dist:
				best_dist = d
				best = squad
	return best


# ============================================================================
# ПОСТАНОВКА И ВЫДЕЛЕНИЕ
# ============================================================================

func _update_preview(mouse_canvas: Vector2) -> void:
	if _preview == null:
		return
	var point: Variant = _ground_point_at(mouse_canvas, 0.0)
	if point == null:
		_preview.visible = false
		return
	var p: Vector3 = point
	var dist := _camera.global_position.distance_to(p)
	var radius := clampf(
		maxf(_footprint_radius, dist * PREVIEW_DISTANCE_FACTOR),
		_footprint_radius, PREVIEW_MAX_RADIUS
	)
	_preview.position = Vector3(p.x, 0.0, p.z)
	_preview.scale = Vector3(radius, 1.0, radius)
	_preview.visible = true
	_request_redraw()


func _finish_placement_at(point: Vector3) -> void:
	_end_placement_state()
	var squad := _spawn_squad(point)
	if squad != null:
		select_squad(squad)
	_update_hover_cursor(_mouse_canvas)
	_request_redraw()


func _spawn_squad(point: Vector3) -> ReinforcementSquad:
	if _squad_def.is_empty():
		return null
	var margin := _footprint_radius
	var x := point.x
	var z := point.z
	if _map_size > margin * 2.0:
		x = clampf(x, margin, _map_size - margin)
		z = clampf(z, margin, _map_size - margin)
	else:
		x = clampf(x, 0.0, _map_size)
		z = clampf(z, 0.0, _map_size)
	var center := Vector3(x, 0.0, z)

	var squad := ReinforcementSquad.new()
	squad.name = "Reinforcement_%d" % (_squads.size() + 1)
	_squads_root.add_child(squad)
	squad.setup(_squad_def, _soldiers_by_id, _weapons_by_id, center)
	_squads.append(squad)
	print("[UI-4] создан тестовый отряд '%s' (%d бойцов) в (%.1f, %.1f)" % [
		squad.squad_id, squad.get_soldier_count(), x, z])
	return squad


# ============================================================================
# ГЕОМЕТРИЯ
# ============================================================================

## Точка на земле (y=0) под экранной точкой (canvas-координаты HUD).
## Луч камеры WorldViewport: переводим canvas → пиксели SubViewport.
## null — курсор над небом/за горизонтом.
func _ground_point_at(mouse_canvas: Vector2, margin: float) -> Variant:
	if _camera == null or _world_viewport == null:
		return null
	var root_size := get_viewport().get_visible_rect().size
	var vp_size := Vector2(_world_viewport.size)
	if root_size.x < 1.0 or root_size.y < 1.0 or vp_size.x < 1.0 or vp_size.y < 1.0:
		return null
	var mouse_px := mouse_canvas * (vp_size / root_size)
	var origin := _camera.project_ray_origin(mouse_px)
	var dir := _camera.project_ray_normal(mouse_px)
	if absf(dir.y) < 0.0001:
		return null
	var t := -origin.y / dir.y
	if t <= 0.0:
		return null
	var point := origin + dir * t
	point.y = 0.0
	if _map_size > margin * 2.0:
		point.x = clampf(point.x, margin, _map_size - margin)
		point.z = clampf(point.z, margin, _map_size - margin)
	else:
		point.x = clampf(point.x, 0.0, _map_size)
		point.z = clampf(point.z, 0.0, _map_size)
	return point


func _request_redraw() -> void:
	if _battle != null and _battle.has_method("request_world_redraw"):
		_battle.call("request_world_redraw")


# ============================================================================
# КУРСОРЫ (UI-5: свой курсор в игре, динамический)
# ============================================================================

## Обычная стрелка (как в SelectionController): белый треугольник с чёрным
## контуром, горячая точка (2, 2). Курсор мира по умолчанию и в режиме вызова.
func _make_arrow_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var white := Color(1.0, 1.0, 1.0, 1.0)
	var outline := Color(0.0, 0.0, 0.0, 1.0)
	for y in range(2, 18):
		for x in range(2, y + 1):
			image.set_pixel(x, y, outline)
	for y in range(3, 16):
		for x in range(3, y):
			image.set_pixel(x, y, white)
	return image


## Курсор «наведение на отряд»: зелёные уголки-скобки (как рамка System Shock 2)
## + центральная точка. Горячая точка — центр (16, 16).
func _make_hover_cursor_image() -> Image:
	var size := 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var green := Color(0.4, 1.0, 0.6, 1.0)
	var dark := Color(0.0, 0.0, 0.0, 0.9)
	# Внешние уголки (с тёмной подложкой для читаемости на светлом песке).
	for corner in [Vector2i(4, 4), Vector2i(27, 4), Vector2i(4, 27), Vector2i(27, 27)]:
		var sx := 1 if corner.x < 16 else -1
		var sy := 1 if corner.y < 16 else -1
		for arm in range(0, 7):
			image.set_pixel(corner.x + sx * arm, corner.y, dark)
			image.set_pixel(corner.x, corner.y + sy * arm, dark)
		for arm in range(0, 6):
			image.set_pixel(corner.x + sx * arm, corner.y, green)
			image.set_pixel(corner.x, corner.y + sy * arm, green)
	# Центральная точка (2x2).
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			image.set_pixel(16 + dx, 16 + dy, green)
	return image


func _exit_tree() -> void:
	# Не оставить игру на паузе/с чужим курсором при выходе из сцены.
	Input.set_custom_mouse_cursor(null)
	if _placing:
		Input.set_custom_mouse_cursor(null)
		if _paused_by_placement:
			_paused_by_placement = false
			get_tree().paused = false
