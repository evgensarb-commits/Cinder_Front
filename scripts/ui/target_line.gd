class_name TargetLine
extends Node3D

## INF-1 UI — ЛИНИЯ «СВОЙ ОТРЯД → ВРАГ» ПРИ НАВЕДЕНИИ (просьба автора).
##
## Когда выбран свой отряд и курсор наведён на вражеский отряд, между ними
## рисуется линия с числом дистанции:
##   БЕЛАЯ  — дальности хватает И линия видимости чистая → отряд может стрелять;
##   КРАСНАЯ — не хватает дальности ИЛИ нет LOS.
##
## Реализация: один MeshInstance3D (толстая линия как растянутый бокс) +
## один Label3D с дистанцией. Никаких нод на кадр: оба созданы один раз,
## меняется только трансформ/текст/цвет.
##
## Проверка LOS — ТОЛЬКО по сетке (GridData.line_clear_world). Raycast запрещён.

@export var squads_group: StringName = &"squads"
## Толщина линии, м.
@export var line_width: float = 1.6
## Высота, на которой висит линия над землёй.
@export var line_height: float = 1.6
## Цвет «можно стрелять».
@export var ready_color: Color = Color(1.0, 1.0, 1.0, 0.92)
## Цвет «нельзя стрелять» (нет LOS или мало дальности).
@export var blocked_color: Color = Color(1.0, 0.22, 0.18, 0.95)
## Размер шрифта подписи.
@export var label_font_size: int = 44
## Базовый масштаб подписи в мире. Итоговый размер подбирается по дистанции,
## чтобы цифра не занимала полэкрана (было: font 64 × pixel 0.9 = 57 м высоты).
@export var label_pixel_base: float = 0.0009
@export var label_pixel_min: float = 0.05
@export var label_pixel_max: float = 0.28
## Максимальная длина линии, м. Защита от выбросов при битой позиции.
@export var max_line_length: float = 20000.0

var selection: SelectionController
var grid: GridData

## Тест-хук: принудительная пара «свой/враг» (минуя курсор мыши).
## Нужен автопроверке: в headless нет реального курсора.
var debug_own: Squad
var debug_enemy: Squad
var use_debug_pair: bool = false

var _line_node: MeshInstance3D
var _line_mesh: BoxMesh
var _line_material: StandardMaterial3D
var _label: Label3D
var _visible_now: bool = false

# --- Значения последнего кадра (для самопроверки/инспектора) ---
var last_distance: float = 0.0
var last_can_fire: bool = false
var last_has_los: bool = false
var last_in_range: bool = false
var last_reason: String = ""


func _ready() -> void:
	# Линия: бокс длиной 1 по Z, растягиваем масштабом.
	_line_mesh = BoxMesh.new()
	_line_mesh.size = Vector3(line_width, line_width, 1.0)

	_line_material = StandardMaterial3D.new()
	_line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_material.albedo_color = ready_color
	_line_material.no_depth_test = true
	_line_material.disable_receive_shadows = true
	_line_mesh.material = _line_material

	_line_node = MeshInstance3D.new()
	_line_node.name = "TargetLineMesh"
	_line_node.mesh = _line_mesh
	_line_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_line_node.visible = false
	add_child(_line_node)

	_label = Label3D.new()
	_label.name = "TargetDistanceLabel"
	_label.font_size = label_font_size
	_label.pixel_size = 0.1
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.modulate = ready_color
	_label.outline_size = 10
	_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_label.visible = false
	add_child(_label)


func _process(_delta: float) -> void:
	_refresh()


## Обновить линию по текущему выбору и наведению.
func _refresh() -> void:
	var own: Squad = null
	var enemy: Squad = null
	if use_debug_pair:
		own = debug_own
		enemy = debug_enemy
	elif selection != null:
		own = selection.get_selected()
		enemy = selection.get_hovered_enemy()

	# Показываем только когда есть свой отряд И курсор над врагом.
	if own == null or not is_instance_valid(own) or enemy == null or not is_instance_valid(enemy):
		_hide()
		return

	var own_point := own.get_footprint_center()
	var enemy_point := enemy.get_footprint_center()
	var distance := own_point.distance_to(enemy_point)

	# Защита от выбросов: битые/нечисловые координаты не должны растягивать
	# линию «куда-то в сторону» (проявлялось на большом зуме).
	if not _is_finite(own_point) or not _is_finite(enemy_point):
		_hide()
		return
	if distance > max_line_length or distance <= 0.01:
		_hide()
		return

	# LOS — по сетке.
	var has_los := true
	if grid != null:
		has_los = grid.line_clear_world(own_point, enemy_point)

	# Дальность — из модели оружия (группа rifles / набор оружия отряда).
	var max_range := own.weapon_range_against(enemy)
	var in_range := distance <= max_range and max_range > 0.0

	var can_fire := has_los and in_range

	last_distance = distance
	last_has_los = has_los
	last_in_range = in_range
	last_can_fire = can_fire
	if can_fire:
		last_reason = "можно стрелять"
	elif not has_los:
		last_reason = "нет линии видимости"
	else:
		last_reason = "вне дальности (%.0f > %.0f м)" % [distance, max_range]

	var colour := ready_color if can_fire else blocked_color

	# Позиционируем линию между центрами.
	var from_point := own_point + Vector3(0.0, line_height, 0.0)
	var to_point := enemy_point + Vector3(0.0, line_height, 0.0)
	var delta := to_point - from_point
	var length := delta.length()
	if length <= 0.01:
		_hide()
		return

	var midpoint := from_point + delta * 0.5
	var direction := delta / length
	# Базис строим ЯВНЫМИ осями (Basis.x/.y/.z в Godot 4 — СТРОКИ матрицы,
	# поэтому .scaled() и from_scale() на диагонали давали перекос — линия
	# «улетала в сторону»).
	var right := direction.cross(Vector3.UP)
	if right.length() < 0.001:
		right = Vector3.RIGHT
	right = right.normalized()
	var up := right.cross(direction).normalized()
	# Толщина растёт с дистанцией: на большом зуме линия остаётся читаемой.
	var width_factor := clampf(distance * 0.006, 1.0, 6.0)
	var line_basis := Basis(right * width_factor, up * width_factor, direction * length)
	_line_node.transform = Transform3D(line_basis, midpoint)
	_line_material.albedo_color = colour
	_line_node.visible = true

	# Подпись с дистанцией — над серединой линии.
	# Размер подбирается по дистанции: на 300 м цифра ~12 м, на 40 м ~2 м.
	_label.text = "%d м" % int(round(distance))
	_label.pixel_size = clampf(distance * label_pixel_base, label_pixel_min, label_pixel_max)
	_label.modulate = colour
	_label.position = midpoint + Vector3(0.0, 4.0, 0.0)
	_label.visible = true
	_visible_now = true


## Конечна ли точка (защита от NaN/INF, которые растягивают линию).
func _is_finite(point: Vector3) -> bool:
	return is_finite(point.x) and is_finite(point.y) and is_finite(point.z)


func _hide() -> void:
	if _visible_now:
		_line_node.visible = false
		_label.visible = false
		_visible_now = false


## Видна ли линия сейчас (для самопроверки).
func is_showing() -> bool:
	return _visible_now


## Текущий цвет линии (для самопроверки).
func get_line_color() -> Color:
	return _line_material.albedo_color


## Текст подписи (для самопроверки).
func get_label_text() -> String:
	return _label.text
