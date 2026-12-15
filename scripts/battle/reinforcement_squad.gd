class_name ReinforcementSquad
extends Node3D
## UI-4: лёгкий тестовый дружественный отряд для ВЫДЕЛЕНИЯ и проверки UI.
##
## НЕ боевая симуляция: без ИИ, стрельбы, приказов, сетки, урона и радара.
## Состав/статы/оружие читаются из файлов проекта:
##   data/squads.json    — squad_nsr_rifle (hp_total, hp_per_soldier, armor,
##                         base_accuracy, formation, spawn_facing_deg, accent_color…)
##   data/soldiers.json  — бойцы по soldier_ids (роль, оружие, stats.morale…)
##   data/weapons.json   — через whitelist-адаптер WeaponDisplay (id/name/kind/
##                         ammo_pool/belt_capacity/spare_belts/default_fire_mode)
##
## Визуал: 10 плейсхолдеров-боксов в строю из formation (columns/spacing/
## rank_gap) + кольца-маркер на земле. 2D-подпись/стрелка — в
## ReinforcementMarkers (видна на любом зуме).

const SOLDIER_SIZE := Vector3(0.6, 1.75, 0.45)
const SOLDIER_ROUGHNESS := 0.95
const DEFAULT_ACCENT := Color(0.36, 0.42, 0.28, 1.0)
const SELECTED_TINT := Color(1.0, 0.86, 0.25, 1.0)
const DEFAULT_FOOTPRINT_RADIUS := 3.7
## Построение: НЕ идеальная сетка, а равномерный случайный паттерн внутри круга
## (как в старом Squad: best-candidate / Poisson-disk, детерминированный seed от
## squad_id + имя узла). Бойцы не кучкуются и не ходят идеальным строем.
const FORMATION_CIRCLE_MARGIN := 0.2
const SOLDIER_SEPARATION := 1.05
const SCATTER_CANDIDATES := 24
## Позывные для тактического знака (над верхней гранью треугольника).
## Случайно выбирается один при появлении отряда и закрепляется за ним.
## Пока список из одного; история отделения не сохраняется — при перезапуске
## позывной выбирается заново.
const CALLSIGNS := ["test_dummy"]

## Роли из data/soldiers.json → подписи UI (README §5.3: «с подписанной ролью»).
const ROLE_LABELS := {
	"sergeant": "КОМАНДИР",
	"radio": "РАДИСТ",
	"mg_gunner": "ПУЛЕМЁТ",
	"mg_assist": "ПОМ. ПУЛ.",
	"rpg_gunner": "ГРАН.",
	"rpg_assist": "ПОМ. ГР.",
	"rifleman_1": "СТРЕЛОК",
	"rifleman_2": "СТРЕЛОК",
	"rifleman_3": "СТРЕЛОК",
	"rifleman_4": "СТРЕЛОК",
}

var squad_id := ""
var squad_type := ""
## Позывной отряда (для тактического знака и ростера), выбирается из CALLSIGNS.
var callsign := ""
var squad_def: Dictionary = {}
var soldier_defs: Array = []
var weapon_defs: Dictionary = {}
var team := "player"

var _center := Vector3.ZERO
var _facing_yaw := 0.0
var _soldier_positions: Array[Vector3] = []
var _footprint_radius := DEFAULT_FOOTPRINT_RADIUS
var _selected := false
var _accent := DEFAULT_ACCENT
var _multimesh: MultiMesh = null
var _multimesh_instance: MultiMeshInstance3D = null
var _initialized := false


## Радиус круга-площади: как в старом Squad — по числу бойцов и номинальному
## интервалу (spacing из formation), с запасом 1.15 + габарит бойца + margin.
## Тот же радиус используют превью-круг под курсором, 2D-рамка и hit-test.
static func compute_footprint_radius(definition: Dictionary, count: int) -> float:
	if count <= 0:
		return 1.5
	var spacing := 1.5
	if definition.get("formation") is Dictionary:
		spacing = float((definition["formation"] as Dictionary).get("spacing", spacing))
	var soldier_radius := Vector2(SOLDIER_SIZE.x, SOLDIER_SIZE.z).length() * 0.5
	var nominal := sqrt(float(count) / PI) * spacing * 1.15
	return maxf(nominal + soldier_radius + FORMATION_CIRCLE_MARGIN, 0.75)


## Инициализация тестового отряда в мировой точке center (y=0).
func setup(
		definition: Dictionary,
		soldier_pool: Dictionary,
		weapon_pool: Dictionary,
		center: Vector3,
		facing_deg: float = -1.0
	) -> void:
	squad_def = definition
	squad_id = str(definition.get("id", "squad"))
	squad_type = str(definition.get("type", ""))
	callsign = _roll_callsign()
	weapon_defs = weapon_pool
	_center = Vector3(center.x, 0.0, center.z)
	var facing := facing_deg
	if facing < 0.0:
		facing = float(definition.get("spawn_facing_deg", 0.0))
	_facing_yaw = deg_to_rad(facing)
	_accent = DEFAULT_ACCENT
	if definition.get("accent_color") is Array and (definition["accent_color"] as Array).size() >= 3:
		var raw: Array = definition["accent_color"]
		_accent = Color(float(raw[0]), float(raw[1]), float(raw[2]), 1.0)

	soldier_defs.clear()
	if definition.get("soldier_ids") is Array:
		for entry in definition["soldier_ids"]:
			var sid := str(entry)
			var soldier: Dictionary = soldier_pool.get(sid, {})
			if soldier.is_empty():
				soldier = {"id": sid, "name": sid, "role": "", "weapon": ""}
			soldier_defs.append(soldier)

	_build_formation()
	_footprint_radius = compute_footprint_radius(definition, soldier_defs.size())
	_build_visuals()
	_refresh_highlight()
	_initialized = true


## Построение: равномерный случайный паттерн внутри круга (best-candidate).
## Seed = squad_id + имя узла: два отряда одного типа получают разные паттерны,
## повторный расчёт для того же узла даёт тот же результат (детерминизм).
func _build_formation() -> void:
	_soldier_positions.clear()
	var count := soldier_defs.size()
	if count <= 0:
		return
	var spacing := 1.5
	if squad_def.get("formation") is Dictionary:
		spacing = float((squad_def["formation"] as Dictionary).get("spacing", spacing))
	var soldier_radius := Vector2(SOLDIER_SIZE.x, SOLDIER_SIZE.z).length() * 0.5
	var limit := maxf(_footprint_radius - FORMATION_CIRCLE_MARGIN - soldier_radius, 0.35)
	var min_gap := minf(SOLDIER_SEPARATION, limit * 0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = _make_seed(squad_id + "|" + name)
	var placed: Array[Vector2] = []
	# Первый боец — ближе к центру, чтобы паттерн не «уезжал».
	placed.append(Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * limit * 0.25)
	for index in range(1, count):
		var best_point := Vector2.ZERO
		var best_score := -1.0
		for attempt in range(SCATTER_CANDIDATES):
			var angle := rng.randf_range(0.0, TAU)
			var radius := limit * sqrt(rng.randf())
			var candidate := Vector2(cos(angle), sin(angle)) * radius
			var nearest := INF
			for other in placed:
				nearest = minf(nearest, candidate.distance_to(other))
			var score := nearest
			if nearest < min_gap:
				score = nearest - min_gap
			if score > best_score:
				best_score = score
				best_point = candidate
		placed.append(best_point)
	var right := Vector3(cos(_facing_yaw), 0.0, -sin(_facing_yaw))
	var forward := Vector3(-sin(_facing_yaw), 0.0, -cos(_facing_yaw))
	for offset in placed:
		var pos := _center + right * offset.x - forward * offset.y
		pos.y = 0.0
		_soldier_positions.append(pos)


func _make_seed(id: String) -> int:
	var value := 1337
	for character in id:
		value = (value * 31 + character.unicode_at(0)) & 0x7FFFFFFF
	return value


func _build_visuals() -> void:
	if _multimesh_instance != null:
		return
	var mesh := BoxMesh.new()
	mesh.size = SOLDIER_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.roughness = SOLDIER_ROUGHNESS
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = soldier_defs.size()
	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "Soldiers"
	_multimesh_instance.multimesh = _multimesh
	_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_multimesh_instance)
	_push_soldier_transforms()


func _push_soldier_transforms() -> void:
	if _multimesh == null:
		return
	var lift := Vector3(0.0, SOLDIER_SIZE.y * 0.5, 0.0)
	var color := SELECTED_TINT if _selected else _accent.lightened(0.08)
	for i in _soldier_positions.size():
		_multimesh.set_instance_transform(
			i, Transform3D(Basis(Vector3.UP, _facing_yaw), _soldier_positions[i] + lift)
		)
		_multimesh.set_instance_color(i, color)


## Подсветка выделения: только цвет бойцов. Круг-площадь и рамка выделения —
## 2D-маркер в ReinforcementMarkers (квадратные «углы» как в System Shock 2).
func _refresh_highlight() -> void:
	_push_soldier_transforms()


func set_selected(value: bool) -> void:
	if _selected == value:
		return
	_selected = value
	_refresh_highlight()


func is_selected() -> bool:
	return _selected


func get_center() -> Vector3:
	return _center


func get_footprint_radius() -> float:
	return _footprint_radius


func get_callsign() -> String:
	return callsign


## Случайный позывной из CALLSIGNS; закрепляется за отрядом до его удаления.
static func _roll_callsign() -> String:
	if CALLSIGNS.is_empty():
		return ""
	return String(CALLSIGNS[randi() % CALLSIGNS.size()])


func get_soldier_positions() -> Array[Vector3]:
	return _soldier_positions.duplicate()


func get_soldier_count() -> int:
	return _soldier_positions.size()


func _primary_weapon_id(soldier: Dictionary) -> String:
	var weapon := str(soldier.get("weapon", ""))
	if weapon != "":
		return weapon
	if soldier.get("weapons") is Array and not (soldier["weapons"] as Array).is_empty():
		return str(soldier["weapons"][0])
	return ""


func _role_label(role_id: String) -> String:
	if ROLE_LABELS.has(role_id):
		return String(ROLE_LABELS[role_id])
	return role_id.to_upper()


## Данные для нижней полосы UI-3 (тот же формат, что MOCK_SQUAD в battle_hud.gd):
## soldiers[] с ролью/HP, morale/xp, weapons[] с БК. Ничего не выдумываем:
## HP — hp_per_soldier из squads.json, мораль — среднее stats.morale бойцов,
## XP в данных отсутствует → 0; оружие и БК — из weapons.json.
func get_ui_data() -> Dictionary:
	var hp_per := maxf(float(squad_def.get("hp_per_soldier", 5.0)), 1.0)
	var soldiers: Array = []
	var morale_sum := 0.0
	var morale_count := 0
	var weapon_ids: Array = []
	for entry in soldier_defs:
		var soldier: Dictionary = entry
		var role_id := str(soldier.get("role", ""))
		var weapon_id := _primary_weapon_id(soldier)
		if weapon_id != "":
			weapon_ids.append(weapon_id)
		var stats: Dictionary = {}
		if soldier.get("stats") is Dictionary:
			stats = soldier["stats"]
		if stats.has("morale"):
			morale_sum += float(stats["morale"])
			morale_count += 1
		soldiers.append({
			"role": _role_label(role_id),
			"role_id": role_id,
			"name": str(soldier.get("name", "")),
			"weapon": weapon_id,
			"hp": int(round(hp_per)),
			"max_hp": int(round(hp_per)),
			"alive": true,
			"enabled": true,
		})

	var morale := 0.0
	if morale_count > 0:
		morale = clampf(morale_sum / float(morale_count) / 100.0, 0.0, 1.0)

	var weapons_state: Array = []
	for weapon in WeaponDisplay.for_squad(weapon_ids):
		var state: Dictionary = {"id": String(weapon["id"])}
		if String(weapon["kind"]) == WeaponDisplay.MG_KIND:
			var belt := int(weapon["belt_capacity"])
			state["in_belt"] = belt
			state["spare"] = belt * int(weapon["spare_belts"])
			var mode := String(weapon["default_fire_mode"])
			state["mode"] = mode if mode != "" else "long"
		else:
			state["ammo"] = int(weapon["ammo_pool"])
		weapons_state.append(state)

	return {
		"squad_id": squad_id,
		"squad_type": str(squad_def.get("type", "")),
		"callsign": callsign,
		"soldiers": soldiers,
		"morale": morale,
		"xp": float(squad_def.get("xp", 0.0)),
		"weapons": weapons_state,
		"stats": {
			"armor": int(squad_def.get("armor", 0)),
			"accuracy": int(squad_def.get("base_accuracy", 0)),
			"move_speed": float(squad_def.get("move_speed", 0.0)),
			"view_radius": float(squad_def.get("view_radius", 0.0)),
		},
	}
