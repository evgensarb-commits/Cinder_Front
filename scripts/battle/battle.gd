extends Node3D
## Бой (MAP-1): рельеф + свободная RTS-камера + HUD. Геймплея нет.

@onready var terrain: Node3D = $Terrain
@onready var rts_camera: Camera3D = $RTSCamera
@onready var sun: DirectionalLight3D = $Sun
@onready var fill_light: DirectionalLight3D = $FillLight
@onready var hud: Control = $HUD/HUDRoot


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
	_add_far_ground(map_dir)

	# Камера: над центром карты, с видимым горизонтом.
	var center := Vector3(terrain.size_m * 0.5, 0.0, terrain.size_m * 0.5)
	center.y = terrain.height_at(center.x, center.z)
	rts_camera.call("configure", center, terrain, terrain.size_m)
	rts_camera.make_current()

	if hud.has_method("setup"):
		hud.call("setup", String(terrain.get("meta").get("name", "—")), terrain)


## Дальний грунт за краем карты, чтобы за границей рельефа не было пустоты.
func _add_far_ground(map_dir: String) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(16000.0, 16000.0)
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	mat.metallic = 0.0
	var albedo_path := map_dir.path_join("terrain_albedo.png")
	if ResourceLoader.exists(albedo_path):
		var tex = load(albedo_path)
		if tex is Texture2D:
			mat.albedo_texture = tex
			mat.uv1_scale = Vector3(8.0, 8.0, 1.0)
	else:
		mat.albedo_color = Color(0.55, 0.5, 0.38, 1.0)
	var far := MeshInstance3D.new()
	far.name = "FarGround"
	far.mesh = plane
	far.material_override = mat
	far.position = Vector3(terrain.size_m * 0.5, -0.05, terrain.size_m * 0.5)
	add_child(far)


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
