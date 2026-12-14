class_name CoverField
extends Node

## POLY-1.3 — РЕЕСТР УКРЫТИЙ и расчёт множителей.
##
## Задача: по мировой точке отряда/бойца быстро найти укрытие и посчитать
## множитель. Никаких новых проходов по клеткам не добавляется (§3.1):
## поиск укрытия идёт по РЕЕСТРУ объектов (их единицы), а направленность
## считается из уже известной позиции стрелка.
##
## Здания обрабатываются отдельно: отряд «внутри» — это состояние, а не позиция.

## Все объекты укрытий на карте.
var places: Array[CoverPlace] = []
## id типа -> CoverDef (из data/cover.json).
var definitions: Dictionary = {}
## Отряд -> занимаемый объект (здание).
var _occupants: Dictionary = {}

## Замеры: сколько раз искали и сколько это заняло.
var lookups: int = 0
var total_usec: int = 0


## Загрузить типы из data/cover.json.
func setup(definitions_by_id: Dictionary) -> void:
	definitions.clear()
	for id in definitions_by_id.keys():
		var raw: Variant = definitions_by_id[id]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var cover_def := CoverDef.new()
		cover_def.setup(raw)
		definitions[id] = cover_def


func get_def(id: String) -> CoverDef:
	return definitions.get(id) as CoverDef


## Зарегистрировать объект на карте.
func register(place: CoverPlace) -> void:
	if place == null:
		return
	places.append(place)


func clear_places() -> void:
	places.clear()
	_occupants.clear()


func place_by_grid_id(grid_id: int) -> CoverPlace:
	for place in places:
		if place.grid_id == grid_id:
			return place
	return null


## Здание, в чей footprint попадает точка (XZ). null — нет здания.
## Нужно для курсора «можно войти» и выделения кликом по объекту.
func building_at(point: Vector3) -> CoverPlace:
	for place in places:
		if place == null or place.def == null or place.destroyed:
			continue
		if place.def.kind != CoverDef.Kind.BUILDING:
			continue
		if place.contains_point(point):
			return place
	return null


## Может ли отряд войти в это здание (свободных слотов ≥ живых бойцов).
func can_enter(place: CoverPlace, squad) -> bool:
	if place == null or squad == null or place.def == null:
		return false
	if place.def.kind != CoverDef.Kind.BUILDING or not place.def.occupiable:
		return false
	# Уже внутри этого же здания — повторный вход не нужен.
	if _occupants.get(squad) == place:
		return false
	return place.can_admit(squad.alive_count())


## Все здания на карте (для отрисовки маркеров «занято»).
func buildings() -> Array[CoverPlace]:
	var result: Array[CoverPlace] = []
	for place in places:
		if place != null and place.def != null \
				and place.def.kind == CoverDef.Kind.BUILDING:
			result.append(place)
	return result


## Найти укрытие в мировой точке. Возвращает null, если открытая местность.
## prefer_class: если задан — возвращает только объекты этого класса
## (для зданий нужен отдельный путь через occupancy).
func cover_at(point: Vector3, exclude_class: int = -1) -> CoverPlace:
	var started := Time.get_ticks_usec()
	lookups += 1
	var best: CoverPlace
	# Обратный порядок: позже добавленные объекты перекрывают ранние
	# (окоп поверх мусора — берём более специфичный).
	for index in range(places.size() - 1, -1, -1):
		var place := places[index]
		if place == null or place.def == null or place.destroyed:
			continue
		if place.def.kind == CoverDef.Kind.BUILDING:
			continue
		if exclude_class >= 0 and place.def.kind != exclude_class:
			continue
		if place.contains_point(point):
			best = place
			break
	total_usec += Time.get_ticks_usec() - started
	return best


## Множитель урона/подавления для отряда в точке против стрелка.
## channel: "ballistic" | "he" | "suppression".
## cover_ignore: из оружия стрелка.
## Возвращает 1.0, если укрытия нет.
func multiplier_at(point: Vector3, shooter_position: Vector3,
		channel: String, cover_ignore: float = 0.0,
		he_inside: bool = false) -> float:
	var place := cover_at(point)
	if place == null:
		return 1.0
	return place.multiplier_for(shooter_position, channel, cover_ignore, he_inside)


## Тип укрытия в точке (для инспектора/панели). null — открытая местность.
func cover_type_at(point: Vector3) -> CoverDef:
	var place := cover_at(point)
	return place.def if place != null else null


## Пометить отряд как занявший объект (здание).
func occupy(squad, place: CoverPlace) -> bool:
	if squad == null or place == null or place.def == null:
		return false
	var soldier_count: int = squad.alive_count()
	if not place.can_admit(soldier_count):
		return false
	_occupants[squad] = place
	place.occupied_slots += soldier_count
	return true


## Снять отряд с объекта.
func release(squad) -> void:
	var place: CoverPlace = _occupants.get(squad)
	if place == null:
		return
	var soldier_count: int = squad.alive_count()
	place.occupied_slots = maxi(place.occupied_slots - soldier_count, 0)
	_occupants.erase(squad)


## Занимает ли отряд объект.
func occupied_place_of(squad) -> CoverPlace:
	return _occupants.get(squad)


## Число занятых объектов (для HUD).
func occupied_count() -> int:
	return _occupants.size()


## Средняя стоимость поиска укрытия, мкс.
func average_lookup_usec() -> float:
	if lookups <= 0:
		return 0.0
	return float(total_usec) / float(lookups)


func reset_stats() -> void:
	lookups = 0
	total_usec = 0


## Сводка для отчёта.
func summary() -> String:
	return "укрытий %d, поисков %d, средняя стоимость %.2f мкс" % [
		places.size(), lookups, average_lookup_usec()]