class_name CombatDirector
extends Node
## R1 — РЕЕСТР ОТРЯДОВ И РАЗДАЧА ВРАГОВ. Переписан С НУЛЯ под InfantrySquad.
##
## Старый пакетный конвейер M2 удалён целиком: обнаружение через
## effective_view_radius/has_line_to, _try_fire/perform_attack, кэш целей,
## _tick_supply и пополнение от SupplyPoint — в R1 их нет.
##
## Роль директора предельно узкая (важно для тестируемости):
##   • держит реестр отрядов (register_squad/unregister_squad);
##   • в _process(delta) раздаёт КАЖДОМУ отряду список ВРАГОВ и зовёт
##     squad.tick_fire(delta, enemies) — вся машина огня (скан целей 1 Гц,
##     наведение, очередь, пауза, броски, урон, БК) живёт в InfantrySquad и НЕ
##     завязана ни на _process, ни на дерево: тот же вызов делает headless-тест;
##   • владеет ShotFx (дочерний узел world_viewport) и рисует по сигналу
##     round_fired. Симуляция от визуала НЕ зависит.
##
## Числа баланса здесь не живут: всё в data/*.json (карточка оружия отряда).

## Группа, в которой лежат отделения (для внешнего поиска; необязательна).
@export var squads_group: StringName = &"squads"

## Вьюпорт мира, в который кладётся ShotFx (может быть null — визуала не будет).
var world_viewport: SubViewport = null
## Сетка карты. Директор её НЕ использует для расчётов (видимость считает сам
## InfantrySquad по своей сетке) — она задаётся как сетка по умолчанию для
## отрядов, у которых своей ещё нет на момент регистрации.
var grid: GridData = null
## Визуал выстрелов; создаётся в _ready, если есть world_viewport.
var shot_fx: ShotFx = null

var _squads: Array[InfantrySquad] = []

## ОСКОЛКИ ГРАНАТ (AG-71). Рождает их GrenadeFire (spawn_shrapnel →
## submit_shrapnel), а двигает и считает попадания директор — один шаг на
## физический кадр. Элемент — словарь:
## {"pos": Vector3, "vel": Vector3, "life": float, "hit_radius": float,
##  "damage": float, "ap": float, "morale_damage": float}.
var _shrapnel: Array[Dictionary] = []


func _ready() -> void:
	_ensure_shot_fx()


## Создать ShotFx (идемпотентно) и подключить к нему сигналы всех отрядов.
func _ensure_shot_fx() -> void:
	if shot_fx != null:
		return
	shot_fx = ShotFx.new()
	shot_fx.name = "ShotFx"
	if world_viewport != null:
		world_viewport.add_child(shot_fx)
	else:
		# Вьюпорта нет (headless/тест) — визуал не нужен, симуляция не страдает.
		shot_fx = null


## Кто-то (battle.gd) задал вьюпорт после создания директора.
func set_world_viewport(viewport: SubViewport) -> void:
	world_viewport = viewport
	if shot_fx == null:
		_ensure_shot_fx()
	elif shot_fx.get_parent() != viewport and viewport != null:
		if shot_fx.get_parent() != null:
			shot_fx.get_parent().remove_child(shot_fx)
		viewport.add_child(shot_fx)


## Сетка карты (battle.gd). Отдаётся отрядам без своей сетки при регистрации.
func set_grid(value: GridData) -> void:
	grid = value
	for squad in _squads:
		if is_instance_valid(squad) and squad.grid == null:
			squad.grid = value


## Поставить отряд на учёт. Подписывает round_fired → визуал.
func register_squad(squad: InfantrySquad) -> void:
	if squad == null or not is_instance_valid(squad) or _squads.has(squad):
		return
	# Сетка по умолчанию: отряд без своей сетки получит сетку карты от директора
	# (иначе видимость считалась бы «препятствий нет»).
	if squad.grid == null and grid != null:
		squad.grid = grid
	_squads.append(squad)
	# Машине огня нужен директор: взрыв гранаты бьёт по ВСЕМ отрядам поля, а
	# осколки уходят на обсчёт сюда (all_squads / submit_shrapnel).
	if squad.fire != null:
		squad.fire.director = self
	if shot_fx != null and not squad.round_fired.is_connected(_on_round_fired):
		squad.round_fired.connect(_on_round_fired)
	if shot_fx != null and not squad.grenade_thrown.is_connected(_on_grenade_thrown):
		squad.grenade_thrown.connect(_on_grenade_thrown)


func unregister_squad(squad: InfantrySquad) -> void:
	if squad == null:
		return
	# Стадия 2: снять сигнал ДО queue_free узла (иначе подписка на удалённый
	# объект осталась бы висеть и звала визуал по мёртвому отряду).
	if is_instance_valid(squad) and squad.round_fired.is_connected(_on_round_fired):
		squad.round_fired.disconnect(_on_round_fired)
	if is_instance_valid(squad) and squad.grenade_thrown.is_connected(_on_grenade_thrown):
		squad.grenade_thrown.disconnect(_on_grenade_thrown)
	_squads.erase(squad)


func get_squads() -> Array[InfantrySquad]:
	return _squads


## ЕДИНСТВЕННАЯ логика тика: раздать каждому отряду врагов и продвинуть огонь.
## Стадия 2: отряды без живых бойцов не тикают (контроллер удаляет их с поля).
func _process(delta: float) -> void:
	_prune()
	for squad in _squads:
		if not is_instance_valid(squad):
			continue
		if not squad.has_alive_soldiers():
			continue
		squad.tick_fire(delta, enemies_of(squad))


## Список врагов отряда: все зарегистрированные отряды другого team.
func enemies_of(squad: InfantrySquad) -> Array:
	var result: Array = []
	for other in _squads:
		if other == squad:
			continue
		if other.team == squad.team:
			continue
		result.append(other)
	return result


## Сводка по всем отрядам — для теста и лога боя.
func battle_summary() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for squad in _squads:
		var entry := squad.get_fire_summary()
		entry["id"] = squad.squad_id
		entry["team"] = squad.team
		result.append(entry)
	return result


## Визуал выстрела: летящий трассер «стрелок → цель». weapon_id и площадь
## отряда-цели — только для визуала (веер пулемёта), расчёт боя не меняется.
## tracer (каждый третий патрон очереди, решает infantry_fire) — рисовать ли
## видимый отрезок: вспышка и пыль есть на КАЖДОМ выстреле.
func _on_round_fired(from_point: Vector3, to_point: Vector3, hit: bool,
		weapon_id: String, target_center: Vector3, target_radius: float,
		tracer: bool) -> void:
	if shot_fx != null and is_instance_valid(shot_fx):
		shot_fx.show_shot(from_point, to_point, hit, weapon_id, target_center,
			target_radius, tracer)


## Визуал гранаты AG-71: полёт start → end за flight_time по точкам траектории
## path (внешняя баллистика). Детонацию посчитала симуляция в момент выстрела —
## здесь только картинка (дуга, взрыв, пыль).
func _on_grenade_thrown(from_point: Vector3, to_point: Vector3,
		flight_time: float, path: PackedVector3Array) -> void:
	if shot_fx != null and is_instance_valid(shot_fx):
		shot_fx.show_grenade(from_point, to_point, flight_time, path)


## Выкинуть освобождённые отряды (сцена/тест удалили узел).
func _prune() -> void:
	for index in range(_squads.size() - 1, -1, -1):
		var squad := _squads[index]
		if not is_instance_valid(squad):
			_squads.remove_at(index)
			continue
		if not squad.has_alive_soldiers():
			unregister_squad(squad)


# ==========================================================================
# ОСКОЛКИ ГРАНАТ (AG-71)
# ==========================================================================

## Принять порцию осколков на обсчёт (зовёт InfantryFire.submit_shrapnel).
func add_shrapnel(list: Array) -> void:
	for element in list:
		_shrapnel.append(element)
	# Визуал осколков: короткие белые искры в пуле трассеров (другая длина — свой пул).
	if shot_fx != null and is_instance_valid(shot_fx):
		shot_fx.show_shrapnel(list)


## ШАГ ОСКОЛКОВ: летят по прямой, гаснут о стены/землю и о живых бойцов.
## Физический луч здесь РАЗРЕШЁН ТЗ AG-71 и только для препятствий (стена,
## земля) — видимость по-прежнему считает сетка, огонь луч не использует.
## Попавший обломок снимается сразу: дальше он не летит и урона не повторяет.
func _physics_process(delta: float) -> void:
	if _shrapnel.is_empty() or delta <= 0.0:
		return
	var viewport := get_viewport() if is_inside_tree() else null
	var world: World3D = viewport.find_world_3d() if viewport != null else null
	var space: PhysicsDirectSpaceState3D = null
	if world != null:
		space = world.direct_space_state
	for index in range(_shrapnel.size() - 1, -1, -1):
		var element: Dictionary = _shrapnel[index]
		element["life"] = float(element.get("life", 0.0)) - delta
		if float(element["life"]) <= 0.0:
			_shrapnel.remove_at(index)
			continue
		var pos: Vector3 = element.get("pos", Vector3.ZERO)
		var velocity: Vector3 = element.get("vel", Vector3.ZERO)
		var next: Vector3 = pos + velocity * delta
		# Препятствие (стена/земля) — обломок гаснет, урона не наносит.
		if space != null:
			var query := PhysicsRayQueryParameters3D.create(pos, next)
			query.collide_with_areas = false
			query.collide_with_bodies = true
			var hit: Dictionary = space.intersect_ray(query)
			if not hit.is_empty():
				_shrapnel.remove_at(index)
				continue
		# Попадание по бойцу: расстояние до ОТРЕЗКА за кадр (обломок пролетает
		# несколько метров — по одной точке pos бойца можно проскочить).
		var hit_radius := float(element.get("hit_radius", 0.0))
		var consumed := false
		for squad in _squads:
			if not is_instance_valid(squad):
				continue
			for soldier_index in range(squad.get_soldier_count()):
				if not squad.soldier_alive(soldier_index):
					continue
				var soldier: Vector3 = squad.soldier_position(soldier_index)
				if _point_segment_distance(soldier, pos, next) > hit_radius:
					continue
				var damage := float(element.get("damage", 0.0))
				damage *= CombatMath.ap_multiplier(float(element.get("ap", 0.0)),
					float(squad.squad_def.get("armor", 0.0)))
				damage *= squad.formation_incoming_damage_multiplier()
				squad.apply_damage_at(soldier_index, damage)
				squad.note_morale_hit(float(element.get("morale_damage", 0.0)))
				consumed = true
				break
			if consumed:
				break
		if consumed:
			_shrapnel.remove_at(index)
			continue
		element["pos"] = next


## Расстояние от точки p до ОТРЕЗКА a→b, м (короткий путь обломка за кадр
## нельзя проверять по одной точке).
static func _point_segment_distance(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var length_squared := ab.length_squared()
	if length_squared <= 0.0:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / length_squared, 0.0, 1.0)
	return p.distance_to(a + ab * t)
