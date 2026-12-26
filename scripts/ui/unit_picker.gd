extends Control
## Встроенная под строку формирования панель выбора юнита (roster_editor.gd)
## по референсу «Арсенал» (Wargame): отряд на весь экран, слева список юнитов
## по батальонам, справа карточка юнита.
##
## Разметка — слои поверх друг друга (не колонки):
##   ФОН: 3D-вьювер ВСЕГО отряда в строю на весь прямоугольник панели. Построен
##     программно: SubViewportContainer (stretch) + SubViewport (own_world_3d,
##     UPDATE_ALWAYS) + WorldEnvironment (пустыня: фон Color(0.72, 0.70, 0.64),
##     туман 0.0035, ambient 0.6) + DirectionalLight3D + Ground (PlaneMesh
##     400×400 на y=0, цвет песка) + SquadRoot + Camera3D (перспектива, fov 50).
##     Бойцы — заглушки-боксы 0.6×1.75×0.45 (как SOLDIER_SIZE в
##     infantry_visual.gd) цвета стороны; строй по formation карточки (columns,
##     spacing, rank_gap), центр строя в origin. ЛМБ-драг — вращение SquadRoot
##     по Y, колесо — дистанция камеры ×(1 ± 0.1) в пределах [0.5×, 2×]
##     исходной, R — сброс. Курсор захватывается только на время драга (как в
##     army_painter.gd). Мышь над левой или правой панелью отряд не вращает.
##   СЛЕВА: панель «зелёное стекло» (PanelContainer, LEFT_WIDTH = 360, отступы
##     12 px от краёв пикера, на всю высоту). Внутри VBox: заголовок раздела
##     section_title (font_size 16) и прокручиваемый список: для каждого
##     батальона из data/battalions.json заголовок группы (font_size 14) и
##     GridContainer в CARD_COLUMNS (3) колонки карточек, затем группа «ПРОЧИЕ»
##     для юнитов без requires_battalions. Карточка — Button без текста: цветной
##     квадрат стороны 40×25 сверху по центру, название (font_size 10, не длиннее
##     14 символов) и цена «<N> очк.» (font_size 9). Карточка, на которую не
##     хватает очков (цена + потраченное > лимит), — disabled с текстом «не
##     хватает очков». У выбранной карточки рамка 2 px ярко-зелёная, у остальных
##     1 px тусклая. base_id лежит в метаданных кнопки.
##   СПРАВА: такое же стекло (RIGHT_WIDTH = 460, на всю высоту) с прокруткой:
##     название юнита (font_size 18), роль (font_size 12, из unit_roles), цена
##     «<N> очк.» (font_size 14), кнопка «ВООРУЖЕНИЕ» (WeaponsButton, нажатие
##     пока ничего не делает), таблица характеристик StatsGrid (3 колонки, 8
##     блоков «Stat_<код>»: Состав, Здоровье, Мораль, Броня, Точность, Скорость,
##     Обзор, Скрытность; только числа), заголовок «ОРУЖЕНИЕ» и строки оружия
##     «<название> ×<число носителей>» (основное оружие — с наибольшим числом
##     появлений — первым, остальные в порядке появления). Внизу — [ЗАКРЫТЬ]
##     [ДОБАВИТЬ В РОСТЕР].
## «ДОБАВИТЬ» шлёт picked(base_id) и закрывается (disabled-карточка — ничего не
## делает); «ЗАКРЫТЬ» / Esc шлют cancelled и закрываются. Начальный выбор —
## первая доступная карточка (если все недоступны — первая).
##
## Список пикер строит сам: все юниты из data/formations.json, у которых есть
## карточка отряда (ARMY_ROSTER._base_def не пуста), доступные по
## requires_battalions (пусто или пересекается с roster_core/roster_support),
## сгруппированные по батальонам в порядке data/battalions.json. Юнит с
## requires_battalions попадает в каждую группу своего батальона; юнит без
## requires_battalions — в последнюю группу «ПРОЧИЕ».
##
## Поля side, section_code, section_title, side_title, weapons, limit_points,
## spent_points, unit_roles и unit_loadout задаёт вызывающий (roster_editor.gd)
## ДО add_child. unit_roles — {id юнита: роль} (нет роли — пусто). Цена —
## ARMY_ROSTER.unit_price. unit_loadout — закачка ячейки формирования ({} —
## штатная закачка); при непустой закачке список оружия строится по
## ROSTER_LOADOUT.build_definition, характеристики — по исходной карточке.
##
## ArmyRoster, FormationPicker, RosterCreateDialog и RosterLoadout подключаются
## preload-константами, а не class_name.

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const FORMATION_PICKER := preload("res://scripts/ui/formation_picker.gd")
const ROSTER_CREATE_DIALOG := preload("res://scripts/ui/roster_create_dialog.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")

signal picked(base_id: String)
signal cancelled

const SIDE_PLAYER := 0
## Цвета сторон: Шварцвальден — цвет НСР, Пропатрия — свой (как в roster_setup.gd).
const SIDE_COLORS := [Color(0.36, 0.42, 0.28), Color(0.42, 0.28, 0.20)]
## Плейсхолдер-«изображение» стороны в карточке (40×25).
const CARD_ICON_W := 40
const CARD_ICON_H := 25
## Панели «зелёное стекло»: ширина, отступ от краёв пикера, подложка, рамка,
## внутренние поля и зазор VBox.
const LEFT_WIDTH := 360.0
const RIGHT_WIDTH := 460.0
const PANEL_MARGIN := 12.0
const PANEL_BG := Color(0.0, 0.07, 0.035, 0.72)
const PANEL_BORDER := Color(0.4, 1.0, 0.6, 0.55)
const PANEL_BORDER_WIDTH := 1
const PANEL_PADDING := 12
const PANEL_SEPARATION := 8
## Сетка карточек в левой панели: 3 колонки, карточка 96×60, зазор 6.
const CARD_COLUMNS := 3
const CARD_W := 96
const CARD_H := 60
const CARD_GAP := 6
const CARD_NAME_FONT_SIZE := 10
const CARD_PRICE_FONT_SIZE := 9
## Заголовки: раздела (слева), группы батальона, название юнита.
const SECTION_TITLE_FONT_SIZE := 16
const GROUP_TITLE_FONT_SIZE := 14
const GROUP_TITLE_COLOR := Color(0.85, 1.0, 0.9)
## Зазор между заголовком группы и её сеткой (и между группами).
const GROUP_TITLE_SEPARATION := 6
const TITLE_FONT_SIZE := 18
const TITLE_COLOR := Color(0.85, 1.0, 0.9)
## Роль юнита под названием: шрифт и приглушённый цвет.
const ROLE_FONT_SIZE := 12
const ROLE_COLOR := Color(0.6, 0.8, 0.7)
## Цена юнита в правой панели: шрифт и цвет.
const PRICE_FONT_SIZE := 14
const PRICE_COLOR := Color(0.784, 0.710, 0.376)
## Таблица характеристик: 3 колонки, зазор 6, блоки-плитки.
const STAT_COLUMNS := 3
const STAT_GAP := 6
const STAT_BG := Color(0.0, 0.05, 0.025, 0.8)
const STAT_BORDER := Color(0.4, 1.0, 0.6, 0.4)
const STAT_BORDER_WIDTH := 1
const STAT_PADDING := 6
const STAT_TITLE_FONT_SIZE := 9
const STAT_TITLE_COLOR := Color(0.6, 0.8, 0.7)
const STAT_VALUE_FONT_SIZE := 16
const STAT_VALUE_COLOR := Color(0.55, 1.0, 0.75)
## Блоки StatsGrid: [код блока, подпись] в порядке показа (8 блоков).
const STATS := [
	["count", "Состав"],
	["hp", "Здоровье"],
	["morale", "Мораль"],
	["armor", "Броня"],
	["accuracy", "Точность"],
	["speed", "Скорость"],
	["view", "Обзор"],
	["stealth", "Скрытность"],
]
## Кнопка «ВООРУЖЕНИЕ» (нажатие пока ничего не делает) и список оружия.
const WEAPONS_BUTTON_TEXT := "ВООРУЖЕНИЕ"
const WEAPONS_BUTTON_TOOLTIP := "Экран изменения закачки — позже"
const WEAPONS_TITLE_TEXT := "ОРУЖЕНИЕ"
const WEAPONS_TITLE_FONT_SIZE := 12
const WEAPON_FONT_SIZE := 11
## Заголовок группы юнитов без requires_battalions.
const OTHER_GROUP_TITLE := "ПРОЧИЕ"
## Кнопки внизу правой панели.
const CANCEL_TEXT := "ЗАКРЫТЬ"
const ADD_TEXT := "ДОБАВИТЬ В РОСТЕР"
const BUTTONS_SEPARATION := 12
## Подложки и рамки карточек: выбранная — 2 px ярко-зелёная, прочие — 1 px тусклая.
const CARD_BG := Color(0.0, 0.05, 0.02, 0.72)
const CARD_BG_HOVER := Color(0.06, 0.16, 0.09, 0.82)
const CARD_BORDER_SELECTED := Color(0.4, 1.0, 0.6, 1.0)
const CARD_BORDER := Color(0.4, 1.0, 0.6, 0.35)
const CARD_BORDER_DISABLED := Color(0.2, 0.5, 0.3, 0.6)
const CARD_BORDER_WIDTH_SELECTED := 2
const CARD_BORDER_WIDTH := 1
## Вьювер отряда: пустыня, бокс бойца (как SOLDIER_SIZE в infantry_visual.gd),
## фон/туман и свет.
const SOLDIER_SIZE := Vector3(0.6, 1.75, 0.45)
const SOLDIER_ROUGHNESS := 0.95
const GROUND_SIZE := 400.0
const GROUND_COLOR := Color(0.62, 0.56, 0.42)
const GROUND_ROUGHNESS := 1.0
const VIEWER_BG := Color(0.72, 0.70, 0.64)
const VIEWER_FOG_LIGHT := Color(0.74, 0.71, 0.63)
const VIEWER_FOG_DENSITY := 0.0035
const VIEWER_FOG_SKY_AFFECT := 1.0
const VIEWER_AMBIENT_ENERGY := 0.6
const LIGHT_ROTATION_DEGREES := Vector3(-45.0, -35.0, 0.0)
const LIGHT_ENERGY := 1.0
const CAMERA_FOV := 50.0
## Камера смотрит на центр строя на высоте 0.9; дистанция зависит от размера строя
## и роста бойцов: max(6.0, 1.3 * max(width, depth, SOLDIER_SIZE.y * 2.0) + 4.0),
## чтобы отряд занимал по высоте около 60 % вьювера. Позиция = центр +
## (0, dist*0.45, -dist).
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
## Роли юнитов (id -> роль): подпись под названием в правой панели.
var unit_roles: Dictionary = {}
## Закачка ячейки формирования ({} — штатная закачка); задаёт roster_editor.gd.
var unit_loadout: Dictionary = {}

## Левая панель со списком и правая панель с карточкой юнита: мышь над ними
## не вращает отряд, а доходит до карточек, прокрутки и кнопок.
var _cards_block: Control = null
var _right_block: Control = null
## Список групп в левой панели (VBox внутри ScrollContainer): «заголовок + сетка».
var _cards_list: VBoxContainer = null
## Все карточки списка (юнит может повторяться в группах разных батальонов).
var _card_nodes: Array = []
## Карточки списка: base_id -> Button (первая карточка юнита).
var _card_buttons: Dictionary = {}
## base_id отрядов, на которые не хватает очков (карточка disabled).
var _disabled: Dictionary = {}
## base_id выбранной карточки.
var _selected_base_id: String = ""
var _title_label: Label = null
## Роль выбранного юнита под названием (текст — из unit_roles).
var _role_label: Label = null
## Цена выбранного юнита.
var _price_label: Label = null
## Значения блоков характеристик: код блока -> Label (StatValue).
var _stat_values: Dictionary = {}
## Список оружия выбранного юнита (строки Weapon_<id>).
var _weapons_list: VBoxContainer = null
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
	# Панель встроена под строку раздела: мышь вне её элементов пропускаем
	# сквозь панель, а размер назначает слот редактора (PickerSlot).
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	_fill_list()


# ==========================================================================
# ИНТЕРФЕЙС
# ==========================================================================

func _build_ui() -> void:
	# Панель встроена под строку раздела: уголки рамок этой панели не нужны.
	set_meta("no_corners", true)

	# Слои поверх друг друга (не колонки): фон — 3D-вид на весь прямоугольник
	# панели, поверх него — левая панель со списком и правая с карточкой юнита.
	var viewer := _build_viewer()
	viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(viewer)

	_cards_block = _build_cards_block()
	add_child(_cards_block)

	_right_block = _build_right_block()
	add_child(_right_block)


## Стиль панели «зелёное стекло»: тёмная подложка, рамка 1 px, углы 0,
## внутренние поля PANEL_PADDING.
func _glass_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.border_color = PANEL_BORDER
	style.set_border_width_all(PANEL_BORDER_WIDTH)
	style.set_corner_radius_all(0)
	style.content_margin_left = float(PANEL_PADDING)
	style.content_margin_right = float(PANEL_PADDING)
	style.content_margin_top = float(PANEL_PADDING)
	style.content_margin_bottom = float(PANEL_PADDING)
	return style


## Стиль блока характеристики: тёмная подложка, рамка 1 px, поля STAT_PADDING.
func _stat_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = STAT_BG
	style.border_color = STAT_BORDER
	style.set_border_width_all(STAT_BORDER_WIDTH)
	style.set_corner_radius_all(0)
	style.content_margin_left = float(STAT_PADDING)
	style.content_margin_right = float(STAT_PADDING)
	style.content_margin_top = float(STAT_PADDING)
	style.content_margin_bottom = float(STAT_PADDING)
	return style


## Левая панель на всю высоту: заголовок раздела и прокручиваемый список
## «батальон -> сетка карточек». Стоит поверх 3D-вида; её прямоугольник мышь
## не пропускает к вьюверу (_mouse_owns).
func _build_cards_block() -> Control:
	var panel := PanelContainer.new()
	panel.name = "LeftPanel"
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _glass_style())
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = PANEL_MARGIN
	panel.offset_top = PANEL_MARGIN
	panel.offset_right = LEFT_WIDTH + PANEL_MARGIN
	panel.offset_bottom = -PANEL_MARGIN

	var box := VBoxContainer.new()
	box.name = "LeftBox"
	box.add_theme_constant_override("separation", PANEL_SEPARATION)
	panel.add_child(box)

	var label := Label.new()
	label.name = "SectionTitleLabel"
	label.text = section_title
	label.clip_text = true
	label.add_theme_font_size_override("font_size", SECTION_TITLE_FONT_SIZE)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(label)

	var scroll := ScrollContainer.new()
	scroll.name = "CardsScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Прокрутка только вертикальная: сетка карточек по ширине панели.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	_cards_list = VBoxContainer.new()
	_cards_list.name = "CardsList"
	_cards_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_list.add_theme_constant_override("separation", GROUP_TITLE_SEPARATION)
	scroll.add_child(_cards_list)
	return panel


## Правая панель на всю высоту: карточка юнита в ScrollContainer — название,
## роль, цена, кнопка «ВООРУЖЕНИЕ», таблица характеристик, список оружия,
## нижний ряд [ЗАКРЫТЬ] [ДОБАВИТЬ В РОСТЕР].
func _build_right_block() -> Control:
	var panel := PanelContainer.new()
	panel.name = "RightPanel"
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _glass_style())
	panel.anchor_left = 1.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -(RIGHT_WIDTH + PANEL_MARGIN)
	panel.offset_top = PANEL_MARGIN
	panel.offset_right = -PANEL_MARGIN
	panel.offset_bottom = -PANEL_MARGIN

	var scroll := ScrollContainer.new()
	scroll.name = "RightScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var box := VBoxContainer.new()
	box.name = "RightBox"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", PANEL_SEPARATION)
	scroll.add_child(box)

	_title_label = _make_label("SquadTitleLabel", TITLE_FONT_SIZE, TITLE_COLOR)
	box.add_child(_title_label)

	_role_label = _make_label("UnitRoleLabel", ROLE_FONT_SIZE, ROLE_COLOR)
	box.add_child(_role_label)

	_price_label = _make_label("PriceLabel", PRICE_FONT_SIZE, PRICE_COLOR)
	box.add_child(_price_label)

	# Кнопка-заглушка экрана изменения закачки: пока ничего не делает.
	var weapons_button := Button.new()
	weapons_button.name = "WeaponsButton"
	weapons_button.text = WEAPONS_BUTTON_TEXT
	weapons_button.tooltip_text = WEAPONS_BUTTON_TOOLTIP
	box.add_child(weapons_button)

	box.add_child(_build_stats_grid())

	var weapons_title := _make_label("WeaponsTitle", WEAPONS_TITLE_FONT_SIZE, TITLE_COLOR)
	weapons_title.text = WEAPONS_TITLE_TEXT
	box.add_child(weapons_title)

	_weapons_list = VBoxContainer.new()
	_weapons_list.name = "WeaponsList"
	_weapons_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapons_list.add_theme_constant_override("separation", 2)
	box.add_child(_weapons_list)

	# Распорка: при короткой карточке прижимает кнопки к низу панели.
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(spacer)

	var buttons := HBoxContainer.new()
	buttons.name = "ButtonsRow"
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", BUTTONS_SEPARATION)
	box.add_child(buttons)

	var cancel_button := Button.new()
	cancel_button.name = "CancelButton"
	cancel_button.text = CANCEL_TEXT
	cancel_button.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_button)

	var add_button := Button.new()
	add_button.name = "AddButton"
	add_button.text = ADD_TEXT
	add_button.pressed.connect(_on_add_pressed)
	buttons.add_child(add_button)
	return panel


## Таблица характеристик: 8 блоков «Stat_<код>» в STAT_COLUMNS колонок. Блок —
## PanelContainer с VBox: заголовок (StatLabel) и значение (StatValue) по центру.
func _build_stats_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.name = "StatsGrid"
	grid.columns = STAT_COLUMNS
	grid.add_theme_constant_override("h_separation", STAT_GAP)
	grid.add_theme_constant_override("v_separation", STAT_GAP)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for stat in STATS:
		var code := str(stat[0])
		var title := str(stat[1])
		var block := PanelContainer.new()
		block.name = "Stat_%s" % code
		block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		block.add_theme_stylebox_override("panel", _stat_style())
		grid.add_child(block)

		var box := VBoxContainer.new()
		box.name = "StatBox"
		box.add_theme_constant_override("separation", 2)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		block.add_child(box)

		var title_label := Label.new()
		title_label.name = "StatLabel"
		title_label.text = title
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.clip_text = true
		title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_label.add_theme_font_size_override("font_size", STAT_TITLE_FONT_SIZE)
		title_label.add_theme_color_override("font_color", STAT_TITLE_COLOR)
		box.add_child(title_label)

		var value_label := Label.new()
		value_label.name = "StatValue"
		value_label.text = "0"
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value_label.clip_text = true
		value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value_label.add_theme_font_size_override("font_size", STAT_VALUE_FONT_SIZE)
		value_label.add_theme_color_override("font_color", STAT_VALUE_COLOR)
		box.add_child(value_label)
		_stat_values[code] = value_label
	return grid


## Фон панели: вьювер ВСЕГО отряда в строю — SubViewportContainer + собственный
## мир. Занимает весь прямоугольник панели (первый ребёнок, PRESET_FULL_RECT).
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
	# Пустыня: светлый фон и лёгкий туман, смягчающий дальний план.
	env.fog_enabled = true
	env.fog_light_color = VIEWER_FOG_LIGHT
	env.fog_density = VIEWER_FOG_DENSITY
	env.fog_sky_affect = VIEWER_FOG_SKY_AFFECT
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

	# Земля пустыни: плоскость 400×400 на y=0 (не вращается вместе с отрядом).
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = GROUND_COLOR
	ground_material.roughness = GROUND_ROUGHNESS
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	ground_mesh.material = ground_material
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = ground_mesh
	ground.position = Vector3(0.0, 0.0, 0.0)
	viewport.add_child(ground)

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


## Строка карточки — отдельный Label (многострочный текст не склеиваем в один).
func _make_line(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Label панели: имя узла, шрифт, цвет, обрезка, мышь пропускает.
func _make_label(node_name: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


## Плейсхолдер-«изображение» стороны width×height: тёмная окантовка 2 px,
## светлая рамка 2 px, внутри цвет стороны (та же логика, что _side_icon
## в roster_setup.gd).
func _side_texture(width: int = CARD_ICON_W, height: int = CARD_ICON_H) -> Texture2D:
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

## Карточка отряда: компактная Button CARD_W×CARD_H без текста, как плитка
## Wargame. Внутри — VBoxContainer на всю кнопку: сверху по центру цветной
## квадрат стороны CARD_ICON_W×CARD_ICON_H, под ним название (font_size 10,
## не длиннее 14 символов), внизу цена (font_size 9). base_id — в метаданных
## кнопки.
func _make_card(base_id: String) -> Button:
	var title := _squad_title(base_id)
	var price: int = ARMY_ROSTER.unit_price(base_id)
	var affordable: bool = price + spent_points <= limit_points
	# В узкой карточке название сокращается: первые 13 символов + «…».
	var card_title: String = title
	if card_title.length() > 14:
		card_title = card_title.substr(0, 13) + "…"

	var button := Button.new()
	button.name = "Card_%s" % base_id
	button.text = ""
	button.custom_minimum_size = Vector2(CARD_W, CARD_H)
	# Карточка держит свой размер CARD_W×CARD_H и не растягивается по сетке.
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.tooltip_text = "%s — %d очк." % [title, price]
	button.disabled = not affordable
	button.set_meta("base_id", base_id)
	button.add_theme_stylebox_override("normal", _card_style(false, affordable, false))
	button.add_theme_stylebox_override("hover", _card_style(false, affordable, true))
	button.add_theme_stylebox_override("pressed", _card_style(false, affordable, true))
	button.add_theme_stylebox_override("disabled", _card_style(false, false, false))

	var content := VBoxContainer.new()
	content.name = "CardContent"
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)

	var icon := TextureRect.new()
	icon.name = "SideIcon"
	icon.custom_minimum_size = Vector2(CARD_ICON_W, CARD_ICON_H)
	icon.texture = _side_texture(CARD_ICON_W, CARD_ICON_H)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(icon)

	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = card_title
	name_label.clip_text = true
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", CARD_NAME_FONT_SIZE)
	content.add_child(name_label)

	var price_label := Label.new()
	price_label.name = "PriceLabel"
	price_label.text = "%d очк." % price if affordable else "не хватает очков"
	price_label.clip_text = true
	price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	price_label.add_theme_font_size_override("font_size", CARD_PRICE_FONT_SIZE)
	content.add_child(price_label)
	return button


## Заполнить список: группы «батальон -> сетка карточек». disabled — при
## нехватке очков, начальный выбор — первая доступная карточка (если все
## недоступны — первая).
func _fill_list() -> void:
	if _cards_list == null:
		return
	_clear_children(_cards_list)
	_card_nodes.clear()
	_card_buttons.clear()
	_disabled.clear()
	var groups: Array = _build_groups()
	var first_available := ""
	var first_any := ""
	for group in groups:
		var group_ids: Array = group["ids"]
		if group_ids.is_empty():
			continue
		var group_key := str(group["key"])
		var title_label := _make_label(
			"Group_%s" % group_key, GROUP_TITLE_FONT_SIZE, GROUP_TITLE_COLOR
		)
		title_label.text = str(group["title"])
		_cards_list.add_child(title_label)

		var grid := GridContainer.new()
		grid.name = "CardsGrid_%s" % group_key
		grid.columns = CARD_COLUMNS
		grid.add_theme_constant_override("h_separation", CARD_GAP)
		grid.add_theme_constant_override("v_separation", CARD_GAP)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cards_list.add_child(grid)

		for id_value in group_ids:
			var base_id := str(id_value)
			var card := _make_card(base_id)
			card.pressed.connect(_on_card_pressed.bind(base_id))
			grid.add_child(card)
			_card_nodes.append(card)
			if not _card_buttons.has(base_id):
				_card_buttons[base_id] = card
			if first_any.is_empty():
				first_any = base_id
			if card.disabled:
				_disabled[base_id] = true
			elif first_available.is_empty():
				first_available = base_id
	if first_any.is_empty():
		_reset_unit_card()
		_update_card_styles()
		return
	var initial: String = first_available if first_available != "" else first_any
	_select_candidate(initial)


## Группы списка: батальоны в порядке data/battalions.json, затем «ПРОЧИЕ» для
## юнитов без requires_battalions. В группу попадают только доступные юниты
## (требования пусты или пересекаются с roster_core/roster_support) с карточкой
## отряда. Возвращает массив {key, title, ids}; пустые группы не входят.
func _build_groups() -> Array:
	var order: Array[String] = []
	var titles: Dictionary = {}
	for entry in ROSTER_CREATE_DIALOG.load_battalions():
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var battalion: Dictionary = entry
		var battalion_id := str(battalion.get("id", ""))
		if battalion_id.is_empty() or titles.has(battalion_id):
			continue
		titles[battalion_id] = str(battalion.get("title", battalion_id))
		order.append(battalion_id)

	var grouped: Dictionary = {}
	var others: Array[String] = []
	var seen: Dictionary = {}
	for entry in FORMATION_PICKER.units_list():
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var unit: Dictionary = entry
		var unit_id := str(unit.get("id", ""))
		if unit_id.is_empty() or seen.has(unit_id):
			continue
		seen[unit_id] = true
		# Юниты без карточки отряда (заглушки) в список не попадают.
		if ARMY_ROSTER._base_def(unit_id).is_empty():
			continue
		var raw_requires: Variant = unit.get("requires_battalions", [])
		var requires: Array = raw_requires if typeof(raw_requires) == TYPE_ARRAY else []
		if requires.is_empty():
			others.append(unit_id)
			continue
		if not (requires.has(ARMY_ROSTER.roster_core) or requires.has(ARMY_ROSTER.roster_support)):
			continue
		for battalion_id in order:
			if not requires.has(battalion_id):
				continue
			if not grouped.has(battalion_id):
				grouped[battalion_id] = []
			var group_ids: Array = grouped[battalion_id]
			group_ids.append(unit_id)

	var result: Array = []
	for battalion_id in order:
		if not grouped.has(battalion_id):
			continue
		var ids: Array = grouped[battalion_id]
		if ids.is_empty():
			continue
		result.append({"key": battalion_id, "title": titles[battalion_id], "ids": ids})
	if not others.is_empty():
		result.append({"key": "others", "title": OTHER_GROUP_TITLE, "ids": others})
	return result


func _on_card_pressed(base_id: String) -> void:
	if _disabled.has(base_id):
		return
	_select_candidate(base_id)


## Выбрать карточку: обновить рамки, правую панель и строй в центре.
func _select_candidate(base_id: String) -> void:
	if not _card_buttons.has(base_id):
		return
	_selected_base_id = base_id
	_update_card_styles()
	_show_unit(base_id)


## Обновить рамки карточек: выбранная — 2 px ярко-зелёная, остальные — 1 px.
## Карточек у юнита может быть несколько (в группах разных батальонов).
func _update_card_styles() -> void:
	for node in _card_nodes:
		var button: Button = node as Button
		if button == null or not is_instance_valid(button):
			continue
		var base_id := str(button.get_meta("base_id", ""))
		var selected: bool = base_id == _selected_base_id
		var enabled: bool = not _disabled.has(base_id)
		button.add_theme_stylebox_override("normal", _card_style(selected, enabled, false))
		button.add_theme_stylebox_override("hover", _card_style(selected, enabled, true))
		button.add_theme_stylebox_override("pressed", _card_style(selected, enabled, true))
		button.add_theme_stylebox_override("disabled", _card_style(selected, false, false))


## Обновить правую панель и строй по base_id. Список оружия — по карточке с
## закачкой ячейки (unit_loadout), характеристики — по исходной карточке.
func _show_unit(base_id: String) -> void:
	if base_id == "":
		return
	var base_definition: Dictionary = ARMY_ROSTER._base_def(base_id)
	var definition: Dictionary = base_definition
	if not unit_loadout.is_empty():
		definition = ROSTER_LOADOUT.build_definition(base_id, unit_loadout, base_definition, weapons)
	_title_label.text = _squad_title(base_id)
	_role_label.text = str(unit_roles.get(base_id, ""))
	_price_label.text = "%d очк." % ARMY_ROSTER.unit_price(base_id)
	_update_stats(base_definition)
	_update_weapons(definition)
	show_squad(base_id)


## Пустая карточка юнита (список пуст): нули и без оружия.
func _reset_unit_card() -> void:
	_title_label.text = ""
	_role_label.text = ""
	_price_label.text = ""
	_update_stats({})
	_clear_children(_weapons_list)
	show_squad("")


## Значения блоков характеристик из карточки отряда (нет поля — 0; скрытность
## без поля — 1; обзор — максимум из view_radius и view_radius_moving).
func _update_stats(definition: Dictionary) -> void:
	for code in _stat_values:
		var label: Label = _stat_values[code]
		if label == null or not is_instance_valid(label):
			continue
		label.text = _format_value(_stat_value(str(code), definition))


## Значение одной характеристики по коду блока (см. STATS).
func _stat_value(code: String, definition: Dictionary) -> Variant:
	match code:
		"count":
			var raw_soldiers: Variant = definition.get("soldiers", [])
			if typeof(raw_soldiers) == TYPE_ARRAY:
				return (raw_soldiers as Array).size()
			return 0
		"hp":
			return _definition_value(definition, "soldier_hp")
		"morale":
			return _definition_value(definition, "morale")
		"armor":
			return _definition_value(definition, "armor")
		"accuracy":
			return _definition_value(definition, "base_accuracy")
		"speed":
			return _definition_value(definition, "move_speed")
		"view":
			var view := float(_definition_value(definition, "view_radius"))
			if "view_radius_moving" in definition:
				view = maxf(view, float(definition["view_radius_moving"]))
			return view
		"stealth":
			if "stealth" in definition:
				return definition["stealth"]
			return 1
	return 0


## Строки оружия выбранного юнита: по одной на уникальный id из списков
## "weapons" всех бойцов, «<название> ×<число носителей>». Первой — основное
## оружие (id с наибольшим числом появлений; при равенстве — первый
## встреченный), остальные — в порядке появления. Имена узлов Weapon_<id>.
func _update_weapons(definition: Dictionary) -> void:
	_clear_children(_weapons_list)
	var raw_soldiers: Variant = definition.get("soldiers", [])
	var soldiers: Array = raw_soldiers if typeof(raw_soldiers) == TYPE_ARRAY else []
	# Порядок появления, число появлений во всех списках и число носителей.
	var order: Array[String] = []
	var occurrences: Dictionary = {}
	var carriers: Dictionary = {}
	for entry in soldiers:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var raw: Variant = (entry as Dictionary).get("weapons", [])
		if typeof(raw) != TYPE_ARRAY:
			continue
		var seen: Dictionary = {}
		for value in raw:
			var weapon_id := str(value)
			if weapon_id.is_empty():
				continue
			if not occurrences.has(weapon_id):
				occurrences[weapon_id] = 0
				carriers[weapon_id] = 0
				order.append(weapon_id)
			occurrences[weapon_id] = int(occurrences[weapon_id]) + 1
			if not seen.has(weapon_id):
				seen[weapon_id] = true
				carriers[weapon_id] = int(carriers[weapon_id]) + 1
	if order.is_empty():
		return
	# Основное оружие: максимум появлений, при равенстве остаётся первый.
	var primary: String = order[0]
	for weapon_id in order:
		if int(occurrences[weapon_id]) > int(occurrences[primary]):
			primary = weapon_id
	var sorted_ids: Array[String] = [primary]
	for weapon_id in order:
		if weapon_id != primary:
			sorted_ids.append(weapon_id)
	for weapon_id in sorted_ids:
		var line := _make_line("%s ×%d" % [_weapon_title(weapon_id), int(carriers[weapon_id])])
		line.name = "Weapon_%s" % weapon_id
		line.add_theme_font_size_override("font_size", WEAPON_FONT_SIZE)
		_weapons_list.add_child(line)


## Значение поля карточки отряда (нет поля — 0).
func _definition_value(definition: Dictionary, key: String) -> Variant:
	if key in definition:
		return definition[key]
	return 0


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

	# Дистанция камеры — от размера строя и роста бойцов: ширина по X, глубина
	# по Z, height = SOLDIER_SIZE.y * 2.0 (отряд занимает ~60 % высоты вьювера).
	# Центр строя остаётся в origin (и в центре вьювера).
	var width := float(columns - 1) * spacing
	var depth := float(maxi(rows - 1, 0)) * rank_gap
	var height: float = SOLDIER_SIZE.y * 2.0
	_base_distance = maxf(CAMERA_DIST_MIN, CAMERA_DIST_SPAN * maxf(maxf(width, depth), height) + CAMERA_DIST_MARGIN)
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


## Вьювер слушает мышь в пределах своего прямоугольника, кроме левой и правой
## панелей: клики по карточкам, прокрутка списков и кнопки должны доходить до
## панелей, а не вращать отряд.
func _mouse_owns(event: InputEventMouseButton) -> bool:
	if _viewport_container == null or not is_instance_valid(_viewport_container):
		return false
	if not _viewport_container.get_global_rect().has_point(event.position):
		return false
	if _cards_block != null and is_instance_valid(_cards_block):
		if _cards_block.get_global_rect().has_point(event.position):
			return false
	if _right_block != null and is_instance_valid(_right_block):
		if _right_block.get_global_rect().has_point(event.position):
			return false
	return true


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


## «ЗАКРЫТЬ»: сообщить cancelled и закрыться.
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

## Название юнита по base_id (из data/formations.json).
func _squad_title(base_id: String) -> String:
	return FORMATION_PICKER.unit_title(base_id)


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
