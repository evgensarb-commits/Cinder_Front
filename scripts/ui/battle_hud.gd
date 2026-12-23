class_name BattleHUD
extends CanvasLayer
## Боевой HUD «Командный центр» (UI-3, README §5, стиль Peripetia).
##
## Сцена: res://scenes/ui/battle_hud.tscn. Панели строятся кодом, чтобы
## геометрия была адаптивной.
## Состав (README §5.3):
##   верх-лево  — миникарта всей карты + кнопки МЕНЮ / ЖУРНАЛ + служебная
##                строка FPS / frame-time / proc-ms / draw-calls (видны ВСЕГДА);
##   низ        — ЕДИНАЯ нижняя полоса высотой ~1/5 экрана, только при выбранном
##                отряде (README §5.2). Слева направо 4 блока:
##                  Б1 «Командир» — портрет (SubViewport ~15 fps) + 3 вертикальные
##                     шкалы (HP отряда, мораль, опыт);
##                  Б2 «Состав» — ряд плиток бойцов (роль, HP-заливка, серый=мёртв,
##                     тусклый=отключён; клик = вкл/выкл);
##                  Б3 «Оружие» — блоки из data/weapons.json через WeaponDisplay
##                     (SG-71 первым, MG один блок с индикатором режима, счётчик
##                     БК внутри бокса; блок «БОЕЗАПАС» справа убран);
##                  Б4 «Действия» — режимы пулемёта, СТОП, режимы огня, ОКОПАТЬСЯ;
##   Esc / МЕНЮ — внутреннее меню паузы; ЖУРНАЛ — окно условий сценария.
##   верх-право  — кнопка «ВЫЗОВ ПОДКРЕПЛЕНИЙ» (UI-4): пауза, круг под курсором,
##                 ЛКМ — поставить тестовый отряд squad_nsr_rifle, ПКМ/Esc — отмена.
##
## README §5.3: боковых панелей командира и действий НЕТ — всё внутри полосы.
## README §5.2: панель отряда скрыта до выбора; показ — set_squad_selected().
## UI-3: реального выбора отряда НЕТ (геймплей, отдельная задача). Мок-отряд
## для визуальной оценки — только под dev-флагом CINDER_FAKE_SQUAD / --fake-squad
## (дефолт OFF; без флага панель скрыта, как раньше).
## UI-4: выделение тестового отряда (spawn по кнопке) показывает в полосе его
## реальные данные (карточка отряда + weapons.json), а не мок.
##
## Внешний API: setup(map_name, map_size, map_dir), set_camera(cam),
## set_reinforcement_controller(ctrl), show_squad_data(data), clear_squad_data().
## Камера боя живёт в WorldViewport — HUD получает её явно, не из root viewport.

const PAL_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)      # #35ff6f
const PAL_DIM := Color(0.090196, 0.501961, 0.227451, 1.0)  # #17803a
const PAL_FRAME := Color(0.4, 1.0, 0.6, 1.0)               # #66ff99
const PAL_TEXT := Color(0.8, 1.0, 0.866667, 1.0)           # #ccffdd
const PAL_ALERT := Color(1.0, 0.333333, 0.2, 1.0)          # #ff5533
const PAL_DEAD := Color(0.415686, 0.415686, 0.415686, 1.0) # #6a6a6a

const MARGIN := 12.0

# --- LAYOUT v4 (bottom UI): GAP=0, высоты по контенту ----------------------
## Боковые панели: 17% ширины, высота = контент, низ вровень с экраном.
const SIDE_W_RATIO := 0.17
const TITLE_H := 22.0
const PANEL_PAD := 8.0
## Левая панель: 8 + title22 + 4 + портрет + 8; портрет = min(0.55*SIDE_W, 200).
const PORTRAIT_W_RATIO := 0.55
const PORTRAIT_MAX := 200.0
const TITLE_GAP := 4.0
## Шкалы: 3 вертикальные по 18 px, зазор 10 px, высота = стороне портрета.
const BAR_W := 18.0
const BAR_GAP := 10.0
## Правая панель: сетка 6×6 сокетов; cell=(SIDE_W-16-10)/6, gap=2.
const SOCKET_COLS := 6
const SOCKET_ROWS := 6
const SOCKET_GAP := 2.0
## Центр: ОДНА панель, две строки через линию 1px.
const STRIP_H_RATIO := 0.10
const STRIP_H_MIN := 90.0
const STRIP_H_MAX := 130.0
const ROW_LINE_H := 1.0
const WEAPON_BOX_W := 150.0
## Зазор между плиткой оружия и меню выбора ракеты (PopupMenu) над ней, px.
const ROCKET_MENU_GAP := 4.0
## UI-9c: окно тактической карты — все текущие размеры /1.5.
const MAP_SCALE := 2.0 / 3.0

const THEME_BATTLE := "res://assets/theme/battle_theme.tres"
const THEME_BASE := "res://assets/theme/cinder_theme.tres"
const FONT_ITALIC := "res://assets/fonts/terminus_italic.ttf"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"

const FIRE_MODES := ["НЕ СТРЕЛЯТЬ", "ОТВЕТНЫЙ ОГОНЬ", "ОГОНЬ БЕЗ ПРИКАЗА"]

## UI-3: МОК-отряд для визуальной оценки полосы (только под CINDER_FAKE_SQUAD).
## DEV-данные, НЕ активные данные: карточка отряда в data/ (FROZEN) не трогаем,
## реальный выбор отряда не реализуется. Состав: 10 бойцов, 1 MG + винтовки.
## HP отряда считается как сумма текущих / сумма максимальных HP.
const MOCK_SQUAD := {
	"soldiers": [
		{"role": "КОМАНДИР", "weapon": "sg71", "hp": 100, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "ПУЛЕМЁТ", "weapon": "mg71", "hp": 62, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 100, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 44, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 100, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 0, "max_hp": 100, "enabled": true, "alive": false},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 100, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 100, "max_hp": 100, "enabled": false, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 88, "max_hp": 100, "enabled": true, "alive": true},
		{"role": "СТРЕЛОК", "weapon": "sg71", "hp": 100, "max_hp": 100, "enabled": true, "alive": true},
	],
	"morale": 0.82,
	"xp": 0.37,
	# R1: режим огня для синхронизации индикатора (2 = «ОГОНЬ БЕЗ ПРИКАЗА»).
	"fire_mode": 2,
	# БК: винтовка — общий пул отряда (норма ammo_per_soldier карточки оружия ×
	# число бойцов с этим оружием основным), MG —
	# «в ленте / в запасе» + режим. MG: лента 250, запас 2 ленты × 250 = 500
	# (belt_capacity=250, spare_belts=2 в data/weapons.json) → счётчик «250/500»,
	# заливка 250 из 500 = 50% (ТЗ §5.3).
	"weapons": [
		{"id": "sg71", "ammo": 1440, "ammo_max": 1440},
		{"id": "mg71", "in_belt": 250, "spare": 500, "mode": "long"},
	],
}

var _root: Control
var _top_left: Panel
var _minimap: TextureRect
var _minimap_tint: ColorRect
var _minimap_frame: FrameDecor
var _minimap_marker: ColorRect
var _minimap_buttons: HBoxContainer
var _map_label: Label
var _map_title: Label
var _readout_label: Label
var _top_left_frame: FrameDecor
## UI-3/UI-8: нижняя сборка (LAYOUT v2): левая панель командира, правая —
## действий, центр — строка оружия + строка состава.
var _squad_panel: Panel
var _left_panel: Panel
var _left_body: VBoxContainer
var _callsign_label: Label
var _right_panel: Panel
var _right_body: VBoxContainer
var _center_panel: Panel
## v10c: монолитная нижняя сборка (одна плита + одна рамка): фон-подложка из
## 4 прямоугольников вокруг «окна» строки оружия, единая рамка/разделители и
## общие скан-линии на всю плиту. Отдельных рамок у блоков больше нет.
var _backdrop_rects: Array[ColorRect] = []
var _monolith_frame: MonolithFrame = null
var _bar_overlay: Control = null
var _roster_scan: Control = null
var _tower_overlay: Control = null
var _weapon_row: Panel
var _roster_row: Panel
var _weapon_margin: MarginContainer
var _roster_margin: MarginContainer
var _socket_grid: SocketGrid = null
var _portrait: TextureRect
var _portrait_frame: FrameDecor
var _portrait_vp: SubViewport
var _bars_box: HBoxContainer
var _bars: Array = []
## МОРАЛЬ: короткая подпись состояния отряда рядом со шкалой морали.
var _morale_state_label: Label = null
## UI-3: состояние бойцов/оружия (словари) + custom-контролы, которые их рисуют.
var _roster: RosterStrip = null
var _weapons_strip: WeaponsStrip = null
var _fighter_tiles: Array = []
var _weapon_tiles: Array = []
## СУБ-МЕНЮ РАКЕТ (РПГ-7): PopupMenu выбора типа ракеты (правый клик по плитке).
var _rocket_menu: PopupMenu = null
## id оружия и записи боезапаса, для которых открыто меню (id_pressed → выбор).
var _rocket_menu_weapon_id := ""
var _rocket_menu_entries: Array = []
## СУБ-МЕНЮ ВЫЗОВА (РОСТЕР): PopupMenu списка невызванных отрядов стороны.
var _deploy_menu: PopupMenu = null
## Сторона и записи pending_entries, для которых открыто меню (id_pressed → выбор).
var _deploy_menu_side := ReinforcementController.SIDE_PLAYER
var _deploy_menu_entries: Array = []
var _fire_icon: IconButton = null
var _stop_icon: IconButton = null
var _mg_icon: IconButton = null
var _dig_icon: IconButton = null
var _icon_buttons: Array = []
var _mg_mode_btn: IconButton = null
## МОРАЛЬ: кнопка СПРИНТА в панели действий (иконка СТОП + подпись «СПРИНТ»);
## клавиша Z обрабатывается контроллером отрядов.
var _sprint_icon: IconButton = null
## ЭВАКУАЦИЯ: кнопка «ЭВАК» в панели действий (иконка СТОП + подпись «ЭВАК»).
var _evac_icon: IconButton = null
var _fire_mode_index := 2  # 0 не стрелять (HOLD), 1 ответный (RETURN), 2 без приказа (FREE)
## v14: режим нижнего UI и текстовые плитки Modern.
var _ui_mode := Settings.UI_MODE_MODERN
var _modern_fire_btn: Button = null
var _modern_mg_btn: Button = null
var _modern_dig_btn: Button = null
## МОРАЛЬ: текстовая плитка СПРИНТА в Modern-режиме нижней полосы.
var _modern_sprint_btn: Button = null
## Заливка плитки СПРИНТА: дочерний ColorRect поверх кнопки (спринт/перезарядка).
var _modern_sprint_fill: ColorRect = null
## ЭВАКУАЦИЯ: текстовая плитка «ЭВАК» в Modern-режиме нижней полосы.
var _modern_evac_btn: Button = null
## СТРОЙ: плитка-переключатель «ПЛОТНЫЙ СТРОЙ» / «РАЗОЙТИСЬ» (label из данных).
var _modern_formation_btn: Button = null
var _modern_grid: GridContainer = null
var _modern_plate: Panel = null
var _modern_scan: Control = null
var _modern_callsign_label: Label = null
## v20: клип оружейной ячейки; сетка плиток, без скролла.
var _weapon_clip: Control = null
var _mg_index := -1
var _portrait_side := 96.0
var _icon_side := 58.0
var _socket_cell := 28.0
var _left_h := 150.0
var _right_h := 222.0
var _center_h := 181.0
var _weapon_h := 90.0
var _roster_h := 90.0
var _squad_data: Dictionary = {}
## ПАНЕЛЬ СОСТАВА: режим «группа» — выделено БОЛЬШЕ одного отряда, поэтому
## RosterStrip показывает плитки-ОТРЯДЫ (позывной + доля HP), а не бойцов
## главного отряда выделения. Переключается при смене выделения
## (_rebuild_squad_content) и в update_squad_data.
var _roster_group_mode := false
var _pause_overlay: Control = null
var _journal_overlay: Control = null
## VN-1: оверлей диалога (слой 20, выше HUD 10). Создаётся один раз в _build()
## и переиспользуется; открытие — клавиша J.
var _dialogue: DialogueOverlay = null
## UI-4: верх-право (кнопка вызова подкреплений) и контроллер вызова.
var _top_right: Panel = null
var _reinforce_btn: Button = null
## R1: вторая кнопка — вызов вражеского пехотного отделения Пропатрии
## (propatria_rifle_squad, team=enemy из карточки).
var _enemy_btn: Button = null
var _hint_label: Label = null
var _reinforcements: ReinforcementController = null
var _placement_active := false
## R1: троттлинг обновления счётчика БК по сигналу ammo_changed (~4 Гц).
var _ammo_dirty := false
var _ammo_timer := 0.0
## R1: отряды, к ammo_changed которых HUD уже подписан (не переподписываемся).
var _ammo_watch: Array[InfantrySquad] = []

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
	_ui_mode = Settings.ui_mode
	Settings.ui_mode_changed.connect(_on_ui_mode_changed)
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
			var phys_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			var nav_ms := Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0
			var objects := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) + int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
			_readout_label.text = "FPS %d · %.1f МС · PROC %.1f · PHYS %.1f · NAV %.1f · CALLS %d · OBJ %d" % [fps, ms, proc_ms, phys_ms, nav_ms, calls, objects]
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
	# R1: троттлинг обновления счётчика БК (по сигналу ammo_changed).
	_tick_ammo_refresh(delta)


func _unhandled_input(event: InputEvent) -> void:
	# VN-1: диалог открыт — бой ввод не получает (все события, кроме ui_cancel,
	# помечаются handled). Esc НЕ помечаем и пропускаем вниз: пауза/меню
	# остаются вне системы диалога (ТЗ §2/§3).
	if _dialogue != null and _dialogue.is_open():
		if not event.is_action("ui_cancel"):
			get_viewport().set_input_as_handled()
			return
	# VN-1: J открывает тестовый диалог (не echo). При постановке отряда J
	# игнорируется — режим вызова не трогаем (см. _reinforcements ниже).
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_J \
				and not (_reinforcements != null and _reinforcements.is_placing()):
			get_viewport().set_input_as_handled()
			_open_dialogue()
			return
	# UI-4: режим вызова/выделение тестового отряда (пауза, круг, спавн, клик).
	if _reinforcements != null and _reinforcements.handle_input(event):
		get_viewport().set_input_as_handled()
		return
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
	_squad_data = MOCK_SQUAD.duplicate(true) if DevFlags.fake_squad() else {}
	_build_top_left()
	_build_top_right()
	_build_squad_panel()
	# VN-1: оверлей диалога — дочерний к HUD (CanvasLayer 20, выше HUD 10).
	_build_dialogue_overlay()
	# README §5.2: панель отряда видна ТОЛЬКО при выбранном отряде.
	# UI-3: реального выбора отряда нет; мок-отряд для визуальной оценки —
	# только под dev-флагом CINDER_FAKE_SQUAD / --fake-squad (дефолт OFF).
	# Без флага панель скрыта (как в cca1d71), виден только блок 5.1.
	set_squad_selected(DevFlags.fake_squad())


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


func _add_frame(panel: Control) -> FrameDecor:
	var f := FrameDecor.new()
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(f)
	f.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return f


## UI-3: дешёвые угловые скобки #66ff99 (8 линий, без градиента/сканлайнов)
## для блоков нижней полосы: полный FrameDecor на 5 панелях стоил ~2.5 мс
## на Intel HD 4400 (замерено в UI-3).
func _add_corners(panel: Control) -> void:
	var c := CornerDecor.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _make_button(text: String, tip: String, min_h: float = 26.0) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0.0, min_h)
	# UI-5: динамический курсор — над кнопками HUD системный «палец»
	# (свой курсор-стрелка мира при этом остаётся для поля боя).
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


## UI-5: открыто модальное окно (пауза/журнал) — курсор мира не обновляем.
func is_modal_open() -> bool:
	if _pause_overlay != null and _pause_overlay.visible:
		return true
	if _journal_overlay != null and _journal_overlay.visible:
		return true
	return false


## UI-5: курсор над панелью HUD (миникарта/кнопки/полоса) — мир не подсвечиваем.
## Координаты — canvas-единицы HUD.
func is_mouse_over_hud(pos: Vector2) -> bool:
	for panel in [_top_left, _top_right, _left_panel, _right_panel, _weapon_row, _roster_row]:
		if panel == null or not is_instance_valid(panel) or not panel.visible:
			continue
		if panel.get_global_rect().has_point(pos):
			return true
	return false


# --- верх-лево: миникарта и кнопки (README §5.1) ---------------------------

func _build_top_left() -> void:
	_top_left = _make_panel("TopLeft")
	# STOP: клик по миникарте/панели не должен проваливаться в мир и снимать
	# выделение тестового отряда (UI-4).
	_top_left.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_top_left)

	# UI-9c: размеры окна карты /1.5; шрифты = max(10, текущий/1.5).
	_map_title = _label("ТАКТИЧЕСКАЯ КАРТА", maxi(10, int(round(11.0 / 1.5))), PAL_TEXT)
	_map_title.position = Vector2(12.0, 8.0)
	_top_left.add_child(_map_title)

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
	_minimap_marker.size = Vector2(8.0, 8.0) * MAP_SCALE
	_top_left.add_child(_minimap_marker)

	_minimap_buttons = HBoxContainer.new()
	_minimap_buttons.add_theme_constant_override("separation", 4)
	_minimap_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_left.add_child(_minimap_buttons)

	var menu_btn := _make_button("МЕНЮ", "Внутреннее меню (Esc).", 18.0)
	menu_btn.add_theme_font_size_override("font_size", 12)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.pressed.connect(toggle_pause)
	_minimap_buttons.add_child(menu_btn)

	var journal_btn := _make_button("ЖУРНАЛ", "Полевой журнал: условия сценария.", 18.0)
	journal_btn.add_theme_font_size_override("font_size", 12)
	journal_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	journal_btn.pressed.connect(_toggle_journal)
	_minimap_buttons.add_child(journal_btn)

	_map_label = _label("КАРТА: —", 10, PAL_DIM.lightened(0.35))
	_map_label.clip_text = true
	_top_left.add_child(_map_label)

	_readout_label = _label("FPS —", 10, PAL_DIM.lightened(0.35))
	_readout_label.clip_text = false
	_top_left.add_child(_readout_label)

	_top_left_frame = _add_frame(_top_left)
	if _top_left_frame != null:
		_top_left_frame.decor_scale = MAP_SCALE
	if _minimap_frame != null:
		_minimap_frame.decor_scale = MAP_SCALE
	# v8: скан-линии на всё окно карты (миникарта/кнопки/текст — внутри).
	UISkin.add_scanlines(_top_left)


# --- верх-право: вызов подкреплений (UI-4) ---------------------------------

## Кнопка «ВЫЗОВ ПОДКРЕПЛЕНИЙ» + подсказка режима. Всегда видна (как блок 5.1).
## По нажатию — пауза, курсор-стрелка, круг под курсором на поле; ЛКМ ставит
## тестовый отряд squad_nsr_rifle, ПКМ/Esc отменяют (см. ReinforcementController).
func _build_top_right() -> void:
	_top_right = _make_panel("TopRight")
	# STOP: клики по панели кнопки не проваливаются в мир (UI-4).
	_top_right.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_top_right)

	_reinforce_btn = _make_button(
		"ВЫЗОВ ПОДКРЕПЛЕНИЙ",
		"Тестовый дружественный отряд: пауза, круг под курсором; ЛКМ — поставить, ПКМ / Esc — отмена.",
		24.0
	)
	_reinforce_btn.name = "ReinforceButton"
	_reinforce_btn.toggle_mode = true
	_reinforce_btn.toggled.connect(_on_reinforce_toggled)
	_top_right.add_child(_reinforce_btn)

	# R1: вторая кнопка — вызов ВРАГА (тот же круг-превью/пауза/ЛКМ-спавн, но
	# отдельный def Пропатрии из data/propatria/infantry/).
	_enemy_btn = _make_button(
		"ВЫЗОВ ВРАГА",
		"Вражеское пехотное отделение Пропатрии: пауза, круг под курсором; ЛКМ — поставить, ПКМ / Esc — отмена.",
		24.0
	)
	_enemy_btn.name = "EnemyButton"
	_enemy_btn.toggle_mode = true
	_enemy_btn.toggled.connect(_on_enemy_toggled)
	_top_right.add_child(_enemy_btn)

	_hint_label = _label("ПАУЗА · ЛКМ — ПОСТАВИТЬ · ПКМ / ESC — ОТМЕНА", 9, PAL_TEXT)
	_hint_label.name = "PlacementHint"
	_hint_label.visible = false
	_hint_label.clip_text = true
	_top_right.add_child(_hint_label)

	_add_frame(_top_right)
	# v8: скан-линии на верхнюю кнопку/панель.
	UISkin.add_scanlines(_top_right)


## UI-4: контроллер вызова (ставит battle.gd после создания).
func set_reinforcement_controller(ctrl: ReinforcementController) -> void:
	_reinforcements = ctrl
	# ПОДСВЕТКА (обе стороны): наведение мыши на отряд В ИГРЕ подсвечивает его
	# плитку в панели состава (режим группы).
	if _reinforcements != null and not _reinforcements.hovered_squad_changed.is_connected(_on_hovered_squad_changed):
		_reinforcements.hovered_squad_changed.connect(_on_hovered_squad_changed)
	# РОСТЕР: кнопки вызова disabled, если у стороны нет невызванных отрядов
	# (сразу после привязки контроллера, не дожидаясь тика HUD).
	_tick_deploy_buttons()


## ПОДСВЕТКА: сменился отряд под курсором в игре — подсветить его плитку в
## панели состава (режим группы). В режиме бойцов плитки-отрядов нет: игнорируем.
func _on_hovered_squad_changed(squad) -> void:
	if not _roster_group_mode or _roster == null or not is_instance_valid(_roster):
		return
	if squad == null or not is_instance_valid(squad):
		# Наведение ушло с отряда в игре: возвращаем плитке СОБСТВЕННОЕ наведение
		# панели (мышь может стоять на плитке), иначе подсветка плитки гасла бы.
		_roster.sync_hover_from_mouse()
		return
	var selected: Array = _reinforcements.get_selected_squads() if _reinforcements != null else []
	var index := selected.find(squad)
	if _roster.hover_index == index:
		return
	_roster.hover_index = index
	_roster.queue_redraw()


## UI-4: состояние режима вызова (кнопка/подсказка/высота панели).
func set_placement_active(active: bool) -> void:
	_placement_active = active
	if _reinforce_btn != null:
		_reinforce_btn.set_pressed_no_signal(
			active and (_reinforcements == null
				or _reinforcements.get_side() == ReinforcementController.SIDE_PLAYER))
	if _enemy_btn != null:
		_enemy_btn.set_pressed_no_signal(
			active and _reinforcements != null
				and _reinforcements.get_side() == ReinforcementController.SIDE_ENEMY)
	if _hint_label != null:
		_hint_label.visible = active
	_layout()


## РОСТЕР: кнопка «ВЫЗОВ ПОДКРЕПЛЕНИЙ» — вызов своей стороны. Отжатие кнопки —
## отмена режима вызова (как раньше).
func _on_reinforce_toggled(pressed: bool) -> void:
	_on_deploy_button_toggled(pressed, ReinforcementController.SIDE_PLAYER, _reinforce_btn)


## R1: кнопка «ВЫЗОВ ВРАГА» — тот же режим вызова, но вражеский def.
func _on_enemy_toggled(pressed: bool) -> void:
	_on_deploy_button_toggled(pressed, ReinforcementController.SIDE_ENEMY, _enemy_btn)


## РОСТЕР: клик по кнопке вызова (своя или вражеская сторона). Нажатие открывает
## выбор отряда, отжатие — отмена режима вызова:
##   • > 1 невызванного — суб-меню списком pending_entries (по строке на отряд);
##     выбор строки — _reinforcements.deploy_at(side, queue_index);
##   • ровно 1 — сразу режим вызова этого отряда, без меню;
##   • 0 — ничего не делаем (кнопка disabled в _tick_deploy_buttons).
func _on_deploy_button_toggled(pressed: bool, side: int, button: Button) -> void:
	if _reinforcements == null:
		if button != null:
			button.set_pressed_no_signal(false)
		return
	if not pressed:
		_reinforcements.cancel_placement()
		return
	var entries: Array = _reinforcements.pending_entries(side)
	if entries.is_empty():
		if button != null:
			button.set_pressed_no_signal(false)
		return
	if entries.size() > 1:
		# Режим вызова ещё не начат: кнопку возвращаем в отжатое состояние —
		# отряд поставит выбранный пункт меню (deploy_at → begin_placement).
		if button != null:
			button.set_pressed_no_signal(false)
		_open_deploy_menu(side, entries, button)
		return
	var queue_index := int((entries[0] as Dictionary).get("queue_index", 0))
	if not _reinforcements.deploy_at(side, queue_index):
		if button != null:
			button.set_pressed_no_signal(false)


## РОСТЕР: открыть PopupMenu со списком невызванных отрядов стороны НАД кнопкой
## вызова (образец оформления — _rocket_menu: тема проекта, положение у кнопки).
func _open_deploy_menu(side: int, entries: Array, button: Button) -> void:
	if _root == null:
		return
	if _deploy_menu == null or not is_instance_valid(_deploy_menu):
		_deploy_menu = PopupMenu.new()
		_deploy_menu.name = "DeployMenu"
		_deploy_menu.theme = _root.theme
		_root.add_child(_deploy_menu)
		_deploy_menu.id_pressed.connect(_on_deploy_menu_id_pressed)
	_deploy_menu_side = side
	_deploy_menu_entries = entries
	_deploy_menu.clear()
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		_deploy_menu.add_item(String(entry.get("label", "")), i)
	_deploy_menu.reset_size()
	_deploy_menu.position = _deploy_menu_position(button)
	_deploy_menu.popup()


## Позиция меню вызова: у кнопки вызова (под её глобальным rect). Rect кнопки
## недоступен — запасной вариант: под курсором.
func _deploy_menu_position(button: Button) -> Vector2i:
	if button == null or not is_instance_valid(button):
		var mouse := get_viewport().get_mouse_position()
		return Vector2i(roundi(mouse.x), roundi(mouse.y))
	var rect := button.get_global_rect()
	return Vector2i(roundi(rect.position.x),
		roundi(rect.end.y + ROCKET_MENU_GAP))


## Выбор строки меню вызова: поставить ИМЕННО этот отряд (deploy_at помечает его
## следующим и включает режим вызова), меню скрыть.
func _on_deploy_menu_id_pressed(id: int) -> void:
	var side := _deploy_menu_side
	var entries: Array = _deploy_menu_entries
	_deploy_menu_entries = []
	if _deploy_menu != null and is_instance_valid(_deploy_menu):
		_deploy_menu.hide()
	if id < 0 or id >= entries.size():
		return
	if _reinforcements == null:
		return
	var queue_index := int((entries[id] as Dictionary).get("queue_index", 0))
	_reinforcements.deploy_at(side, queue_index)


## РОСТЕР: состояние кнопок вызова — disabled, когда у стороны не осталось
## невызванных отрядов (pending_count == 0). Частота — общий тик HUD (~4 Гц).
func _tick_deploy_buttons() -> void:
	if _reinforcements == null:
		return
	if _reinforce_btn != null:
		_reinforce_btn.disabled = _reinforcements.pending_count(
			ReinforcementController.SIDE_PLAYER) == 0
	if _enemy_btn != null:
		_enemy_btn.disabled = _reinforcements.pending_count(
			ReinforcementController.SIDE_ENEMY) == 0


# --- ЛЕВЫЙ БЛОК: позывной + портрет + 3 вертикальные шкалы ------------------

## Строит левую панель (LAYOUT v2): позывной сверху (Terminus 16), ниже —
## квадратный портрет-заглушка и справа от него 3 вертикальные шкалы
## (ширина 18, зазор 10, высота = стороне портрета).
func _build_commander_content(body: VBoxContainer, with_title: bool = true) -> void:
	_ensure_portrait()

	var callsign := String(_squad_data.get("callsign", ""))
	var title := callsign.to_upper() if callsign != "" else "КОМАНДИР"
	if with_title:
		_callsign_label = _label(title, 16, PAL_TEXT)
		_callsign_label.name = "CallsignLabel"
		_callsign_label.clip_text = true
		_callsign_label.custom_minimum_size = Vector2(0.0, TITLE_H)
		_callsign_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		body.add_child(_callsign_label)
	else:
		_callsign_label = null

	var row := HBoxContainer.new()
	row.name = "CommanderRow"
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(row)

	_portrait = TextureRect.new()
	_portrait.name = "CommanderPortrait"
	# PASS (не IGNORE): нужен tooltip со статами отряда; клики всё равно
	# уходят в панель и не влияют на выделение.
	_portrait.mouse_filter = Control.MOUSE_FILTER_PASS
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait.custom_minimum_size = Vector2(_portrait_side, _portrait_side)
	_portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if _portrait_vp != null:
		_portrait.texture = _portrait_vp.get_texture()
	row.add_child(_portrait)

	_portrait_frame = FrameDecor.new()
	_portrait_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait.add_child(_portrait_frame)

	_bars_box = HBoxContainer.new()
	_bars_box.name = "CommanderBars"
	_bars_box.add_theme_constant_override("separation", int(BAR_GAP))
	_bars_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_bars_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_bars_box)

	# Значения шкал — ОДИН расчёт на полную сборку и на обновление на месте
	# (update_squad_data): HP отряда = сумма текущих / сумма максимальных HP.
	var bar_data := _commander_bar_data()
	for entry in bar_data:
		var bar := Bar.new()
		bar.title = entry[0]
		bar.value = entry[1]
		bar.readout = entry[2]
		bar.custom_minimum_size = Vector2(BAR_W, _portrait_side)
		bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bars_box.add_child(bar)
		_bars.append(bar)

	# МОРАЛЬ: короткая подпись состояния РЯДОМ со шкалой морали (НОРМА / ПРИЖАТ /
	# ОТСТУПАЕТ). Текст — из данных отряда (morale_label), HUD его не считает.
	_morale_state_label = _label(String(_squad_data.get("morale_label", "")), 8, PAL_TEXT)
	_morale_state_label.name = "MoraleStateLabel"
	_morale_state_label.clip_text = true
	_morale_state_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_morale_state_label.custom_minimum_size = Vector2(0.0, 0.0)
	_bars_box.add_child(_morale_state_label)

	# Задел: при гибели командира портрет/подпись переходят к следующему
	# по порядку потерь (порядок ростера = порядок потерь). Пока данные — из мока
	# или из выбранного тестового отряда; реальной симуляции нет, поэтому
	# меняется только tooltip-подпись. Текст — общий расчёт с update_squad_data.
	var cmd := _current_commander()
	if cmd >= 0 and _portrait != null:
		_portrait.tooltip_text = _commander_tooltip()


## МОРАЛЬ: шкала «МОРАЛЬ» показывает ТЕКУЩУЮ мораль отряда — долю от максимума
## отряда (значение шкалы) и ЧИСЛО ОЧКОВ в подписи (например «95/120»).
func _commander_bar_data() -> Array:
	var hp_sum := 0.0
	var hp_max := 0.0
	for soldier in _soldiers():
		hp_sum += float(soldier.get("hp", 0))
		hp_max += float(soldier.get("max_hp", 0))
	var hp_frac := 0.0 if hp_max <= 0.0 else clampf(hp_sum / hp_max, 0.0, 1.0)
	var morale_frac := clampf(float(_squad_data.get("morale", 0.0)), 0.0, 1.0)
	var morale_points := float(_squad_data.get("morale_points", morale_frac * 100.0))
	var morale_max := float(_squad_data.get("morale_max", 100.0))
	return [
		["HP", hp_frac, "%d%%" % int(round(hp_frac * 100.0))],
		["МОРАЛЬ", morale_frac, "%d/%d" % [
			int(round(morale_points)), int(round(morale_max))]],
		["ОПЫТ", float(_squad_data.get("xp", 0.0)), "%d%%" % int(round(float(_squad_data.get("xp", 0.0)) * 100.0))],
	]


## Tooltip портрета командира (текст из данных; HP меняется от попаданий).
## ОДИН расчёт на полную сборку и на обновление на месте (update_squad_data).
func _commander_tooltip() -> String:
	var cmd := _current_commander()
	if cmd < 0:
		return ""
	var c: Dictionary = _soldiers()[cmd]
	var tip := "Позывной: %s\nКомандир: %d. %s · HP %d/%d\nПри гибели — следующий по порядку потерь." % [
		String(_squad_data.get("callsign", _squad_data.get("squad_id", "—"))), cmd + 1,
		String(c.get("role", "?")), int(c.get("hp", 0)), int(c.get("max_hp", 0))]
	var squad_stats: Dictionary = _squad_data.get("stats", {})
	if not squad_stats.is_empty():
		# ЧИСТКА ДАННЫХ: места под точность отряда в HUD нет — ключ
		# stats.accuracy больше не читается (база точности живёт в карточке
		# отряда и в HUD не выводится).
		tip += "\nБроня %d · скорость %.1f м/с" % [
			int(squad_stats.get("armor", 0)),
			float(squad_stats.get("move_speed", 0.0))]
	return tip


## Портрет создаётся один раз (SubViewport + таймер на HUD); при пересборке
## содержимого полосы (смена выбранного отряда) переиспользуется.
func _ensure_portrait() -> void:
	if _portrait_vp != null and is_instance_valid(_portrait_vp):
		return
	_build_portrait()


## Задел Б1: текущий командир — первый живой по порядку потерь (порядок
## ростера). Возвращает индекс бойца или -1, если живых нет.
func _current_commander() -> int:
	var soldiers := _soldiers()
	for i in soldiers.size():
		if bool(soldiers[i].get("alive", true)):
			return i
	return -1


## Портрет: отдельный SubViewport 192x192 (ракурс 3/4) с 3D-заглушкой командира.
## Обновляется ~15 раз/с (UPDATE_ONCE по таймеру 0.066) — НЕ каждый кадр.
## Свой world_3d, в WorldViewport-блит не вмешивается; TextureRect в Б1.
func _build_portrait() -> void:
	_portrait_vp = SubViewport.new()
	_portrait_vp.name = "CommanderViewport"
	_portrait_vp.size = Vector2i(192, 192)
	_portrait_vp.own_world_3d = true
	_portrait_vp.transparent_bg = false
	_portrait_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_portrait_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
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


# --- ПРАВЫЙ БЛОК: сетка 6×6 сокетов, 4 кнопки-предмета 2×2 ----------------

## Заголовок ДЕЙСТВИЯ (height 22) + сетка 6×6 сокетов. Кнопки-предметы 2×2
## ячейки: цикл огня (0,0), СТОП (2,0), МГ (0,2), окопаться (2,2).
## Пустые сокеты — резерв. Текстовых кнопок нет.
func _build_actions_grid(body: VBoxContainer) -> void:
	var title := _label("ДЕЙСТВИЯ", 14, PAL_TEXT)
	title.custom_minimum_size = Vector2(0.0, TITLE_H)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.add_child(title)

	_socket_grid = SocketGrid.new()
	_socket_grid.name = "ActionsGrid"
	_socket_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_socket_grid.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_socket_grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_socket_grid.configure(SOCKET_COLS, SOCKET_ROWS, _socket_cell, SOCKET_GAP)
	body.add_child(_socket_grid)

	_fire_icon = IconButton.new()
	_fire_icon.name = "FireIcon"
	_fire_icon.kind = IconButton.Kind.FIRE
	_fire_icon.fire_mode = _fire_mode_index
	_fire_icon.icon_name = _fire_icon_name(_fire_mode_index)
	_fire_icon.pressed.connect(_on_fire_cycle)
	_socket_grid.add_item(_fire_icon, 0, 0)

	_stop_icon = IconButton.new()
	_stop_icon.name = "StopIcon"
	_stop_icon.kind = IconButton.Kind.STOP
	_stop_icon.icon_name = "stop"
	_stop_icon.pressed.connect(_on_stop)
	_socket_grid.add_item(_stop_icon, 2, 0)

	var mg_data: Dictionary = {}
	_mg_index = -1
	for i in _weapon_tiles.size():
		if String(_weapon_tiles[i].get("kind", "")) == WeaponDisplay.MG_KIND:
			mg_data = _weapon_tiles[i]
			_mg_index = i
			break
	_mg_mode_btn = IconButton.new()
	_mg_mode_btn.name = "MgIcon"
	_mg_icon = _mg_mode_btn
	_mg_mode_btn.kind = IconButton.Kind.MG
	_mg_mode_btn.enabled = not mg_data.is_empty()
	_mg_mode_btn.toggled = mg_data.is_empty() or String(mg_data.get("mode", "long")) == "long"
	_mg_mode_btn.icon_name = "mg_long" if _mg_mode_btn.toggled else "mg_short"
	_mg_mode_btn.pressed.connect(_on_mg_mode.bind(_mg_mode_btn))
	_socket_grid.add_item(_mg_mode_btn, 0, 2)

	_dig_icon = IconButton.new()
	_dig_icon.name = "DigIcon"
	_dig_icon.kind = IconButton.Kind.DIG
	_dig_icon.icon_name = "dig"
	_dig_icon.pressed.connect(_on_dig_toggled)
	_socket_grid.add_item(_dig_icon, 2, 2)

	# МОРАЛЬ: кнопка СПРИНТА (4,2) — иконка СТОП + текст «СПРИНТ» (своей иконки
	# спринта в проекте нет, новую не рисуем). Клавиша Z — в контроллере отрядов.
	_sprint_icon = IconButton.new()
	_sprint_icon.name = "SprintIcon"
	_sprint_icon.kind = IconButton.Kind.SPRINT
	_sprint_icon.icon_name = "stop"
	_sprint_icon.caption = "СПРИНТ"
	_sprint_icon.pressed.connect(_on_sprint)
	_socket_grid.add_item(_sprint_icon, 4, 2)

	# ЭВАКУАЦИЯ: кнопка «ЭВАК» (4,4) — тот же способ, что у спринта. Ячейки
	# (5,1)/(5,2) для кнопки 2×2 не годятся: в сетке 6 колонок ячейка 5 —
	# последняя, и 2×2 из неё вылезает за правый край. Свободная 2×2 ниже
	# спринта — (4,4); там же остаются пустые сокеты-резерв (0,4) и (2,4).
	_evac_icon = IconButton.new()
	_evac_icon.name = "EvacIcon"
	_evac_icon.kind = IconButton.Kind.EVAC
	_evac_icon.icon_name = "stop"
	_evac_icon.caption = "ЭВАК"
	_evac_icon.pressed.connect(_on_evac)
	_socket_grid.add_item(_evac_icon, 4, 4)

	_icon_buttons = [_fire_icon, _stop_icon, _mg_mode_btn, _dig_icon, _sprint_icon,
		_evac_icon]


func _fire_icon_name(index: int) -> String:
	# FREE (без приказа) → RETURN (ответный) → HOLD (не стрелять).
	match index:
		1:
			return "fire_return"
		0:
			return "fire_hold"
		_:
			return "fire_free"


## ЦИКЛ ОГНЯ: FREE(без приказа) → RETURN(ответный) → HOLD(не стрелять) → FREE.
## Логику режимов не переписываем — зовём _on_fire_mode().
func _on_fire_cycle() -> void:
	var order := [2, 1, 0]  # FREE → RETURN → HOLD
	var pos := order.find(_fire_mode_index)
	_fire_mode_index = order[(pos + 1) % order.size()] if pos >= 0 else 2
	if _fire_icon != null:
		_fire_icon.fire_mode = _fire_mode_index
		_fire_icon.icon_name = _fire_icon_name(_fire_mode_index)
	if _modern_fire_btn != null and is_instance_valid(_modern_fire_btn):
		_modern_fire_btn.text = FIRE_MODES[_fire_mode_index]
	_on_fire_mode(_fire_mode_index)


func _on_dig_toggled() -> void:
	if _dig_icon != null:
		_dig_icon.toggled = not _dig_icon.toggled
	_on_dig_in()


# --- НИЗ: сборка LAYOUT v4 (одна система bottom UI) ------------------------

## Нижняя сборка v4: боковые панели 17%W с высотой по контенту (низ экрана),
## центр — ОДНА панель из двух строк (оружие/состав) через линию 1px.
## GAP=0: панели стыкуются край-в-край, фоновых полос между ними нет.
## Вся сборка видна только при выбранном отряде.
func _build_squad_panel() -> void:
	if _ui_mode == Settings.UI_MODE_MODERN:
		_build_modern_squad_panel()
	else:
		_build_legacy_squad_panel()


func _on_ui_mode_changed(mode: String) -> void:
	if mode == _ui_mode:
		return
	_ui_mode = mode
	_rebuild_bottom_ui()


## v14: live-переключение режима — старые узлы низа сносятся, новые строятся
## из тех же данных; повторные переключения не плодят узлы.
func _rebuild_bottom_ui() -> void:
	if _squad_panel != null and is_instance_valid(_squad_panel):
		if _squad_panel.get_parent() != null:
			_squad_panel.get_parent().remove_child(_squad_panel)
		_squad_panel.queue_free()
	_squad_panel = null
	_left_panel = null
	_right_panel = null
	_center_panel = null
	_weapon_row = null
	_roster_row = null
	_weapon_margin = null
	_roster_margin = null
	_left_body = null
	_right_body = null
	_backdrop_rects.clear()
	_monolith_frame = null
	_bar_overlay = null
	_roster_scan = null
	_tower_overlay = null
	_socket_grid = null
	_modern_grid = null
	_modern_fire_btn = null
	_modern_mg_btn = null
	_modern_dig_btn = null
	_modern_sprint_btn = null
	_modern_sprint_fill = null
	_modern_evac_btn = null
	_modern_formation_btn = null
	_modern_plate = null
	_modern_scan = null
	_modern_callsign_label = null
	_roster = null
	_weapons_strip = null
	_icon_buttons.clear()
	_build_squad_panel()
	_layout()
	set_squad_selected(_squad_selected)


func _build_legacy_squad_panel() -> void:
	_squad_panel = _make_panel("SquadPanel")
	_squad_panel.anchor_left = 0.0
	_squad_panel.anchor_right = 1.0
	_squad_panel.anchor_top = 0.0
	_squad_panel.anchor_bottom = 1.0
	_squad_panel.offset_left = 0.0
	_squad_panel.offset_right = 0.0
	_squad_panel.offset_top = 0.0
	_squad_panel.offset_bottom = 0.0
	# IGNORE: прозрачный контейнер, клики ловят сами панели/кнопки/плитки.
	_squad_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_root.add_child(_squad_panel)

	# v12: фон только у командира/ростера/башни действий. Строка оружия
	# остаётся прозрачной справа от последнего бокса — чистый мир без тинта.
	const MONOLITH_BG := Color(0.012, 0.060, 0.030, 0.70)
	_backdrop_rects.clear()
	for i in 3:
		var bd := ColorRect.new()
		bd.name = "MonolithBackdrop%d" % i
		bd.color = MONOLITH_BG
		bd.mouse_filter = Control.MOUSE_FILTER_STOP
		_squad_panel.add_child(bd)
		_backdrop_rects.append(bd)

	# Единая рамка/разделители монолита (рисуются поверх плиты, под контентом).
	_monolith_frame = MonolithFrame.new()
	_monolith_frame.name = "MonolithFrame"
	_monolith_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_child(_monolith_frame)

	# Левая панель: командир (без собственной рамки/фона — монолит).
	_left_panel = _make_box_panel("CommanderPanel")
	_squad_panel.add_child(_left_panel)
	_left_body = _make_box_body(_left_panel, int(PANEL_PAD))
	_left_body.add_theme_constant_override("separation", int(TITLE_GAP))
	_build_commander_content(_left_body)

	# Правая панель: действия (сетка 6×6 сокетов, кнопки 2×2).
	_right_panel = _make_box_panel("ActionsPanel")
	_squad_panel.add_child(_right_panel)
	_right_body = _make_box_body(_right_panel, int(PANEL_PAD))
	_right_body.add_theme_constant_override("separation", int(TITLE_GAP))

	# Центр: строка оружия — панель по контенту (справа прозрачно); строка
	# состава — панель на всю ширину; стык без зазора.
	_center_panel = _make_panel("CenterPanel")
	_center_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_squad_panel.add_child(_center_panel)

	_weapon_row = _make_transparent_row("WeaponRow")
	_squad_panel.add_child(_weapon_row)
	_weapon_margin = _make_row_margin(_weapon_row)
	_roster_row = _make_box_panel("RosterRow")
	_squad_panel.add_child(_roster_row)
	_roster_margin = _make_row_margin(_roster_row)

	# Скан-линии: зона левее/равно последнему боксу + ростер + башня.
	# Справа от боксов — чистый мир без оверлея и без тинта.
	_bar_overlay = Control.new()
	_bar_overlay.name = "MonolithBarScan"
	_bar_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_child(_bar_overlay)
	_roster_scan = Control.new()
	_roster_scan.name = "RosterScan"
	_roster_scan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_child(_roster_scan)
	_tower_overlay = Control.new()
	_tower_overlay.name = "MonolithTowerScan"
	_tower_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_child(_tower_overlay)

	_rebuild_squad_content()
	_layout()
	# v10c: оверлеи на зоны монолита (материал общий).
	UISkin.add_scanlines(_bar_overlay)
	UISkin.add_scanlines(_roster_scan)
	UISkin.add_scanlines(_tower_overlay)


## Панель-блок: без своей рамки/фона/уголков — фон даёт монолитная плита
## (v10c: нижний UI должен читаться одним куском, а не набором панелей).
func _make_box_panel(node_name: String) -> Panel:
	var p := _make_panel(node_name)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return p


func _make_box_body(panel: Panel, pad: int) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", pad)
	margin.add_theme_constant_override("margin_right", pad)
	margin.add_theme_constant_override("margin_top", pad)
	margin.add_theme_constant_override("margin_bottom", pad)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	v.name = "Body"
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(v)
	return v


## v9: прозрачная строка оружия. Единственный фон боксов — градиентный
## StyleBoxTexture (v8) внутри WeaponsStrip; opaque-подложки и рамки строки нет,
## поэтому мир виден сквозь верх бокса.
func _make_transparent_row(node_name: String) -> Panel:
	var p := _make_panel(node_name)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return p


## v14 Modern: отдельная панель с собственной рамкой (одна линия #35ff6f) и
## угловыми скобками; тёмный фон панели.
func _make_modern_panel(node_name: String) -> Panel:
	var p := _make_panel(node_name)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.012, 0.05, 0.025, 0.94)
	sb.border_color = PAL_MAIN
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	p.add_theme_stylebox_override("panel", sb)
	_add_corners(p)
	return p


## v14 Modern: кнопка-плитка таблицы действий (стиль старых кнопок, Terminus).
func _make_modern_button(text: String) -> Button:
	var b := _make_button(text, "", 0.0)
	b.add_theme_font_size_override("font_size", 9)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	return b


func _mg_tile() -> Dictionary:
	for w in _weapon_tiles:
		if String(w.get("kind", "")) == WeaponDisplay.MG_KIND:
			return w
	return {}


## v20: сетка оружейных плиток внутри W×Hc (без скролла).
## 1 — вся; 2 — две равные половины; 3 — две половины сверху + одна
## на всю ширину снизу; 4 — четверти 2×2; N≥5 — ряды по 3 сверху вниз;
## последний ряд занимает всю ширину (2 → по половине, 1 → вся ширина).
func _modern_weapon_tiles(n: int, w: float, h: float) -> Dictionary:
	var rects: Array = []
	var seps: Array = []
	if n <= 0 or w < 8.0 or h < 8.0:
		return {"rects": rects, "seps": seps}
	if n == 1:
		rects.append(Rect2(0.0, 0.0, w, h))
	elif n == 2:
		var tw := (w - 1.0) * 0.5
		rects.append(Rect2(0.0, 0.0, tw, h))
		rects.append(Rect2(tw + 1.0, 0.0, tw, h))
		seps.append(Rect2(tw, 0.0, 1.0, h))
	elif n == 3:
		# Исправление v20: две четверти сверху, одна плитка во всю ширину снизу.
		var tw := (w - 1.0) * 0.5
		var th := (h - 1.0) * 0.5
		rects.append(Rect2(0.0, 0.0, tw, th))
		rects.append(Rect2(tw + 1.0, 0.0, tw, th))
		rects.append(Rect2(0.0, th + 1.0, w, h - th - 1.0))
		seps.append(Rect2(tw, 0.0, 1.0, th))
		seps.append(Rect2(0.0, th, w, 1.0))
	elif n == 4:
		var tw := (w - 1.0) * 0.5
		var th := (h - 1.0) * 0.5
		rects.append(Rect2(0.0, 0.0, tw, th))
		rects.append(Rect2(tw + 1.0, 0.0, tw, th))
		rects.append(Rect2(0.0, th + 1.0, tw, th))
		rects.append(Rect2(tw + 1.0, th + 1.0, tw, th))
		seps.append(Rect2(tw, 0.0, 1.0, h))
		seps.append(Rect2(0.0, th, w, 1.0))
	else:
		# N≥5: ряды по 3 сверху вниз; последний ряд занимает всю ширину.
		var rows := int(ceil(n / 3.0))
		var th := (h - float(rows - 1)) / float(rows)
		for row in rows:
			var k := 3
			if row == rows - 1:
				k = n - 3 * (rows - 1)
			var tw := (w - float(k - 1)) / float(k)
			var y := float(row) * (th + 1.0)
			for col in k:
				var x := float(col) * (tw + 1.0)
				rects.append(Rect2(x, y, tw, th))
			for col in range(k - 1):
				var sx := float(col) * (tw + 1.0) + tw
				seps.append(Rect2(sx, y, 1.0, th))
			if row + 1 < rows:
				seps.append(Rect2(0.0, y + th, w, 1.0))
	return {"rects": rects, "seps": seps}


func _modern_mg_text(mode: String) -> String:
	return "ПУЛЕМЕТ: ДЛИННЫЕ" if mode != "short" else "ПУЛЕМЕТ: КОРОТКИЕ"


## СТРОЙ: подпись плитки — label РЕЖИМА выбранного отряда (из данных через
## контроллер). Нет выделения — пустая строка (плитка скрыта вместе с панелью).
func _formation_mode_text() -> String:
	if _reinforcements == null:
		return ""
	return _reinforcements.selected_formation_mode_label()


## СТРОЙ: обновить подпись плитки из данных (после клика и обновления панели).
func _update_formation_tile() -> void:
	if _modern_formation_btn == null or not is_instance_valid(_modern_formation_btn):
		return
	_modern_formation_btn.text = _formation_mode_text()


## v14 Modern: таблица 2×3 текстовых плиток действий (без иконок).
func _build_modern_actions(body: VBoxContainer) -> void:
	body.add_theme_constant_override("separation", 4)
	_modern_grid = GridContainer.new()
	_modern_grid.name = "ModernActionsGrid"
	_modern_grid.columns = 2
	_modern_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modern_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_modern_grid.add_theme_constant_override("h_separation", 4)
	_modern_grid.add_theme_constant_override("v_separation", 4)
	_modern_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_modern_grid)

	_modern_fire_btn = _make_modern_button(FIRE_MODES[_fire_mode_index])
	_modern_fire_btn.name = "FireTile"
	_modern_fire_btn.tooltip_text = "Режим огня: клик — FREE → RETURN → HOLD → FREE."
	_modern_fire_btn.pressed.connect(_on_fire_cycle)
	_modern_grid.add_child(_modern_fire_btn)

	var mg: Dictionary = _mg_tile()
	_modern_mg_btn = _make_modern_button(
		_modern_mg_text(String(mg.get("mode", "long"))) if not mg.is_empty() else "ПУЛЕМЕТ: —"
	)
	_modern_mg_btn.name = "MgTile"
	_modern_mg_btn.disabled = mg.is_empty()
	_modern_mg_btn.tooltip_text = "Режим пулемёта: длинные/короткие очереди."
	_modern_mg_btn.pressed.connect(_on_mg_mode.bind(null))
	_modern_grid.add_child(_modern_mg_btn)

	var stop_btn := _make_modern_button("СТОП")
	stop_btn.name = "StopTile"
	stop_btn.tooltip_text = "Стоп: моментально сбросить приказы отряда."
	stop_btn.pressed.connect(_on_stop)
	_modern_grid.add_child(stop_btn)

	_modern_dig_btn = _make_modern_button("ОКОПАТЬСЯ")
	_modern_dig_btn.name = "DigTile"
	_modern_dig_btn.toggle_mode = true
	_modern_dig_btn.tooltip_text = "Окопаться: включить/выключить."
	_modern_dig_btn.pressed.connect(_on_dig_toggled)
	_modern_grid.add_child(_modern_dig_btn)

	# МОРАЛЬ: текстовая плитка СПРИНТА (та же логика, что у кнопки-иконки).
	_modern_sprint_btn = _make_modern_button("СПРИНТ")
	_modern_sprint_btn.name = "SprintTile"
	_modern_sprint_btn.tooltip_text = "Спринт: ускорить отряд по текущему пути (Z)."
	# Контрастный текст поверх зелёной заливки (белый; не перетираем уже заданные).
	if not _modern_sprint_btn.has_theme_color_override("font_color"):
		_modern_sprint_btn.add_theme_color_override("font_color", Color.WHITE)
	if not _modern_sprint_btn.has_theme_color_override("font_focus_color"):
		_modern_sprint_btn.add_theme_color_override("font_focus_color", Color.WHITE)
	if not _modern_sprint_btn.has_theme_color_override("font_hover_color"):
		_modern_sprint_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	# Заливка создаётся ОДИН раз: дочерний ColorRect поверх кнопки, мышь не ловит.
	_modern_sprint_fill = ColorRect.new()
	_modern_sprint_fill.name = "SprintFill"
	_modern_sprint_fill.color = Color(PAL_TEXT.r, PAL_TEXT.g, PAL_TEXT.b, 0.22)
	_modern_sprint_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modern_sprint_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modern_sprint_fill.visible = false
	_modern_sprint_btn.add_child(_modern_sprint_fill)
	_modern_sprint_btn.pressed.connect(_on_sprint)
	_modern_grid.add_child(_modern_sprint_btn)

	# ЭВАКУАЦИЯ: текстовая плитка «ЭВАК» — место есть (сетка 2×N расширяется
	# строкой), поэтому в Modern-режиме кнопка есть, как и в legacy-сетке.
	_modern_evac_btn = _make_modern_button("ЭВАК")
	_modern_evac_btn.name = "EvacTile"
	_modern_evac_btn.tooltip_text = "Эвак: отряд уходит к своему краю карты и покидает поле."
	_modern_evac_btn.pressed.connect(_on_evac)
	_modern_grid.add_child(_modern_evac_btn)

	# СТРОЙ: переключатель «ПЛОТНЫЙ СТРОЙ» ↔ «РАЗОЙТИСЬ». Подпись — label режима
	# из данных отряда через контроллер (в HUD строки режимов не дублируются).
	_modern_formation_btn = _make_modern_button(_formation_mode_text())
	_modern_formation_btn.name = "FormationTile"
	_modern_formation_btn.tooltip_text = "Режим строя: клик — плотный строй / разойтись."
	_modern_formation_btn.pressed.connect(_on_formation_toggle)
	_modern_grid.add_child(_modern_formation_btn)

	# Одна плитка-заглушка: плитка строя заняла место второй (сетка не растёт).
	for i in 1:
		var wip := _make_modern_button("В РАЗРАБОТКЕ")
		wip.name = "WipTile%d" % i
		wip.disabled = true
		_modern_grid.add_child(wip)


## v14 Modern: четыре отдельные панели нижней полосы (y = H−0.20H..H):
## командир 0..0.12W, состав 0.12W..0.42W, оружие 0.42W..0.76W,
## действия 0.76W..W; зазор 4px. Виджеты те же, что в legacy.
func _build_modern_squad_panel() -> void:
	_squad_panel = _make_panel("SquadPanel")
	_squad_panel.anchor_left = 0.0
	_squad_panel.anchor_right = 1.0
	_squad_panel.anchor_top = 0.0
	_squad_panel.anchor_bottom = 1.0
	_squad_panel.offset_left = 0.0
	_squad_panel.offset_right = 0.0
	_squad_panel.offset_top = 0.0
	_squad_panel.offset_bottom = 0.0
	_squad_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_root.add_child(_squad_panel)

	# v16: ОДНА плита на всю ширину — общий фон и один внешний контур.
	# v22: плита РИСУЕТСЯ как раньше, но мышь НЕ перехватывает: она лежит в
	# _squad_panel ПЕРВОЙ, и при STOP могла съедать клики по плиткам бойцов/
	# оружия (их ловят RosterStrip/WeaponsStrip/кнопки). IGNORE — клик проходит
	# насквозь к тем ячейкам, что лежат выше по порядку отрисовки.
	_modern_plate = _make_panel("ModernPlate")
	_modern_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_style := StyleBoxFlat.new()
	plate_style.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	plate_style.border_color = PAL_MAIN
	plate_style.set_border_width_all(1)
	plate_style.set_corner_radius_all(0)
	_modern_plate.add_theme_stylebox_override("panel", plate_style)
	_add_corners(_modern_plate)
	_squad_panel.add_child(_modern_plate)

	# Ячейки-блоки: без собственного фона; внутри каждой — своя рамка (inset 3px),
	# углы и шапка 16px. Между рамками видна плита.
	_left_panel = _make_modern_cell("CommanderCell")
	_squad_panel.add_child(_left_panel)
	_left_body = _make_box_body(_left_panel, 0)
	_set_body_margins(_left_panel, 12, 28, 8, 12)
	_left_body.add_theme_constant_override("separation", int(TITLE_GAP))
	_add_modern_cell_chrome(_left_panel, "КОМАНДИР", true, 8, 4)

	_right_panel = _make_modern_cell("ActionsCell")
	_squad_panel.add_child(_right_panel)
	_right_body = _make_box_body(_right_panel, 0)
	_set_body_margins(_right_panel, 8, 28, 12, 12)
	_right_body.add_theme_constant_override("separation", int(TITLE_GAP))
	_add_modern_cell_chrome(_right_panel, "ДЕЙСТВИЯ", false, 4, 8)

	_roster_row = _make_modern_cell("RosterCell")
	_squad_panel.add_child(_roster_row)
	_roster_margin = _make_row_margin(_roster_row, 0)
	_set_margin_container_pad(_roster_margin, 8, 28, 8, 12)
	_add_modern_cell_chrome(_roster_row, "СОСТАВ", false, 4, 4)

	_weapon_row = _make_modern_cell("WeaponCell")
	_squad_panel.add_child(_weapon_row)
	_weapon_margin = _make_row_margin(_weapon_row, 0)
	_set_margin_container_pad(_weapon_margin, 8, 28, 8, 12)
	_add_modern_cell_chrome(_weapon_row, "ОРУЖИЕ", false, 4, 8)

	# v20: клип-контейнер (без скролла) — сетка плиток всегда влезает в ячейку.
	_weapon_clip = Control.new()
	_weapon_clip.name = "WeaponClip"
	_weapon_clip.clip_contents = true
	_weapon_clip.mouse_filter = Control.MOUSE_FILTER_STOP
	_weapon_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_weapon_margin.add_child(_weapon_clip)

	# Скан-линии: один оверлей на всю плиту (материал общий, ≤8 всего).
	_modern_scan = Control.new()
	_modern_scan.name = "ModernPlateScan"
	_modern_scan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_panel.add_child(_modern_scan)

	_rebuild_squad_content()
	_layout()
	UISkin.add_scanlines(_modern_scan)


## v16: рамка ячейки (одна линия inset 3px) + углы + шапка 16px.
func _add_modern_cell_chrome(
		cell: Panel, caption: String, with_callsign: bool,
		inset_left: float, inset_right: float
	) -> void:
	var frame := ModernCellFrame.new()
	frame.name = "CellFrame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_insets(inset_left, inset_right, 8.0, 8.0)
	cell.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var left := inset_left + 4.0
	var right := -(inset_right + 4.0)
	var header := _label(caption, 12, Color(0.4, 1.0, 0.6, 1.0))
	header.name = "CellHeader"
	header.anchor_left = 0.0
	header.anchor_right = 1.0
	header.offset_left = left
	header.offset_right = right
	header.offset_top = 12.0
	header.offset_bottom = 28.0
	header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.add_child(header)

	if with_callsign:
		_modern_callsign_label = _label("", 12, Color(0.8, 1.0, 0.866667, 1.0))
		_modern_callsign_label.name = "CellCallsign"
		_modern_callsign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_modern_callsign_label.clip_text = true
		_modern_callsign_label.anchor_left = 0.0
		_modern_callsign_label.anchor_right = 1.0
		_modern_callsign_label.offset_left = left
		_modern_callsign_label.offset_right = right
		_modern_callsign_label.offset_top = 12.0
		_modern_callsign_label.offset_bottom = 28.0
		_modern_callsign_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cell.add_child(_modern_callsign_label)


func _set_body_margins(panel: Panel, left: int, top: int, right: int, bottom: int) -> void:
	var margin := panel.get_node_or_null("Margin") as MarginContainer
	if margin != null:
		_set_margin_container_pad(margin, left, top, right, bottom)


func _set_margin_container_pad(margin: MarginContainer, left: int, top: int, right: int, bottom: int) -> void:
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_bottom", bottom)


## v15 Modern: ячейка таблицы без собственной рамки/фона/углов.
func _make_modern_cell(node_name: String) -> Panel:
	var p := _make_panel(node_name)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return p


func _make_row_margin(panel: Panel, pad: int = 0) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.name = "RowMargin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# v11: ячейки встык — без внешних отступов строки (legacy). v14 modern
	# использует небольшой внутренний отступ панели.
	margin.add_theme_constant_override("margin_left", pad)
	margin.add_theme_constant_override("margin_right", pad)
	margin.add_theme_constant_override("margin_top", pad)
	margin.add_theme_constant_override("margin_bottom", pad)
	panel.add_child(margin)
	return margin


func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## Пересобрать левую/правую панели и обе центральные строки из _squad_data.
## Вызывается при старте и при смене выбранного отряда (show_squad_data /
## clear_squad_data). Якоря/размеры — в _layout() (LAYOUT v2).
func _rebuild_squad_content() -> void:
	if _left_body == null:
		return
	_clear_children(_left_body)
	_clear_children(_right_body)
	_clear_children(_weapon_margin)
	_clear_children(_roster_margin)
	_bars.clear()
	_fighter_tiles.clear()
	_weapon_tiles.clear()
	_icon_buttons.clear()
	_morale_state_label = null
	_roster = null
	_weapons_strip = null
	# Юнит-2: _clear_children(_weapon_margin) удаляет узел WeaponClip, но ссылка
	# на него оставалась, и _ensure_weapon_clip() считал её валидной — новый
	# WeaponsStrip попадал в уже удалённый узел и блок оружия становился чёрным
	# при повторном выделении. Сбрасываем ссылку вместе с остальными.
	_weapon_clip = null
	_fire_icon = null
	_stop_icon = null
	_mg_icon = null
	_dig_icon = null
	_mg_mode_btn = null
	_mg_index = -1
	_modern_fire_btn = null
	_modern_mg_btn = null
	_modern_dig_btn = null
	_modern_grid = null
	# МОРАЛЬ: кнопка/плитка спринта сносится вместе с панелью действий.
	_sprint_icon = null
	_modern_sprint_btn = null
	_modern_sprint_fill = null
	# ЭВАКУАЦИЯ: кнопка/плитка «ЭВАК» — там же.
	_evac_icon = null
	_modern_evac_btn = null
	# СТРОЙ: плитка режима строя — там же.
	_modern_formation_btn = null

	_build_commander_content(_left_body, _ui_mode != Settings.UI_MODE_MODERN)
	# Оружие строим до действий: сетке нужен список оружия для слота МГ.
	_build_weapons_row()
	if _ui_mode == Settings.UI_MODE_MODERN:
		_build_modern_actions(_right_body)
		_update_modern_callsign()
	else:
		_build_actions_grid(_right_body)
	# ПАНЕЛЬ СОСТАВА: режим выбирается ДО постройки строки состава (группа
	# отрядов при выделении > 1, иначе — бойцы главного отряда).
	_roster_group_mode = _group_roster_active()
	_build_roster_row()
	_layout()


func _update_modern_callsign() -> void:
	if _modern_callsign_label == null or not is_instance_valid(_modern_callsign_label):
		return
	var callsign := String(_squad_data.get("callsign", ""))
	_modern_callsign_label.text = callsign.to_upper() if callsign != "" else ""


## UI-4: показать данные выбранного отряда в нижней полосе (и показать саму
## полосу). Вызывается контроллером подкреплений при выделении тестового отряда.
## R1: индикатор режима огня берётся ИЗ ДАННЫХ ОТРЯДА («fire_mode»), а не из
## последнего клика игрока; аммо-счётчик подписывается на сигнал отряда.
## PERF: эта функция — ПОЛНАЯ пересборка содержимого, она для СМЕНЫ отряда
## (выделение) и для первого показа полосы. Изменение состояния ТОГО ЖЕ отряда
## (HP, гибель бойца, вкл/выкл бойца) — только update_squad_data().
func show_squad_data(data: Dictionary) -> void:
	_squad_data = data
	_sync_fire_mode_from_data()
	# Смена выделения — подсветка из панели состава больше не актуальна.
	if _reinforcements != null:
		_reinforcements.set_ui_hovered_squad(null)
	_rebuild_squad_content()
	set_squad_selected(true)
	_watch_selected_ammo()


## PERF: обновить полосу ПО МЕСТУ, без удаления и создания узлов. Вызывается на
## каждый signal state_changed — в бою это КАЖДОЕ попадание (apply_damage), то
## есть горячий путь; _rebuild_squad_content() здесь вызывается ТОЛЬКО если
## сменился состав ячеек (другой отряд/бойцы/набор оружия).
## Полная пересборка — show_squad_data() (смена отряда) и первый показ.
func update_squad_data(data: Dictionary) -> void:
	_squad_data = data
	_sync_fire_mode_from_data()
	# СТРОЙ: подпись плитки режима — из данных отряда (как прочие плитки действий).
	_update_formation_tile()
	# ПАНЕЛЬ СОСТАВА: смена ЧИСЛА выделенных отрядов — это уже другая панель
	# (группа плиток-отрядов ↔ плитки бойцов), поэтому пересобираем.
	var group_mode := _group_roster_active()
	if group_mode != _roster_group_mode:
		_rebuild_squad_content()
		return
	if group_mode:
		var tiles: Array = _squad_tiles()
		# Плиток стало меньше (отряд погиб и ушёл из выделения) — пересобираем.
		if tiles.size() != _fighter_tiles.size():
			_rebuild_squad_content()
			return
		_update_squad_tiles(tiles)
		_update_commander_bars()
		_update_commander_tooltip()
		return
	var soldiers: Array = _soldiers()
	# Число ячеек бойцов/оружия прежнее? Если нет — это уже другая панель:
	# пересобираем (смена отряда, смена числа бойцов, подбор оружия).
	if _roster == null or not is_instance_valid(_roster) \
			or _fighter_tiles.size() != soldiers.size() \
			or _weapon_entries_changed():
		_rebuild_squad_content()
		return
	_update_fighter_tiles(soldiers)
	# R1: состояние плиток оружия берём из ТЕХ ЖЕ данных (отряд — источник
	# правды); иначе карточка/плитка затирала бы клик игрока.
	_apply_weapon_enabled_from_data()
	_update_commander_bars()
	_update_commander_tooltip()


## ПАНЕЛЬ СОСТАВА: включён ли режим «группа» — выделено больше одного отряда.
func _group_roster_active() -> bool:
	if _reinforcements == null:
		return false
	return _reinforcements.get_selected_squads().size() > 1


## ПАНЕЛЬ СОСТАВА (режим группы): переписать поля плиток-отрядов НА МЕСТЕ (без
## пересборки узлов) — HP/живые могли измениться попаданием.
func _update_squad_tiles(tiles: Array) -> void:
	if _roster == null or not is_instance_valid(_roster) or tiles.size() != _fighter_tiles.size():
		return
	for i in tiles.size():
		var fresh: Dictionary = tiles[i]
		var f: Dictionary = _fighter_tiles[i]
		f["role"] = String(fresh.get("role", ""))
		f["hp"] = int(fresh.get("hp", 0))
		f["max_hp"] = int(fresh.get("max_hp", 0))
		f["alive"] = bool(fresh.get("alive", true))
		f["alive_count"] = int(fresh.get("alive_count", 0))
		f["squad_max"] = int(fresh.get("squad_max", 0))
		f["morale_label"] = String(fresh.get("morale_label", ""))
	_roster.queue_redraw()


## PERF: переписать поля бойцов в СУЩЕСТВУЮЩИХ словарях. _fighter_tiles и
## RosterStrip.fighters — ОДИН и тот же массив, поэтому ссылку на массив не
## заменяем (иначе плитки перестали бы видеть данные). Один redraw на пачку.
func _update_fighter_tiles(soldiers: Array) -> void:
	for i in soldiers.size():
		var s: Dictionary = soldiers[i]
		var f: Dictionary = _fighter_tiles[i]
		f["role"] = String(s.get("role", "СТРЕЛОК"))
		f["hp"] = int(s.get("hp", 0))
		f["max_hp"] = int(s.get("max_hp", 100))
		f["alive"] = bool(s.get("alive", true))
		f["enabled"] = bool(s.get("enabled", true))
	if _roster != null and is_instance_valid(_roster):
		_roster.queue_redraw()


## PERF: обновить ТОЛЬКО значения шкал командира (узлы Bar не пересоздаются).
## Правила значений — те же, что в полной сборке (_commander_bar_data).
func _update_commander_bars() -> void:
	if _bars.is_empty():
		return
	var bar_data := _commander_bar_data()
	for i in mini(_bars.size(), bar_data.size()):
		var bar = _bars[i]
		if bar == null or not is_instance_valid(bar):
			continue
		var entry: Array = bar_data[i]
		bar.value = float(entry[1])
		bar.readout = String(entry[2])
		bar.queue_redraw()
	# МОРАЛЬ: подпись состояния рядом со шкалой (НОРМА / ПРИЖАТ / ОТСТУПАЕТ).
	if _morale_state_label != null and is_instance_valid(_morale_state_label):
		_morale_state_label.text = String(_squad_data.get("morale_label", ""))


## PERF: обновить tooltip портрета — HP командира меняется от попаданий.
func _update_commander_tooltip() -> void:
	if _portrait == null or not is_instance_valid(_portrait):
		return
	var tip := _commander_tooltip()
	if tip != "":
		_portrait.tooltip_text = tip


## PERF: изменился бы набор блоков оружия при полной сборке? Сравниваем id
## блоков, которые построит _build_weapons_row по ТЕКУЩИМ данным, с уже
## построенными ячейками: при подборе/смене оружия строку надо пересобрать.
func _weapon_entries_changed() -> bool:
	var entries := WeaponDisplay.for_squad(_weapon_ids())
	if entries.size() != _weapon_tiles.size():
		return true
	for i in entries.size():
		if String(entries[i]["id"]) != String(_weapon_tiles[i].get("id", "")):
			return true
	return false


## R1: синхронизировать индикатор режима огня с режимом отряда.
## HUD-индексы: 0 HOLD / 1 RETURN / 2 FIRE_AT_WILL (FIRE_MODES, дефолт 2).
func _sync_fire_mode_from_data() -> void:
	var mode := 2
	if _squad_data.has("fire_mode"):
		mode = clampi(int(_squad_data.get("fire_mode", 2)), 0, 2)
	_fire_mode_index = mode


## UI-4: снять выделение. Если включён CINDER_FAKE_SQUAD — вернуть мок-отряд,
## иначе полоса скрывается (README §5.2: нет выбранного отряда — нет полосы).
func clear_squad_data() -> void:
	_squad_data = MOCK_SQUAD.duplicate(true) if DevFlags.fake_squad() else {}
	# ПАНЕЛЬ СОСТАВА: без выделения режим группы выключен (мок-отряд — бойцы).
	_roster_group_mode = false
	if _reinforcements != null:
		_reinforcements.set_ui_hovered_squad(null)
	# R1: у мока режим огня есть всегда — индикатор не должен ломаться.
	if not _squad_data.is_empty() and not _squad_data.has("fire_mode"):
		_squad_data["fire_mode"] = 2
	_sync_fire_mode_from_data()
	_rebuild_squad_content()
	set_squad_selected(DevFlags.fake_squad())


# ============================================================================
# R1: СИНХРОНИЗАЦИЯ СЧЁТЧИКА БК (сигнал ammo_changed, троттлинг ~4 Гц)
# ============================================================================

## Подписаться на ammo_changed выбранного отряда (один раз на отряд).
func _watch_selected_ammo() -> void:
	if _reinforcements == null:
		return
	var squad := _reinforcements.get_selected_squad()
	if squad == null or _ammo_watch.has(squad):
		return
	if not squad.ammo_changed.is_connected(_on_ammo_changed):
		squad.ammo_changed.connect(_on_ammo_changed)
	_ammo_watch.append(squad)


## Отряд потратил патрон — помечаем счётчик к обновлению (не перестраиваем панель).
func _on_ammo_changed() -> void:
	_ammo_dirty = true


## Стадия 2: отряд удалён/уничтожен — снять подписку и забыть ссылку, чтобы
## список _ammo_watch не держал удалённый узел.
func unwatch_squad(squad: InfantrySquad) -> void:
	if squad == null:
		return
	if is_instance_valid(squad) and squad.ammo_changed.is_connected(_on_ammo_changed):
		squad.ammo_changed.disconnect(_on_ammo_changed)
	_ammo_watch.erase(squad)


## Троттлинг: не чаще ~4 Гц обновляем ТОЛЬКО текст БК (без пересборки панели).
## ПУЛЕМЁТ: та же частота, но независимо от ammo_changed — лента/перезарядка
## меняются каждый тик, поэтому плитку MG перечитываем из get_ui_data() отряда.
func _tick_ammo_refresh(delta: float) -> void:
	_prune_ammo_watch()
	# ПУЛЕМЁТ: во время перезарядки reload_progress меняется каждый кадр — данные
	# плитки MG перечитываем БЕЗ троттлинга (плавность даёт анимация WeaponsStrip).
	var mg: Dictionary = _mg_tile()
	if not mg.is_empty() and bool(mg.get("reloading", false)):
		_refresh_mg_tile_from_squad()
	_ammo_timer += delta
	if _ammo_timer < 0.25:
		return
	_ammo_timer = 0.0
	_refresh_mg_tile_from_squad()
	# МОРАЛЬ: доступность кнопки/плитки спринта и остаток в подсказке (~4 Гц).
	_tick_sprint_button()
	# РОСТЕР: кнопки вызова — disabled, когда у стороны не осталось невызванных
	# отрядов (~4 Гц, тот же троттлинг).
	_tick_deploy_buttons()
	# МОРАЛЬ: шкала морали и подпись состояния меняются от боя — обновляем их тем
	# же троттлингом, если выделен отряд (не пересобираем панель).
	_refresh_morale_from_squad()
	# R1: enabled плиток оружия — из отряда (иначе клик «слетал» при обновлении
	# панели: карточка/данные возвращали плитку во «включено»).
	_sync_weapon_enabled_from_squad()
	# РПГ-7: подсказка плитки — выбранная ракета и остатки (~4 Гц, до проверки
	# _ammo_dirty: выбор ракеты не шлёт ammo_changed).
	_refresh_rocket_tooltips()
	if not _ammo_dirty:
		return
	_ammo_dirty = false
	if _reinforcements == null or _squad_data.is_empty():
		return
	var squad := _reinforcements.get_selected_squad()
	# Стадия 2: панель не обновляем для удалённого/погибшего отряда.
	if squad == null or not is_instance_valid(squad) or not squad.has_alive_soldiers():
		return
	var pool := squad.get_ammo_pool()
	for w in _weapon_tiles:
		if String(w.get("kind", "")) == WeaponDisplay.MG_KIND:
			continue
		# ОРУЖИЕ С ЛИЧНЫМ БК: у плитки свой счётчик — остаток берётся у отряда
		# по id оружия; остальным не-MG плиткам — общий пул, как раньше.
		if bool(w.get("own_ammo", false)):
			w["ammo_total"] = squad.get_own_ammo(String(w.get("id", "")))
		else:
			w["ammo_total"] = pool
	if _weapons_strip != null and is_instance_valid(_weapons_strip):
		_weapons_strip.refresh()


## МОРАЛЬ: перечитать ТЕКУЩУЮ мораль и состояние выделенного отряда (шкала,
## число очков, подпись) без пересборки панели. Частота — общий троттлинг 4 Гц.
func _refresh_morale_from_squad() -> void:
	if _reinforcements == null or _squad_data.is_empty():
		return
	var squad := _reinforcements.get_selected_squad()
	if squad == null or not is_instance_valid(squad):
		return
	var data: Dictionary = squad.get_ui_data()
	for key in ["morale", "morale_points", "morale_max", "morale_state", "morale_label"]:
		if data.has(key):
			_squad_data[key] = data[key]
	_update_commander_bars()
	if _roster_group_mode:
		_update_squad_tiles(_squad_tiles())


## Стадия 2: выкинуть из _ammo_watch недействительные/погибшие отряды
## (сигнал удалённого узла больше не должен нас будить).
func _prune_ammo_watch() -> void:
	for index in range(_ammo_watch.size() - 1, -1, -1):
		var squad := _ammo_watch[index]
		if squad == null or not is_instance_valid(squad) or not squad.has_alive_soldiers():
			if squad != null and is_instance_valid(squad) \
					and squad.ammo_changed.is_connected(_on_ammo_changed):
				squad.ammo_changed.disconnect(_on_ammo_changed)
			_ammo_watch.remove_at(index)


## Бойцы мок-отряда (пустой массив без флага).
func _soldiers() -> Array:
	var list = _squad_data.get("soldiers", [])
	if list is Array:
		return list
	return []


## Центр-низ: строка состава. Один RosterStrip рисует все плитки за один
## проход (1 CanvasItem) и сам делает hit-test; ширина плитки =
## (внутр.ширина - зазоры)/N по шаблону отряда, высота = внутр. высота строки.
## ПАНЕЛЬ СОСТАВА: два режима — БОЙЦЫ главного отряда выделения (один отряд) и
## ОТРЯДЫ группы (выделено больше одного). Режим — _roster_group_mode.
func _build_roster_row() -> void:
	_roster = RosterStrip.new()
	_roster.name = "RosterStrip"
	_roster.mouse_filter = Control.MOUSE_FILTER_STOP
	_roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster.custom_minimum_size = Vector2(120.0, 40.0)
	var fighters: Array = _squad_tiles() if _roster_group_mode else _fighter_entries()
	_roster.fighters = fighters
	_roster.fighter_clicked.connect(_on_fighter_clicked)
	# ПОДСВЕТКА (обе стороны): наведение на плитку-отряд подсвечивает отряд в игре.
	_roster.squad_hovered.connect(_on_roster_squad_hovered)
	_roster_margin.add_child(_roster)
	_fighter_tiles = fighters


## Плитки БОЙЦОВ главного отряда выделения (прежний режим панели состава).
func _fighter_entries() -> Array:
	var fighters: Array = []
	for s in _soldiers():
		fighters.append({
			"role": String(s.get("role", "СТРЕЛОК")),
			"hp": int(s.get("hp", 0)),
			"max_hp": int(s.get("max_hp", 100)),
			"alive": bool(s.get("alive", true)),
			"enabled": bool(s.get("enabled", true)),
		})
	return fighters


## Плитки-ОТРЯДЫ группы (выделено > 1): позывной + доля HP отряда. Источник —
## контроллер (get_selected_squads_summary), HUD в отряды сам не лезет.
## Число живых бойцов показывается в tooltip плитки (см. RosterStrip).
func _squad_tiles() -> Array:
	var tiles: Array = []
	if _reinforcements == null:
		return tiles
	var summary: Array = _reinforcements.get_selected_squads_summary()
	for index in range(summary.size()):
		var s: Dictionary = summary[index]
		var alive := int(s.get("alive", 0)) > 0
		tiles.append({
			"role": String(s.get("callsign", "")),
			"hp": int(s.get("hp_total", 0)),
			"max_hp": int(s.get("hp_max", 0)),
			"alive": alive,
			"enabled": true,
			"is_squad": true,
			"squad_index": index,
			"alive_count": int(s.get("alive", 0)),
			"squad_max": int(s.get("max", 0)),
			# МОРАЛЬ: состояние отряда той же подписью, что и в панели командира.
			"morale_label": String(s.get("morale_label", "")),
		})
	return tiles


## id оружия для строки оружия: оружие КАЖДОГО бойца (погибшие тоже — строка
## остаётся, как и раньше) + id из записей БК данных отряда. ОДИН расчёт на
## полную сборку (_build_weapons_row) и на проверку в update_squad_data.
func _weapon_ids() -> Array:
	var ids: Array = []
	for s in _soldiers():
		ids.append(String(s.get("weapon", "")))
	for w in _squad_data.get("weapons", []):
		if w is Dictionary:
			ids.append(String(w.get("id", "")))
	return ids


## Центр-верх: строка оружия. Боксы фиксированной ширины (WEAPON_BOX_W),
## слева направо, SG-71 первым; высота = внутр. высота строки.
## Состав — id оружия бойцов + записи БК; WeaponDisplay.for_squad() ставит
## базовое (SG-71) первым и схлопывает MG в один блок. Счётчик БК — внутри.
func _build_weapons_row() -> void:
	_weapons_strip = WeaponsStrip.new()
	_weapons_strip.name = "WeaponsStrip"
	_weapons_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	_weapons_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapons_strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_weapons_strip.custom_minimum_size = Vector2(120.0, 40.0)
	_weapons_strip.block_width = WEAPON_BOX_W
	_weapons_strip.art_cropped = _ui_mode == Settings.UI_MODE_MODERN
	_weapons_strip.weapon_clicked.connect(_on_weapon_clicked)
	_weapons_strip.weapon_right_clicked.connect(_on_weapon_right_clicked)

	var ids: Array = _weapon_ids()
	var state_by_id := {}
	for w in _squad_data.get("weapons", []):
		if w is Dictionary:
			state_by_id[String(w.get("id", ""))] = w
	var entries := WeaponDisplay.for_squad(ids)
	var weapons: Array = []
	for entry in entries:
		var st: Dictionary = state_by_id.get(String(entry["id"]), {})
		var data := {
			"id": String(entry["id"]),
			# Суффикс «(placeholder)» — служебный; в узком боксе показываем
			# короткое имя (полное остаётся в tooltip-данных оружия).
			"name": String(entry["name"]).replace(" (placeholder)", ""),
			"kind": String(entry["kind"]),
			# ЕДИНЫЙ ИСТОЧНИК ПРАВДЫ — отряд: карточка оружия может лишь
			# ВЫКЛЮЧИТЬ плитку (enabled=false в данных), включённость типа даёт
			# состояние отряда ("enabled" записи get_ui_data).
			"enabled": bool(entry["enabled"]) and bool(st.get("enabled", true)),
			"ammo_max": WeaponDisplay.capacity(entry),
			"ammo_total": 0,
			"in_belt": 0,
			"spare": 0,
			"mode": "",
			"reloading": false,
			"reload_progress": 0.0,
			# ОРУЖИЕ С ЛИЧНЫМ БК (own_ammo карточки): своя плитка со своим
			# счётчиком — при обновлении БК берём остаток у ОТРЯДА по id оружия,
			# а не общий пул винтовок.
			"own_ammo": bool(st.get("own_ammo", false)),
		}
		if data["kind"] == WeaponDisplay.MG_KIND:
			var belt := int(entry["belt_capacity"])
			var reserve := belt * int(entry["spare_belts"])
			data["in_belt"] = int(st.get("in_belt", belt))
			data["spare"] = int(st.get("spare", reserve))
			data["ammo_total"] = int(data["in_belt"]) + int(data["spare"])
			# Заливка MG = «в ленте из запаса»: 250 из 500 → 50% (ТЗ §5.3).
			data["ammo_max"] = maxi(int(data["spare"]), 1)
			data["mode"] = String(st.get("mode", entry["default_fire_mode"]))
			if data["mode"] == "":
				data["mode"] = "long"
		else:
			# ЧИСТКА ДАННЫХ: у НЕ-MG вида и максимум, и остаток БК приходят из
			# данных отряда (get_ui_data: ammo_max — расчёт отряда из карточки
			# оружия, ammo = живой остаток пула). Поля ammo_pool в карточке
			# оружия больше нет.
			data["ammo_max"] = int(st.get("ammo_max", 0))
			data["ammo_total"] = int(st.get("ammo", 0))
		weapons.append(data)
	_weapons_strip.weapons = weapons
	if _ui_mode == Settings.UI_MODE_MODERN:
		_ensure_weapon_clip()
		if _weapon_clip != null:
			_weapon_clip.add_child(_weapons_strip)
	else:
		_weapon_margin.add_child(_weapons_strip)
	_weapon_tiles = weapons
	# Плавность БК: у нового WeaponsStrip словари показа пустые — цели берутся
	# сразу, без анимации с нуля.
	if _weapons_strip != null and is_instance_valid(_weapons_strip):
		_weapons_strip._sync_anim_targets()


## v19: клип-контейнер пересоздаётся после очистки _weapon_margin при rebuild.
func _ensure_weapon_clip() -> void:
	if _weapon_margin == null:
		return
	if _weapon_clip != null and is_instance_valid(_weapon_clip):
		return
	_weapon_clip = Control.new()
	_weapon_clip.name = "WeaponClip"
	_weapon_clip.clip_contents = true
	_weapon_clip.mouse_filter = Control.MOUSE_FILTER_STOP
	_weapon_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_weapon_margin.add_child(_weapon_clip)


## README §5.2: нижняя полоса показывается ТОЛЬКО при выбранном отряде.
## UI-3: мок-отряд включается только dev-флагом CINDER_FAKE_SQUAD (дефолт OFF).
## UI-4: реальный выбор отряда по-прежнему не реализован; полоса показывает
## данные тестового отряда, поставленного кнопкой «ВЫЗОВ ПОДКРЕПЛЕНИЙ».
func set_squad_selected(selected: bool) -> void:
	_squad_selected = selected
	if _squad_panel != null:
		_squad_panel.visible = selected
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
	var h := vp.y

	if _ui_mode == Settings.UI_MODE_MODERN:
		_layout_modern(vp)
		_layout_top_panels(vp, h * 0.22)
		return

	# LAYOUT v4: GAP=0, боковые панели 17%W с высотой по контенту (низ=H),
	# центр — ОДНА панель (оружие/состав) через линию 1px.
	var side_w := vp.x * SIDE_W_RATIO
	var inner_w := side_w - PANEL_PAD * 2.0
	var bars_w := BAR_W * 3.0 + BAR_GAP * 2.0
	_portrait_side = clampf(
		minf(minf(side_w * PORTRAIT_W_RATIO, PORTRAIT_MAX), inner_w - bars_w - 4.0),
		32.0, PORTRAIT_MAX
	)
	_left_h = PANEL_PAD + TITLE_H + TITLE_GAP + _portrait_side + PANEL_PAD
	# Центр опускаем до высоты панели командира: верхние кромки совпадают,
	# строки оружия/состава делят эту высоту пополам (минус линия 1px).
	var base_strip := clampf(h * STRIP_H_RATIO, STRIP_H_MIN, STRIP_H_MAX)
	var prev_center_h := 2.0 * base_strip + ROW_LINE_H
	_center_h = _left_h
	_weapon_h = _center_h * 0.5
	_roster_h = _center_h - _weapon_h
	# v5: сетка действий растягивается на ВЕСЬ внутренний rect панели:
	# cell = (side_w - 2*margin - 5*gap)/6, высота панели = по сетке.
	var delta := maxf(prev_center_h - _center_h, 0.0)
	_socket_cell = maxf(
		(side_w - PANEL_PAD * 2.0 - float(SOCKET_COLS - 1) * SOCKET_GAP)
		/ float(SOCKET_COLS),
		8.0
	)
	var grid_side := float(SOCKET_COLS) * _socket_cell + float(SOCKET_COLS - 1) * SOCKET_GAP
	_right_h = PANEL_PAD + TITLE_H + TITLE_GAP + grid_side + PANEL_PAD
	_icon_side = clampf(2.0 * _socket_cell + SOCKET_GAP, 24.0, 140.0)
	# Опорная высота правой панели ДО v5 (нужна только для /1.5 карты).
	var map_ref_right_h := maxf(_right_h - delta, 0.0)
	if _left_panel != null:
		_left_panel.position = Vector2(0.0, h - _left_h)
		_left_panel.size = Vector2(side_w, _left_h)
	if _right_panel != null:
		_right_panel.position = Vector2(vp.x - side_w, h - _right_h)
		_right_panel.size = Vector2(side_w, _right_h)
	var center_x := side_w
	var center_w := maxf(vp.x - side_w * 2.0, 120.0)
	var center_y := h - _center_h
	if _center_panel != null:
		_center_panel.position = Vector2(center_x, center_y)
		_center_panel.size = Vector2(center_w, _center_h)
	if _weapon_row != null:
		# v8: ширина строки оружия — по контенту (боксы + зазоры + отступы),
		# слева; правее прозрачно (мир виден, фона/рамки нет). Нет оружия —
		# строки нет вообще (никаких пустых рамок-плейсхолдеров).
		var weapon_count := _weapon_tiles.size()
		var content_w := (
			float(weapon_count) * WEAPON_BOX_W
			+ float(maxi(weapon_count - 1, 0)) * 1.0
		)
		content_w = clampf(content_w, 8.0, center_w)
		_weapon_row.visible = weapon_count > 0
		_weapon_row.position = Vector2(center_x, center_y)
		_weapon_row.size = Vector2(content_w, _weapon_h)
	if _roster_row != null:
		_roster_row.position = Vector2(center_x, center_y + _weapon_h)
		_roster_row.size = Vector2(center_w, _roster_h)
	# v12: фон только у командира/ростера/действий. Оружейная строка не
	# затемняется справа от последнего бокса: там должен быть чистый мир.
	if _backdrop_rects.size() == 3:
		var right_top := h - _right_h
		var right_left := vp.x - side_w
		var weapon_end := center_x + (
			_weapon_row.size.x if (_weapon_row != null and _weapon_row.visible) else 0.0
		)
		weapon_end = clampf(weapon_end, center_x, right_left)
		var roster_y := center_y + _weapon_h
		# командир: левая зона до низа;
		_backdrop_rects[0].position = Vector2(0.0, center_y)
		_backdrop_rects[0].size = Vector2(center_x, h - center_y)
		# ростер: с верха ростера до низа на всю ширину;
		_backdrop_rects[1].position = Vector2(center_x, roster_y)
		_backdrop_rects[1].size = Vector2(vp.x - center_x, h - roster_y)
		# действия: башня от верха действий до верха ростера;
		_backdrop_rects[2].position = Vector2(right_left, right_top)
		_backdrop_rects[2].size = Vector2(side_w, maxf(roster_y - right_top, 0.0))
		if _monolith_frame != null:
			_monolith_frame.position = Vector2.ZERO
			_monolith_frame.size = vp
			_monolith_frame.set_geometry(
				center_y, right_top, right_left, h, center_x, roster_y, weapon_end, vp.x
			)
		# Скан-линии только над зонами с фоном (мир справа от боксов — чистый).
		if _bar_overlay != null:
			_bar_overlay.position = Vector2(0.0, center_y)
			_bar_overlay.size = Vector2(weapon_end, h - center_y)
		if _roster_scan != null:
			_roster_scan.position = Vector2(weapon_end, roster_y)
			_roster_scan.size = Vector2(vp.x - weapon_end, h - roster_y)
		if _tower_overlay != null:
			_tower_overlay.position = Vector2(right_left, right_top)
			_tower_overlay.size = Vector2(side_w, maxf(roster_y - right_top, 0.0))
	_apply_layout_metrics()

	# Верх-лево/верх-право: карта и кнопка вызова (общие для обоих режимов).
	_layout_top_panels(vp, maxf(maxf(_left_h, _center_h), map_ref_right_h))


## v14 Modern: четыре отдельные панели на нижней полосе H−0.20H..H с зазором
## 4px. Доли: командир 0..0.12W, состав 0.12..0.42W, оружие 0.42..0.76W,
## действия 0.76..1.0W. Виджеты — те же, что в legacy.
func _layout_modern(vp: Vector2) -> void:
	var h := vp.y
	var strip_h := h * 0.26
	var y := h - strip_h
	var width := vp.x

	# v15: без зазоров; ячейки точно по долям ширины.
	var x_roster := width * 0.12
	var x_weapon := width * 0.42
	var x_actions := width * 0.76
	var cmd_w := x_roster
	var roster_w := x_weapon - x_roster
	var weapon_w := x_actions - x_weapon
	var actions_w := width - x_actions

	_left_h = strip_h
	_center_h = strip_h
	_right_h = strip_h
	_weapon_h = strip_h
	_roster_h = strip_h

	var inner_w := cmd_w - PANEL_PAD * 2.0
	var bars_w := BAR_W * 3.0 + BAR_GAP * 2.0
	var inner_h := strip_h - 30.0  # 3px рамка + 16px шапка + 4px + нижний отступ
	_portrait_side = clampf(
		minf(minf(cmd_w * PORTRAIT_W_RATIO, PORTRAIT_MAX), minf(inner_w - bars_w - 4.0, inner_h)),
		24.0,
		PORTRAIT_MAX
	)

	if _modern_plate != null:
		_modern_plate.position = Vector2(0.0, y)
		_modern_plate.size = Vector2(width, strip_h)
	if _left_panel != null:
		_left_panel.position = Vector2(0.0, y)
		_left_panel.size = Vector2(cmd_w, strip_h)
	if _roster_row != null:
		_roster_row.position = Vector2(x_roster, y)
		_roster_row.size = Vector2(roster_w, strip_h)
	if _weapon_row != null:
		_weapon_row.position = Vector2(x_weapon, y)
		_weapon_row.size = Vector2(weapon_w, strip_h)
	if _right_panel != null:
		_right_panel.position = Vector2(x_actions, y)
		_right_panel.size = Vector2(actions_w, strip_h)

	if _weapons_strip != null:
		# v20: сетка плиток, без скролла и без хвоста справа.
		_weapons_strip.block_width = WEAPON_BOX_W
		var n := _weapon_tiles.size()
		var inner_w2 := maxf(weapon_w - 16.0, 40.0)
		var inner_h2 := maxf(strip_h - 40.0, 20.0)
		var grid := _modern_weapon_tiles(n, inner_w2, inner_h2)
		_weapons_strip.tile_rects = grid["rects"]
		_weapons_strip.sep_rects = grid["seps"]
		if _weapon_clip != null and _weapons_strip.get_parent() == _weapon_clip:
			_weapons_strip.position = Vector2.ZERO
		_weapons_strip.size = Vector2(inner_w2, inner_h2)
		_weapons_strip.refresh()

	if _modern_scan != null:
		_modern_scan.position = Vector2(0.0, y)
		_modern_scan.size = Vector2(width, strip_h)

	_apply_layout_metrics()

	# v18: командир — контент заполняет всю высоту после шапки. Портрет слева
	# высотой Hc−12 (ширина ограничена ячейкой, пропорция 0.8), справа три
	# вертикальные шкалы высотой Hc−36; низ портрета и процентов — на одной линии.
	if _left_panel != null and _portrait != null:
		var cell_h := _left_panel.size.y
		var hc := cell_h - 28.0 - 12.0
		var portrait_h := maxf(hc - 4.0, 24.0)
		var available_w := _left_panel.size.x - 12.0 - 8.0
		var portrait_w := minf(0.8 * portrait_h, maxf(available_w - bars_w - 4.0, 24.0))
		_portrait.custom_minimum_size = Vector2(portrait_w, portrait_h)
		_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var row := _portrait.get_parent() as HBoxContainer
		if row != null:
			row.custom_minimum_size = Vector2(0.0, hc)
			row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if _bars_box != null:
			_bars_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
			for bar in _bars:
				bar.modern_mode = true
				bar.modern_h = hc
				bar.readout_offset = 4.0
				bar.custom_minimum_size = Vector2(BAR_W, hc)
				bar.size_flags_vertical = Control.SIZE_FILL


## Верхние панели (карта/вызов) — общие для legacy и modern. bottom_ref —
## высота нижней полосы, выше которой карта должна помещаться.
func _layout_top_panels(vp: Vector2, bottom_ref: float) -> void:
	var h := vp.y
	var s := MAP_SCALE
	var ref_bottom := bottom_ref
	var ref_top_h := maxf(h - ref_bottom - h * 0.20 - MARGIN * 2.0, 120.0)
	var ref_mm := clampf(ref_top_h - 98.0, 96.0, 256.0)
	var mm := ref_mm * s
	_top_left.position = Vector2(MARGIN, MARGIN)
	_top_left.size = Vector2(mm + 24.0 * s, mm + 98.0 * s + 6.0)
	_map_title.position = Vector2(12.0 * s, 8.0 * s)
	_minimap.position = Vector2(12.0 * s, 26.0 * s)
	_minimap.size = Vector2(mm, mm)
	_minimap_tint.position = _minimap.position
	_minimap_tint.size = _minimap.size
	_minimap_frame.position = _minimap.position
	_minimap_frame.size = _minimap.size
	_minimap_marker.size = Vector2(8.0, 8.0) * s
	_minimap_buttons.position = Vector2(12.0 * s, (26.0 + ref_mm + 8.0) * s)
	_minimap_buttons.size = Vector2(mm, 26.0 * s)
	# Шрифты ≥10px: строки не масштабируем ниже высоты шрифта, иначе наложение.
	var labels_y := (26.0 + ref_mm + 8.0) * s + 18.0 + 5.0
	_map_label.position = Vector2(12.0 * s, labels_y)
	_map_label.size = Vector2(mm, 12.0)
	_readout_label.position = Vector2(12.0 * s, labels_y + 12.0)
	_readout_label.size = Vector2(mm, 12.0)

	# Верх-право: кнопки «ВЫЗОВ ПОДКРЕПЛЕНИЙ» и «ВЫЗОВ ВРАГА» + подсказка режима.
	if _top_right != null:
		var tr_w := clampf(vp.x * 0.22, 230.0, 300.0)
		var row_h := 26.0
		var tr_h := row_h * 2.0 + 34.0 + (16.0 if _placement_active else 0.0)
		_top_right.position = Vector2(vp.x - MARGIN - tr_w, MARGIN)
		_top_right.size = Vector2(tr_w, tr_h)
		if _reinforce_btn != null:
			_reinforce_btn.position = Vector2(8.0, 6.0)
			_reinforce_btn.size = Vector2(tr_w - 16.0, row_h)
		if _enemy_btn != null:
			_enemy_btn.position = Vector2(8.0, 6.0 + row_h + 4.0)
			_enemy_btn.size = Vector2(tr_w - 16.0, row_h)
		if _hint_label != null:
			_hint_label.position = Vector2(8.0, 6.0 + row_h * 2.0 + 8.0)
			_hint_label.size = Vector2(tr_w - 16.0, 14.0)


## Применить метрики LAYOUT v2 к уже созданным контролам (портрет, шкалы,
## иконки). Вызывается из _layout() и после пересборки содержимого.
func _apply_layout_metrics() -> void:
	if _portrait != null:
		_portrait.custom_minimum_size = Vector2(_portrait_side, _portrait_side)
	for bar in _bars:
		bar.custom_minimum_size = Vector2(BAR_W, _portrait_side)
	if _socket_grid != null:
		_socket_grid.custom_minimum_size = Vector2(
			float(SOCKET_COLS) * _socket_cell + float(SOCKET_COLS - 1) * SOCKET_GAP,
			float(SOCKET_ROWS) * _socket_cell + float(SOCKET_ROWS - 1) * SOCKET_GAP
		)
		_socket_grid.configure(SOCKET_COLS, SOCKET_ROWS, _socket_cell, SOCKET_GAP)
		_socket_grid.layout_items(_icon_side)


# ============================================================================
# ДЕЙСТВИЯ (WIP-заглушки: меняют только визуальное состояние; геймплей позже)
# ============================================================================

func _on_fire_mode(index: int) -> void:
	# R1: кнопки режимов РЕАЛЬНО переключают режим выбранного отряда (через
	# контроллер подкреплений). Нет выбранного отряда — только визуал кнопки.
	if _reinforcements != null and _reinforcements.set_selected_fire_mode(index):
		print("[R1] режим огня отряда: %s" % FIRE_MODES[clampi(index, 0, 2)])
	else:
		print("[UI-3] режим огня: %s (отряд не выбран — только индикатор)" % FIRE_MODES[index])


## Юнит-1: СТОП — сброс пути, очереди и забега ВЫБРАННОГО отряда.
## Кнопка одна, логику исполняет отряд через контроллер подкреплений.
func _on_stop() -> void:
	if _reinforcements == null or not _reinforcements.stop_selected():
		print("[UI-3] СТОП: отряд не выбран — останавливать нечего")
		return
	print("[UI-3] СТОП: приказы движения выбранного отряда сброшены")


func _on_dig_in() -> void:
	print("[UI-3] ОКОПАТЬСЯ: отряд окапывается (WIP)")


## МОРАЛЬ: СПРИНТ — ускорение ВСЕЙ выделенной группы своих отрядов (как СТОП).
## Доступность и остаток считает контроллер/отряд (нужен путь либо отступление);
## во время спринта и паузы кнопка и клавиша неактивны.
func _on_sprint() -> void:
	if _reinforcements == null or not _reinforcements.sprint_selected():
		print("[МОРАЛЬ] СПРИНТ недоступен: нет выделенного своего отряда с путём")
		return
	print("[МОРАЛЬ] СПРИНТ отдан выделенным отрядам")


## ЭВАКУАЦИЯ: ЭВАК — уход ВСЕЙ выделенной группы своих отрядов к своему краю
## карты (как СТОП и СПРИНТ). Нет выделенного своего отряда — сообщение в лог.
func _on_evac() -> void:
	if _reinforcements == null or not _reinforcements.start_evacuation_selected():
		print("[МОРАЛЬ] ЭВАК: нет выделенного своего отряда — эвакуировать некого")
		return
	print("[МОРАЛЬ] ЭВАК отдан выделенным отрядам")


## СТРОЙ: плитка «ПЛОТНЫЙ СТРОЙ»/«РАЗОЙТИСЬ» — переключить режим ВСЕЙ выделенной
## группы своих отрядов (как СТОП/СПРИНТ/ЭВАК). Логику исполняет контроллер,
## HUD только перечитывает подпись из данных.
func _on_formation_toggle() -> void:
	var applied := false
	if _reinforcements != null:
		applied = _reinforcements.toggle_selected_formation_mode()
	if not applied:
		print("[UI-3] СТРОЙ: нет выделенного своего отряда — режим менять не у кого")
		return
	_update_formation_tile()
	print("[UI-3] СТРОЙ: режим выбранного отряда — %s" % _formation_mode_text())


## МОРАЛЬ: раз в ~4 Гц обновить доступность кнопки/плитки спринта и остаток в
## подсказке. Кнопка Modern-режима НИКОГДА не disabled (клик отклоняет
## контроллер): состояние показывает заливка — ready (обычная кнопка), running
## (убывающая слева направо зелёная заливка), cooldown (тусклая кнопка и
## растущая справа налево заливка). В тултипе — остаток.
func _tick_sprint_button() -> void:
	if _reinforcements == null:
		return
	var state: Dictionary = _reinforcements.get_sprint_state()
	var available := bool(state.get("available", false))
	var running := bool(state.get("running", false))
	var cooldown := float(state.get("cooldown", 0.0))
	var seconds := float(state.get("time_left", 0.0)) if running else cooldown
	var enabled := available and not running and cooldown <= 0.0
	if _sprint_icon != null and is_instance_valid(_sprint_icon):
		_sprint_icon.enabled = enabled
		_sprint_icon.sprint_seconds = seconds
	if _modern_sprint_btn != null and is_instance_valid(_modern_sprint_btn):
		_modern_sprint_btn.disabled = false
		_modern_sprint_btn.tooltip_text = (
			"Спринт: осталось %.1f с." % seconds if seconds > 0.0
			else "Спринт: ускорить отряд по текущему пути (Z).")
		_update_modern_sprint_fill(state, running, cooldown)


## Заливка/цвет плитки СПРИНТА по состоянию контроллера. Длительности и паузы —
## из state либо из карточки выбранного отряда; недоступны — 10 с и 30 с.
func _update_modern_sprint_fill(state: Dictionary, running: bool, cooldown: float) -> void:
	var fill := _modern_sprint_fill
	if _modern_sprint_btn == null or not is_instance_valid(_modern_sprint_btn):
		return
	if fill == null or not is_instance_valid(fill):
		return
	var squad: InfantrySquad = null
	if _reinforcements != null:
		squad = _reinforcements.get_selected_squad()
	var squad_def: Dictionary = {}
	if squad != null and is_instance_valid(squad) and squad.squad_def is Dictionary:
		squad_def = squad.squad_def
	var duration := float(state.get("duration", 0.0))
	if duration <= 0.0:
		duration = float(squad_def.get("sprint_duration_s", 10.0))
	if duration <= 0.0:
		duration = 10.0
	var cooldown_max := float(state.get("cooldown_max", 0.0))
	if cooldown_max <= 0.0:
		cooldown_max = float(squad_def.get("sprint_cooldown_s", 30.0))
	if cooldown_max <= 0.0:
		cooldown_max = 30.0
	if running:
		# Заливка убывает СЛЕВА НАПРАВО: остаток = time_left / duration, правый
		# край закреплён, левый уходит вправо.
		var fraction := clampf(float(state.get("time_left", 0.0)) / duration, 0.0, 1.0)
		fill.visible = true
		fill.anchor_left = 1.0 - fraction
		fill.anchor_right = 1.0
		_modern_sprint_btn.modulate = Color.WHITE
	elif cooldown > 0.0:
		# Заливка растёт СПРАВА НАЛЕВО: доля = 1 − cooldown / cooldown_max.
		var fraction := clampf(1.0 - cooldown / cooldown_max, 0.0, 1.0)
		fill.visible = true
		fill.anchor_left = 1.0 - fraction
		fill.anchor_right = 1.0
		_modern_sprint_btn.modulate = Color(0.55, 0.55, 0.55)
	else:
		# ready: заливка скрыта, кнопка обычного цвета.
		fill.visible = false
		_modern_sprint_btn.modulate = Color.WHITE
		_modern_sprint_btn.text = "СПРИНТ"


## Переключает РЕЖИМ пулемёта у ВЫБРАННОГО отряда (через контроллер) и обновляет
## визуал кнопки/плитки. HUD не правит _weapon_tiles в обход отряда: режим живёт
## в машине огня, а плитка MG обновляется из get_ui_data() отряда.
func _on_mg_mode(button: IconButton = null) -> void:
	# Текущий режим берём из ДАННЫХ отряда (единственный источник правды).
	var current := ""
	if not _squad_data.is_empty():
		var mg_data: Dictionary = _mg_tile()
		current = String(mg_data.get("mode", "long"))
		if current == "":
			current = "long"
	var mode := "short" if current == "long" else "long"
	var applied := false
	if _reinforcements != null:
		applied = _reinforcements.set_selected_mg_mode(mode)
	if not applied:
		print("[UI-3] режим пулемёта: отряд не выбран или пулемёта нет")
		return
	# Плитка MG — из реального состояния отряда (refresh_selected_ui уже позвал
	# контроллер; здесь только визуал кнопок, если он разошёлся с данными).
	_refresh_mg_tile_from_squad()
	# Кнопка-иконка и переданная кнопка (если это она же) — один и тот же визуал.
	if _mg_mode_btn != null:
		_mg_mode_btn.toggled = mode == "long"
		_mg_mode_btn.icon_name = "mg_long" if mode == "long" else "mg_short"
	if button != null and button != _mg_mode_btn:
		button.toggled = mode == "long"
		button.icon_name = "mg_long" if mode == "long" else "mg_short"
	if _modern_mg_btn != null and is_instance_valid(_modern_mg_btn):
		_modern_mg_btn.text = _modern_mg_text(mode)
	print("[UI-3] режим пулемёта: %s" % mode)


## Плитка MG: перечитать РЕАЛЬНЫЕ ленту/запас/перезарядку/режим из данных
## выбранного отряда (get_ui_data) и обновить строку оружия БЕЗ пересборки панели.
func _refresh_mg_tile_from_squad() -> void:
	if _reinforcements == null or _squad_data.is_empty():
		return
	# Нет плитки MG в панели — перечитывать нечего (не дёргаем get_ui_data зря).
	if _mg_tile().is_empty():
		return
	var squad := _reinforcements.get_selected_squad()
	if squad == null or not is_instance_valid(squad):
		return
	var state_by_id := {}
	for w in squad.get_ui_data().get("weapons", []):
		if w is Dictionary:
			state_by_id[String(w.get("id", ""))] = w
	var changed := false
	for w in _weapon_tiles:
		if String(w.get("kind", "")) != WeaponDisplay.MG_KIND:
			continue
		var st: Dictionary = state_by_id.get(String(w.get("id", "")), {})
		if st.is_empty():
			continue
		var belt := int(st.get("in_belt", w.get("in_belt", 0)))
		var spare := int(st.get("spare", w.get("spare", 0)))
		var mode := String(st.get("mode", w.get("mode", "long")))
		var reloading := bool(st.get("reloading", false))
		var progress := float(st.get("reload_progress", 0.0))
		if belt == int(w.get("in_belt", 0)) and spare == int(w.get("spare", 0)) \
				and mode == String(w.get("mode", "")) \
				and reloading == bool(w.get("reloading", false)) \
				and is_equal_approx(progress, float(w.get("reload_progress", 0.0))):
			continue
		w["in_belt"] = belt
		w["spare"] = spare
		w["mode"] = mode
		w["reloading"] = reloading
		w["reload_progress"] = progress
		w["ammo_total"] = belt + spare
		w["ammo_max"] = maxi(spare, 1)
		changed = true
	if changed and _weapons_strip != null and is_instance_valid(_weapons_strip):
		_weapons_strip.refresh()


## Клик по плитке панели состава. ПАНЕЛЬ СОСТАВА, режим ГРУППЫ: плитка-ОТРЯД —
## выделяется ТОЛЬКО этот отряд (enabled не трогаем). Режим БОЙЦОВ: RosterStrip
## уже переключил enabled — R1 передаёт состояние ВЫБРАННОМУ отряду
## (set_soldier_enabled), чтобы боец реально не стрелял.
## ТЕСТОВОЕ ПРАВИЛО: отряд ЛЮБОЙ стороны — бойцов можно выключать и врагу.
## Неудача (отряд не выбран/боец мёртв/индекс невалиден) — плитка возвращается к
## РЕАЛЬНОМУ состоянию отряда: единый источник правды для поля enabled — отряд,
## иначе плитка бойца оставалась бы в состоянии, которого у отряда нет (и
## «всплывала» во «включено» на ближайшем обновлении панели).
func _on_fighter_clicked(index: int) -> void:
	if index < 0 or index >= _fighter_tiles.size():
		return
	var f: Dictionary = _fighter_tiles[index]
	# ПАНЕЛЬ СОСТАВА (режим группы): клик по плитке-отряду — выбрать только его.
	if bool(f.get("is_squad", false)):
		_select_roster_squad(int(f.get("squad_index", index)))
		return
	var enabled := bool(f.get("enabled", true))
	var state := "включён" if enabled else "отключён"
	if _reinforcements == null \
			or not _reinforcements.set_selected_soldier_enabled(index, enabled):
		_restore_fighter_tile(index)
		print("[UI-3] боец %d (%s): %s (отряд не выбран)" % [
			index + 1, String(f.get("role", "?")), state])
		return
	print("[R1] боец %d (%s): %s" % [index + 1, String(f.get("role", "?")), state])


## ПАНЕЛЬ СОСТАВА (режим группы): выбрать ОДИН отряд по индексу в выделении
## (клик по его плитке). enabled плитки при этом не переключается.
func _select_roster_squad(squad_index: int) -> void:
	if _reinforcements == null:
		return
	var selected: Array = _reinforcements.get_selected_squads()
	if squad_index < 0 or squad_index >= selected.size():
		return
	var squad = selected[squad_index]
	if squad == null or not is_instance_valid(squad):
		return
	_reinforcements.select_squad(squad)
	print("[UI-3] панель состава: выбран отряд '%s'" % String(squad.squad_id))


## ПОДСВЕТКА (обе стороны): наведение на плитку-ОТРЯД в панели состава —
## подсветить этот отряд В ИГРЕ (маркеры). -1 — наведение ушло с панели.
func _on_roster_squad_hovered(index: int) -> void:
	if _reinforcements == null:
		return
	var squad = null
	var selected: Array = _reinforcements.get_selected_squads()
	if index >= 0 and index < selected.size():
		squad = selected[index]
	_reinforcements.set_ui_hovered_squad(squad)


## Вернуть плитку бойца к РЕАЛЬНОМУ состоянию отряда (данные панели). Нет данных
## о бойце — плитка остаётся как есть.
func _restore_fighter_tile(index: int) -> void:
	var soldiers: Array = _soldiers()
	if index < 0 or index >= soldiers.size() or index >= _fighter_tiles.size():
		return
	var real := bool((soldiers[index] as Dictionary).get("enabled", true))
	var f: Dictionary = _fighter_tiles[index]
	if real == bool(f.get("enabled", true)):
		return
	f["enabled"] = real
	if _roster != null and is_instance_valid(_roster):
		_roster.queue_redraw()


## Клик по оружию: единственный источник правды — ОТРЯД (не плитка).
## WeaponsStrip уже переключил карточечное поле enabled, но оно производное:
## берём id плитки и просим контроллер переключить ТИП ОРУЖИЯ в отряде.
## ТЕСТОВОЕ ПРАВИЛО: отряд ЛЮБОЙ стороны — оружие можно выключать и врагу.
## Неудача (отряд не выбран/состояние не изменилось) — плитка возвращается
## к реальному состоянию отряда; успех — печать события.
func _on_weapon_clicked(index: int) -> void:
	if index < 0 or index >= _weapon_tiles.size():
		return
	var w: Dictionary = _weapon_tiles[index]
	var weapon_id := String(w.get("id", ""))
	# Новое значение = НЕ текущее состояние ОТРЯДА (а не карточечное поле плитки).
	var next := not _squad_weapon_enabled(weapon_id)
	var applied := false
	if _reinforcements != null and weapon_id != "":
		applied = _reinforcements.set_selected_weapon_enabled(weapon_id, next)
	# Плитка всегда возвращается к РЕАЛЬНОМУ состоянию отряда (при неудаче — и
	# карточка оружия учтена): визуал не может разойтись с отрядом.
	_sync_weapon_enabled_from_squad()
	if not applied:
		print("[UI-3] оружие %s: отряд не выбран или состояние не изменилось" % [
			String(w.get("name", "?"))])
		return
	print("[UI] оружие %s: %s" % [
		String(w.get("name", "?")), "включено" if next else "выключено"])


## Правый клик по плитке оружия: суб-меню выбора ракеты (РПГ-7). Нет записей
## боезапаса по типам (не РПГ / ствол без default_loadout) — меню не открываем.
## Левый клик по-прежнему включает/выключает оружие (_on_weapon_clicked).
func _on_weapon_right_clicked(index: int) -> void:
	if index < 0 or index >= _weapon_tiles.size():
		return
	if _reinforcements == null:
		return
	var weapon_id := String(_weapon_tiles[index].get("id", ""))
	var entries: Array = _reinforcements.selected_rocket_entries(weapon_id)
	if entries.is_empty():
		return
	_open_rocket_menu(weapon_id, entries, index)


## Открыть PopupMenu выбора ракеты НАД плиткой index: пункты «имя — остаток»
## (порядок — rocket_entries), остаток 0 — пункт отключён, выбранная ракета
## отмечена радио-галочкой. Выбор → id_pressed → set_selected_rocket.
func _open_rocket_menu(weapon_id: String, entries: Array, index: int) -> void:
	if _root == null:
		return
	if _rocket_menu == null or not is_instance_valid(_rocket_menu):
		_rocket_menu = PopupMenu.new()
		_rocket_menu.name = "RocketMenu"
		_rocket_menu.theme = _root.theme
		_root.add_child(_rocket_menu)
		_rocket_menu.id_pressed.connect(_on_rocket_menu_id_pressed)
	_rocket_menu_weapon_id = weapon_id
	_rocket_menu_entries = entries
	var selected := _reinforcements.selected_rocket(weapon_id)
	_rocket_menu.clear()
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		var entry_id := String(entry.get("id", ""))
		var entry_name := String(entry.get("name", ""))
		if entry_name == "":
			entry_name = entry_id
		var ammo := int(entry.get("ammo", 0))
		_rocket_menu.add_item("%s — %d" % [entry_name, ammo], i)
		_rocket_menu.set_item_disabled(i, ammo <= 0)
		_rocket_menu.set_item_as_radio_checkable(i, true)
		_rocket_menu.set_item_checked(i, entry_id == selected)
	_rocket_menu.reset_size()
	_rocket_menu.position = _rocket_menu_position(index)
	_rocket_menu.popup()


## Позиция меню ракет: над плиткой index (глобальный rect плитки), по центру.
## Rect плитки недоступен — запасной вариант: над курсором.
func _rocket_menu_position(index: int) -> Vector2i:
	var menu_size := Vector2(_rocket_menu.get_contents_minimum_size())
	var anchor_pos := Vector2.ZERO
	var anchor_size := Vector2.ZERO
	if _weapons_strip != null and is_instance_valid(_weapons_strip) \
			and index >= 0 and index < _weapon_tiles.size():
		var strip_rect := _weapons_strip.get_global_rect()
		var tile_rect := _weapons_strip.block_rect(index)
		anchor_pos = strip_rect.position + tile_rect.position
		anchor_size = tile_rect.size
	else:
		anchor_pos = get_viewport().get_mouse_position()
	var x := anchor_pos.x + (anchor_size.x - menu_size.x) * 0.5
	var y := anchor_pos.y - menu_size.y - ROCKET_MENU_GAP
	return Vector2i(roundi(x), roundi(y))


## Выбор пункта меню ракет: применить выбранную ракету выделенным отрядам,
## меню скрыть, плитки синхронизировать с отрядом.
func _on_rocket_menu_id_pressed(id: int) -> void:
	var weapon_id := _rocket_menu_weapon_id
	var entries: Array = _rocket_menu_entries
	_rocket_menu_weapon_id = ""
	_rocket_menu_entries = []
	if _rocket_menu != null and is_instance_valid(_rocket_menu):
		_rocket_menu.hide()
	if id < 0 or id >= entries.size():
		return
	var entry: Dictionary = entries[id]
	var rocket_id := String(entry.get("id", ""))
	if _reinforcements == null or weapon_id == "" or rocket_id == "":
		return
	_reinforcements.set_selected_rocket(weapon_id, rocket_id)
	_sync_weapon_enabled_from_squad()


## РПГ-7: подсказка плиток с личным БК — выбранная ракета и остатки
## («РПГ-7: ОГ-7В — 2, ПГ-7В — 3»). Проходит тем же троттлингом 4 Гц; поле
## плитки "rocket_tooltip" читает WeaponsStrip._tooltip_for.
func _refresh_rocket_tooltips() -> void:
	if _reinforcements == null or _squad_data.is_empty() or _weapon_tiles.is_empty():
		return
	if _weapons_strip == null or not is_instance_valid(_weapons_strip):
		return
	var changed := false
	for w in _weapon_tiles:
		if not bool(w.get("own_ammo", false)):
			continue
		var entries: Array = _reinforcements.selected_rocket_entries(String(w.get("id", "")))
		var text := ""
		if not entries.is_empty():
			var parts: Array = []
			for entry in entries:
				if not (entry is Dictionary):
					continue
				var entry_id := String(entry.get("id", ""))
				var entry_name := String(entry.get("name", ""))
				if entry_name == "":
					entry_name = entry_id
				parts.append("%s — %d" % [entry_name, int(entry.get("ammo", 0))])
			if not parts.is_empty():
				text = "%s: %s" % [String(w.get("name", "")), ", ".join(parts)]
		if String(w.get("rocket_tooltip", "")) == text:
			continue
		w["rocket_tooltip"] = text
		changed = true
	if not changed:
		return
	var hover := _weapons_strip.hover_index
	if hover >= 0 and hover < _weapon_tiles.size():
		_weapons_strip.tooltip_text = _weapons_strip._tooltip_for(hover)


## Состояние ТИПА ОРУЖИЯ в отряде из данных панели (_squad_data["weapons"]):
## true — тип включён. Нет записи/нет данных — считаем включённым.
func _squad_weapon_enabled(weapon_id: String) -> bool:
	for entry in _squad_data.get("weapons", []):
		if entry is Dictionary and String(entry.get("id", "")) == weapon_id:
			return bool(entry.get("enabled", true))
	return true


## Плитки оружия: перечитать enabled из get_ui_data() ВЫБРАННОГО отряда (единый
## источник правды) и перерисовать строку при изменении. Вызывается тем же
## троттлингом ~4 Гц, что и _refresh_mg_tile_from_squad, и после клика — иначе
## плитка возвращалась бы во «включено» после обновления панели.
func _sync_weapon_enabled_from_squad() -> void:
	if _reinforcements == null or _squad_data.is_empty():
		return
	if _weapon_tiles.is_empty():
		return
	var squad := _reinforcements.get_selected_squad()
	if squad == null or not is_instance_valid(squad):
		return
	_apply_weapon_enabled_states(squad.get_ui_data().get("weapons", []))


## То же, но по УЖЕ полученным данным отряда (update_squad_data — горячий путь
## каждого попадания: лишний get_ui_data() там не нужен).
func _apply_weapon_enabled_from_data() -> void:
	if _squad_data.is_empty() or _weapon_tiles.is_empty():
		return
	_apply_weapon_enabled_states(_squad_data.get("weapons", []))


## Применить состояние типов оружия отряда к плиткам: enabled плитки =
## карточка оружия (в данных) И состояние отряда. Нет записи состояния (отряд не
## выбран) — плитка возвращается к карточному значению. Один redraw на пачку.
func _apply_weapon_enabled_states(weapons_state) -> void:
	if not (weapons_state is Array):
		return
	var state_by_id := {}
	for w in weapons_state:
		if w is Dictionary:
			state_by_id[String(w.get("id", ""))] = w
	var card_by_id := {}
	for entry in WeaponDisplay.for_squad(_weapon_ids()):
		card_by_id[String(entry["id"])] = bool(entry.get("enabled", true))
	var changed := false
	for w in _weapon_tiles:
		var id := String(w.get("id", ""))
		var st: Dictionary = state_by_id.get(id, {})
		var real := bool(card_by_id.get(id, true))
		if not st.is_empty():
			real = real and bool(st.get("enabled", true))
		if real == bool(w.get("enabled", true)):
			continue
		w["enabled"] = real
		changed = true
	if changed and _weapons_strip != null and is_instance_valid(_weapons_strip):
		_weapons_strip.refresh()


# ============================================================================
# VN-1: ДИАЛОГ (визуальная новелла)
# ============================================================================

## Оверлей диалога создаётся ОДИН раз (как пауза/журнал) и переиспользуется.
## CanvasLayer 20 — выше HUD (10), process_mode ALWAYS — работает при паузе.
func _build_dialogue_overlay() -> void:
	if _dialogue != null and is_instance_valid(_dialogue):
		return
	_dialogue = DialogueOverlay.new()
	_dialogue.name = "DialogueOverlay"
	add_child(_dialogue)


## VN-1: тестовый диалог Ники по клавише J (content — data/dialogues/nika_test.json).
func _open_dialogue() -> void:
	if _dialogue == null:
		return
	_dialogue.open("res://data/dialogues/nika_test.json")


# ============================================================================
# МЕНЮ ПАУЗЫ И ЖУРНАЛ
# ============================================================================

## Внутреннее меню скирмиша (Esc / кнопка МЕНЮ). Не выходит из игры сам по себе.
func toggle_pause() -> void:
	# UI-4: во время выбора точки вызова МЕНЮ сначала отменяет вызов.
	if _reinforcements != null and _reinforcements.is_placing():
		_reinforcements.cancel_placement()
		return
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
	# UI-4: во время выбора точки вызова журнал не открываем.
	if _reinforcements != null and _reinforcements.is_placing():
		return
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
	## UI-9c: масштаб декора (1/1.5 для уменьшенного окна карты).
	var decor_scale := 1.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 4.0 or h < 4.0:
			return
		var s := decor_scale
		var lw := maxf(2.0 * s, 1.0)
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
			sy += 4.0 * s
		# Угловые скобки: двойная линия (толстая + тонкая внутри).
		var l := minf(18.0 * s, minf(w, h) * 0.22)
		draw_line(Vector2(0.0, 0.0), Vector2(l, 0.0), C_FRAME, lw)
		draw_line(Vector2(0.0, 0.0), Vector2(0.0, l), C_FRAME, lw)
		draw_line(Vector2(w, 0.0), Vector2(w - l, 0.0), C_FRAME, lw)
		draw_line(Vector2(w, 0.0), Vector2(w, l), C_FRAME, lw)
		draw_line(Vector2(0.0, h), Vector2(l, h), C_FRAME, lw)
		draw_line(Vector2(0.0, h), Vector2(0.0, h - l), C_FRAME, lw)
		draw_line(Vector2(w, h), Vector2(w - l, h), C_FRAME, lw)
		draw_line(Vector2(w, h), Vector2(w, h - l), C_FRAME, lw)
		var inset := 4.0 * s
		var l2 := maxf(l - 6.0 * s, 4.0 * s)
		var soft := Color(0.4, 1.0, 0.6, 0.45)
		var soft_w := maxf(s, 0.6)
		draw_line(Vector2(inset, inset), Vector2(inset + l2, inset), soft, soft_w)
		draw_line(Vector2(inset, inset), Vector2(inset, inset + l2), soft, soft_w)
		draw_line(Vector2(w - inset, inset), Vector2(w - inset - l2, inset), soft, soft_w)
		draw_line(Vector2(w - inset, inset), Vector2(w - inset, inset + l2), soft, soft_w)
		draw_line(Vector2(inset, h - inset), Vector2(inset + l2, h - inset), soft, soft_w)
		draw_line(Vector2(inset, h - inset), Vector2(inset, h - inset - l2), soft, soft_w)
		draw_line(Vector2(w - inset, h - inset), Vector2(w - inset - l2, h - inset), soft, soft_w)
		draw_line(Vector2(w - inset, h - inset), Vector2(w - inset, h - inset - l2), soft, soft_w)


## Вертикальная шкала (HP / мораль / опыт): заголовок, трек, зелёная заливка, значение.
class Bar extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)
	const C_DIM := Color(0.090196, 0.501961, 0.227451, 1.0)
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)
	const C_TEXT := Color(0.8, 1.0, 0.866667, 1.0)

	var title := "HP"
	var value := 1.0
	var readout := "100%"
	## v18: Modern опускает строку процентов к низу (Legacy остаётся h−3).
	var readout_offset := 3.0
	## v19: Modern-геометрия шкалы (подписи 10px, столбец Hc−36, проценты снизу).
	var modern_mode := false
	var modern_h := 0.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 30.0:
			return
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font
		var track: Rect2
		if modern_mode:
			track = Rect2(0.0, 12.0, w, maxf(modern_h - 36.0, 8.0))
		else:
			track = Rect2(0.0, 14.0, w, h - 28.0)
		# Сначала прямоугольники (батчатся), потом строки: draw_line и
		# чередование text/rect в UI-3 давали лишние draw-calls на шкалу.
		draw_rect(track, Color(0.0, 0.0, 0.0, 0.55))
		for i in range(1, 4):
			var ty := track.position.y + track.size.y * (1.0 - float(i) / 4.0)
			draw_rect(Rect2(track.position.x + 1.0, ty, track.size.x - 2.0, 1.0), Color(0.4, 1.0, 0.6, 0.2))
		var frac := clampf(value, 0.0, 1.0)
		var fh := track.size.y * frac
		if fh > 0.5:
			draw_rect(
				Rect2(track.position.x + 3.0, track.position.y + track.size.y - fh, track.size.x - 6.0, fh),
				C_MAIN
			)
			draw_rect(
				Rect2(track.position.x + 3.0, track.position.y + track.size.y - fh, track.size.x - 6.0, 1.0),
				C_TEXT
			)
		draw_rect(track, C_FRAME, false, 1.0)
		# v15: «МОРАЛЬ» не влезает в 18px при размере 7 и обрезалась до «МОРАЛ»;
		# для длинных подписей чуть уменьшаем шрифт (HP/ОПЫТ — как раньше).
		var title_size := 6 if title.length() >= 6 else 7
		draw_string(font, Vector2(0.0, 10.0), title, HORIZONTAL_ALIGNMENT_CENTER, w, title_size, C_TEXT)
		draw_string(font, Vector2(0.0, h - readout_offset), readout, HORIZONTAL_ALIGNMENT_CENTER, w, 7, C_TEXT)



## v16: внутренняя рамка ячейки Modern: одна линия #35ff6f 1px с inset 3px
## от границ ячейки + угловые скобки по 4 углам (между рамками видна плита).
class ModernCellFrame extends Control:
	const C_FRAME := Color(0.207843, 1.0, 0.435294, 1.0)  # #35ff6f
	var inset_left := 8.0
	var inset_right := 8.0
	var inset_top := 8.0
	var inset_bottom := 8.0

	func set_insets(l: float, r: float, t: float, b: float) -> void:
		inset_left = l
		inset_right = r
		inset_top = t
		inset_bottom = b
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 30.0 or h < 30.0:
			return
		draw_rect(
			Rect2(
				inset_left, inset_top,
				w - inset_left - inset_right, h - inset_top - inset_bottom
			),
			C_FRAME,
			false,
			1.0
		)
		_corner(Vector2(inset_left, inset_top), Vector2(1.0, 1.0))
		_corner(Vector2(w - inset_right, inset_top), Vector2(-1.0, 1.0))
		_corner(Vector2(inset_left, h - inset_bottom), Vector2(1.0, -1.0))
		_corner(Vector2(w - inset_right, h - inset_bottom), Vector2(-1.0, -1.0))

	func _corner(origin: Vector2, dir: Vector2) -> void:
		var arm := 10.0
		draw_line(origin, origin + Vector2(dir.x * arm, 0.0), C_FRAME, 2.0)
		draw_line(origin, origin + Vector2(0.0, dir.y * arm), C_FRAME, 2.0)


## v10c: единая рамка/разделители монолитной нижней сборки. Рисуется в
## абсолютных координатах HUD поверх плиты и под контентом: внешний контур
## «Г»-образной плиты (низ на всю ширину + башня действий справа), угловые
## скобки и тонкие внутренние разделители (#17803a) между зонами.
class MonolithFrame extends Control:
	const C_OUTER := Color(0.207843, 1.0, 0.435294, 1.0)  # #35ff6f (двойная)
	const C_LINE := Color(0.090196, 0.501961, 0.227451, 1.0)  # #17803a (стыки)

	var bar_top := 0.0
	var tower_top := 0.0
	var tower_left := 0.0
	var bar_bottom := 0.0
	var side_x := 0.0
	var roster_y := 0.0
	var weapon_end := 0.0
	var right_edge := 0.0

	func set_geometry(
			bar_top_: float, tower_top_: float, tower_left_: float,
			bar_bottom_: float, side_x_: float, roster_y_: float,
			weapon_end_: float, right_edge_: float
		) -> void:
		bar_top = bar_top_
		tower_top = tower_top_
		tower_left = tower_left_
		bar_bottom = bar_bottom_
		side_x = side_x_
		roster_y = roster_y_
		weapon_end = weapon_end_
		right_edge = right_edge_
		queue_redraw()

	func _draw() -> void:
		if bar_bottom <= bar_top or right_edge <= 0.0:
			return
		# Внутренние стыки блоков — РОВНО одна линия 1px (#17803a).
		draw_line(Vector2(side_x, bar_top), Vector2(side_x, bar_bottom), C_LINE, 1.0)
		draw_line(Vector2(tower_left, roster_y), Vector2(tower_left, bar_bottom), C_LINE, 1.0)
		draw_line(Vector2(side_x, roster_y), Vector2(weapon_end, roster_y), C_LINE, 1.0)
		# Внешний силуэт: ОДНА линия #35ff6f 1px, ступенька после последнего
		# оружейного бокса вниз до верха ростера; башня действий выше центра.
		var outer := PackedVector2Array([
			Vector2(0.0, bar_top),
			Vector2(weapon_end, bar_top),
			Vector2(weapon_end, roster_y),
			Vector2(tower_left, roster_y),
			Vector2(tower_left, tower_top),
			Vector2(right_edge, tower_top),
			Vector2(right_edge, bar_bottom),
			Vector2(0.0, bar_bottom),
			Vector2(0.0, bar_top),
		])
		draw_polyline(outer, C_OUTER, 1.0, true)
		# Угловые скобки по внешним углам (ui_corner-стиль).
		_corner(Vector2(0.0, bar_top), Vector2(1.0, 1.0))
		_corner(Vector2(weapon_end, bar_top), Vector2(-1.0, 1.0))
		_corner(Vector2(weapon_end, roster_y), Vector2(-1.0, -1.0))
		_corner(Vector2(tower_left, tower_top), Vector2(1.0, 1.0))
		_corner(Vector2(right_edge, tower_top), Vector2(-1.0, 1.0))
		_corner(Vector2(right_edge, bar_bottom), Vector2(-1.0, -1.0))
		_corner(Vector2(0.0, bar_bottom), Vector2(1.0, -1.0))

	func _corner(origin: Vector2, dir: Vector2) -> void:
		var arm := 12.0
		draw_line(origin, origin + Vector2(dir.x * arm, 0.0), C_OUTER, 2.0)
		draw_line(origin, origin + Vector2(0.0, dir.y * arm), C_OUTER, 2.0)


## UI-9: сетка 6×6 сокетов правой панели. Пустые сокеты — резерв; кнопки-
## предметы занимают 2×2 ячейки и позиционируются вручную (без контейнеров).
class SocketGrid extends Control:
	const BG := Color(0.023529, 0.137255, 0.058824, 1.0)     # #06230f
	const BORDER := Color(0.090196, 0.501961, 0.227451, 1.0)  # #17803a

	var cols := 6
	var rows := 6
	var cell := 28.0
	var gap := 2.0
	var _items: Array = []

	func configure(columns: int, rows_count: int, cell_size: float, cell_gap: float) -> void:
		cols = columns
		rows = rows_count
		cell = cell_size
		gap = cell_gap
		_layout_items()
		queue_redraw()

	func add_item(item: Control, col: int, row: int) -> void:
		_items.append({"control": item, "col": col, "row": row})
		add_child(item)
		_layout_items()

	func layout_items(button_side: float = -1.0) -> void:
		_layout_items(button_side)

	func _layout_items(button_side: float = -1.0) -> void:
		var side := 2.0 * cell + gap if button_side < 0.0 else button_side
		for entry in _items:
			var item: Control = entry["control"]
			item.position = Vector2(
				float(entry["col"]) * (cell + gap), float(entry["row"]) * (cell + gap)
			)
			item.size = Vector2(side, side)
			item.custom_minimum_size = Vector2(side, side)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		for r in rows:
			for c in cols:
				var rect := Rect2(
					float(c) * (cell + gap), float(r) * (cell + gap), cell, cell
				)
				draw_rect(rect, BG, true)
				draw_rect(rect, BORDER, false, 1.0)


## UI-3: дешёвые угловые скобки #66ff99 (8 линий) для блоков нижней полосы.
class CornerDecor extends Control:
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 8.0:
			return
		var l := minf(10.0, minf(w, h) * 0.25)
		draw_line(Vector2(0.0, 0.0), Vector2(l, 0.0), C_FRAME, 1.5)
		draw_line(Vector2(0.0, 0.0), Vector2(0.0, l), C_FRAME, 1.5)
		draw_line(Vector2(w, 0.0), Vector2(w - l, 0.0), C_FRAME, 1.5)
		draw_line(Vector2(w, 0.0), Vector2(w, l), C_FRAME, 1.5)
		draw_line(Vector2(0.0, h), Vector2(l, h), C_FRAME, 1.5)
		draw_line(Vector2(0.0, h), Vector2(0.0, h - l), C_FRAME, 1.5)
		draw_line(Vector2(w, h), Vector2(w - l, h), C_FRAME, 1.5)
		draw_line(Vector2(w, h), Vector2(w, h - l), C_FRAME, 1.5)


## Б2: ряд плиток бойцов, рисуется ОДНИМ CanvasItem (10 отдельных Control-плиток
## в UI-3 стоили ~44 draw-calls и ~1.1 мс). Клик — hit-test по x (tile_rect).
## Клик переключает отключён/включён (мёртвых не трогаем).
##
## Юнит-2: узкого столбика HP больше нет — САМА ПЛИТКА и есть вертикальный
## healthbar: зелёная доля hp/max_hp (C_DIM) прижата к НИЖНЕМУ краю плитки, а
## верхняя часть — тёмно-красная («кровь»). Зелёное убывает СВЕРХУ ВНИЗ по мере
## потери HP: 100 HP — вся плитка зелёная; 75 HP — нижние 75 % зелёные, верхние
## 25 % тёмно-красные; 25 HP — нижняя четверть зелёная, остальное тёмно-красное.
## Погибший — вся плитка тёмно-красная и в
## центре череп (assets/ui/dead.png, nearest-фильтр). «Отключён» — тусклая
## плитка без градиента (отличается и от погибшего, и от раненого).
class RosterStrip extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)
	const C_DIM := Color(0.090196, 0.501961, 0.227451, 1.0)
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)
	const C_TEXT := Color(0.8, 1.0, 0.866667, 1.0)
	const C_ALERT := Color(1.0, 0.333333, 0.2, 1.0)
	const C_DEAD := Color(0.415686, 0.415686, 0.415686, 1.0)
	const C_OFF := Color(0.16, 0.19, 0.17, 1.0)
	const C_DIV := Color(0.090196, 0.501961, 0.227451, 1.0)  # #17803a
	## Юнит-2: «кровавая» доля плитки (потерянное здоровье) и вся плитка
	## погибшего бойца.
	const C_HP_LOSS := Color(0.42, 0.12, 0.08, 0.95)
	## Иконка черепа для погибшего бойца.
	const DEAD_ICON_PATH := "res://assets/ui/dead.png"
	## Отступ текста от края плитки (узкого столбика HP больше нет).
	const TEXT_INSET := 3.0
	## v21: зазор 3px, фон панели между плитками (разделители убраны).
	const GAP := 3.0

	var fighters: Array = []
	var hover_index := -1
	## Текстура черепа: грузится один раз на процесс (load по пути проекта).
	static var _dead_icon: Texture2D = null
	static var _dead_icon_loaded := false
	signal fighter_clicked(index: int)
	## ПОДСВЕТКА (обе стороны): наведение на плитку-ОТРЯД в режиме группы.
	## Индекс плитки или -1 при уходе мыши с панели.
	signal squad_hovered(index: int)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		# Юнит-1: иконка черепа — пиксель-арт, не сглаживаем при уменьшении.
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_exited.connect(_on_mouse_exited)

	func _on_mouse_exited() -> void:
		if hover_index != -1:
			var was_squad := _is_squad_tile(hover_index)
			hover_index = -1
			if was_squad:
				squad_hovered.emit(-1)
			queue_redraw()

	## Плитка-ОТРЯД (режим группы панели состава), а не плитка бойца.
	func _is_squad_tile(i: int) -> bool:
		if i < 0 or i >= fighters.size():
			return false
		return bool((fighters[i] as Dictionary).get("is_squad", false))

	## ПОДСВЕТКА: восстановить hover_index по ФАКТИЧЕСКОМУ положению мыши — нужно,
	## когда наведение в игре ушло (мышь над панелью), а плитка под ней осталась.
	func sync_hover_from_mouse() -> void:
		var idx := -1
		if is_visible_in_tree() and get_global_rect().has_point(get_global_mouse_position()):
			idx = _index_at(get_local_mouse_position())
		if idx == hover_index:
			return
		hover_index = idx
		tooltip_text = _tooltip_for(idx)
		queue_redraw()

	func tile_rect(i: int) -> Rect2:
		var n := fighters.size()
		if n <= 0:
			return Rect2()
		var w := maxf((size.x - GAP * float(n - 1)) / float(n), 1.0)
		return Rect2(i * (w + GAP), 0.0, w, size.y)

	func _index_at(pos: Vector2) -> int:
		for i in fighters.size():
			if tile_rect(i).has_point(pos):
				return i
		return -1

	func _tooltip_for(i: int) -> String:
		if i < 0 or i >= fighters.size():
			return ""
		var f: Dictionary = fighters[i]
		# ПАНЕЛЬ СОСТАВА (режим группы): плитка отряда — позывной, живые бойцы.
		if bool(f.get("is_squad", false)):
			return "%d. %s · живых %d/%d · HP %d/%d%s\nКлик — выбрать только этот отряд." % [
				i + 1, String(f.get("role", "?")), int(f.get("alive_count", 0)),
				int(f.get("squad_max", 0)), int(f.get("hp", 0)), int(f.get("max_hp", 0)),
				_morale_suffix(f)]
		var state := "активен"
		if not bool(f.get("alive", true)):
			state = "мёртв"
		elif not bool(f.get("enabled", true)):
			state = "отключён"
		return "%d. %s · HP %d/%d · %s\nКлик — переключить отключён/включён." % [
			i + 1, String(f.get("role", "?")), int(f.get("hp", 0)),
			int(f.get("max_hp", 0)), state]

	## МОРАЛЬ: короткая подпись состояния отряда (норма/прижат/отступает) для
	## плитки-ОТРЯДА в панели состава и её подсказки.
	func _morale_suffix(f: Dictionary) -> String:
		var label := String(f.get("morale_label", ""))
		return "" if label == "" else " · %s" % label

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var idx := _index_at(event.position)
			if idx != hover_index:
				var was_squad := _is_squad_tile(hover_index)
				hover_index = idx
				tooltip_text = _tooltip_for(idx)
				# ПОДСВЕТКА (обе стороны): плитка-отряд подсвечивает отряд в игре.
				if _is_squad_tile(idx):
					squad_hovered.emit(idx)
				elif was_squad:
					squad_hovered.emit(-1)
				queue_redraw()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var idx := _index_at(event.position)
			if idx >= 0 and bool(fighters[idx].get("alive", true)):
				# Плитка-ОТРЯД: enabled не переключаем — только выбор отряда.
				if not bool(fighters[idx].get("is_squad", false)):
					fighters[idx]["enabled"] = not bool(fighters[idx].get("enabled", true))
				tooltip_text = _tooltip_for(idx)
				queue_redraw()
				fighter_clicked.emit(idx)
			accept_event()

	func _draw() -> void:
		if fighters.is_empty():
			return
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font
		# Два прохода (батчинг): сначала ВСЕ прямоугольники, затем ВСЕ строки.
		# Чередование rect/текст по плиткам ломало батчи и давало ~40 draw-calls
		# на 10 бойцов (замерено в UI-3); два прохода — единицы вызовов.
		for i in fighters.size():
			var rect := tile_rect(i)
			if rect.size.x < 8.0 or rect.size.y < 16.0:
				continue
			_draw_tile_bg(rect, fighters[i], i)
		for i in fighters.size():
			var rect := tile_rect(i)
			if rect.size.x < 8.0 or rect.size.y < 16.0:
				continue
			_draw_tile_text(font, rect, fighters[i], i)

	func _tile_colors(f: Dictionary, index: int) -> Dictionary:
		var hp := int(f.get("hp", 0))
		var max_hp := int(f.get("max_hp", 100))
		var alive := bool(f.get("alive", true))
		var enabled := bool(f.get("enabled", true))
		var frac := 0.0 if max_hp <= 0 else clampf(float(hp) / float(max_hp), 0.0, 1.0)
		# fill — нижняя («живая») доля плитки; loss — верхняя («кровавая»).
		var fill := C_DIM
		var loss := C_HP_LOSS
		var text_col := C_TEXT
		if not alive:
			# Погибший: вся плитка тёмно-красная (не серая).
			fill = C_HP_LOSS
			loss = C_HP_LOSS
			text_col = Color(0.85, 0.85, 0.85, 0.75)
		elif not enabled:
			# Отключён: тусклая плитка без деления по HP.
			fill = C_OFF
			loss = C_OFF
			text_col = Color(0.8, 1.0, 0.866667, 0.38)
		if index == hover_index:
			fill = fill.lightened(0.08)
			loss = loss.lightened(0.08)
		return {"fill": fill, "loss": loss, "text": text_col, "frac": frac,
			"alive": alive, "enabled": enabled}

	func _draw_tile_bg(rect: Rect2, f: Dictionary, index: int) -> void:
		var c := _tile_colors(f, index)
		var alive := bool(c["alive"])
		var enabled := bool(c["enabled"])
		if alive and enabled:
			# Обычный вертикальный healthbar, только размером с плитку: зелёная
			# доля прижата к НИЖНЕМУ краю и убывает СВЕРХУ ВНИЗ по мере потери
			# HP, освободившееся место сверху залито тёмно-красным (c["loss"]).
			draw_rect(rect, c["loss"])
			var green_h := rect.size.y * float(c["frac"])
			if green_h > 0.0:
				var green_y := rect.position.y + (rect.size.y - green_h)
				draw_rect(Rect2(rect.position.x, green_y, rect.size.x, green_h),
					c["fill"])
		else:
			# Погибший (вся тёмно-красная) и отключённый (тусклая) — без градиента.
			draw_rect(rect, c["fill"])

	func _draw_tile_text(font: Font, rect: Rect2, f: Dictionary, index: int) -> void:
		var w := rect.size.x
		var h := rect.size.y
		var x := rect.position.x + TEXT_INSET
		var y := rect.position.y
		var c := _tile_colors(f, index)
		# Номер слота.
		draw_string(
			font, Vector2(x + 1.0, y + 13.0), "%d" % (index + 1),
			HORIZONTAL_ALIGNMENT_LEFT, w - TEXT_INSET * 2.0 - 2.0, 7,
			Color(0.8, 1.0, 0.866667, 0.55)
		)
		# Подпись роли.
		draw_string(
			font, Vector2(x, y + h - 4.0), String(f.get("role", "СТРЕЛОК")),
			HORIZONTAL_ALIGNMENT_LEFT, w - TEXT_INSET * 2.0, 8, c["text"]
		)
		# МОРАЛЬ: подпись состояния отряда НА ПЛИТКЕ (только плитки-ОТРЯДЫ
		# панели состава в режиме группы — та же подпись, что в панели командира).
		# Рисуется СПРАВА СВЕРХУ, чтобы не спорить с номером слота слева.
		if bool(f.get("is_squad", false)) and String(f.get("morale_label", "")) != "":
			draw_string(
				font, Vector2(x, y + 13.0), String(f.get("morale_label", "")),
				HORIZONTAL_ALIGNMENT_RIGHT, w - TEXT_INSET * 2.0, 7,
				Color(1.0, 0.78, 0.2, 0.95)
			)
		# Юнит-1: иконка черепа в центре плитки погибшего бойца.
		if not bool(f.get("alive", true)):
			_draw_dead_icon(rect)

	## Иконка черепа по центру ПЛИТКИ (узкого столбика HP больше нет, поэтому
	## центрируем по всей плитке) с сохранением пропорций; nearest-фильтр:
	## пиксель-арт не сглаживаем, только уменьшение при отрисовке.
	func _draw_dead_icon(rect: Rect2) -> void:
		var tex := _dead_icon_texture()
		if tex == null:
			return
		var tex_size := Vector2(tex.get_size())
		if tex_size.x <= 0.0 or tex_size.y <= 0.0:
			return
		# Вписываем в 70 % плитки по меньшей стороне, по центру плитки.
		var available := Vector2(
			maxf(rect.size.x * 0.70, 4.0),
			maxf(rect.size.y * 0.70, 4.0))
		var scale := minf(available.x / tex_size.x, available.y / tex_size.y)
		var fit_size := tex_size * scale
		var fit := Rect2(
			rect.position + (rect.size - fit_size) * 0.5,
			fit_size)
		draw_texture_rect(tex, fit, false)

	## Текстура черепа: load() один раз на процесс; при отсутствии файла —
	## null (иконка не рисуется, замены не придумываем).
	static func _dead_icon_texture() -> Texture2D:
		if _dead_icon_loaded:
			return _dead_icon
		_dead_icon_loaded = true
		if not FileAccess.file_exists(DEAD_ICON_PATH):
			push_warning("BattleHUD: нет иконки черепа %s — плитки погибших без иконки" % DEAD_ICON_PATH)
			return null
		_dead_icon = load(DEAD_ICON_PATH) as Texture2D
		return _dead_icon


## Б3: блоки оружия, рисуются ОДНИМ CanvasItem; клик — hit-test по x.
## Полупрозрачный фон + градиент до половины, белый силуэт, заливка = % БК;
## счётчик БК ВНУТРИ бокса; для MG — индикатор режима (long/short).
## Состояния: >0 — залито; =0 — серое с белым контуром; перезарядка — белый
## растёт от 0; выключено — серое тусклое без контура.
class WeaponsStrip extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)
	const C_TEXT := Color(0.8, 1.0, 0.866667, 1.0)
	const C_DEAD := Color(0.415686, 0.415686, 0.415686, 1.0)
	const C_DIV := Color(0.090196, 0.501961, 0.227451, 1.0)  # #17803a
	## v11: ячейки оружия встык, разделитель 1px, без собственных рамок.
	const GAP := 1.0
	const RIFLE_PARTS := [
		Rect2(0.30, 0.46, 0.62, 0.06),
		Rect2(0.20, 0.42, 0.36, 0.15),
		Rect2(0.03, 0.44, 0.19, 0.17),
		Rect2(0.35, 0.57, 0.08, 0.20),
		Rect2(0.45, 0.57, 0.06, 0.14),
	]
	const MG_PARTS := [
		Rect2(0.26, 0.44, 0.64, 0.07),
		Rect2(0.16, 0.42, 0.42, 0.17),
		Rect2(0.02, 0.44, 0.18, 0.18),
		Rect2(0.30, 0.59, 0.18, 0.13),
		Rect2(0.58, 0.51, 0.04, 0.28),
		Rect2(0.66, 0.51, 0.04, 0.28),
	]

	var weapons: Array = []
	var hover_index := -1
	var _art_layer: Control = null
	var _text_layer: Control = null
	## v13: арты автора (sg71/mg71), загрузка один раз на процесс.
	static var _art_cache: Dictionary = {}
	const ART_DIR := "res://assets/ui/weapons/"
	## Фиксированная ширина бокса (LAYOUT v2): 150 px, слева направо.
	var block_width := 150.0
	## v19: Modern использует обрезанный по bbox арт и слот с запасом под счётчик.
	var art_cropped := false
	## v20: плитки сетки (modern); пусто — legacy-режим с block_width.
	var tile_rects: Array = []
	var sep_rects: Array = []
	## ПЛАВНЫЕ ЗНАЧЕНИЯ БК: данные приходят из weapons, показ догоняет цель в _process.
	var _shown_ammo: Dictionary = {}          # индекс плитки -> показываемое число (float)
	var _shown_fill: Dictionary = {}          # индекс плитки -> показываемая доля заливки (float 0..1)
	var _shown_in_belt: Dictionary = {}       # индекс -> показываемая лента (float), для MG «лента/запас»
	var _shown_spare: Dictionary = {}         # индекс -> показываемый запас (float)
	var _anim_active := false
	## Цифры БК подходят к цели за AMMO_ANIM_S, но не медленнее AMMO_MIN_RATE
	## патронов/с; заливка — за FILL_ANIM_S.
	const AMMO_ANIM_S := 0.45
	const AMMO_MIN_RATE := 40.0
	const FILL_ANIM_S := 0.4
	signal weapon_clicked(index: int)
	## Правый клик по плитке: суб-меню выбора ракеты (РПГ-7, обрабатывает HUD).
	signal weapon_right_clicked(index: int)
	## v8: общий градиент боксов (создаётся один раз на процесс).
	static var _grad_style: StyleBoxTexture = null

	static func _gradient_style() -> StyleBoxTexture:
		if _grad_style != null:
			return _grad_style
		# Градиент от чёрного вверху к зелёному внизу (плавный, 5 стопов).
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
		grad.colors = PackedColorArray([
			Color(0.0, 0.0, 0.0, 0.0),
			Color(0.017, 0.119, 0.051, 0.25),
			Color(0.0425, 0.272, 0.119, 0.50),
			Color(0.0765, 0.425, 0.187, 0.75),
			Color(0.0935, 0.527, 0.2295, 0.95),
		])
		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.width = 8
		tex.height = 256
		tex.fill_from = Vector2(0.0, 0.0)
		tex.fill_to = Vector2(0.0, 1.0)
		_grad_style = StyleBoxTexture.new()
		_grad_style.texture = tex
		_grad_style.draw_center = true
		return _grad_style

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_exited.connect(_on_mouse_exited)
		# Плавность БК: показ счётчиков/заливки догоняет цель покадрово.
		set_process(true)
		# v13c: арт уже с alpha-каналом; обычное alpha-смешение (без additive)
		# сохраняет тонкие внутренние линии: они остаются прозрачными и на их
		# месте виден фон. Без mipmaps, иначе линии размываются мип-уровнями.
		_art_layer = WeaponArtLayer.new()
		_art_layer.name = "ArtLayer"
		_art_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# v22: обычное смешение (MIX), чтобы белый арт оставался белым, а не
		# складывался с зелёным фоном; внутренние линии в текстуре прозрачные.
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MIX
		_art_layer.material = mat
		_art_layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_art_layer.set("strip", self)
		add_child(_art_layer)
		_art_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_text_layer = WeaponTextLayer.new()
		_text_layer.name = "TextLayer"
		_text_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_text_layer.set("strip", self)
		add_child(_text_layer)
		_text_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func refresh() -> void:
		queue_redraw()
		if _art_layer != null:
			_art_layer.queue_redraw()
		if _text_layer != null:
			_text_layer.queue_redraw()
		# Плавность БК: подхватить цели из новых данных и запустить догон.
		_sync_anim_targets()

	## плавные значения БК: цифры и заливка подходят к цели за AMMO_ANIM_S/FILL_ANIM_S
	func _process(delta: float) -> void:
		if not _anim_active:
			return
		var changed := false
		var all_done := true
		for i in weapons.size():
			var w: Dictionary = weapons[i]
			if not _shown_ammo.has(i):
				# Новая плитка (панель пересобрана) — значения берутся сразу,
				# без анимации с нуля.
				_shown_ammo[i] = float(w.get("ammo_total", 0))
				_shown_fill[i] = float(_block_state(w)["fill"])
				_shown_in_belt[i] = float(w.get("in_belt", 0))
				_shown_spare[i] = float(w.get("spare", 0))
				continue
			var target_ammo := float(w.get("ammo_total", 0))
			var shown_ammo := float(_shown_ammo[i])
			var next_ammo := move_toward(shown_ammo, target_ammo,
				maxf(absf(target_ammo - shown_ammo) / AMMO_ANIM_S, AMMO_MIN_RATE) * delta)
			if next_ammo != shown_ammo:
				_shown_ammo[i] = next_ammo
				changed = true
			if next_ammo != target_ammo:
				all_done = false
			var target_fill := float(_block_state(w)["fill"])
			var shown_fill := float(_shown_fill[i])
			var next_fill := move_toward(shown_fill, target_fill, delta / FILL_ANIM_S)
			if next_fill != shown_fill:
				_shown_fill[i] = next_fill
				changed = true
			if next_fill != target_fill:
				all_done = false
			if String(w.get("kind", "rifle")) == "mg":
				var target_belt := float(w.get("in_belt", 0))
				var shown_belt := float(_shown_in_belt[i])
				var next_belt := move_toward(shown_belt, target_belt,
					maxf(absf(target_belt - shown_belt) / AMMO_ANIM_S, AMMO_MIN_RATE) * delta)
				if next_belt != shown_belt:
					_shown_in_belt[i] = next_belt
					changed = true
				if next_belt != target_belt:
					all_done = false
				var target_spare := float(w.get("spare", 0))
				var shown_spare := float(_shown_spare[i])
				var next_spare := move_toward(shown_spare, target_spare,
					maxf(absf(target_spare - shown_spare) / AMMO_ANIM_S, AMMO_MIN_RATE) * delta)
				if next_spare != shown_spare:
					_shown_spare[i] = next_spare
					changed = true
				if next_spare != target_spare:
					all_done = false
		if changed:
			refresh()
		if all_done:
			_anim_active = false

	## Плавность: зафиксировать цели для новых плиток (сразу, без анимации с нуля)
	## и включить покадровый догон для текущих данных.
	func _sync_anim_targets() -> void:
		if weapons.is_empty():
			return
		for i in weapons.size():
			var w: Dictionary = weapons[i]
			if not _shown_ammo.has(i):
				_shown_ammo[i] = float(w.get("ammo_total", 0))
			if not _shown_fill.has(i):
				_shown_fill[i] = float(_block_state(w)["fill"])
			if not _shown_in_belt.has(i):
				_shown_in_belt[i] = float(w.get("in_belt", 0))
			if not _shown_spare.has(i):
				_shown_spare[i] = float(w.get("spare", 0))
		_anim_active = true

	## Показываемая доля заливки плитки: плавное значение, иначе запасной вариант.
	func _shown_fill_of(i: int, fallback: float) -> float:
		if i >= 0 and _shown_fill.has(i):
			return clampf(float(_shown_fill[i]), 0.0, 1.0)
		return clampf(fallback, 0.0, 1.0)

	func _on_mouse_exited() -> void:
		if hover_index != -1:
			hover_index = -1
			refresh()

	func block_rect(i: int) -> Rect2:
		if i < 0 or i >= weapons.size():
			return Rect2()
		if not tile_rects.is_empty() and i < tile_rects.size():
			return tile_rects[i]
		return Rect2(float(i) * (block_width + GAP), 0.0, block_width, size.y)

	func _index_at(pos: Vector2) -> int:
		for i in weapons.size():
			if block_rect(i).has_point(pos):
				return i
		return -1

	## Текст счётчика БК по ПОКАЗЫВАЕМЫМ значениям (плавно догоняют данные).
	## Записи показа ещё нет — берём как раньше, из данных плитки.
	func _ammo_text_at(i: int) -> String:
		if i < 0 or i >= weapons.size():
			return ""
		var w: Dictionary = weapons[i]
		if String(w.get("kind", "rifle")) == "mg":
			if _shown_in_belt.has(i) and _shown_spare.has(i):
				return "%d/%d" % [int(round(float(_shown_in_belt[i]))), int(round(float(_shown_spare[i])))]
			return "%d/%d" % [int(w.get("in_belt", 0)), int(w.get("spare", 0))]
		if _shown_ammo.has(i):
			return "%d" % int(round(float(_shown_ammo[i])))
		return "%d" % int(w.get("ammo_total", 0))

	func _tooltip_for(i: int) -> String:
		if i < 0 or i >= weapons.size():
			return ""
		var w: Dictionary = weapons[i]
		var state := "вкл"
		if bool(w.get("reloading", false)):
			state = "перезарядка"
		elif int(w.get("ammo_total", 0)) <= 0:
			state = "нет БК"
		elif not bool(w.get("enabled", true)):
			state = "выкл"
		var mode_text := ""
		if String(w.get("kind", "rifle")) == "mg":
			mode_text = " · режим: %s" % ("длинные" if String(w.get("mode", "long")) == "long" else "короткие")
		var tip := "%s · %s · БК: %s%s" % [
			String(w.get("name", "?")), state, _ammo_text_at(i), mode_text]
		var rocket_text := String(w.get("rocket_tooltip", ""))
		if rocket_text != "":
			tip += "\n" + rocket_text
		return tip + "\nКлик — выключить/включить блок."

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var idx := _index_at(event.position)
			if idx != hover_index:
				hover_index = idx
				tooltip_text = _tooltip_for(idx)
				refresh()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var idx := _index_at(event.position)
			if idx >= 0 and not bool(weapons[idx].get("reloading", false)):
				weapons[idx]["enabled"] = not bool(weapons[idx].get("enabled", true))
				tooltip_text = _tooltip_for(idx)
				refresh()
				weapon_clicked.emit(idx)
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var idx := _index_at(event.position)
			if idx >= 0:
				weapon_right_clicked.emit(idx)
			accept_event()

	func _draw() -> void:
		if weapons.is_empty():
			return
		# v13: фон/градиент/разделители — здесь; арты и тексты — в дочерних слоях.
		if not tile_rects.is_empty():
			for rect in tile_rects:
				if rect.size.x < 20.0 or rect.size.y < 20.0:
					continue
				_draw_block_bg(rect)
			# v20: 1px разделители между плитками сетки.
			for sep in sep_rects:
				draw_rect(sep, C_DIV)
			return
		for i in weapons.size():
			var rect := block_rect(i)
			if rect.size.x < 40.0 or rect.size.y < 40.0:
				continue
			_draw_block_bg(rect)
		# v11: разделители 1px между ячейками оружия (без рамок боксов).
		for i in range(1, weapons.size()):
			var sx := block_rect(i).position.x - 1.0
			draw_line(Vector2(sx, 0.0), Vector2(sx, size.y), C_DIV, 1.0)

	func _draw_block_bg(rect: Rect2) -> void:
		var bw := rect.size.x
		var bh := rect.size.y
		var x := rect.position.x
		var y := rect.position.y
		# v22: градиент от чёрного вверху к зелёному внизу (StyleBoxTexture +
		# вертикальный GradientTexture2D), без тёмной «базы» и резкой половины.
		draw_style_box(_gradient_style(), Rect2(x, y, bw, bh))

	## v13: состояние заливки БК/перезарядки для ячейки (как в v12, без изменений).
	## index >= 0 — заливка берётся из ПОКАЗЫВАЕМОЙ доли (плавная анимация БК).
	func _block_state(w: Dictionary, tile_w: float = -1.0, index: int = -1) -> Dictionary:
		var enabled := bool(w.get("enabled", true))
		var ammo_total := int(w.get("ammo_total", 0))
		var ammo_max := int(w.get("ammo_max", 0))
		var reloading := bool(w.get("reloading", false))
		var reload_progress := float(w.get("reload_progress", 0.0))
		var empty := ammo_total <= 0 and not reloading
		var fill := 0.0
		if reloading:
			fill = clampf(reload_progress, 0.0, 1.0)
		elif ammo_max > 0:
			fill = clampf(float(ammo_total) / float(ammo_max), 0.0, 1.0)
		if index >= 0 and _shown_fill.has(index):
			fill = clampf(float(_shown_fill[index]), 0.0, 1.0)
		var width_for_fill := block_width if tile_w < 0.0 else tile_w
		return {
			"enabled": enabled,
			"empty": empty,
			"reloading": reloading,
			"fill": fill,
			# v13d: заливка горизонтальная — яркая часть слева, убывает вправо.
			"clip_right": width_for_fill * fill,
			"full_cover": fill >= 0.999 and enabled and not empty and not reloading,
		}

	## v13: арт автора для типа оружия; грузится один раз (кэш на процесс).
	## resize до размеров слота внутри бокса, пропорции через вписывание.
	static func _art_texture(kind: String, cropped: bool = false) -> Texture2D:
		var cache_key := kind + ("_crop" if cropped else "")
		if _art_cache.has(cache_key):
			return _art_cache[cache_key]
		var file := ""
		if kind == "rifle":
			file = "sg71.png"
		elif kind == "mg":
			file = "mg71.png"
		if file == "" or not FileAccess.file_exists(ART_DIR + file):
			_art_cache[cache_key] = null
			return null
		var bytes := FileAccess.get_file_as_bytes(ART_DIR + file)
		var img := Image.new()
		if img.load_png_from_buffer(bytes) != OK:
			_art_cache[cache_key] = null
			return null
		if cropped:
			# v19b: кроп по bbox + 4px паддинга, но БЕЗ ресайза при загрузке —
			# полное разрешение остаётся, масштабирует GPU (mipmaps + linear),
			# поэтому глиф не мылится.
			var box := _art_bbox(img)
			if box.size.x > 4 and box.size.y > 4:
				var pad := 4
				var x0 := maxi(box.position.x - pad, 0)
				var y0 := maxi(box.position.y - pad, 0)
				var x1 := mini(box.position.x + box.size.x + pad, img.get_width())
				var y1 := mini(box.position.y + box.size.y + pad, img.get_height())
				img = img.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
		img.generate_mipmaps()
		var tex := ImageTexture.create_from_image(img)
		_art_cache[cache_key] = tex
		return tex

	## v19: bbox пикселей, которые не полностью прозрачные и не чёрные.
	static func _art_bbox(img: Image) -> Rect2i:
		var w := img.get_width()
		var h := img.get_height()
		var min_x := w
		var min_y := h
		var max_x := -1
		var max_y := -1
		for y in h:
			for x in w:
				var c := img.get_pixel(x, y)
				if c.a < 0.04:
					continue
				if c.r + c.g + c.b < 0.05:
					continue
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
		if max_x < min_x or max_y < min_y:
			return Rect2i(0, 0, w, h)
		return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)

	static func _fit_rect(tex: Texture2D, slot: Rect2) -> Rect2:
		var ts := Vector2(tex.get_size())
		if ts.x <= 0.0 or ts.y <= 0.0:
			return slot
		var scale := minf(slot.size.x / ts.x, slot.size.y / ts.y)
		var fit := Vector2(ts.x * scale, ts.y * scale)
		return Rect2(slot.position + (slot.size - fit) * 0.5, fit)

	## v20: метрики текста/слота плитки в зависимости от её ширины.
	## v21: арт масштабируется по всей плитке, текст поверх него на подложке.
	func _tile_metrics(rect: Rect2, w: Dictionary) -> Dictionary:
		var tw := rect.size.x
		var name_font := 9 if tw >= 140.0 else (8 if tw >= 90.0 else 7)
		var mode_font := 7 if tw >= 140.0 else 6
		var counter_font := name_font
		var name_y := rect.position.y + float(name_font) + 3.0
		var mode_y := name_y + float(mode_font) + 4.0
		var counter_baseline := rect.position.y + rect.size.y - 5.0
		# v21: слот арта не зависит от текста — вся плитка с отступами 4 px.
		var slot := Rect2(
			rect.position.x + 4.0,
			rect.position.y + 4.0,
			maxf(rect.size.x - 8.0, 4.0),
			maxf(rect.size.y - 8.0, 4.0)
		)
		return {
			"name_font": name_font,
			"mode_font": mode_font,
			"counter_font": counter_font,
			"name_y": name_y,
			"mode_y": mode_y,
			"counter_baseline": counter_baseline,
			"slot": slot,
		}

	## Рисование артов на слое MIX (вызывается из WeaponArtLayer._draw).
	##
	## Юнит-2: в Modern-режиме (art_cropped) ВСЕ картинки блока масштабируются
	## ОДНИМ коэффициентом. Раньше каждая вписывалась в свой слот независимо,
	## поэтому пулемёт (у него в плитке ещё строка режима, слот ниже) получался
	## заметно мельче винтовки. Коэффициент = min по всем видам оружия блока из
	## (ширина плитки / ширина картинки, высота плитки / высота картинки):
	## каждая картинка целиком влезает в свою плитку (с отступами 4 px) и при
	## этом максимально крупная. Центрирование — по центру плитки.
	func _paint_art(canvas: CanvasItem) -> void:
		var common_scale := _common_art_scale()
		for i in weapons.size():
			var w: Dictionary = weapons[i]
			var rect := block_rect(i)
			if rect.size.x < 40.0 or rect.size.y < 40.0:
				continue
			var tex := _art_texture(String(w.get("kind", "rifle")), art_cropped)
			if tex == null:
				continue
			var fit: Rect2
			if art_cropped:
				# Слот — вся плитка с отступами 4 px; текст рисуется поверх.
				var slot: Rect2 = _tile_metrics(rect, w)["slot"]
				var fit_size := Vector2(tex.get_size()) * common_scale
				fit = Rect2(slot.position + (slot.size - fit_size) * 0.5, fit_size)
			else:
				var legacy_slot := Rect2(
					rect.position + Vector2(3.0, 3.0),
					rect.size - Vector2(6.0, 6.0)
				)
				fit = _fit_rect(tex, legacy_slot)
			var st := _block_state(w, rect.size.x)
			# Заливка арта — по ПОКАЗЫВАЕМОЙ доле (плавная анимация БК).
			var shown_fill := _shown_fill_of(i, float(st["fill"]))
			var tx_size := Vector2(tex.get_size())
			# Тусклый полный силуэт (кроме 100% БК / выключенного / пустого).
			if bool(st["enabled"]) and not bool(st["empty"]) and not bool(st["reloading"]):
				if not bool(st["full_cover"]):
					canvas.draw_texture_rect(tex, fit, false, Color(1.0, 1.0, 1.0, 0.16))
			else:
				# v22: белый однотонный арт; выключенное/пустое — серое.
				canvas.draw_texture_rect(tex, fit, false, Color(0.62, 0.62, 0.62, 0.45))
			# v13d: яркая часть СЛЕВА (заливка убывает справа налево,
			# при перезарядке возвращается слева направо).
			if not bool(st["enabled"]) and not bool(st["reloading"]):
				continue
			var clip_right := rect.position.x + rect.size.x * shown_fill
			var vis_left := fit.position.x
			var vis_right := minf(fit.position.x + fit.size.x, clip_right)
			if vis_right <= vis_left:
				continue
			var src_w := (vis_right - vis_left) / fit.size.x * tx_size.x
			canvas.draw_texture_rect_region(
				tex,
				Rect2(vis_left, fit.position.y, vis_right - vis_left, fit.size.y),
				Rect2(0.0, 0.0, src_w, tx_size.y),
				Color(1.0, 1.0, 1.0, 0.92)
			)

	## Юнит-2: единый коэффициент масштаба картинок блока (только Modern).
	## min по всем видам оружия блока из вписывания в плитку (с отступами 4 px).
	## 1.0 — если картинок нет.
	func _common_art_scale() -> float:
		if not art_cropped:
			return 1.0
		var common := INF
		for i in weapons.size():
			var w: Dictionary = weapons[i]
			var rect := block_rect(i)
			if rect.size.x < 40.0 or rect.size.y < 40.0:
				continue
			var tex := _art_texture(String(w.get("kind", "rifle")), art_cropped)
			if tex == null:
				continue
			var tex_size := Vector2(tex.get_size())
			if tex_size.x <= 0.0 or tex_size.y <= 0.0:
				continue
			var slot: Rect2 = _tile_metrics(rect, w)["slot"]
			var scale := minf(slot.size.x / tex_size.x, slot.size.y / tex_size.y)
			common = minf(common, scale)
		return common if common != INF else 1.0

	## Тексты/счётчики и серый плейсхолдер для оружия без арта.
	func _paint_text(canvas: CanvasItem) -> void:
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font
		for i in weapons.size():
			var rect := block_rect(i)
			if rect.size.x < 40.0 or rect.size.y < 40.0:
				continue
			if _art_texture(String(weapons[i].get("kind", "rifle")), art_cropped) == null:
				_draw_fallback_parts(canvas, rect, weapons[i], i)
			_paint_block_text(canvas, font, rect, weapons[i], i)

	## Прежний векторный плейсхолдер (если для оружия нет файла арта).
	func _draw_fallback_parts(canvas: CanvasItem, rect: Rect2, w: Dictionary, index: int = -1) -> void:
		var bw := rect.size.x
		var bh := rect.size.y
		var x := rect.position.x
		var y := rect.position.y
		var kind := String(w.get("kind", "rifle"))
		var st := _block_state(w, bw, index)
		var parts: Array = MG_PARTS if kind == "mg" else RIFLE_PARTS
		# Заливка плейсхолдера — по ПОКАЗЫВАЕМОЙ доле (плавная анимация БК).
		var shown_fill := _shown_fill_of(index, float(st["fill"]))
		var clip_right := x + bw * shown_fill
		for part in parts:
			var p := Rect2(x + bw * part.position.x, y + bh * part.position.y, bw * part.size.x, bh * part.size.y)
			if not bool(st["enabled"]) or bool(st["empty"]) or bool(st["reloading"]):
				var grey := Color(0.48, 0.50, 0.47, 0.34) if not bool(st["enabled"]) else Color(0.55, 0.57, 0.54, 0.6)
				canvas.draw_rect(p, grey)
				if bool(st["reloading"]):
					var rright := minf(p.position.x + p.size.x, clip_right)
					if rright > p.position.x:
						canvas.draw_rect(Rect2(p.position.x, p.position.y, rright - p.position.x, p.size.y), Color(0.95, 1.0, 0.97, 0.95))
				continue
			if not bool(st["full_cover"]):
				canvas.draw_rect(p, Color(0.8, 1.0, 0.866667, 0.22))
			var rright := minf(p.position.x + p.size.x, clip_right)
			if rright > p.position.x:
				canvas.draw_rect(Rect2(p.position.x, p.position.y, rright - p.position.x, p.size.y), Color(0.95, 1.0, 0.97, 0.95))

	## v13: дочерние слои (additive-арт и текст сверху).
	class WeaponArtLayer extends Control:
		var strip: Control = null
		func _draw() -> void:
			if strip != null:
				strip.call("_paint_art", self)

	class WeaponTextLayer extends Control:
		var strip: Control = null
		func _draw() -> void:
			if strip != null:
				strip.call("_paint_text", self)

	func _paint_block_text(canvas: CanvasItem, font: Font, rect: Rect2, w: Dictionary, index: int = -1) -> void:
		var bw := rect.size.x
		var bh := rect.size.y
		var x := rect.position.x
		var y := rect.position.y
		var kind := String(w.get("kind", "rifle"))
		var enabled := bool(w.get("enabled", true))
		var ammo_total := int(w.get("ammo_total", 0))
		var reloading := bool(w.get("reloading", false))
		var empty := ammo_total <= 0 and not reloading
		var active := enabled and ammo_total > 0 and not reloading

		# Имя оружия — без подложки (не закрывает арт): обводка + основной текст.
		var metrics := _tile_metrics(rect, w)
		var name_col := C_TEXT if enabled else Color(0.8, 1.0, 0.866667, 0.38)
		var name_text := String(w.get("name", "?"))
		var name_pos := Vector2(x + 5.0, float(metrics["name_y"]))
		var name_font := int(metrics["name_font"])
		canvas.draw_string(font, name_pos + Vector2(1.0, 1.0), name_text, HORIZONTAL_ALIGNMENT_LEFT, bw - 10.0, name_font, Color(0.0, 0.0, 0.0, 0.8))
		canvas.draw_string(font, name_pos, name_text, HORIZONTAL_ALIGNMENT_LEFT, bw - 10.0, name_font, name_col)

		# Индикатор режима MG (режимы — не отдельные оружия; переключаются в Б4).
		# v22: без подложки — обводка + основной текст, как у имени.
		if kind == "mg":
			var mode_text := "РЕЖИМ: ДЛИННЫЕ" if String(w.get("mode", "long")) == "long" else "РЕЖИМ: КОРОТКИЕ"
			var mode_col := C_MAIN if enabled else Color(0.8, 1.0, 0.866667, 0.38)
			var mode_pos := Vector2(x + 5.0, float(metrics["mode_y"]))
			var mode_font := int(metrics["mode_font"])
			canvas.draw_string(font, mode_pos + Vector2(1.0, 1.0), mode_text, HORIZONTAL_ALIGNMENT_LEFT, bw - 10.0, mode_font, Color(0.0, 0.0, 0.0, 0.8))
			canvas.draw_string(font, mode_pos, mode_text, HORIZONTAL_ALIGNMENT_LEFT, bw - 10.0, mode_font, mode_col)

		# Счётчик БК ВНУТРИ бокса (v22: без подложки — обводка + основной текст).
		# Показываемое значение — плавное (анимация в _process).
		var counter := _ammo_text_at(index)
		var count_col := C_MAIN
		if not enabled:
			count_col = Color(0.8, 1.0, 0.866667, 0.38)
		elif empty:
			count_col = Color(0.95, 1.0, 0.97, 0.95)
		elif reloading:
			count_col = Color(0.95, 1.0, 0.97, 0.95)
		elif not active:
			count_col = C_DEAD
		var counter_pos := Vector2(x + 5.0, float(metrics["counter_baseline"]))
		var counter_font := int(metrics["counter_font"])
		canvas.draw_string(
			font, counter_pos + Vector2(1.0, 1.0), counter,
			HORIZONTAL_ALIGNMENT_RIGHT, bw - 10.0, counter_font, Color(0.0, 0.0, 0.0, 0.8)
		)
		canvas.draw_string(
			font, counter_pos, counter,
			HORIZONTAL_ALIGNMENT_RIGHT, bw - 10.0, counter_font, count_col
		)
