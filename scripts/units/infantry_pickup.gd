class_name InfantryPickup
extends RefCounted
## МЕХАНИКА УРОНА И ПОДБОРА (Стадия 1) — вынесена из infantry_squad.gd.
##
## Здесь: урон по отряду (выбор случайной жертвы детерминированным RNG отряда,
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

## Фазы забега за оружием погибшего.
const RUN_TO_BODY := 0
const RUN_WAIT := 1
const RUN_RETURN := 2


## Урон отделению. Весь урон получает ОДИН случайный живой боец
## (детерминированный RNG отряда). При смерти вызывается подбор оружия.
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
	var index: int = alive_indices[squad.rng().randi_range(0, alive_indices.size() - 1)]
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

	# --- Гибель бойца ---
	soldier["alive"] = false
	result["died"] = true
	squad.note_death(str(soldier.get("role", "")))
	print("[ЮНИТ-1] '%s': погиб %s (%s)" % [
		squad.squad_id, str(soldier.get("name", "")), str(soldier.get("role", ""))])

	var death_point: Vector3 = positions[index]
	# Подбор оружия: подобравший получает оружие погибшего, но сохраняет СВОЮ
	# роль и своё место в таблице HUD — подпись роли не передаётся.
	if not special_weapons(soldier).is_empty():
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
				", ".join(special_weapons(taker_soldier))])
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
	return result


## Оружие бойца, которого нет в списке обычных (всё, кроме sg71).
func special_weapons(soldier: Dictionary) -> Array:
	var result: Array = []
	var weapons: Variant = soldier.get("weapons", [])
	if typeof(weapons) != TYPE_ARRAY:
		return result
	for entry in weapons:
		var weapon_id := str(entry)
		if weapon_id != InfantrySquad.ORDINARY_WEAPON:
			result.append(weapon_id)
	return result


## Все оружия бойца обычные (винтовочник) — такой может взять спецоружие.
func _is_ordinary_only(soldier: Dictionary) -> bool:
	var weapons: Variant = soldier.get("weapons", [])
	if typeof(weapons) != TYPE_ARRAY or (weapons as Array).is_empty():
		return false
	for entry in weapons:
		if str(entry) != InfantrySquad.ORDINARY_WEAPON:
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
		if not _is_ordinary_only(soldiers[index]):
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


## Подпись роли для HUD (ROLE_LABELS), иначе роль в верхнем регистре.
func role_label(role_id: String) -> String:
	if ROLE_LABELS.has(role_id):
		return String(ROLE_LABELS[role_id])
	return role_id.to_upper()
