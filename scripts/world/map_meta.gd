class_name MapMeta
extends RefCounted
## Сохранение/загрузка map_meta.json карты.

const META_FILE := "map_meta.json"
const VERSION := 1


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
