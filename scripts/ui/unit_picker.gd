extends Control
## Экран выбора отряда — полноэкранный оверлей редактора ростера (roster_editor.gd)
## в стиле Wargame. Открывается кликом по строке раздела (или по «+» в ней).
##
## Разметка на весь экран, три колонки и нижняя полоса:
##   ЛЕВАЯ (300): заголовок раздела и вертикальный список КАРТОЧЕК отрядов
##     (Button 276×64 без текста: цветной квадрат стороны 48×30, название
##     (font_size 12) и цена «<N> очк.» (font_size 10)). Карточка, на которую
##     не хватает очков (цена + потраченное > лимит), — disabled с текстом
##     «не хватает очков». У выбранной карточки рамка 2 px ярко-зелёная, у
##     остальных 1 px тусклая. base_id лежит в метаданных кнопки.
##   ЦЕНТР (EXPAND_FILL): 3D-вьювер ВСЕГО отряда в строю. Построен программно:
##     SubViewportContainer (stretch) + SubViewport (own_world_3d, UPDATE_ALWAYS)
##     + WorldEnvironment (тёмно-зелёный фон, ambient 0.6) + DirectionalLight3D
##     + SquadRoot + Camera3D (перспектива, fov 50). Бойцы — заглушки-боксы
##     0.6×1.75×0.45 (как SOLDIER_SIZE в infantry_visual.gd) цвета стороны;
##     строй по formation карточки (columns, spacing, rank_gap), центр строя в
##     origin. ЛМБ-драг — вращение SquadRoot по Y, колесо — дистанция камеры
##     ×(1 ± 0.1) в пределах [0.5×, 2×] исходной, R — сброс. Курсор захватывается
##     только на время драга (как в army_painter.gd).
##   ПРАВАЯ (360): название отряда (font_size 20), квадрат стороны 64×40, строки
##     характеристик из ARMY_ROSTER._base_def(base_id), список оружия бойцов и
##     внизу «В ростере: N» — сколько отрядов этого типа уже в ростере.
## Внизу справа: [ОТМЕНА] [ДОБАВИТЬ В РОСТЕР]. «ДОБАВИТЬ» шлёт picked(base_id)
## и закрывается (disabled-карточка — ничего не делает); «ОТМЕНА» / Esc шлют
## cancelled и закрываются. Начальный выбор — первая доступная карточка.
##
## Поля side, section_code, section_title, side_title, weapons, limit_points,
## spent_points, candidates, squad_titles и in_roster_counts задаёт вызывающий
## (roster_editor.gd) ДО add_child. candidates — доступные отряды раздела у
## стороны ростера; in_roster_counts — {base_id: сколько уже в ростере}.
##
## ArmyRoster / RosterLoadout подключаются preload-константами, а не class_name.

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")

signal picked(base_id: String)
signal cancelled

const SIDE_PLAYER := 0
## Цвета сторон: Шварцвальден — цвет НСР, Пропатрия — свой (как в roster_setup.gd).
const SIDE_COLORS := [Color(0.36, 0.42, 0.28), Color(0.42, 0.28, 0.20)]
## Плейсхолдер-«изображение» стороны: в карточке 48×30, в правой колонке 64×40.
const CARD_ICON_W := 48
const CARD_ICON_H := 30
const FLAG_W := 64
const FLAG_H := 40
## Колонки и карточка списка.
const LEFT_WIDTH := 300
const RIGHT_WIDTH := 360
const CARD_W := 276
const CARD_H := 64
const CARD_NAME_FONT_SIZE := 12
const CARD_PRICE_FONT_SIZE := 10
const SECTION_TITLE_FONT_SIZE := 16
const TITLE_FONT_SIZE := 20
## Подложки и рамки карточек: выбранная — 2 px ярко-зелёная, прочие — 1 px тусклая.
const CARD_BG := Color(0.0, 0.05, 0.02, 0.72)
const CARD_BG_HOVER := Color(0.06, 0.16, 0.09, 0.82)
const CARD_BORDER_SELECTED := Color(0.4, 1.0, 0.6, 1.0)
const CARD_BORDER := Color(0.4, 1.0, 0.6, 0.35)
const CARD_BORDER_DISABLED := Color(0.2, 0.5, 0.3, 0.6)
const CARD_BORDER_WIDTH_SELECTED := 2
const CARD_BORDER_WIDTH := 1
## Вьювер отряда: бокс бойца (как SOLDIER_SIZE в infantry_visual.gd), фон, свет.
const SOLDIER_SIZE := Vector3(0.6, 1.75, 0.45)
const SOLDIER_ROUGHNESS := 0.95
const VIEWER_BG := Color(0.02, 0.08, 0.04)
const VIEWER_AMBIENT_ENERGY := 0.6
const LIGHT_ROTATION_DEGREES := Vector3(-45.0, -35.0, 0.0)
const LIGHT_ENERGY := 1.0
const CAMERA_FOV := 50.0
## Камера смотрит на центр строя на высоте 0.9; дистанция зависит от размера строя:
## max(6.0, 1.3 * max(width, depth) + 4.0); позиция = центр + (0, dist*0.45, -dist).
const CAMERA_TARGET_Y := 0.9
const CAMERA_DIST_MIN := 6.0
const CAMERA_DIST_SPAN := 1.3
const CAMERA_DIST_MARGIN := 4.0
const CAMERA_HEIGHT_FACTOR := 0.45
## Управление вьювером: yaw — rad на пиксель драга; колесо — шаг ×(1 ± 0.1),
## дистанция в пределах [0.5×, 2×] исходной под выбранный отряд.
const YAW_SENSITIVITY := 0.005
const ZOOM_STEP := 0.1
const ZOOM_MIN_FACTOR := 0.5
const ZOOM_MAX_FACTOR := 2.0
## Строй по умолчанию, если formation в карточке отряда нет.
const DEFAULT_COLUMNS := 5
const DEFAULT_SPACING := 1.5
const DEFAULT_RANK_GAP := 1.6

## Задаются вызывающим до add_child (см. roster_editor.gd).
var side: int = 0
var section_code: String = ""
var section_title: String = ""
var side_title: String = ""
var weapons: Dictionary = {}
var limit_points: int = 0
var spent_points: int = 0
var candidates: Array[String] = []
## Названия отрядов (id карточки -> название): таблица SQUAD_TITLES редактора.
var squad_titles: Dictionary = {}
## Сколько отрядов этого типа уже в ростере (для «В ростере: N»): либо карта
## {base_id: count} (in_roster_counts), либо одно число (in_roster_count).
var in_roster_count: int = 0
var in_roster_counts: Dictionary = {}

var _cards_box: VBoxContainer = null
## Карточки списка: base_id -> Button.
var _card_buttons: Dictionary = {}
## base_id отрядов, на которые не хватает очков (карточка disabled).
var _disabled: Dictionary = {}
## base_id выбранной карточки.
var _selected_base_id: String = ""
var _title_label: Label = null
var _card_box: VBoxContainer = null
var _in_roster_label: Label = null
var _side_color: Color = SIDE_COLORS[0]

## Вьювер отряда: контейнер, корень строя и камера.
var _viewport_container: SubViewportContainer = null
var _squad_root: Node3D = null
var _camera: Camera3D = null
## Исходная дистанция камеры под выбранный отряд и текущая (колесо).
var _base_distance: float = CAMERA_DIST_MIN
var _distance: float = CAMERA_DIST_MIN
var _yaw: float = 0.0
var _dragging: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if weapons.is_empty():
		weapons = DataLoader.load_weapons()
	if side < 0 or side >= SIDE_COLORS.size():
		side = SIDE_PLAYER
	# Цвет стороны — по стороне РОСТЕРА (ARMY_ROSTER.roster_side), а не по полю
	# side: поле side — номер игрока и сторону ростера не задаёт.
	var side_code: String = ARMY_ROSTER.roster_side
	if side_code in ["propatria", "allies_joint"]:
		_side_color = Color(0.42, 0.28, 0.20)
	else:
		_side_color = Color(0.36, 0.42, 0.28)
	_build_ui()
	UISkin.decorate(self)
	_fill_list()


# ==========================================================================
# ИНТЕРФЕЙС
# ==========================================================================

func _build_ui() -> void:
	# Уголки рамок (ui_corner.gd) этому экрану не нужны: корень и его панели
	# помечаются до UISkin.decorate() — _decorate_panel пропустит их.
	set_meta("no_corners", true)

	# Фон: непрозрачный процедурный шейдер (UISkin.add_roster_background) вместо
	# прежнего полупрозрачного Dim — под ним не просвечивает редактор ростера.
	# Отдельный держатель: фон первым ребёнком, под всей разметкой.
	var bg_holder := Control.new()
	bg_holder.name = "BgHolder"
	bg_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg_holder)
	move_child(bg_holder, 0)
	UISkin.add_roster_background(bg_holder)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)

	var box := VBoxContainer.new()
	box.name = "RootBox"
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	var columns := HBoxContainer.new()
	columns.name = "Columns"
	columns.add_theme_constant_override("separation", 12)
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(columns)

	columns.add_child(_build_left_column())
	# Центр: обычный Control-держатель (его минимальный размер 0, поэтому
	# SubViewportContainer не раздвигает колонки своим размером вьюпорта),
	# вьювер растянут по нему якорями.
	var viewer_holder := Control.new()
	viewer_holder.name = "ViewerHolder"
	viewer_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewer_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewer_holder.clip_contents = true
	viewer_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_child(viewer_holder)
	var viewer := _build_viewer()
	viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewer_holder.add_child(viewer)
	columns.add_child(_build_right_column())

	var buttons := HBoxContainer.new()
	buttons.name = "ButtonsRow"
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	var cancel_button := Button.new()
	cancel_button.name = "CancelButton"
	cancel_button.text = "ОТМЕНА"
	cancel_button.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_button)
	var add_button := Button.new()
	add_button.name = "AddButton"
	add_button.text = "ДОБАВИТЬ В РОСТЕР"
	add_button.pressed.connect(_on_add_pressed)
	buttons.add_child(add_button)
	box.add_child(buttons)


## Левая колонка: заголовок раздела и список карточек отрядов.
func _build_left_column() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "LeftPanel"
	panel.custom_minimum_size = Vector2(LEFT_WIDTH, 0)
	panel.set_meta("no_corners", true)
	var inner := _make_margin(12)
	panel.add_child(inner)
	var box := VBoxContainer.new()
	box.name = "LeftBox"
	box.add_theme_constant_override("separation", 8)
	inner.add_child(box)
	var label := Label.new()
	label.name = "SectionTitleLabel"
	label.text = section_title
	label.clip_text = true
	label.add_theme_font_size_override("font_size", SECTION_TITLE_FONT_SIZE)
	box.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.name = "CardsScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_cards_box = VBoxContainer.new()
	_cards_box.name = "CardsBox"
	_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_cards_box)
	return panel


## Правая колонка: карточка юнита — название, изображение, строки характеристик,
## список оружия и «В ростере: N».
func _build_right_column() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "RightPanel"
	panel.custom_minimum_size = Vector2(RIGHT_WIDTH, 0)
	panel.set_meta("no_corners", true)
	var inner := _make_margin(12)
	panel.add_child(inner)
	var box := VBoxContainer.new()
	box.name = "RightBox"
	box.add_theme_constant_override("separation", 8)
	inner.add_child(box)
	_title_label = Label.new()
	_title_label.name = "SquadTitleLabel"
	_title_label.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	_title_label.clip_text = true
	box.add_child(_title_label)
	var side_image := TextureRect.new()
	side_image.name = "SideImage"
	side_image.custom_minimum_size = Vector2(FLAG_W, FLAG_H)
	side_image.texture = _side_texture(FLAG_W, FLAG_H)
	side_image.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(side_image)
	_card_box = VBoxContainer.new()
	_card_box.name = "CardBox"
	_card_box.add_theme_constant_override("separation", 4)
	_card_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_card_box)
	_in_roster_label = Label.new()
	_in_roster_label.name = "InRosterLabel"
	_in_roster_label.text = "В ростере: %d" % in_roster_count
	box.add_child(_in_roster_label)
	return panel


## Центр: вьювер ВСЕГО отряда в строю — SubViewportContainer + собственный мир.
func _build_viewer() -> SubViewportContainer:
	var container := SubViewportContainer.new()
	container.name = "ViewerContainer"
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_STOP
	container.set_meta("no_corners", true)
	_viewport_container = container

	var viewport := SubViewport.new()
	viewport.name = "Viewer"
	viewport.own_world_3d = true
	viewport.size = Vector2i(640, 480)
	# SubViewportContainer со stretch=true всё равно рендерит каждый кадр —
	# UPDATE_ALWAYS надёжнее, чем WHEN_VISIBLE.
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	container.add_child(viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = VIEWER_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 1.0, 1.0, 1.0)
	env.ambient_light_energy = VIEWER_AMBIENT_ENERGY
	var world_env := WorldEnvironment.new()
	world_env.name = "ViewerEnvironment"
	world_env.environment = env
	viewport.add_child(world_env)

	var light := DirectionalLight3D.new()
	light.name = "ViewerLight"
	light.rotation_degrees = LIGHT_ROTATION_DEGREES
	light.light_color = Color(1.0, 1.0, 1.0, 1.0)
	light.light_energy = LIGHT_ENERGY
	light.shadow_enabled = false
	viewport.add_child(light)

	_squad_root = Node3D.new()
	_squad_root.name = "SquadRoot"
	viewport.add_child(_squad_root)

	_camera = Camera3D.new()
	_camera.name = "ViewerCamera"
	_camera.fov = CAMERA_FOV
	_camera.near = 0.1
	_camera.far = 200.0
	viewport.add_child(_camera)
	_camera.current = true
	_apply_view()
	return container


func _make_margin(padding: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", padding)
	margin.add_theme_constant_override("margin_top", padding)
	margin.add_theme_constant_override("margin_right", padding)
	margin.add_theme_constant_override("margin_bottom", padding)
	return margin


## Строка карточки — отдельный Label (многострочный текст не склеиваем в один).
func _make_line(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.clip_text = true
	return label


## Плейсхолдер-«изображение» стороны width×height: тёмная окантовка 2 px,
## светлая рамка 2 px, внутри цвет стороны (та же логика, что _side_icon
## в roster_setup.gd).
func _side_texture(width: int = FLAG_W, height: int = FLAG_H) -> Texture2D:
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.05, 0.08, 0.06))
	image.fill_rect(Rect2i(2, 2, width - 4, height - 4), Color(0.85, 1.0, 0.9))
	image.fill_rect(Rect2i(4, 4, width - 8, height - 8), _side_color)
	return ImageTexture.create_from_image(image)


## Стиль карточки отряда: тёмная подложка и рамка. Выбранная — 2 px
## ярко-зелёная, остальные — 1 px тусклая; disabled — приглушённая.
func _card_style(selected: bool, enabled: bool, hover: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_BG_HOVER if (hover and enabled) else CARD_BG
	if selected:
		style.border_color = CARD_BORDER_SELECTED
	elif enabled:
		style.border_color = CARD_BORDER
	else:
		style.border_color = CARD_BORDER_DISABLED
	style.set_border_width_all(CARD_BORDER_WIDTH_SELECTED if selected else CARD_BORDER_WIDTH)
	style.set_corner_radius_all(0)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


# ==========================================================================
# КАРТОЧКИ, СПИСОК И КАРТОЧКА ОТРЯДА
# ==========================================================================

## Карточка отряда: Button 276×64 без текста, внутри — квадрат стороны и два
## Label (название, цена). base_id — в метаданных кнопки.
func _make_card(base_id: String) -> Button:
	var title := _squad_title(base_id)
	var price := _squad_price(base_id)
	var affordable := price + spent_points <= limit_points

	var button := Button.new()
	button.name = "Card_%s" % base_id
	button.text = ""
	button.custom_minimum_size = Vector2(CARD_W, CARD_H)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.tooltip_text = "%s — %d очк." % [title, price]
	button.disabled = not affordable
	button.set_meta("base_id", base_id)
	button.add_theme_stylebox_override("normal", _card_style(false, affordable, false))
	button.add_theme_stylebox_override("hover", _card_style(false, affordable, true))
	button.add_theme_stylebox_override("pressed", _card_style(false, affordable, true))
	button.add_theme_stylebox_override("disabled", _card_style(false, false, false))

	var inside := HBoxContainer.new()
	inside.name = "CardContent"
	inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inside.add_theme_constant_override("separation", 8)
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(inside)

	var icon := TextureRect.new()
	icon.name = "SideIcon"
	icon.custom_minimum_size = Vector2(CARD_ICON_W, CARD_ICON_H)
	icon.texture = _side_texture(CARD_ICON_W, CARD_ICON_H)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inside.add_child(icon)

	var text_box := VBoxContainer.new()
	text_box.name = "CardText"
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 0)
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inside.add_child(text_box)

	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = title
	name_label.clip_text = true
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", CARD_NAME_FONT_SIZE)
	text_box.add_child(name_label)

	var price_label := Label.new()
	price_label.name = "PriceLabel"
	price_label.text = "%d очк." % price if affordable else "не хватает очков"
	price_label.clip_text = true
	price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price_label.add_theme_font_size_override("font_size", CARD_PRICE_FONT_SIZE)
	text_box.add_child(price_label)
	return button


## Заполнить список карточек: disabled при нехватке очков, начальный выбор —
## первая доступная карточка (если все недоступны — первая).
func _fill_list() -> void:
	if _cards_box == null:
		return
	_clear_children(_cards_box)
	_card_buttons.clear()
	_disabled.clear()
	for base_id in candidates:
		var card := _make_card(base_id)
		card.pressed.connect(_on_card_pressed.bind(base_id))
		_cards_box.add_child(card)
		_card_buttons[base_id] = card
		if card.disabled:
			_disabled[base_id] = true
	var initial := ""
	for base_id in candidates:
		if not _disabled.has(base_id):
			initial = base_id
			break
	if initial.is_empty() and not candidates.is_empty():
		initial = candidates[0]
	if initial.is_empty():
		_title_label.text = ""
		_update_card_styles()
		return
	_select_candidate(initial)


func _on_card_pressed(base_id: String) -> void:
	if _disabled.has(base_id):
		return
	_select_candidate(base_id)


## Выбрать карточку: обновить рамки, правую колонку и строй в центре.
func _select_candidate(base_id: String) -> void:
	if not _card_buttons.has(base_id):
		return
	_selected_base_id = base_id
	_update_card_styles()
	_show_unit(base_id)


## Обновить рамки карточек: выбранная — 2 px ярко-зелёная, остальные — 1 px.
func _update_card_styles() -> void:
	for base_id in _card_buttons:
		var button: Button = _card_buttons[base_id]
		if button == null or not is_instance_valid(button):
			continue
		var selected := base_id == _selected_base_id
		var enabled := not _disabled.has(base_id)
		button.add_theme_stylebox_override("normal", _card_style(selected, enabled, false))
		button.add_theme_stylebox_override("hover", _card_style(selected, enabled, true))
		button.add_theme_stylebox_override("pressed", _card_style(selected, enabled, true))
		button.add_theme_stylebox_override("disabled", _card_style(selected, false, false))


## Обновить правую колонку и строй в центре по base_id.
func _show_unit(base_id: String) -> void:
	if base_id.is_empty():
		return
	var definition := ARMY_ROSTER._base_def(base_id)
	_title_label.text = _squad_title(base_id)
	_clear_card()
	var raw_soldiers: Variant = definition.get("soldiers", [])
	var soldiers: Array = raw_soldiers if typeof(raw_soldiers) == TYPE_ARRAY else []
	_card_box.add_child(_make_line("Бойцов: %d" % soldiers.size()))
	_card_box.add_child(_make_line("Здоровье: %s на бойца" % _format_value(definition.get("soldier_hp", 0))))
	_card_box.add_child(_make_line("Броня: %s" % _format_value(definition.get("armor", 0))))
	_card_box.add_child(_make_line("Точность: %s %%" % _format_value(definition.get("base_accuracy", 0))))
	_card_box.add_child(_make_line("Мораль: %s" % _format_value(definition.get("morale", 0))))
	_card_box.add_child(_make_line("Скорость: %s м/с" % _format_value(definition.get("move_speed", 0))))
	_card_box.add_child(_make_line("Цена: %d очк." % _squad_price(base_id)))
	var weapons_title := Label.new()
	weapons_title.name = "WeaponsTitle"
	weapons_title.text = "ВООРУЖЕНИЕ:"
	_card_box.add_child(weapons_title)
	for weapon_id in _weapon_ids(soldiers):
		var line := _make_line(_weapon_title(weapon_id))
		line.name = "Weapon_%s" % weapon_id
		_card_box.add_child(line)
	# «В ростере: N» — сколько отрядов этого типа уже взято в ростер.
	var count := int(in_roster_counts.get(base_id, in_roster_count))
	in_roster_count = count
	if _in_roster_label != null:
		_in_roster_label.text = "В ростере: %d" % count
	show_squad(base_id)


func _clear_card() -> void:
	_clear_children(_card_box)


func _clear_children(parent: Node) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


# ==========================================================================
# СТРОЙ В ЦЕНТРЕ
# ==========================================================================

## Построить ВЕСЬ отряд в строю по карточке отряда: число бойцов =
## length(definition.soldiers), ряды по formation.columns, шаг по ряду spacing,
## между рядами rank_gap; центр строя — в origin. Бойцы — боксы-заглушки цвета
## стороны. Камера ставится по размеру строя.
func show_squad(base_id: String) -> void:
	if _squad_root == null or not is_instance_valid(_squad_root):
		return
	_clear_children(_squad_root)
	var definition := ARMY_ROSTER._base_def(base_id)
	var raw_soldiers: Variant = definition.get("soldiers", [])
	var soldiers: Array = raw_soldiers if typeof(raw_soldiers) == TYPE_ARRAY else []
	var raw_formation: Variant = definition.get("formation", {})
	var formation: Dictionary = raw_formation if typeof(raw_formation) == TYPE_DICTIONARY else {}
	var columns := maxi(int(formation.get("columns", DEFAULT_COLUMNS)), 1)
	var spacing := float(formation.get("spacing", DEFAULT_SPACING))
	var rank_gap := float(formation.get("rank_gap", DEFAULT_RANK_GAP))
	var count := soldiers.size()
	var rows := int(ceil(float(count) / float(columns)))

	var material := StandardMaterial3D.new()
	material.albedo_color = _side_color
	material.roughness = SOLDIER_ROUGHNESS
	var mesh := BoxMesh.new()
	mesh.size = SOLDIER_SIZE
	mesh.material = material

	for index in range(count):
		var row := int(float(index) / float(columns))
		var col := index % columns
		var box := MeshInstance3D.new()
		box.name = "Soldier%02d" % index
		box.mesh = mesh
		box.material_override = material
		box.position = Vector3(
			(float(col) - float(columns - 1) * 0.5) * spacing,
			SOLDIER_SIZE.y * 0.5,
			(float(row) - float(rows - 1) * 0.5) * rank_gap
		)
		_squad_root.add_child(box)

	# Дистанция камеры — от размера строя: ширина по X, глубина по Z.
	var width := float(columns - 1) * spacing
	var depth := float(maxi(rows - 1, 0)) * rank_gap
	_base_distance = maxf(CAMERA_DIST_MIN, CAMERA_DIST_SPAN * maxf(width, depth) + CAMERA_DIST_MARGIN)
	_reset_view()


## Камера всегда смотрит на центр строя (0, 0.9, 0) с -Z; SquadRoot повёрнут на yaw.
## look_at_from_position — чтобы ставить камеру можно было и до входа в дерево.
func _apply_view() -> void:
	if _squad_root != null and is_instance_valid(_squad_root):
		_squad_root.rotation.y = _yaw
	if _camera == null or not is_instance_valid(_camera):
		return
	var target := Vector3(0.0, CAMERA_TARGET_Y, 0.0)
	_camera.look_at_from_position(
		target + Vector3(0.0, _distance * CAMERA_HEIGHT_FACTOR, -_distance),
		target,
		Vector3.UP
	)


## Сброс вида: yaw 0, дистанция исходная под выбранный отряд.
func _reset_view() -> void:
	_yaw = 0.0
	_distance = _base_distance
	_apply_view()


# ==========================================================================
# УПРАВЛЕНИЕ ВЬЮВЕРОМ
# ==========================================================================

func _exit_tree() -> void:
	if _dragging or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_dragging = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if _dragging:
			_dragging = false
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.keycode == KEY_R or key.physical_keycode == KEY_R:
				get_viewport().set_input_as_handled()
				_reset_view()
		return
	if event is InputEventMouseButton:
		_on_mouse_button(event as InputEventMouseButton)
		return
	if event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		_yaw += motion.relative.x * YAW_SENSITIVITY
		_apply_view()
		get_viewport().set_input_as_handled()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _dragging and _mouse_owns(event):
					_dragging = true
					Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
					get_viewport().set_input_as_handled()
			elif _dragging:
				_dragging = false
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed and _mouse_owns(event):
				_distance = clampf(
					_distance * (1.0 - ZOOM_STEP),
					_base_distance * ZOOM_MIN_FACTOR,
					_base_distance * ZOOM_MAX_FACTOR
				)
				_apply_view()
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed and _mouse_owns(event):
				_distance = clampf(
					_distance * (1.0 + ZOOM_STEP),
					_base_distance * ZOOM_MIN_FACTOR,
					_base_distance * ZOOM_MAX_FACTOR
				)
				_apply_view()
				get_viewport().set_input_as_handled()


## Вьювер слушает мышь только в пределах своего прямоугольника (не над
## карточками и кнопками).
func _mouse_owns(event: InputEventMouseButton) -> bool:
	if _viewport_container == null or not is_instance_valid(_viewport_container):
		return false
	return _viewport_container.get_global_rect().has_point(event.position)


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

## «ДОБАВИТЬ В РОСТЕР»: сообщить base_id выбранной карточки и закрыться.
## Выбранная disabled-карточка (не хватает очков) — ничего не делать.
func _on_add_pressed() -> void:
	if _selected_base_id.is_empty():
		return
	if _disabled.has(_selected_base_id):
		return
	if not _card_buttons.has(_selected_base_id):
		return
	picked.emit(_selected_base_id)
	queue_free()


## «ОТМЕНА»: сообщить cancelled и закрыться.
func _on_cancel_pressed() -> void:
	cancelled.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel_pressed()


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

## Название отряда по base_id (таблица редактора; неизвестный id — сам id).
func _squad_title(base_id: String) -> String:
	var title: Variant = squad_titles.get(base_id, base_id)
	return str(title)


## Цена отряда в штатной закачке — как в списке редактора.
func _squad_price(base_id: String) -> int:
	var loadout := ROSTER_LOADOUT.default_loadout(base_id)
	return ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), weapons)


## Уникальные id оружия из списков "weapons" всех бойцов (в порядке появления).
func _weapon_ids(soldiers: Array) -> Array[String]:
	var result: Array[String] = []
	for entry in soldiers:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var raw: Variant = (entry as Dictionary).get("weapons", [])
		if typeof(raw) != TYPE_ARRAY:
			continue
		for value in raw:
			var weapon_id := str(value)
			if weapon_id.is_empty() or result.has(weapon_id):
				continue
			result.append(weapon_id)
	return result


## Название оружия: поле name карточки; суффикс « (placeholder)» убран.
func _weapon_title(weapon_id: String) -> String:
	var title := weapon_id
	var card: Variant = weapons.get(weapon_id, {})
	if typeof(card) == TYPE_DICTIONARY:
		title = str((card as Dictionary).get("name", weapon_id))
	title = title.replace(" (placeholder)", "").replace("(placeholder)", "").strip_edges()
	return title


## Число карточки строкой: целое — без дробной части (4.5 — «4.5»).
func _format_value(value: Variant) -> String:
	var number := float(value)
	if is_equal_approx(number, round(number)):
		return str(int(round(number)))
	return str(number)
