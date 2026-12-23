class_name RosterCost
extends RefCounted

## Цена отряда: cost_base карточки + сумма cost карточек оружия, входящих в закачку.


## Цена отряда в очках ростера: cost_base карточки + сумма cost УНИКАЛЬНЫХ id оружия
## из списка "weapons" всех бойцов карточки (дубли id не считаются дважды).
## weapons — результат DataLoader.load_weapons(). Округление до целого.
static func squad_cost(definition: Dictionary, weapons: Dictionary) -> int:
	var total := float(definition.get("cost_base", 0))
	var counted: Dictionary = {}
	var soldiers: Variant = definition.get("soldiers", [])
	if typeof(soldiers) == TYPE_ARRAY:
		for entry in soldiers:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var soldier: Dictionary = entry
			var list: Variant = soldier.get("weapons", [])
			if typeof(list) != TYPE_ARRAY:
				continue
			for weapon_id_value in list:
				var weapon_id := str(weapon_id_value)
				if weapon_id.is_empty() or counted.has(weapon_id):
					continue
				counted[weapon_id] = true
				total += float(weapon_cost(weapon_id, weapons))
	return int(round(total))


## Цена одного ствола по id: поле "cost" карточки оружия. Нет карточки/поля — 0.
static func weapon_cost(weapon_id: String, weapons: Dictionary) -> int:
	var card: Variant = weapons.get(weapon_id, {})
	if typeof(card) != TYPE_DICTIONARY:
		return 0
	var entry: Dictionary = card
	return int(round(float(entry.get("cost", 0))))
