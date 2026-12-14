extends Node3D
## Бой (MAP-1): рельеф + FreeCameraRig + HUD (UI-2, отдельная сцена).
## Внутреннее меню (пауза) и журнал живут в BattleHUD.

@onready var terrain: Node3D = $Terrain
@onready var camera: Camera3D = $RTSCamera
@onready var sun: DirectionalLight3D = $Sun
@onready var fill_light: DirectionalLight3D = $FillLight
@onready var hud: BattleHUD = $HUD

var _camera_rig: FreeCameraRig = null


func _ready() -> void:
	sun.rotation_degrees = Vector3(-38.0, 40.0, 0.0)
	fill_light.rotation_degrees = Vector3(-30.0, 130.0, 0.0)

	var map_dir := MapSelection.selected_map_dir
	if map_dir == "" or not FileAccess.file_exists(map_dir.path_join("map_meta.json")):
		map_dir = _find_first_map()
	if map_dir == "":
		push_warning("Battle: карты не найдены в res://maps/")
		return
	terrain.load_map(map_dir)

	# Камера: фокус на центре карты.
	# FreeCameraRig уже прошла _ready(), поэтому её приватное состояние
	# выставляем явно и применяем трансформ через call("_apply_transform")
	# (публичного метода в free_camera.gd нет, а менять камеру в UI-2 нельзя).
	var center := Vector3(terrain.size_m * 0.5, 0.0, terrain.size_m * 0.5)
	center.y = terrain.height_at(center.x, center.z)

	_camera_rig = camera as FreeCameraRig
	if _camera_rig != null:
		_camera_rig.map_rect = Rect2(0.0, 0.0, terrain.size_m, terrain.size_m)
		_camera_rig.start_focus = center
		_camera_rig.start_distance = 700.0
		_camera_rig.start_pitch_deg = 18.0
		_camera_rig.start_yaw_deg = 0.0
		_camera_rig.set("_focus", center)
		_camera_rig.set("_distance", 700.0)
		_camera_rig.set("_target_distance", 700.0)
		_camera_rig.set("_pitch", deg_to_rad(18.0))
		_camera_rig.set("_yaw", 0.0)
		_camera_rig.set("_max_boom_length", 700.0)
		_camera_rig.set("_smoothed_boom", 700.0)
		_camera_rig.call("_apply_transform")
		_camera_rig.make_current()

	if hud != null:
		var meta_dict: Dictionary = terrain.get("meta")
		hud.setup(String(meta_dict.get("name", "—")), terrain)


func _find_first_map() -> String:
	var dirs := DirAccess.get_directories_at("res://maps")
	dirs.sort()
	for dir_name in dirs:
		var path := "res://maps".path_join(dir_name)
		if FileAccess.file_exists(path.path_join("map_meta.json")):
			return path
	return ""
