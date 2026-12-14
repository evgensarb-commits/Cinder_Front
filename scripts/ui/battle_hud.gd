class_name BattleHUD
extends CanvasLayer
## Боевой HUD «Командный центр» (UI-2, README §5, стиль Peripetia).
##
## Сцена: res://scenes/ui/battle_hud.tscn. Панели строятся кодом, чтобы
## геометрия была адаптивной.
## Состав (CLEAN-1, README §5.3):
##   верх-лево  — миникарта всей карты + кнопки МЕНЮ / ЖУРНАЛ + служебная
##                строка FPS / frame-time / proc-ms / draw-calls (видны ВСЕГДА);
##   низ        — панель отряда (WIP): 10 плиток бойцов, 3 блока оружия, БК
##                (скрыта до выбора отряда, README §5.2);
##   Esc / МЕНЮ — внутреннее меню паузы; ЖУРНАЛ — окно условий сценария.
##
## README §5.3: боковых панелей командира и действий больше НЕТ — всё должно
## быть внутри нижней полосы 1/5. В CLEAN-1 боковые панели не строятся
## (содержимое переносится в полосу в UI-3); их билдеры оставлены как задел.
## README §5.2: панель отряда скрыта до выбора; показ — set_squad_selected().
##
## Внешний API (CLEAN-1): setup(map_name, map_size, map_dir), set_camera(cam).
## Камера боя живёт в WorldViewport — HUD получает её явно, не из root viewport.
##
## Числа бойцов/оружия/БК здесь — плейсхолдеры WIP-заглушки (геймплей не в этой задаче).

const PAL_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)      # #35ff6f
const PAL_DIM := Color(0.090196, 0.501961, 0.227451, 1.0)  # #17803a
const PAL_FRAME := Color(0.4, 1.0, 0.6, 1.0)               # #66ff99
const PAL_TEXT := Color(0.8, 1.0, 0.866667, 1.0)           # #ccffdd
const PAL_ALERT := Color(1.0, 0.333333, 0.2, 1.0)          # #ff5533
const PAL_DEAD := Color(0.415686, 0.415686, 0.415686, 1.0) # #6a6a6a

const BOTTOM_RATIO := 0.20
const SIDE_RATIO := 0.40
const MARGIN := 12.0

const THEME_BATTLE := "res://assets/theme/battle_theme.tres"
const THEME_BASE := "res://assets/theme/cinder_theme.tres"
const FONT_ITALIC := "res://assets/fonts/terminus_italic.ttf"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"

const FIRE_MODES := ["НЕ СТРЕЛЯТЬ", "ОТВЕТНЫЙ ОГОНЬ", "ОГОНЬ БЕЗ ПРИКАЗА"]
const FIRE_TIPS := [
	"Отряд не открывает огонь даже по видимой цели.",
	"Отряд отвечает только после атаки по нему.",
	"Отряд стреляет по обнаруженным целям без отдельного приказа.",
]

var _root: Control
var _top_left: Panel
var _minimap: TextureRect
var _minimap_tint: ColorRect
var _minimap_frame: FrameDecor
var _minimap_marker: ColorRect
var _minimap_buttons: HBoxContainer
var _map_label: Label
var _readout_label: Label
var _commander_panel: Panel
var _portrait: TextureRect
var _portrait_frame: FrameDecor
var _portrait_vp: SubViewport
var _bars_box: HBoxContainer
var _bars: Array = []
var _actions_panel: Panel
var _actions_box: VBoxContainer
var _squad_panel: Panel
var _strip: SquadStrip
var _pause_overlay: Control = null
var _journal_overlay: Control = null

var _map_name := "—"
var _map_size := 2000.0
var _camera: Camera3D = null
var _fps_acc := 0.0
var _portrait_ready := false
var _portrait_timer: Timer = null
var _squad_selected := false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_layout()
	get_viewport().size_changed.connect(_layout)


## Вызывается из battle.gd после загрузки карты (CLEAN-1/FLAT-1):
## map_size — размер карты (у Terrain есть только map_size, без size_m/map_dir);
## map_dir — путь карты (нужен для thumb.png миникарты).
func setup(map_name: String, map_size: float, map_dir: String = "") -> void:
	_map_name = map_name
	_map_size = maxf(map_size, 1.0)
	if _map_label != null:
		_map_label.text = "КАРТА: " + map_name.to_upper()
	if _minimap == null or map_dir == "":
		return
	var thumb_path := map_dir.path_join("thumb.png")
	if ResourceLoader.exists(thumb_path):
		var tex = load(thumb_path)
		if tex is Texture2D:
			_minimap.texture = tex
	elif FileAccess.file_exists(thumb_path):
		var img := Image.new()
		if img.load(thumb_path) == OK:
			_minimap.texture = ImageTexture.create_from_image(img)


## Камера боя живёт в WorldViewport, а не в root viewport, поэтому HUD
## получает её явно из battle.gd (CLEAN-1, 6.4 B4).
func set_camera(cam: Camera3D) -> void:
	_camera = cam


func _process(delta: float) -> void:
	# CPU-GPU-SPLIT: dev no-op per-frame логики (CINDER_NO_LOGIC / CINDER_NO_HUD_LOGIC).
	# HUD остаётся отрисованным на месте; обновление FPS/маркера миникарты не идёт.
	if DevFlags.no_logic() or DevFlags.no_hud_logic():
		return
	_fps_acc += delta
	if _fps_acc >= 0.25:
		_fps_acc = 0.0
		if _readout_label != null:
			var fps := Engine.get_frames_per_second()
			var ms := 1000.0 / maxf(float(fps), 1.0)
			var proc_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			var calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			_readout_label.text = "FPS %d · %.1f МС · PROC %.1f · CALLS %d" % [fps, ms, proc_ms, calls]
	if _camera != null and is_instance_valid(_camera) and _minimap_marker != null and _minimap != null:
		var focus: Vector3 = _camera.global_position
		if _camera.has_method("get_focus_position"):
			var f = _camera.call("get_focus_position")
			if f is Vector3:
				focus = f
		var t := Vector2(focus.x, focus.z) / maxf(_map_size, 1.0)
		t = t.clamp(Vector2.ZERO, Vector2.ONE)
		_minimap_marker.position = (
			_minimap.position + t * _minimap.size - _minimap_marker.size * 0.5
		)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _journal_overlay != null and _journal_overlay.visible:
			_close_journal()
		else:
			toggle_pause()


# ============================================================================
# СБОРКА
# ============================================================================

func _build() -> void:
	_root = Control.new()
	_root.name = "HUDRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_theme()
	_build_top_left()
	# README §5.3 (CLEAN-1): боковых панелей командира и действий НЕТ — всё
	# должно быть внутри нижней полосы 1/5. Содержимое переносится в полосу
	# в UI-3, поэтому билдеры ниже не вызываются (оставлены как задел).
	# _build_commander_panel()
	# _build_actions_panel()
	_build_squad_panel()
	# README §5.2: панель отряда видна ТОЛЬКО при выбранном отряде.
	# Выбора отряда пока нет — на старте боя скрыта (виден только блок 5.1).
	set_squad_selected(false)


## Боевая тема (battle_theme.tres) задаёт панели, кнопки, тултипы и Terminus.
## В Godot 4 у Theme нет наследования ресурсом, поэтому battle_theme повторяет
## базовые стили cinder_theme.tres; при отсутствии файла — фолбэк на cinder.
func _apply_theme() -> void:
	var battle_theme: Theme = null
	if ResourceLoader.exists(THEME_BATTLE):
		battle_theme = load(THEME_BATTLE) as Theme
	if battle_theme == null and ResourceLoader.exists(THEME_BASE):
		battle_theme = load(THEME_BASE) as Theme
	if battle_theme == null:
		battle_theme = Theme.new()
	_root.theme = battle_theme


func _make_panel(node_name: String) -> Panel:
	var p := Panel.new()
	p.name = node_name
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _add_frame(panel: Control) -> void:
	var f := FrameDecor.new()
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(f)
	f.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _make_button(text: String, tip: String, min_h: float = 26.0) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0.0, min_h)
	return b


# --- верх-лево: миникарта и кнопки (README §5.1) ---------------------------

func _build_top_left() -> void:
	_top_left = _make_panel("TopLeft")
	_root.add_child(_top_left)

	var title := _label("ТАКТИЧЕСКАЯ КАРТА", 11, PAL_TEXT)
	title.position = Vector2(12.0, 8.0)
	_top_left.add_child(title)

	_minimap = TextureRect.new()
	_minimap.name = "Minimap"
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_minimap.stretch_mode = TextureRect.STRETCH_SCALE
	_minimap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_top_left.add_child(_minimap)

	_minimap_tint = ColorRect.new()
	_minimap_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_tint.color = Color(0.1, 0.9, 0.4, 0.10)
	_top_left.add_child(_minimap_tint)

	_minimap_frame = FrameDecor.new()
	_minimap_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_left.add_child(_minimap_frame)

	_minimap_marker = ColorRect.new()
	_minimap_marker.name = "CameraMarker"
	_minimap_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_marker.color = PAL_MAIN
	_minimap_marker.size = Vector2(8.0, 8.0)
	_top_left.add_child(_minimap_marker)

	_minimap_buttons = HBoxContainer.new()
	_minimap_buttons.add_theme_constant_override("separation", 6)
	_minimap_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_left.add_child(_minimap_buttons)

	var menu_btn := _make_button("МЕНЮ", "Внутреннее меню (Esc).")
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.pressed.connect(toggle_pause)
	_minimap_buttons.add_child(menu_btn)

	var journal_btn := _make_button("ЖУРНАЛ", "Полевой журнал: условия сценария.")
	journal_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	journal_btn.pressed.connect(_toggle_journal)
	_minimap_buttons.add_child(journal_btn)

	_map_label = _label("КАРТА: —", 9, PAL_DIM.lightened(0.35))
	_map_label.clip_text = true
	_top_left.add_child(_map_label)

	_readout_label = _label("FPS —", 9, PAL_DIM.lightened(0.35))
	_readout_label.clip_text = true
	_top_left.add_child(_readout_label)

	_add_frame(_top_left)


# --- лево: командир и шкалы (README §5.3) ----------------------------------
# CLEAN-1: НЕ вызывается из _build() — README §5.3 убрал боковые панели;
# содержимое (портрет + шкалы) переносится в нижнюю полосу в UI-3.

func _build_commander_panel() -> void:
	_commander_panel = _make_panel("CommanderPanel")
	_root.add_child(_commander_panel)

	var title := _label("КОМАНДИР", 11, PAL_TEXT)
	title.position = Vector2(12.0, 8.0)
	_commander_panel.add_child(title)

	_build_portrait()

	_portrait = TextureRect.new()
	_portrait.name = "CommanderPortrait"
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _portrait_vp != null:
		_portrait.texture = _portrait_vp.get_texture()
	_commander_panel.add_child(_portrait)

	_portrait_frame = FrameDecor.new()
	_portrait_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_commander_panel.add_child(_portrait_frame)

	_bars_box = HBoxContainer.new()
	_bars_box.add_theme_constant_override("separation", 6)
	_bars_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_commander_panel.add_child(_bars_box)

	var bar_data := [
		["HP", 1.0, "100%"],
		["МОРАЛЬ", 0.82, "82%"],
		["ОПЫТ", 0.37, "37%"],
	]
	for entry in bar_data:
		var bar := Bar.new()
		bar.title = entry[0]
		bar.value = entry[1]
		bar.readout = entry[2]
		bar.custom_minimum_size = Vector2(38.0, 80.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bars_box.add_child(bar)
		_bars.append(bar)

	_add_frame(_commander_panel)


## Портрет: отдельный SubViewport 256x256 с 3D-камерой на модель-заглушку
## командира. Обновляется ~15 раз/с (UPDATE_ONCE по таймеру) — бережём слабое железо.
func _build_portrait() -> void:
	_portrait_vp = SubViewport.new()
	_portrait_vp.name = "CommanderViewport"
	_portrait_vp.size = Vector2i(256, 256)
	_portrait_vp.own_world_3d = true
	_portrait_vp.transparent_bg = false
	_portrait_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_portrait_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_portrait_vp.msaa_3d = Viewport.MSAA_DISABLED
	_portrait_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_portrait_vp.use_taa = false
	add_child(_portrait_vp)
	_build_commander_model(_portrait_vp)

	var timer := Timer.new()
	timer.name = "PortraitTimer"
	timer.wait_time = 0.066
	timer.autostart = false
	timer.timeout.connect(_on_portrait_tick)
	add_child(timer)
	_portrait_timer = timer
	_portrait_ready = true


func _on_portrait_tick() -> void:
	if _portrait_vp != null and is_instance_valid(_portrait_vp):
		_portrait_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Простая low-poly фигура бойца (заглушка модели командира).
func _build_commander_model(vp: SubViewport) -> void:
	var world := Node3D.new()
	world.name = "CommanderWorld"
	vp.add_child(world)

	var env := Environment.new()
	env.background_mode = 2  # BG_COLOR
	env.background_color = Color(0.012, 0.02, 0.014, 1.0)
	env.ambient_light_source = 2  # AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.46, 0.4, 1.0)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35.0, -40.0, 0.0)
	key.light_color = Color(1.0, 0.95, 0.85, 1.0)
	key.light_energy = 1.3
	key.shadow_enabled = false
	world.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15.0, 140.0, 0.0)
	rim.light_color = Color(0.5, 1.0, 0.65, 1.0)
	rim.light_energy = 0.5
	rim.shadow_enabled = false
	world.add_child(rim)

	var mat_uniform := StandardMaterial3D.new()
	mat_uniform.albedo_color = Color(0.2, 0.22, 0.14, 1.0)
	mat_uniform.roughness = 1.0
	var mat_dark := StandardMaterial3D.new()
	mat_dark.albedo_color = Color(0.1, 0.12, 0.09, 1.0)
	mat_dark.roughness = 1.0
	var mat_skin := StandardMaterial3D.new()
	mat_skin.albedo_color = Color(0.5, 0.43, 0.33, 1.0)
	mat_skin.roughness = 1.0

	# Торс, плечи, голова, каска, руки, ноги, винтовка.
	_add_box(world, Vector3(0.52, 0.62, 0.28), Vector3(0.0, 0.95, 0.0), mat_uniform)
	_add_box(world, Vector3(0.66, 0.16, 0.3), Vector3(0.0, 1.24, 0.0), mat_uniform)
	_add_sphere(world, 0.14, 0.28, Vector3(0.0, 1.46, 0.0), mat_skin)
	_add_sphere(world, 0.175, 0.24, Vector3(0.0, 1.52, -0.01), mat_dark)
	_add_box(world, Vector3(0.13, 0.48, 0.15), Vector3(-0.33, 1.0, 0.0), mat_uniform, 0.12)
	_add_box(world, Vector3(0.13, 0.48, 0.15), Vector3(0.33, 1.0, 0.0), mat_uniform, -0.12)
	_add_box(world, Vector3(0.2, 0.62, 0.22), Vector3(-0.15, 0.38, 0.0), mat_dark)
	_add_box(world, Vector3(0.2, 0.62, 0.22), Vector3(0.15, 0.38, 0.0), mat_dark)
	_add_box(world, Vector3(0.07, 0.09, 0.85), Vector3(0.3, 1.02, 0.2), mat_dark)
	_add_box(world, Vector3(0.045, 0.05, 0.4), Vector3(0.3, 1.05, 0.72), mat_dark)

	var cam := Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.1
	cam.far = 50.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0.95, 1.55, 1.7), Vector3(0.0, 1.12, 0.0), Vector3.UP)
	cam.current = true


func _add_box(parent: Node3D, box_size: Vector3, pos: Vector3, mat: Material, rot_z: float = 0.0) -> void:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation.z = rot_z
	parent.add_child(mi)


func _add_sphere(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 6
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)


# --- право: действия отряда (README §5.3) ----------------------------------
# CLEAN-1: НЕ вызывается из _build() — README §5.3 убрал боковые панели;
# таблица действий переносится в нижнюю полосу в UI-3.

func _build_actions_panel() -> void:
	_actions_panel = _make_panel("ActionsPanel")
	_root.add_child(_actions_panel)

	var title := _label("ДЕЙСТВИЯ ОТРЯДА", 11, PAL_TEXT)
	title.position = Vector2(12.0, 8.0)
	_actions_panel.add_child(title)

	_actions_box = VBoxContainer.new()
	_actions_box.add_theme_constant_override("separation", 4)
	_actions_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_panel.add_child(_actions_box)

	var group := ButtonGroup.new()
	for i in FIRE_MODES.size():
		var b := _make_button(FIRE_MODES[i], FIRE_TIPS[i], 26.0)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = (i == 1)  # по умолчанию «ответный огонь»
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_fire_mode.bind(i))
		_actions_box.add_child(b)

	var stop_btn := _make_button("СТОП", "Сбросить приказы отряда (F).", 26.0)
	stop_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stop_btn.pressed.connect(_on_stop)
	_actions_box.add_child(stop_btn)

	var dig_btn := _make_button("ОКОПАТЬСЯ", "Отряд окапывается на позиции.", 26.0)
	dig_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dig_btn.pressed.connect(_on_dig_in)
	_actions_box.add_child(dig_btn)

	var mg_btn := _make_button("ПУЛЕМЁТ: ДЛИННЫЕ", "Переключить режим пулемёта: длинные / короткие очереди.", 26.0)
	mg_btn.toggle_mode = true
	mg_btn.button_pressed = true
	mg_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mg_btn.pressed.connect(_on_mg_mode.bind(mg_btn))
	_actions_box.add_child(mg_btn)

	_add_frame(_actions_panel)


# --- низ: панель отряда (README §5.2, WIP-заглушка) -------------------------

func _build_squad_panel() -> void:
	_squad_panel = _make_panel("SquadPanel")
	_root.add_child(_squad_panel)

	var title := _label("ОТДЕЛЕНИЕ · ШТАТ 10 · WIP", 11, PAL_TEXT)
	title.position = Vector2(14.0, 8.0)
	_squad_panel.add_child(title)

	_strip = SquadStrip.new()
	_strip.name = "SquadStrip"
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_child(_strip)

	_add_frame(_squad_panel)


## README §5.2: нижняя панель отряда показывается ТОЛЬКО при выбранном отряде.
## До появления выбора отряда на экране остаётся только блок 5.1
## (миникарта, кнопки, служебная строка FPS).
## CLEAN-1: боковые панели больше не строятся (README §5.3), поэтому
## _commander_panel/_actions_panel здесь null; проверки оставлены на случай UI-3.
func set_squad_selected(selected: bool) -> void:
	_squad_selected = selected
	if _squad_panel != null:
		_squad_panel.visible = selected
	if _commander_panel != null:
		_commander_panel.visible = selected
	if _actions_panel != null:
		_actions_panel.visible = selected
	if _portrait_vp != null and is_instance_valid(_portrait_vp):
		_portrait_vp.render_target_update_mode = (
			SubViewport.UPDATE_ONCE if selected else SubViewport.UPDATE_DISABLED
		)
	if _portrait_timer != null and is_instance_valid(_portrait_timer):
		if selected:
			_portrait_timer.start()
		else:
			_portrait_timer.stop()


# ============================================================================
# АДАПТИВНАЯ ГЕОМЕТРИЯ
# ============================================================================

func _layout() -> void:
	if _root == null:
		return
	var vp := get_viewport().get_visible_rect().size
	if vp.x < 16.0 or vp.y < 16.0:
		vp = Vector2(1280.0, 720.0)
	var w := vp.x
	var h := vp.y
	var bottom_h := maxf(h * BOTTOM_RATIO, 120.0)
	# CLEAN-1: боковые панели не строятся (README §5.3), но геометрия миникарты
	# оставлена как в POST-BLIT (тот же mm), чтобы чистка не меняла рендер и
	# FPS. Перекомпоновка под освободившееся место — в UI-3.
	var side_h := maxf(h * SIDE_RATIO, 200.0)

	# Низ: панель отряда на всю ширину.
	_squad_panel.position = Vector2(0.0, h - bottom_h)
	_squad_panel.size = Vector2(w, bottom_h)
	_strip.position = Vector2(14.0, 30.0)
	_strip.size = Vector2(w - 28.0, bottom_h - 42.0)
	_strip.queue_redraw()

	# Верх-лево: миникарта (квадрат, вписанный в свободную полосу).
	var top_h := h - bottom_h - side_h - MARGIN * 2.0
	var mm := clampf(top_h - 98.0, 96.0, 256.0)
	_top_left.position = Vector2(MARGIN, MARGIN)
	_top_left.size = Vector2(mm + 24.0, mm + 98.0)
	_minimap.position = Vector2(12.0, 26.0)
	_minimap.size = Vector2(mm, mm)
	_minimap_tint.position = _minimap.position
	_minimap_tint.size = _minimap.size
	_minimap_frame.position = _minimap.position
	_minimap_frame.size = _minimap.size
	_minimap_buttons.position = Vector2(12.0, 26.0 + mm + 8.0)
	_minimap_buttons.size = Vector2(mm, 26.0)
	_map_label.position = Vector2(12.0, 26.0 + mm + 8.0 + 26.0 + 4.0)
	_map_label.size = Vector2(mm, 13.0)
	_readout_label.position = Vector2(12.0, 26.0 + mm + 8.0 + 26.0 + 4.0 + 13.0)
	_readout_label.size = Vector2(mm, 13.0)

	# Блоки командира и действий в CLEAN-1 не строятся (README §5.3): их
	# раскладка внутри нижней полосы появится в UI-3.


# ============================================================================
# ДЕЙСТВИЯ (WIP-заглушки: меняют только визуальное состояние кнопок)
# ============================================================================

func _on_fire_mode(index: int) -> void:
	print("[UI-2] режим огня: %s" % FIRE_MODES[index])


func _on_stop() -> void:
	print("[UI-2] СТОП: приказы отряда сброшены (WIP)")


func _on_dig_in() -> void:
	print("[UI-2] ОКОПАТЬСЯ: отряд окапывается (WIP)")


func _on_mg_mode(button: Button) -> void:
	button.text = "ПУЛЕМЁТ: ДЛИННЫЕ" if button.button_pressed else "ПУЛЕМЁТ: КОРОТКИЕ"
	print("[UI-2] режим пулемёта: %s" % button.text)


# ============================================================================
# МЕНЮ ПАУЗЫ И ЖУРНАЛ
# ============================================================================

## Внутреннее меню скирмиша (Esc / кнопка МЕНЮ). Не выходит из игры сам по себе.
func toggle_pause() -> void:
	if _pause_overlay == null:
		_pause_overlay = _build_pause_overlay()
		_pause_overlay.visible = false
		_root.add_child(_pause_overlay)
	var show := not _pause_overlay.visible
	_pause_overlay.visible = show
	get_tree().paused = show
	if show and _journal_overlay != null and _journal_overlay.visible:
		_journal_overlay.visible = false


func _build_pause_overlay() -> Control:
	var overlay := Control.new()
	overlay.name = "PauseOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.7)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := Panel.new()
	panel.name = "PausePanel"
	panel.custom_minimum_size = Vector2(380.0, 300.0)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.position = Vector2(24.0, 18.0)
	vbox.size = Vector2(332.0, 264.0)
	panel.add_child(vbox)

	var title := _label("— ПАУЗА —", 18, PAL_MAIN)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var map_caption := _label(_map_name.to_upper(), 12, PAL_TEXT)
	map_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(map_caption)

	var resume_btn := _make_button("ПРОДОЛЖИТЬ", "Вернуться в бой.", 40.0)
	resume_btn.pressed.connect(toggle_pause)
	vbox.add_child(resume_btn)

	var settings_btn := _make_button("НАСТРОЙКИ", "WIP: окно настроек появится позже.", 40.0)
	settings_btn.disabled = true
	vbox.add_child(settings_btn)

	var menu_btn := _make_button("ВЫЙТИ В ГЛАВНОЕ МЕНЮ", "Завершить схватку и выйти в главное меню.", 40.0)
	menu_btn.pressed.connect(_exit_to_menu)
	vbox.add_child(menu_btn)

	var hint := _label("ESC — ПРОДОЛЖИТЬ", 10, PAL_DIM.lightened(0.35))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

	var decor := FrameDecor.new()
	decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(decor)
	decor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return overlay


func _exit_to_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(MENU_SCENE)


func _toggle_journal() -> void:
	if _journal_overlay == null:
		_journal_overlay = _build_journal_overlay()
		_journal_overlay.visible = false
		_root.add_child(_journal_overlay)
	_journal_overlay.visible = not _journal_overlay.visible
	if _journal_overlay.visible and _pause_overlay != null and _pause_overlay.visible:
		toggle_pause()


func _close_journal() -> void:
	if _journal_overlay != null:
		_journal_overlay.visible = false


func _build_journal_overlay() -> Control:
	var overlay := Control.new()
	overlay.name = "JournalOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.02, 0.01, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := Panel.new()
	panel.name = "JournalPanel"
	panel.custom_minimum_size = Vector2(580.0, 380.0)
	center.add_child(panel)

	var italic: Font = null
	if ResourceLoader.exists(FONT_ITALIC):
		italic = load(FONT_ITALIC) as Font

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.position = Vector2(24.0, 16.0)
	vbox.size = Vector2(532.0, 348.0)
	panel.add_child(vbox)

	var title := _label("ПОЛЕВОЙ ЖУРНАЛ", 20, PAL_TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if italic != null:
		title.add_theme_font_override("font", italic)
	vbox.add_child(title)

	var line := _label("— — — — — — — — — — — — — — — — — — — — — —", 10, PAL_DIM.lightened(0.35))
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(line)

	var body_text := (
		"УСЛОВИЯ СЦЕНАРИЯ — WIP\n\n"
		+ "КАРТА: %s\n" % _map_name.to_upper()
		+ "СОСТАВ: 1 отделение (заглушка)\n\n"
		+ "ЗАДАЧИ:\n"
		+ "— условия сценария появятся позже\n"
		+ "— журнал будет дополняться по ходу боя"
	)
	var body := _label(body_text, 14, PAL_TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if italic != null:
		body.add_theme_font_override("font", italic)
	vbox.add_child(body)

	var close_btn := _make_button("ЗАКРЫТЬ", "Закрыть журнал (Esc).", 32.0)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	close_btn.pressed.connect(_close_journal)
	vbox.add_child(close_btn)

	var decor := FrameDecor.new()
	decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(decor)
	decor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return overlay


# ============================================================================
# ВНУТРЕННИЕ КЛАССЫ ОТРИСОВКИ (Peripetia: рамки, скобки, сканлайны)
# ============================================================================

## Декоративная рамка панели: угловые скобки, лёгкий градиент сверху,
## сканлайн-фактура. Рисуется поверх фона панели, мышь не ловит.
class FrameDecor extends Control:
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 4.0 or h < 4.0:
			return
		# Градиент до половины панели (декоративная заливка).
		var steps := 8
		var gh := h * 0.5
		for i in steps:
			var t := float(i) / float(steps)
			draw_rect(
				Rect2(1.0, 1.0 + gh * t, w - 2.0, gh / float(steps) + 0.5),
				Color(0.207843, 1.0, 0.435294, 0.06 * (1.0 - t))
			)
		# Лёгкая сканлайн-фактура.
		var sy := 2.0
		while sy < h - 2.0:
			draw_line(Vector2(1.0, sy), Vector2(w - 1.0, sy), Color(0.4, 1.0, 0.6, 0.028), 1.0)
			sy += 4.0
		# Угловые скобки: двойная линия (толстая + тонкая внутри).
		var l := minf(18.0, minf(w, h) * 0.22)
		draw_line(Vector2(0.0, 0.0), Vector2(l, 0.0), C_FRAME, 2.0)
		draw_line(Vector2(0.0, 0.0), Vector2(0.0, l), C_FRAME, 2.0)
		draw_line(Vector2(w, 0.0), Vector2(w - l, 0.0), C_FRAME, 2.0)
		draw_line(Vector2(w, 0.0), Vector2(w, l), C_FRAME, 2.0)
		draw_line(Vector2(0.0, h), Vector2(l, h), C_FRAME, 2.0)
		draw_line(Vector2(0.0, h), Vector2(0.0, h - l), C_FRAME, 2.0)
		draw_line(Vector2(w, h), Vector2(w - l, h), C_FRAME, 2.0)
		draw_line(Vector2(w, h), Vector2(w, h - l), C_FRAME, 2.0)
		var l2 := maxf(l - 6.0, 4.0)
		var soft := Color(0.4, 1.0, 0.6, 0.45)
		draw_line(Vector2(4.0, 4.0), Vector2(4.0 + l2, 4.0), soft, 1.0)
		draw_line(Vector2(4.0, 4.0), Vector2(4.0, 4.0 + l2), soft, 1.0)
		draw_line(Vector2(w - 4.0, 4.0), Vector2(w - 4.0 - l2, 4.0), soft, 1.0)
		draw_line(Vector2(w - 4.0, 4.0), Vector2(w - 4.0, 4.0 + l2), soft, 1.0)
		draw_line(Vector2(4.0, h - 4.0), Vector2(4.0 + l2, h - 4.0), soft, 1.0)
		draw_line(Vector2(4.0, h - 4.0), Vector2(4.0, h - 4.0 - l2), soft, 1.0)
		draw_line(Vector2(w - 4.0, h - 4.0), Vector2(w - 4.0 - l2, h - 4.0), soft, 1.0)
		draw_line(Vector2(w - 4.0, h - 4.0), Vector2(w - 4.0, h - 4.0 - l2), soft, 1.0)


## Вертикальная шкала (HP / мораль / опыт): заголовок, трек, зелёная заливка, значение.
class Bar extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)
	const C_DIM := Color(0.090196, 0.501961, 0.227451, 1.0)
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)
	const C_TEXT := Color(0.8, 1.0, 0.866667, 1.0)

	var title := "HP"
	var value := 1.0
	var readout := "100%"

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 30.0:
			return
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font
		draw_string(font, Vector2(0.0, 11.0), title, HORIZONTAL_ALIGNMENT_CENTER, w, 9, C_TEXT)
		var track := Rect2(0.0, 17.0, w, h - 34.0)
		draw_rect(track, Color(0.0, 0.0, 0.0, 0.55))
		for i in range(1, 4):
			var ty := track.position.y + track.size.y * (1.0 - float(i) / 4.0)
			draw_line(
				Vector2(track.position.x + 1.0, ty),
				Vector2(track.position.x + track.size.x - 1.0, ty),
				Color(0.4, 1.0, 0.6, 0.2),
				1.0
			)
		var frac := clampf(value, 0.0, 1.0)
		var fh := track.size.y * frac
		if fh > 0.5:
			draw_rect(
				Rect2(track.position.x + 3.0, track.position.y + track.size.y - fh, track.size.x - 6.0, fh),
				C_MAIN
			)
			draw_line(
				Vector2(track.position.x + 3.0, track.position.y + track.size.y - fh),
				Vector2(track.position.x + track.size.x - 3.0, track.position.y + track.size.y - fh),
				C_TEXT,
				1.0
			)
		draw_rect(track, C_FRAME, false, 1.0)
		draw_string(font, Vector2(0.0, h - 4.0), readout, HORIZONTAL_ALIGNMENT_CENTER, w, 9, C_TEXT)


## Низ панели отряда: 3 блока оружия + 10 плиток бойцов + бокс БК.
## WIP-заглушка: значения статичны, рисуется одним CanvasItem.
class SquadStrip extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)
	const C_DIM := Color(0.090196, 0.501961, 0.227451, 1.0)
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)
	const C_TEXT := Color(0.8, 1.0, 0.866667, 1.0)
	const C_ALERT := Color(1.0, 0.333333, 0.2, 1.0)
	const C_DEAD := Color(0.415686, 0.415686, 0.415686, 1.0)

	const ROLES := [
		"КОМАНДИР", "ПУЛЕМЁТ", "ПУЛЕМЁТ", "СТРЕЛОК", "СТРЕЛОК",
		"СТРЕЛОК", "СТРЕЛОК", "СТРЕЛОК", "СТРЕЛОК", "СТРЕЛОК",
	]
	const WEAPONS := [
		{"name": "MG-71 ДЛИННЫЕ", "ammo": 250, "max": 500},
		{"name": "MG-71 КОРОТКИЕ", "ammo": 180, "max": 500},
		{"name": "SG-71", "ammo": 42, "max": 42},
	]

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 120.0 or h < 40.0:
			return
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font
		var gap := 8.0
		var ammo_w := clampf(w * 0.18, 150.0, 210.0)
		var left_w := w - ammo_w - gap
		var weapons_h := h * 0.46
		var fighters_y := weapons_h + 8.0
		var fighters_h := h - fighters_y

		# Блоки оружия.
		var block_w := (left_w - gap * 2.0) / 3.0
		for i in WEAPONS.size():
			_draw_weapon_block(
				font, Rect2(i * (block_w + gap), 0.0, block_w, weapons_h), WEAPONS[i]
			)

		# Бокс счётчика боеприпасов.
		_draw_ammo_box(font, Rect2(left_w + gap, 0.0, ammo_w, h))

		# Плитки бойцов (порядок фиксирован по шаблону; все живые — WIP).
		var count := ROLES.size()
		var fw := (left_w - gap * float(count - 1)) / float(count)
		for i in count:
			_draw_fighter(
				font, Rect2(i * (fw + gap), fighters_y, fw, fighters_h), ROLES[i], i
			)

	func _draw_weapon_block(font: Font, rect: Rect2, weapon: Dictionary) -> void:
		# Полупрозрачный фон + градиент до половины (декоративная заливка UI-цветом).
		draw_rect(rect, Color(0.0, 0.0, 0.0, 0.42))
		var half_h := rect.size.y * 0.5
		var steps := 6
		for s in steps:
			var t := float(s) / float(steps)
			var strip_h := half_h / float(steps)
			draw_rect(
				Rect2(
					rect.position.x + 1.0,
					rect.position.y + rect.size.y - half_h + strip_h * s,
					rect.size.x - 2.0,
					strip_h + 0.5
				),
				Color(0.207843, 1.0, 0.435294, 0.16 * (1.0 - t * 0.85))
			)
		draw_rect(rect, Color(0.4, 1.0, 0.6, 0.55), false, 1.0)

		var name_text := String(weapon["name"])
		var ammo := int(weapon["ammo"])
		var max_ammo := int(weapon["max"])
		var fill := 0.0 if max_ammo <= 0 else clampf(float(ammo) / float(max_ammo), 0.0, 1.0)

		# Изображение оружия: белый силуэт (rect-примитивы), заливка снизу = % БК.
		var parts := [
			Rect2(0.30, 0.46, 0.62, 0.06),  # ствол
			Rect2(0.20, 0.42, 0.36, 0.15),  # ствольная коробка
			Rect2(0.03, 0.44, 0.19, 0.17),  # приклад
			Rect2(0.35, 0.57, 0.08, 0.20),  # магазин
			Rect2(0.45, 0.57, 0.06, 0.14),  # рукоять
			Rect2(0.42, 0.35, 0.10, 0.07),  # прицел
		]
		var clip_top := rect.position.y + rect.size.y - rect.size.y * fill
		var clip_bottom := rect.position.y + rect.size.y - 2.0
		for part in parts:
			var p := Rect2(
				rect.position.x + rect.size.x * part.position.x,
				rect.position.y + rect.size.y * part.position.y,
				rect.size.x * part.size.x,
				rect.size.y * part.size.y
			)
			# Тусклый полный силуэт.
			draw_rect(p, Color(0.8, 1.0, 0.866667, 0.22))
			# Белая часть снизу — «залито белым на % БК».
			var top := maxf(p.position.y, clip_top)
			var bot := minf(p.position.y + p.size.y, clip_bottom)
			if bot > top:
				draw_rect(
					Rect2(p.position.x, top, p.size.x, bot - top),
					Color(0.95, 1.0, 0.97, 0.95)
				)

		draw_string(
			font, Vector2(rect.position.x + 6.0, rect.position.y + 13.0),
			name_text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 10, C_TEXT
		)
		draw_string(
			font, Vector2(rect.position.x + 6.0, rect.position.y + rect.size.y - 5.0),
			"%d/%d" % [ammo, max_ammo], HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 12.0, 10,
			C_MAIN if fill > 0.0 else C_DEAD
		)

	func _draw_ammo_box(font: Font, rect: Rect2) -> void:
		draw_rect(rect, Color(0.0, 0.0, 0.0, 0.42))
		var half_h := rect.size.y * 0.5
		var steps := 6
		for s in steps:
			var t := float(s) / float(steps)
			var strip_h := half_h / float(steps)
			draw_rect(
				Rect2(
					rect.position.x + 1.0,
					rect.position.y + rect.size.y - half_h + strip_h * s,
					rect.size.x - 2.0,
					strip_h + 0.5
				),
				Color(0.207843, 1.0, 0.435294, 0.16 * (1.0 - t * 0.85))
			)
		draw_rect(rect, Color(0.4, 1.0, 0.6, 0.55), false, 1.0)
		draw_string(
			font, Vector2(rect.position.x + 8.0, rect.position.y + 15.0),
			"БОЕЗАПАС", HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 11, C_TEXT
		)
		draw_line(
			Vector2(rect.position.x + 8.0, rect.position.y + 20.0),
			Vector2(rect.position.x + rect.size.x - 8.0, rect.position.y + 20.0),
			Color(0.4, 1.0, 0.6, 0.35), 1.0
		)
		var y := rect.position.y + 38.0
		for weapon in WEAPONS:
			var line := "%s  %d/%d" % [weapon["name"], weapon["ammo"], weapon["max"]]
			draw_string(
				font, Vector2(rect.position.x + 8.0, y),
				line, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 10, C_TEXT
			)
			y += 16.0

	func _draw_fighter(font: Font, rect: Rect2, role: String, index: int) -> void:
		# Заливка по HP (заглушка: все живы, полное HP) — зелёный.
		draw_rect(rect, Color(0.090196, 0.501961, 0.227451, 0.92))
		# Верхняя полоса HP.
		draw_rect(
			Rect2(rect.position.x + 1.0, rect.position.y + 1.0, rect.size.x - 2.0, 3.0),
			Color(0.207843, 1.0, 0.435294, 0.95)
		)
		draw_rect(rect, Color(0.4, 1.0, 0.6, 0.9), false, 1.0)
		# Номер слота.
		draw_string(
			font, Vector2(rect.position.x + rect.size.x - 14.0, rect.position.y + 15.0),
			"%d" % (index + 1), HORIZONTAL_ALIGNMENT_RIGHT, 10.0, 9, Color(0.8, 1.0, 0.866667, 0.6)
		)
		# Подпись роли.
		draw_string(
			font, Vector2(rect.position.x + 4.0, rect.position.y + rect.size.y - 6.0),
			role, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8.0, 9, C_TEXT
		)
