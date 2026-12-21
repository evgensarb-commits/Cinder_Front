class_name InfantryPickup
extends RefCounted
## МЕХАНИКА УРОНА И ПОДБОРА (Стадия 1) — вынесена из infantry_squad.gd.
##
## Здесь: урон по отряду (выбор жертвы детерминированным RNG отряда,
## HP, гибель, журнал гибели, флаг «получил попадание» для ответного огня),
## передача ролей по loss_order (запасной путь, если подобравшего нет),
## подбор спецоружия ближайшим винтовочником (передаётся ТОЛЬКО оружие —
## роль и подпись в HUD остаются у подобравшего свои),
## роли-подписи для HUD.
##
## Механика НЕ создаёт узлов и НЕ зависит от дерева сцены. Состояние отряда
## читается через публичные доступы InfantrySquad (soldiers_data(), rng(),
## squad_positions(), loss_order_indices(), ...).
##
## Параметр squad — БЕЗ аннотации типа: InfantrySquad держит InfantryPickup как
## тип поля, поэтому типизированный параметр замкнул бы разбор классов.

## Роли из карточки отряда → подписи UI (README §5.3: «с подписанной ролью»).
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

## ПОДПИСИ РОЛЕЙ ПРОПАТРИИ (латиница). Ключи пересекаются с ролями НСР
## (sergeant, rifleman_1, rifleman_2), поэтому это ОТДЕЛЬНАЯ таблица, а не
## дополнение ROLE_LABELS: у НСР подписи остаются прежними.
const PROPATRIA_SQUAD_ID := "propatria_rifle_squad"
const PROPATRIA_ROLE_LABELS := {
	"sergeant": "Sergeant",
	"mg_gunner_1": "LMG",
	"marksman": "Marksman",
	"lat_1": "Light AT",
	"lat_2": "Light AT",
	"lat_3": "Light AT",
	"rifleman_1": "Rifleman",
	"rifleman_2": "Rifleman",
}

## Фазы забега за оружием погибшего.
const RUN_TO_BODY := 0
const RUN_WAIT := 1
const RUN_RETURN := 2


## Урон отделению. Весь урон получает ОДИН живой боец (детерминированный RNG
## отряда): без списка ключевых ролей — случайный, со списком — по правилу
## приоритета ролей (см. _pick_victim). При смерти вызывается подбор оружия.
## Возвращает словарь: index, hp, died, role, applied, weapon_taken_by,
## role_taken_by, pickup_run.
func apply_damage(squad, amount: float) -> Dictionary:
	var result := {
		"amount": amount,
		"index": -1,
		"hp": 0.0,
		"died": false,
		"role": "",
		# Фактически снятый HP (последний патрон может «перебрать» ноль).
		"applied": 0.0,
		"weapon_taken_by": -1,
		"role_taken_by": -1,
		"pickup_run": false,
	}
	if amount <= 0.0 or not squad.squad_initialized():
		return result

	var alive_indices: Array[int] = squad.alive_soldier_indices()
	if alive_indices.is_empty():
		return result

	# R1: отряд получил попадание. Режим «ответный огонь» разрешает автоогонь
	# только после этого (пункт 9); до конца боя флаг больше не сбрасывается.
	squad.note_took_hit()

	var soldiers: Array[Dictionary] = squad.soldiers_data()
	var positions: PackedVector3Array = squad.squad_positions()
	var index: int = _pick_victim(squad, alive_indices, soldiers)
	var soldier: Dictionary = soldiers[index]
	var hp := maxf(float(soldier.get("hp", 0.0)) - amount, 0.0)
	result["applied"] = float(soldier.get("hp", 0.0)) - hp
	soldier["hp"] = hp
	result["index"] = index
	result["hp"] = hp
	result["role"] = str(soldier.get("role", ""))

	if hp > 0.0:
		squad.state_changed.emit()
		return result

	_kill_soldier(squad, index, soldiers, positions, result)
	return result


## --- Гибель бойца ---
## Снимает бойца с учёта отряда, сообщает сцене о гибели, передаёт его
## спецоружие подобравшему (или роль — следующему по loss_order) и обновляет
## визуал. Вынесено из apply_damage, чтобы тем же путём гибли бойцы от урона
## площадью (apply_damage_at): soldiers и positions — снимки состояния отряда,
## result — словарь результата вызывающего (заполняются died/weapon_taken_by/
## role_taken_by/pickup_run).
func _kill_soldier(squad, index: int, soldiers: Array[Dictionary],
		positions: PackedVector3Array, result: Dictionary) -> void:
	var soldier: Dictionary = soldiers[index]
	soldier["alive"] = false
	result["died"] = true
	squad.note_death(str(soldier.get("role", "")))
	print("[ЮНИТ-1] '%s': погиб %s (%s)" % [
		squad.squad_id, str(soldier.get("name", "")), str(soldier.get("role", ""))])

	var death_point: Vector3 = positions[index]
	# Подбор оружия: подобравший получает оружие погибшего, но сохраняет СВОЮ
	# роль и своё место в таблице HUD — подпись роли не передаётся.
	if not special_weapons(squad, soldier).is_empty():
		var taker := _nearest_rifleman(squad, death_point, index)
		if taker >= 0:
			var taker_soldier: Dictionary = soldiers[taker]
			taker_soldier["weapons"] = (soldier.get("weapons", []) as Array).duplicate()
			taker_soldier["weapon"] = primary_weapon_id(taker_soldier)
			# Флаг перезарядки спецоружия сбрасывается (в этой задаче никто не стреляет).
			taker_soldier["reloading"] = false
			result["weapon_taken_by"] = taker
			print("[ЮНИТ-1] '%s': %s подобрал %s" % [
				squad.squad_id, str(taker_soldier.get("name", "")),
				", ".join(special_weapons(squad, taker_soldier))])
			# Стоящий отряд: боец бежит к телу и возвращается в строй.
			if squad.is_stopped():
				squad.start_pickup_run(taker, death_point)
				result["pickup_run"] = true
		else:
			# Подходящих нет — роль уходит следующему живому по loss_order.
			var next := _next_alive_by_loss_order(squad, index)
			if next >= 0:
				soldiers[next]["role"] = str(soldier.get("role", ""))
				result["role_taken_by"] = next

	# Погибшего бойца сразу убираем из MultiMesh: не ждём кадра — консольный
	# вызов apply_damage должен немедленно менять картинку, а не «на следующем
	# тике».
	squad.refresh_visual_transforms()
	squad.state_changed.emit()


## Урон КОНКРЕТНОМУ бойцу по индексу: жертва задана индексом, _pick_victim НЕ
## вызывается. Нужен эффектам с площадью (волна взрыва, осколки), где отбор
## случайной жертвы не имеет смысла: урон получает каждый боец в радиусе.
## index неверен, боец уже мёртв или amount <= 0 — возвращает result с
## index = -1, ничего не меняя. Иначе — отмечает попадание по отряду, снимает
## HP (applied), при hp > 0 сообщает об изменении состояния и выходит, при
## hp == 0 — гибель через _kill_soldier.
func apply_damage_at(squad, index: int, amount: float) -> Dictionary:
	var result := {
		"amount": amount,
		"index": -1,
		"hp": 0.0,
		"died": false,
		"role": "",
		# Фактически снятый HP (последний патрон может «перебрать» ноль).
		"applied": 0.0,
		"weapon_taken_by": -1,
		"role_taken_by": -1,
		"pickup_run": false,
	}

	var soldiers: Array[Dictionary] = squad.soldiers_data()
	if amount <= 0.0 or index < 0 or index >= soldiers.size() \
			or not squad.soldier_alive(index):
		return result

	# R1: отряд получил попадание (тот же флаг, что и в apply_damage).
	squad.note_took_hit()

	var positions: PackedVector3Array = squad.squad_positions()
	var soldier: Dictionary = soldiers[index]
	var hp := maxf(float(soldier.get("hp", 0.0)) - amount, 0.0)
	result["applied"] = float(soldier.get("hp", 0.0)) - hp
	soldier["hp"] = hp
	result["index"] = index
	result["hp"] = hp
	result["role"] = str(soldier.get("role", ""))

	if hp > 0.0:
		squad.state_changed.emit()
		return result

	_kill_soldier(squad, index, soldiers, positions, result)
	return result


## Выбор жертвы. БЕЗ списка ключевых ролей у отряда (squad_def.key_roles пуст —
## НСР, тестовый враг) — прежний СЛУЧАЙНЫЙ живой боец.
##
## СО СПИСКОМ (Пропатрия) правило: сначала гибнут НЕключевые (сержант, стрелки) —
## случайный из них. Когда их не осталось, гибнет представитель САМОЙ
## МНОГОЧИСЛЕННОЙ из ключевых ролей (по числу ЖИВЫХ носителей роли); при
## равенстве численности — роль, стоящая РАНЬШЕ в списке карточки.
func _pick_victim(squad, alive_indices: Array[int],
		soldiers: Array[Dictionary]) -> int:
	var key_roles: Array = squad.key_roles()
	if key_roles.is_empty():
		return alive_indices[squad.rng().randi_range(0, alive_indices.size() - 1)]

	# 1) Неключевые живы — жертва среди них (случайная).
	var ordinary: Array[int] = []
	for index in alive_indices:
		if _key_role_of(key_roles, soldiers[index]) == "":
			ordinary.append(index)
	if not ordinary.is_empty():
		return ordinary[squad.rng().randi_range(0, ordinary.size() - 1)]

	# 2) Остались только ключевые: самая многочисленная роль, при равенстве —
	# раньше в списке (строгий ">" оставляет прежнюю роль при равенстве).
	var best_members: Array[int] = []
	for role in key_roles:
		var members: Array[int] = []
		for index in alive_indices:
			if _key_role_of(key_roles, soldiers[index]) == str(role):
				members.append(index)
		if members.size() > best_members.size():
			best_members = members
	if best_members.is_empty():
		return alive_indices[squad.rng().randi_range(0, alive_indices.size() - 1)]
	return best_members[squad.rng().randi_range(0, best_members.size() - 1)]


## Ключевая роль бойца из списка карточки отряда; "" — боец неключевой.
## Источник — ОБЩАЯ роль бойца (поле key_role, задаётся в карточке отряда):
## так mg_gunner_1/mg_gunner_2 считаются одной ролью "mg_gunner", а lat_1..lat_3 —
## ролью "lat". Поля key_role нет — берём роль бойца как есть (у сержанта и
## стрелков её в списке нет, значит они неключевые и гибнут первыми).
func _key_role_of(key_roles: Array, soldier: Dictionary) -> String:
	var role := str(soldier.get("key_role", ""))
	if role.is_empty():
		role = str(soldier.get("role", ""))
	for key in key_roles:
		if str(key) == role:
			return role
	return ""


## Оружие бойца, которое ПОДБИРАЕТСЯ: всё, кроме обычного оружия отряда
## (ordinary_weapon() — из данных), и ТОЛЬКО включённое в данных (enabled карточки
## оружия). Спецоружие с нереализованным огнём (enabled: false — propatria_mg,
## propatria_law) не передаётся.
func special_weapons(squad, soldier: Dictionary) -> Array:
	var result: Array = []
	var weapons: Variant = soldier.get("weapons", [])
	if typeof(weapons) != TYPE_ARRAY:
		return result
	for entry in weapons:
		var weapon_id := str(entry)
		if weapon_id == squad.ordinary_weapon():
			continue
		if not squad.is_weapon_card_enabled(weapon_id):
			continue
		result.append(weapon_id)
	return result


## Все оружия бойца обычные (винтовочник) — такой может взять спецоружие.
func _is_ordinary_only(squad, soldier: Dictionary) -> bool:
	var weapons: Variant = soldier.get("weapons", [])
	if typeof(weapons) != TYPE_ARRAY or (weapons as Array).is_empty():
		return false
	for entry in weapons:
		if str(entry) != squad.ordinary_weapon():
			return false
	return true


## Ближайший ЖИВОЙ винтовочник к точке (кроме exclude). -1 — нет такого.
func _nearest_rifleman(squad, point: Vector3, exclude: int) -> int:
	var soldiers: Array[Dictionary] = squad.soldiers_data()
	var positions: PackedVector3Array = squad.squad_positions()
	var best := -1
	var best_distance := INF
	for index in range(soldiers.size()):
		if index == exclude or not squad.soldier_alive(index):
			continue
		if not _is_ordinary_only(squad, soldiers[index]):
			continue
		var distance: float = squad.flat_distance(positions[index], point)
		if distance < best_distance:
			best_distance = distance
			best = index
	return best


## Следующий живой боец по loss_order (после указанного, с заворотом).
func _next_alive_by_loss_order(squad, from_index: int) -> int:
	var order: Array[int] = squad.loss_order_indices()
	if order.is_empty():
		return -1
	var start := order.find(from_index)
	if start < 0:
		start = 0
	for step in range(1, order.size() + 1):
		var index: int = order[(start + step) % order.size()]
		if index != from_index and squad.soldier_alive(index):
			return index
	return -1


func primary_weapon_id(soldier: Dictionary) -> String:
	var weapons: Variant = soldier.get("weapons", [])
	if typeof(weapons) == TYPE_ARRAY and not (weapons as Array).is_empty():
		return str((weapons as Array)[0])
	return str(soldier.get("weapon", ""))


## Подпись роли для HUD. Таблица подписей выбирается ПО КАРТОЧКЕ ОТРЯДА:
## Пропатрия (id propatria_rifle_squad И поле key_roles) — PROPATRIA_ROLE_LABELS
## (Sergeant / LMG / Marksman / Light AT / Rifleman), иначе (НСР, тестовый враг) —
## прежняя ROLE_LABELS с русскими подписями. Роль без подписи — в верхнем регистре.
## squad — объект отряда (или сама карточка отряда); не передан — прежнее
## поведение (ROLE_LABELS), чтобы существующий вызов без карточки не менялся.
func role_label(role_id: String, squad = null) -> String:
	if _is_propatria_squad(squad):
		if PROPATRIA_ROLE_LABELS.has(role_id):
			return String(PROPATRIA_ROLE_LABELS[role_id])
	elif ROLE_LABELS.has(role_id):
		return String(ROLE_LABELS[role_id])
	return role_id.to_upper()


## Отряд Пропатрии? Признак — id отряда propatria_rifle_squad И поле key_roles
## в карточке (у НСР key_roles нет). Принимает объект отряда (берёт его squad_def)
## или саму карточку отряда; null/неизвестное — false (прежние подписи).
func _is_propatria_squad(squad) -> bool:
	if squad == null:
		return false
	var card: Dictionary = {}
	if typeof(squad) == TYPE_DICTIONARY:
		card = squad
	elif typeof(squad) == TYPE_OBJECT:
		var raw: Variant = (squad as Object).get("squad_def")
		if typeof(raw) == TYPE_DICTIONARY:
			card = raw
	if card.is_empty():
		return false
	return str(card.get("id", "")) == PROPATRIA_SQUAD_ID and card.has("key_roles")
