extends CanvasLayer
## Боевой HUD: FPS/frame-time (DebugHUD-стиль), кнопка Меню (Esc), миникарта.
## По README/TESTS.md: счётчик FPS всегда в тест-режиме.

@export var update_interval: float = 0.25
@export var text_color: Color = Color(0.93, 0.96, 0.86)
@export var accent_color: Color = Color(0.72, 0.95, 0.55)
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.85)

var _fps_label: Label = null
var _status_label: Label = null
var _help_label: Label = null
var _minimap_texture: TextureRect = null
var _minimap_panel: PanelContainer = null
var _menu_button: Button = null
var _coords_label: Label = null

var _elapsed: float = 0.0
var _map_size := 2000.0
var _camera: Camera3D = null


func _ready() -> void:
	_build()


func setup(map_name: String, terrain: Node) -> void:
	if _status_label != null:
		_status_label.text = "КАРТА: %s   ·   РЕЖИМ: СВОБОДНАЯ КАМЕРА" % map_name
	if terrain == null:
		return
	_map_size = float(terrain.get("size_m"))
	var map_dir := String(terrain.get("map_dir"))
	var thumb_path := map_dir.path_join("thumb.png")
	if ResourceLoader.exists(thumb_path) and _minimap_texture != null:
		var tex = load(thumb_path)
		if tex is Texture2D:
			_minimap_texture.texture = tex
	_camera = get_viewport().get_camera_3d()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= update_interval:
		_elapsed = 0.0
		_update_fps()
	if _camera != null and _coords_label != null:
		var p := _camera.global_position
		_coords_label.text = "%.0f, %.0f, %.0f" % [p.x, p.y, p.z]


func _update_fps() -> void:
	if _fps_label == null:
		return
	var fps := Engine.get_frames_per_second()
	var frame_ms := 1000.0 / maxf(float(fps), 1.0)
	var proc_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_fps_label.text = "FPS %d | %.2f ms | proc %.2f ms | calls %d" % [fps, frame_ms, proc_ms, draw_calls]


func _build() -> void:
	layer = 10

	# --- FPS строка, верх слева ---
	_fps_label = _make_label(16, text_color)
	_fps_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_fps_label.offset_left = 14.0
	_fps_label.offset_top = 10.0
	_fps_label.offset_right = 700.0
	_fps_label.offset_bottom = 36.0
	_fps_label.text = "FPS —"

	# --- Статус (имя карты, режим) ---
	_status_label = _make_label(14, accent_color)
	_status_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_status_label.offset_left = 14.0
	_status_label.offset_top = 36.0
	_status_label.offset_right = 800.0
	_status_label.offset_bottom = 56.0
	_status_label.text = "КАРТА: —"

	# --- Координаты камеры, левый низ ---
	_coords_label = _make_label(13, text_color)
	_coords_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_coords_label.offset_left = 14.0
	_coords_label.offset_top = -26.0
	_coords_label.offset_right = 300.0
	_coords_label.offset_bottom = -6.0
	_coords_label.text = "0, 0, 0"

	# --- Подсказка, правый низ ---
	_help_label = _make_label(13, text_color)
	_help_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_help_label.offset_left = -700.0
	_help_label.offset_right = -14.0
	_help_label.offset_top = -100.0
	_help_label.offset_bottom = -14.0
	_help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_help_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.text = "WASD — панорама (Shift ×3)   СКМ+мышь — вращение   колесо — зум\nEsc — меню"

	# --- Кнопка Меню, верх справа ---
	_menu_button = Button.new()
	_menu_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_button.offset_left = -130.0
	_menu_button.offset_top = 10.0
	_menu_button.offset_right = -14.0
	_menu_button.offset_bottom = 40.0
	_menu_button.text = "МЕНЮ [Esc]"
	_menu_button.pressed.connect(_on_menu_pressed)
	add_child(_menu_button)

	# --- Миникарта, верх справа под кнопкой ---
	_minimap_panel = PanelContainer.new()
	_minimap_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_minimap_panel.offset_left = -178.0
	_minimap_panel.offset_top = 50.0
	_minimap_panel.offset_right = -14.0
	_minimap_panel.offset_bottom = 214.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.04, 0.9)
	style.set_border_width_all(2)
	style.border_color = Color(0.4, 0.55, 0.3, 0.85)
	style.set_content_margin_all(2)
	_minimap_panel.add_theme_stylebox_override("panel", style)
	add_child(_minimap_panel)

	_minimap_texture = TextureRect.new()
	_minimap_texture.custom_minimum_size = Vector2(156, 156)
	_minimap_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_minimap_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_minimap_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_panel.add_child(_minimap_texture)


func _on_menu_pressed() -> void:
	# Нажатие кнопки меню = Escape = пауза — делегируем в боевую сцену
	var battle: Node = get_viewport().get_tree().current_scene
	if battle != null and battle.has_method("_toggle_pause"):
		battle.call("_toggle_pause")
	else:
		# fallback
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", outline_color)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
	return label
