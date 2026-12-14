extends Node3D
## Бой (заготовка MAP-1): рельеф + свободная RTS-камера. Геймплея нет.

@onready var terrain: Node3D = $Terrain
@onready var camera: Camera3D = $RTSCamera
@onready var sun: DirectionalLight3D = $Sun


func _ready() -> void:
	sun.rotation_degrees = Vector3(-52.0, 38.0, 0.0)
	var map_dir := MapSelection.selected_map_dir
	if map_dir == "" or not FileAccess.file_exists(map_dir.path_join("map_meta.json")):
		map_dir = _find_first_map()
	if map_dir == "":
		push_warning("Battle: карты не найдены в res://maps")
		return
	terrain.load_map(map_dir)
	camera.make_current()
	camera.target = Vector3(terrain.size_m * 0.5, 0.0, terrain.size_m * 0.5)
	camera.distance = 420.0
	camera.apply_view()


func _find_first_map() -> String:
	var dirs := DirAccess.get_directories_at("res://maps")
	dirs.sort()
	for dir_name in dirs:
		var path := "res://maps".path_join(dir_name)
		if FileAccess.file_exists(path.path_join("map_meta.json")):
			return path
	return ""
