class_name RosterCost
extends RefCounted

## Цена отряда — одно поле "cost" карточки отряда; от закачки (выбора оружия)
## не зависит. Взаимозаменяемые пресеты закачки — позже.


## Цена отряда в очках ростера: поле "cost" карточки отряда (0 — поля нет).
## Закачка на цену не влияет.
static func squad_cost_by_card(definition: Dictionary) -> int:
	return int(definition.get("cost", 0))


## Цена одного ствола по id: поле "cost" карточки оружия. Нет карточки/поля — 0.
## На цену отряда не влияет: нужна окну закачки и экрану юнита.
static func weapon_cost(weapon_id: String, weapons: Dictionary) -> int:
	var card: Variant = weapons.get(weapon_id, {})
	if typeof(card) != TYPE_DICTIONARY:
		return 0
	var entry: Dictionary = card
	return int(round(float(entry.get("cost", 0))))
