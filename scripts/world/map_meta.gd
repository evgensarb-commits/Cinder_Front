class_name MapMeta
extends RefCounted
## Сохранение/загрузка map_meta.json карты.

const META_FILE := "map_meta.json"
const VERSION := 1
## Поле направления ветра карты, градусы (пишется map_generator.gd).
const WIND_DIR_FIELD := "wind_dir_deg"
## Каталог карт проекта (поиск карты — как в battle.gd / skirmish_setup.gd).
const MAPS_ROOT := "res://maps"
## Направление ветра, когда карты или поля нет: в данных обеих карт проекта поле
## есть, поэтому это только страховка от пустого res://maps.
const WIND_DIR_FALLBACK_DEG := 55.0


## Направление ветра ТЕКУЩЕЙ карты в градусах — ЕДИНОЕ место чтения для всех,
## кому нужен ветер (ShotFx — снос облаков от промахов, WindDust — постоянная
## пыль). Карта ищется по образцу battle.gd: MapSelection.selected_map_dir, а
## если он пуст или в каталоге нет map_meta.json — первый каталог карты в
## res://maps. Поля нет / карты нет вовсе — WIND_DIR_FALLBACK_DEG.
static func wind_dir_deg_for_map(map_dir: String = "") -> float:
	var dir := map_dir
	if dir.is_empty() or not FileAccess.file_exists(dir.path_join(META_FILE)):
		dir = find_first_map()
	if dir.is_empty():
		return WIND_DIR_FALLBACK_DEG
	var meta := load_meta(dir)
	if not meta.has(WIND_DIR_FIELD):
		return WIND_DIR_FALLBACK_DEG
	return float(meta[WIND_DIR_FIELD])


## Направление ветра в плоскости XZ единичным вектором, где x — мировой X, y —
## мировой Z. Перевод — как в MapGen.generate_heightmap: (cos, sin) от градусов
## (дюны вытянуты вдоль этого направления).
static func wind_dir_xz_for_map(map_dir: String = "") -> Vector2:
	var wind_rad := deg_to_rad(wind_dir_deg_for_map(map_dir))
	return Vector2(cos(wind_rad), sin(wind_rad))


## Первый каталог карты в res://maps с map_meta.json (образец battle.gd).
static func find_first_map() -> String:
	var dirs := DirAccess.get_directories_at(MAPS_ROOT)
	dirs.sort()
	for dir_name in dirs:
		var path := MAPS_ROOT.path_join(dir_name)
		if FileAccess.file_exists(path.path_join(META_FILE)):
			return path
	return ""


static func save_meta(map_dir: String, meta: Dictionary) -> Error:
	var path := map_dir.path_join(META_FILE)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(meta, "\t"))
	file.close()
	return OK


static func load_meta(map_dir: String) -> Dictionary:
	var path := map_dir.path_join(META_FILE)
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return {}
	var data = JSON.parse_string(text)
	if data is Dictionary:
		return data
	return {}
