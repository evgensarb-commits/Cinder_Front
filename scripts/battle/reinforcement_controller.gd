class_name ReinforcementController
extends Node
## UI-4: «ВЫЗОВ ПОДКРЕПЛЕНИЙ» — тестовый дружественный отряд для выделения
## и проверки UI. НЕ геймплей: без ИИ, стрельбы, приказов, сетки и урона.
##
## Поток:
##   1) кнопка «ВЫЗОВ ПОДКРЕПЛЕНИЙ» (HUD, верх-право) → begin_placement();
##   2) игра на паузе (get_tree().paused = true), курсор — стрелка,
##      под курсором на земле (y=0) круг-превью (TorusMesh + диск);
##   3) ЛКМ — отряд squad_nsr_rifle появляется в точке круга, пауза снимается,
##      отряд сразу выделяется (нижняя полоса UI-3 показывает его данные);
##      ПКМ / Esc — отмена; клик по земле вне отряда — снять выделение.
##
## Данные — из data/squads.json, data/soldiers.json, data/weapons.json.
## Выделение — только для этого тестового отряда (реальный выбор отряда
## в геймплее по-прежнему не реализован).

const SQUAD_DEF_ID := "squad_nsr_rifle"
const MARKER_PICK_RADIUS := 38.0
## Превью-круг на дальнем зуме не меньше этого углового размера (м):
## радиус = clamp(max(footprint, dist * factor), footprint, max).
const PREVIEW_DISTANCE_FACTOR := 0.045
const PREVIEW_MAX_RADIUS := 40.0
const PLACEMENT_MARGIN := 0.5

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

var _placing := false
var _paused_by_placement := false
var _mouse_canvas := Vector2.ZERO
var _preview: Node3D = null
var _preview_disc: MeshInstance3D = null
var _preview_ring: MeshInstance3D = null
var _arrow_cursor: ImageTexture = null
var _markers_layer: CanvasLayer = null
var _markers: ReinforcementMarkers = null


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
	print("[UI-4] готов: отряд '%s' (%d бойцов), радиус круга %.2f м" % [
		SQUAD_DEF_ID, _soldier_count(), _footprint_radius])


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
	_placing = true
	_paused_by_placement = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Input.set_custom_mouse_cursor(_arrow_cursor, Input.CURSOR_ARROW, Vector2(2.0, 2.0))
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
	Input.set_custom_mouse_cursor(null)
	if _paused_by_placement:
		_paused_by_placement = false
		get_tree().paused = false
	if _hud != null:
		_hud.set_placement_active(false)


func select_squad(squad: ReinforcementSquad) -> void:
	if squad == _selected:
		if squad != null and _hud != null:
			_hud.show_squad_data(squad.get_ui_data())
		return
	if _selected != null and is_instance_valid(_selected):
		_selected.set_selected(false)
	_selected = squad
	if _selected != null:
		_selected.set_selected(true)
		if _hud != null:
			_hud.show_squad_data(_selected.get_ui_data())
		print("[UI-4] выбран тестовый отряд '%s'" % _selected.squad_id)
	else:
		if _hud != null:
			_hud.clear_squad_data()
		print("[UI-4] выделение снято")
	_request_redraw()


func clear_selection() -> void:
	select_squad(null)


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
		_mouse_canvas = event.position
		if _placing:
			_update_preview(_mouse_canvas)
			return true
		return false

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
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_mouse_canvas = mb.position
			_handle_click_select(_mouse_canvas)
			return true
		return false

	if event is InputEventKey:
		var key := event as InputEventKey
		if _placing and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
			cancel_placement()
			return true
	return false


func _handle_click_select(mouse_canvas: Vector2) -> void:
	var hit := _squad_at(mouse_canvas)
	if hit != null:
		select_squad(hit)
	elif _selected != null:
		clear_selection()


## Радиус круга-площади для клика/2D-маркера: на дальнем зуме (камера ~700 м)
## реальный круг 3.85 м — меньше 6 px, поэтому экранный радиус не меньше
## dist * factor (как у превью-круга при выборе точки). Возвращает (radius,
## is_scaled); реальный радиус — squad.get_footprint_radius().
func visual_radius(squad: ReinforcementSquad) -> float:
	var dist := _camera.global_position.distance_to(squad.get_center()) if _camera != null else 0.0
	return clampf(
		maxf(squad.get_footprint_radius(), dist * PREVIEW_DISTANCE_FACTOR),
		squad.get_footprint_radius(), PREVIEW_MAX_RADIUS
	)


## Отряд под курсором: 2D-маркер (стрелка/подпись) или круг на земле.
func _squad_at(mouse_canvas: Vector2) -> ReinforcementSquad:
	if _squads.is_empty():
		return null
	var best: ReinforcementSquad = null
	var best_score := INF

	for squad in _squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var marker_pos := world_to_canvas(squad.get_center() + Vector3(0.0, 1.0, 0.0))
		if marker_pos == Vector2.INF:
			continue
		var d := mouse_canvas.distance_to(marker_pos + Vector2(0.0, -22.0))
		if d <= MARKER_PICK_RADIUS and d < best_score:
			best_score = d
			best = squad
	if best != null:
		return best

	var ground: Variant = _ground_point_at(mouse_canvas, 0.0)
	if ground == null:
		return null
	var gp: Vector3 = ground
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
# КУРСОР-СТРЕЛКА
# ============================================================================

## Обычная стрелка (как в SelectionController): белый треугольник с чёрным
## контуром, горячая точка (2, 2). Ставится на время режима вызова.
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


func _exit_tree() -> void:
	# Не оставить игру на паузе с чужим курсором при выходе из сцены.
	if _placing:
		Input.set_custom_mouse_cursor(null)
		if _paused_by_placement:
			_paused_by_placement = false
			get_tree().paused = false
