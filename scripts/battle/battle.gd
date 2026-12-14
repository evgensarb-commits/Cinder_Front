extends Node3D
## Бой (MAP-1): рельеф + FreeCameraRig + DebugHUD. Геймплея нет.

@onready var terrain: Node3D = $Terrain
@onready var camera: Camera3D = $RTSCamera
@onready var sun: DirectionalLight3D = $Sun
@onready var fill_light: DirectionalLight3D = $FillLight
@onready var hud: Node = $HUD

var _pause_menu: Control = null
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
	
	# Камера: над центром карты, с видимым горизонтом.
	var center := Vector3(terrain.size_m * 0.5, 0.0, terrain.size_m * 0.5)
	center.y = terrain.height_at(center.x, center.z)
	
	# Применяем настройки FreeCameraRig
	_camera_rig = camera as FreeCameraRig
	if _camera_rig != null:
		# map_rect: левый-верхний угол (0,0), правый-нижний (size_m, size_m)
		_camera_rig.map_rect = Rect2(0.0, 0.0, terrain.size_m, terrain.size_m)
		# Установка начальных значений (как в _ready)
		_camera_rig._focus = center
		_camera_rig._distance = 700.0
		_camera_rig._target_distance = 700.0
		_camera_rig._yaw = deg_to_rad(0.0)
		_camera_rig._pitch = deg_to_rad(18.0)
		_camera_rig._max_boom_length = 700.0
		_camera_rig._smoothed_boom = 700.0
		# Применяем трансформ
		_camera_rig._apply_transform()
		_camera_rig.make_current()
	
	if hud != null and hud.has_method("setup"):
		var meta_dict: Dictionary = terrain.get("meta")
		hud.call("setup", String(meta_dict.get("name", "—")), terrain)


## Дальний грунт за краем карты убран по запросу: карта 2×2 км, виден обрыв.
## Оставляю заглушку на случай, если понадобится позже.
func _add_far_ground(map_dir: String) -> void:
	pass


func _find_first_map() -> String:
	var dirs := DirAccess.get_directories_at("res://maps")
	dirs.sort()
	for dir_name in dirs:
		var path := "res://maps".path_join(dir_name)
		if FileAccess.file_exists(path.path_join("map_meta.json")):
			return path
	return ""


func _unhandled_input(event: InputEvent) -> void:
	# Escape — внутреннее меню паузы
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_toggle_pause()
		return


func _toggle_pause() -> void:
	if _pause_menu == null:
		# Создаём CanvasLayer для меню (layer=20, выше HUD=10)
		var menu_layer := CanvasLayer.new()
		menu_layer.name = "PauseMenuLayer"
		menu_layer.layer = 20
		add_child(menu_layer)
		
		# Создаём меню внутри CanvasLayer
		_pause_menu = _create_pause_menu()
		menu_layer.add_child(_pause_menu)
		
		get_tree().paused = true
	else:
		get_tree().paused = false
		# Удаляем CanvasLayer (убивает и меню)
		var menu_layer := _pause_menu.get_parent()
		_pause_menu.queue_free()
		_pause_menu = null
		if is_instance_valid(menu_layer):
			menu_layer.queue_free()


func _create_pause_menu() -> Control:
	# Корневой полупрозрачный оверлей на весь экран
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	
	# Затемнение фона
	var dim := ColorRect.new()
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.color = Color(0.0, 0.0, 0.0, 0.65)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	
	# Центральная панель
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(400.0, 280.0)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.06, 0.97)
	style.set_corner_radius_all(0)
	style.set_content_margin_all(24)
	style.set_border_width_all(2)
	style.border_color = Color(0.4, 0.55, 0.3, 0.9)
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	
	# Статус карты
	var meta_dict: Dictionary = terrain.get("meta")
	var map_name := String(meta_dict.get("name", "—"))
	var title_label := Label.new()
	title_label.text = "ПАУЗА — %s" % map_name.to_upper()
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 18)
	title_label.add_theme_color_override("font_color", Color(0.72, 0.95, 0.55))
	title_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	title_label.add_theme_constant_override("outline_size", 4)
	vbox.add_child(title_label)
	
	# Кнопки меню
	var btn_contin := Button.new()
	btn_contin.text = "ПРОДОЛЖИТЬ"
	btn_contin.custom_minimum_size = Vector2(0, 42)
	btn_contin.pressed.connect(func(): _toggle_pause())
	vbox.add_child(btn_contin)
	
	var btn_settings := Button.new()
	btn_settings.text = "НАСТРОЙКИ"
	btn_settings.custom_minimum_size = Vector2(0, 42)
	btn_settings.disabled = true
	vbox.add_child(btn_settings)
	
	var btn_menu := Button.new()
	btn_menu.text = "ВЫЙТИ В ГЛАВНОЕ МЕНЮ"
	btn_menu.custom_minimum_size = Vector2(0, 42)
	btn_menu.pressed.connect(func(): _go_to_main_menu())
	vbox.add_child(btn_menu)
	
	return root


func _go_to_main_menu() -> void:
	get_tree().paused = false
	if _pause_menu != null:
		_pause_menu.queue_free()
		_pause_menu = null
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
