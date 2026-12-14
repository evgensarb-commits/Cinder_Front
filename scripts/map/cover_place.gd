class_name CoverPlace
extends RefCounted

## POLY-1.2/POLY-1.3 — КОНКРЕТНЫЙ объект укрытия на карте.
##
## Один объект = один тип (CoverDef) + геометрия + ёмкость и занятые слоты.
## Секция траншеи — тоже отдельный CoverPlace со своим facing: анфиладный
## прострел поражает только тот фас, в чей сегмент попал (§3.3).

var def: CoverDef
## Числовой id в сетке (GridData.object_id). 0 — не размечен.
var grid_id: int = 0
## Мировой центр footprint.
var center: Vector3 = Vector3.ZERO
## Ориентация объекта, градусы. Для направленных задаёт ось.
var facing_deg: float = 0.0
## Габарит footprint (полуразмеры по X/Z) — по фактическому коллайдеру.
var half_extents: Vector2 = Vector2.ONE
## Ёмкость слотов (для area/направленных — сколько бойцов влезает).
var capacity_slots: int = 0
## Занятые слоты (сколько бойцов внутри).
var occupied_slots: int = 0
## Здание: текущая прочность и состояние.
var structure_hp: float = 0.0
var structure_max_hp: float = 0.0
var destroyed: bool = false

# --- Статистика для инспектора ---
## Последний применённый множитель (для отчёта/инспектора).
var last_multiplier: float = 1.0
## Последний угол на стрелка и попадание в дугу.
var last_shooter_angle: float = 0.0
var last_in_arc: bool = true
## Последний канал, по которому считали.
var last_channel: String = ""


func setup(cover_def: CoverDef, id_value: int, world_position: Vector3,
		facing: float, extents: Vector2) -> void:
	def = cover_def
	grid_id = id_value
	center = Vector3(world_position.x, 0.0, world_position.z)
	facing_deg = facing
	half_extents = extents
	capacity_slots = cover_def.capacity_slots
	structure_max_hp = cover_def.structure_hp
	structure_hp = cover_def.structure_hp


## Свободные слоты.
func free_slots() -> int:
	return maxi(capacity_slots - occupied_slots, 0)


## Влезает ли отряд целиком (§7.4: свободных слотов ≥ живых бойцов).
func can_admit(soldier_count: int) -> bool:
	if destroyed:
		return false
	return free_slots() >= soldier_count


## Угол от центра укрытия на точку, градусы (0 = +X, по часовой в XZ).
func angle_to_world_degrees(point: Vector3) -> float:
	var delta := Vector2(point.x - center.x, point.z - center.z)
	if delta.length() <= 0.001:
		return 0.0
	return rad_to_deg(atan2(delta.y, delta.x))


## Лежит ли точка внутри footprint объекта.
func contains_point(point: Vector3) -> bool:
	if def != null and def.kind == CoverDef.Kind.DIRECTIONAL:
		# Для направленных (сегмент траншеи) — по габариту с поворотом.
		return _contains_local(point)
	var delta := Vector2(point.x - center.x, point.z - center.z)
	return absf(delta.x) <= half_extents.x + 0.5 and absf(delta.y) <= half_extents.y + 0.5


func _contains_local(point: Vector3) -> bool:
	var delta := Vector2(point.x - center.x, point.z - center.z)
	var angle := -deg_to_rad(facing_deg)
	var local := Vector2(
		delta.x * cos(angle) - delta.y * sin(angle),
		delta.x * sin(angle) + delta.y * cos(angle))
	return absf(local.x) <= half_extents.x + 0.3 and absf(local.y) <= half_extents.y + 0.3


## МНОЖИТЕЛЬ УРОНА/ПОДАВЛЕНИЯ по каналу с учётом направления и cover_ignore.
##
## channel: "ballistic" | "he" | "suppression"
## shooter_position: откуда стреляют (для направленных — проверка дуги).
## cover_ignore: из оружия (data/weapons.json).
## he_inside: снаряд пришёл внутрь footprint (траншея §3.2).
func multiplier_for(shooter_position: Vector3, channel: String,
		cover_ignore: float, he_inside: bool = false) -> float:
	if destroyed:
		return 1.0

	var base := 1.0
	if def.kind == CoverDef.Kind.DIRECTIONAL:
		# Вне защищённой дуги защиты нет вообще (§3).
		var world_angle := angle_to_world_degrees(shooter_position)
		var in_arc := def.protects_world_angle(world_angle, facing_deg)
		last_shooter_angle = world_angle
		last_in_arc = in_arc
		if not in_arc:
			last_multiplier = 1.0
			last_channel = channel
			return 1.0
		# Артиллерия по траншее: внутрь footprint ×1.0, снаружи ×0.25 (§3.2).
		if channel == "he":
			base = def.mult_he_inside if he_inside else def.mult_he
		else:
			base = def.channel_multiplier(channel)
	else:
		base = def.channel_multiplier(channel)

	var result := CoverDef.apply_cover_ignore(base, cover_ignore)
	last_multiplier = result
	last_channel = channel
	return result


## Текст для строки состояния.
func describe() -> String:
	if def == null:
		return "нет укрытия"
	return "%s (%s)" % [def.display_name, def.kind_label()]