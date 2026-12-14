extends Node3D
## Бой (MAP-1): рельеф + свободная RTS-камера. Геймплея нет.

@onready var terrain: Node3D = $Terrain
@onready var rts_camera: Camera3D = $RTSCamera
@onready var sun: DirectionalLight3D = $Sun
@onready var fill_light: DirectionalLight3D = $FillLight
@onready var world_env: WorldEnvironment = $WorldEnvironment


func _ready() -> void:
	# Освещение
	sun.rotation_degrees = Vector3(-55.0, 42.0, 0.0)
	fill_light.rotation_degrees = Vector3(-25.0, -140.0, 0.0)

	# Окружение — создаётся кодом чтобы избежать проблем с .tres ресурсами
	var env := Environment.new()
	env.background_mode = 2  # BG_COLOR
	env.background_color = Color(0.52, 0.56, 0.60, 1.0)
	env.ambient_light_source = 2  # AMBIENT_COLOR
	env.ambient_light_color = Color(0.72, 0.68, 0.58, 1.0)
	env.ambient_light_energy = 0.6
	env.fog_enabled = false
	world_env.environment = env

	# Загрузка карты
	var map_dir := MapSelection.selected_map_dir
	if map_dir == "" or not FileAccess.file_exists(map_dir.path_join("map_meta.json")):
		map_dir = _find_first_map()
	if map_dir == "":
		push_warning("Battle: карты не найдены в res://maps/")
		return
	terrain.load_map(map_dir)

	# Камера: над центром карты
	var center := Vector3(terrain.size_m * 0.5, 0.0, terrain.size_m * 0.5)
	rts_camera.set("target", center)
	rts_camera.set("distance", 420.0)
	rts_camera.call("apply_view")
	rts_camera.make_current()


func _find_first_map() -> String:
	var dirs := DirAccess.get_directories_at("res://maps")
	dirs.sort()
	for dir_name in dirs:
		var path := "res://maps".path_join(dir_name)
		if FileAccess.file_exists(path.path_join("map_meta.json")):
			return path
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
