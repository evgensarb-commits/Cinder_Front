class_name CoverDef
extends RefCounted

## POLY-1.0 — описание ТИПА укрытия (MECHANICS «Укрытия» §9).
##
## Все множители приходят из data/cover.json. Здесь НЕТ чисел баланса —
## только чтение и одна формула (cover_ignore), заданная спецификацией §2.1.
##
## ВАЖНО: укрытие НЕ меняет шанс попадания. Оно режет УРОН (баллистику/фугас),
## ПОДАВЛЕНИЕ и (только буря) обнаружение/обзор.

## Классы укрытий по §1.
enum Kind {
	BUILDING,      ## отряд занимает объект
	DIRECTIONAL,   ## защищённые дуги, вне дуги ×1.0
	AREA,          ## всенаправленное
	STORM          ## кочующая зона
}

var id: String = ""
var display_name: String = ""
var kind: Kind = Kind.AREA

var mult_ballistic: float = 1.0
var mult_he: float = 1.0
## Множитель фугаса, если снаряд пришёл ВНУТРЬ footprint (траншея §3.2).
var mult_he_inside: float = 1.0
var mult_suppression: float = 1.0
var mult_detect_in: float = 1.0
var mult_vision_out: float = 1.0
var mult_speed: float = 1.0
var rad_per_sec: float = 0.0
var capacity_slots: int = 0

## Направленные: центры дуг в градусах ОТНОСИТЕЛЬНО facing_deg.
var protected_arcs: PackedFloat32Array = PackedFloat32Array()
var arc_tolerance_deg: float = 45.0
var segment_length: float = 10.0

## Здание.
var structure_hp: float = 0.0
var occupiable: bool = false
var collapse_damage_frac: float = 0.5


func setup(definition: Dictionary) -> void:
	id = str(definition.get("id", ""))
	display_name = str(definition.get("name", id))
	kind = _parse_kind(str(definition.get("class", "area")))

	mult_ballistic = float(definition.get("mult_ballistic", 1.0))
	mult_he = float(definition.get("mult_he", 1.0))
	mult_he_inside = float(definition.get("mult_he_inside", mult_he))
	mult_suppression = float(definition.get("mult_suppression", 1.0))
	mult_detect_in = float(definition.get("mult_detect_in", 1.0))
	mult_vision_out = float(definition.get("mult_vision_out", 1.0))
	mult_speed = float(definition.get("mult_speed", 1.0))
	rad_per_sec = maxf(float(definition.get("rad_per_sec", 0.0)), 0.0)
	capacity_slots = maxi(int(definition.get("capacity_slots", 0)), 0)

	protected_arcs = PackedFloat32Array()
	var arcs: Variant = definition.get("protected_arcs", [])
	if typeof(arcs) == TYPE_ARRAY:
		for entry in arcs:
			protected_arcs.append(float(entry))
	arc_tolerance_deg = float(definition.get("arc_tolerance_deg", 45.0))
	segment_length = maxf(float(definition.get("segment_length", 10.0)), 1.0)

	structure_hp = float(definition.get("structure_hp", 0.0))
	occupiable = bool(definition.get("occupiable", false))
	collapse_damage_frac = clampf(float(definition.get("collapse_damage_frac", 0.5)), 0.0, 1.0)


func _parse_kind(text: String) -> Kind:
	match text:
		"building":
			return Kind.BUILDING
		"directional":
			return Kind.DIRECTIONAL
		"storm":
			return Kind.STORM
		_:
			return Kind.AREA


## Множитель по каналу. channel: "ballistic" | "he" | "suppression".
func channel_multiplier(channel: String) -> float:
	match channel:
		"he":
			return mult_he
		"suppression":
			return mult_suppression
		_:
			return mult_ballistic


## Игнор укрытия оружием (MECHANICS §2.1):
##     множитель = 1 − (1 − база) × (1 − cover_ignore)
## cover_ignore 0 → база, 1 → 1.0 (укрытие не работает).
static func apply_cover_ignore(base: float, cover_ignore: float) -> float:
	var base_clamped := clampf(base, 0.0, 1.0)
	var ignore := clampf(cover_ignore, 0.0, 1.0)
	return 1.0 - (1.0 - base_clamped) * (1.0 - ignore)


## Защищён ли угол (градусы, МИРОВОЙ) дугами объекта при его facing.
func protects_world_angle(world_angle_deg: float, facing_deg: float) -> bool:
	if kind != Kind.DIRECTIONAL:
		return true
	if protected_arcs.is_empty():
		return true
	for arc_center in protected_arcs:
		var centre := facing_deg + arc_center
		var difference := absf(_wrap_deg(world_angle_deg - centre))
		if difference <= arc_tolerance_deg:
			return true
	return false


## Привести угол к диапазону −180…+180.
static func _wrap_deg(value: float) -> float:
	var result := fmod(value + 180.0, 360.0)
	if result < 0.0:
		result += 360.0
	return result - 180.0


## Текст класса для инспектора.
func kind_label() -> String:
	match kind:
		Kind.BUILDING:
			return "здание"
		Kind.DIRECTIONAL:
			return "направленное"
		Kind.STORM:
			return "буря"
		_:
			return "area terrain"