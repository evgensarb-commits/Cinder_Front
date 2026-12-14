extends Node3D
## Бой (MAP-1): рельеф + FreeCameraRig + HUD. Геймплея нет.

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

	# Настраиваем камеру через публичные свойства start_*
	# FreeCameraRig читает их в _ready(), но мы уже прошли _ready().
	# Устанавливаем приватные переменные напрямую через call().
	var center := Vector3(terrain.size_m * 0.5, 0.0, terrain.size_m * 0.5)
	center.y = terrain.height_at(center.x, center.z)

	_camera_rig = camera as FreeCameraRig
	if _camera_rig != null:
		_camera_rig.map_rect = Rect2(0.0, 0.0, terrain.size_m, terrain.size_m)
		_camera_rig.start_focus = center
		_camera_rig.start_distance = 700.0
		_camera_rig.start_pitch_deg = 18.0
		_camera_rig.start_yaw_deg = 0.0
		# Переинициализируем приватное состояние
		_camera_rig.call("_apply_transform")
		_camera_rig.make_current()

	if hud != null and hud.has_method("setup"):
		var meta_dict: Dictionary = terrain.get("meta")
		hud.call("setup", String(meta_dict.get("name", "—")), terrain)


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
		_toggle_pause()


func _toggle_pause() -> void:
	if _pause_menu == null:
		var layer := CanvasLayer.new()
		layer.name = "PauseMenuLayer"
		layer.layer = 20
		add_child(layer)
		_pause_menu = _create_pause_menu()
		layer.add_child(_pause_menu)
		get_tree().paused = true
	else:
		get_tree().paused = false
		var parent := _pause_menu.get_parent()
		if is_instance_valid(parent):
			parent.queue_free()
		else:
			_pause_menu.queue_free()
		_pause_menu = null


func _create_pause_menu() -> Control:
	# Корневой оверлей на весь экран
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.process_mode = Node.PROCESS_MODE_ALWAYS

	# Затемнение
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.7)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	# Центральная панель
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360.0, 260.0)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.04, 0.97)
	style.set_corner_radius_all(0)
	style.set_content_margin_all(20)
	style.set_border_width_all(2)
	style.border_color = Color(0.2, 0.75, 0.4, 1.0)   # зелёный по ТЗ
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.process_mode = Node.PROCESS_MODE_ALWAYS
	panel.add_child(vbox)

	var meta_dict: Dictionary = terrain.get("meta")
	var map_name := String(meta_dict.get("name", "—"))
	var title := Label.new()
	title.text = "— ПАУЗА —"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.2, 0.9, 0.5))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	title.add_theme_constant_override("outline_size", 4)
	vbox.add_child(title)

	var sep := Label.new()
	sep.text = map_name.to_upper()
	sep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sep.add_theme_font_size_override("font_size", 13)
	sep.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
	vbox.add_child(sep)

	for btn_data in [
		["ПРОДОЛЖИТЬ", func(): _toggle_pause(), false],
		["НАСТРОЙКИ", null, true],
		["ВЫЙТИ В ГЛАВНОЕ МЕНЮ", func(): _go_to_main_menu(), false],
	]:
		var btn := Button.new()
		btn.text = btn_data[0]
		btn.custom_minimum_size = Vector2(0, 40)
		btn.disabled = btn_data[2]
		btn.process_mode = Node.PROCESS_MODE_ALWAYS
		if not btn.disabled and btn_data[1] != null:
			btn.pressed.connect(btn_data[1])
		vbox.add_child(btn)

	return root


func _go_to_main_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
