extends Control
## Встроенная под строку формирования панель выбора юнита (roster_editor.gd)
## в стиле Wargame. Открывается кликом по ячейке формирования, закрывает
## редактор только в пределах своего слота.
##
## Разметка — три слоя поверх друг друга (не колонки):
##   ФОН: 3D-вьювер ВСЕГО отряда в строю на весь прямоугольник панели. Построен
##     программно: SubViewportContainer (stretch) + SubViewport (own_world_3d,
##     UPDATE_ALWAYS) + WorldEnvironment (тёмно-зелёный фон, ambient 0.6) +
##     DirectionalLight3D + SquadRoot + Camera3D (перспектива, fov 50). Бойцы —
##     заглушки-боксы 0.6×1.75×0.45 (как SOLDIER_SIZE в infantry_visual.gd) цвета
##     стороны; строй по formation карточки (columns, spacing, rank_gap), центр
##     строя в origin. ЛМБ-драг — вращение SquadRoot по Y, колесо — дистанция
##     камеры ×(1 ± 0.1) в пределах [0.5×, 2×] исходной, R — сброс. Курсор
##     захватывается только на время драга (как в army_painter.gd).
##   СЛЕВА СВЕРХУ: заголовок раздела и сетка КАРТОЧЕК отрядов в CARD_COLUMNS (3)
##     колонки, CARD_W × CARD_H = 96×60, с вертикальной прокруткой в пределах
##     CARDS_BLOCK_HEIGHT. Карточка — Button без текста: цветной квадрат стороны
##     40×25 сверху по центру, название (font_size 10, не длиннее 14 символов) и
##     цена «<N> очк.» (font_size 9). Карточка, на которую не хватает очков (цена +
##     потраченное > лимит), — disabled с текстом «не хватает очков». У выбранной
##     карточки рамка 2 px ярко-зелёная, у остальных 1 px тусклая. base_id лежит
##     в метаданных кнопки.
##   СПРАВА СВЕРХУ: карточка юнита (только чтение, мышь пропускает к вьюверу) —
##     название (font_size 18), под ним роль юнита (UnitRoleLabel, font_size 12,
##     из unit_roles), квадрат стороны 64×40, строки характеристик из
##     ARMY_ROSTER._base_def(base_id), среди них «Обзор» (в движении → в стойке
##     при view_radius_moving, иначе view_radius) и «Скрытность» (при stealth),
##     список оружия бойцов. Для юнита без карточки отряда (заглушка) — нули,
##     «Обзор: 0 м», «Скрытность: ×1», без оружия, строй не строится.
## Внизу справа: [ЗАКАЧКА...] [ЗАКРЫТЬ] [ДОБАВИТЬ В РОСТЕР]. «ЗАКАЧКА...»
## (LoadoutButton) активна, только если в выбранной ячейке уже есть юнит
## (cell_has_unit), и шлёт loadout_requested — окно закачки открывает
## roster_editor.gd. «ДОБАВИТЬ» шлёт picked(base_id) и закрывается
## (disabled-карточка — ничего не делает); «ЗАКРЫТЬ» / Esc шлют cancelled и
## закрываются. Начальный выбор — первая доступная карточка.
##
## Поля side, section_code, section_title, side_title, weapons, limit_points,
## spent_points, candidates, squad_titles, unit_costs и unit_roles задаёт
## вызывающий (roster_editor.gd) ДО add_child. candidates — доступные юниты;
## unit_costs — {id юнита: стоимость} (цена 0 показывается как «0 очк.»);
## unit_roles — {id юнита: роль} (нет роли — пусто).
##
## ArmyRoster / RosterLoadout подключаются preload-константами, а не class_name.

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")

signal picked(base_id: String)
signal cancelled
## «ЗАКАЧКА...»: запрошено окно закачки юнита выбранной ячейки.
signal loadout_requested

const SIDE_PLAYER := 0
## Цвета сторон: Шварцвальден — цвет НСР, Пропатрия — свой (как в roster_setup.gd).
const SIDE_COLORS := [Color(0.36, 0.42, 0.28), Color(0.42, 0.28, 0.20)]
## Плейсхолдер-«изображение» стороны: в карточке 40×25, в правой панели 64×40.
const CARD_ICON_W := 40
const CARD_ICON_H := 25
const FLAG_W := 64
const FLAG_H := 40
## Сетка карточек в левом верхнем углу: 3 колонки, карточка 96×60, зазор 6.
const CARD_COLUMNS := 3
const CARD_W := 96
const CARD_H := 60
const CARD_GAP := 6
## Ширина блока карточек с отступами по 12 px слева и справа от сетки.
const CARDS_BLOCK_WIDTH := CARD_COLUMNS * CARD_W + (CARD_COLUMNS - 1) * CARD_GAP + 24
const CARDS_BLOCK_HEIGHT := 300
## Правая панель характеристик: ширина и высота блока.
const RIGHT_WIDTH := 360
const RIGHT_BLOCK_HEIGHT := 420
const CARD_NAME_FONT_SIZE := 10
const CARD_PRICE_FONT_SIZE := 9
const SECTION_TITLE_FONT_SIZE := 16
const TITLE_FONT_SIZE := 18
## Роль юнита под названием: шрифт и приглушённый цвет.
const ROLE_FONT_SIZE := 12
const ROLE_COLOR := Color(0.6, 0.8, 0.7)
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
var candidates: Array[String] = []
## Названия юнитов (id -> название): таблица для строк карточек и заголовка.
var squad_titles: Dictionary = {}
## Стоимость юнитов (id -> стоимость): цена в карточке и в правой панели.
var unit_costs: Dictionary = {}
## Роли юнитов (id -> роль): подпись под названием в правой панели.
var unit_roles: Dictionary = {}
## В выбранной ячейке формирования уже есть юнит: кнопка «ЗАКАЧКА...» активна,
## только если true. Задаётся вызывающим (roster_editor.gd) до add_child.
var cell_has_unit: bool = false

var _cards_grid: GridContainer = null
## Блок карточек (левый верхний) и ряд кнопок (правый нижний): мышь над ними
## не вращает отряд, а доходит до карточек и кнопок.
var _cards_block: Control = null
var _buttons_row: HBoxContainer = null
## Карточки списка: base_id -> Button.
var _card_buttons: Dictionary = {}
## base_id отрядов, на которые не хватает очков (карточка disabled).
var _disabled: Dictionary = {}
## base_id выбранной карточки.
var _selected_base_id: String = ""
var _title_label: Label = null
## Роль выбранного юнита под названием (текст — из unit_roles).
var _role_label: Label = null
var _card_box: VBoxContainer = null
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
	# панели, поверх него — сетка карточек слева сверху, карточка отряда справа
	# сверху и ряд кнопок справа снизу.
	var viewer := _build_viewer()
	viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(viewer)

	_cards_block = _build_cards_block()
	add_child(_cards_block)

	add_child(_build_right_block())

	_buttons_row = HBoxContainer.new()
	_buttons_row.name = "ButtonsRow"
	_buttons_row.alignment = BoxContainer.ALIGNMENT_END
	_buttons_row.add_theme_constant_override("separation", 12)
	_buttons_row.anchor_left = 1.0
	_buttons_row.anchor_top = 1.0
	_buttons_row.anchor_right = 1.0
	_buttons_row.anchor_bottom = 1.0
	# Ряд из трёх кнопок ([ЗАКАЧКА...] [ЗАКРЫТЬ] [ДОБАВИТЬ В РОСТЕР]): ширина
	# с запасом на все три.
	_buttons_row.offset_left = -440.0
	_buttons_row.offset_top = -48.0
	_buttons_row.offset_right = -12.0
	_buttons_row.offset_bottom = -12.0
	_buttons_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_buttons_row)

	var loadout_button := Button.new()
	loadout_button.name = "LoadoutButton"
	loadout_button.text = "ЗАКАЧКА..."
	loadout_button.disabled = not cell_has_unit
	loadout_button.pressed.connect(_on_loadout_pressed)
	_buttons_row.add_child(loadout_button)
	var cancel_button := Button.new()
	cancel_button.name = "CancelButton"
	cancel_button.text = "ЗАКРЫТЬ"
	cancel_button.pressed.connect(_on_cancel_pressed)
	_buttons_row.add_child(cancel_button)
	var add_button := Button.new()
	add_button.name = "AddButton"
	add_button.text = "ДОБАВИТЬ В РОСТЕР"
	add_button.pressed.connect(_on_add_pressed)
	_buttons_row.add_child(add_button)


## Левый верхний блок: заголовок раздела и сетка карточек отрядов в
## CARD_COLUMNS колонок с вертикальной прокруткой. Стоит поверх 3D-вида;
## карточки — кнопки, клики мимо них уходят в ScrollContainer.
func _build_cards_block() -> Control:
	var block := Control.new()
	block.name = "CardsBlock"
	block.anchor_left = 0.0
	block.anchor_top = 0.0
	block.anchor_right = 0.0
	block.anchor_bottom = 0.0
	block.offset_left = 12.0
	block.offset_top = 12.0
	block.offset_right = CARDS_BLOCK_WIDTH + 12.0
	block.offset_bottom = CARDS_BLOCK_HEIGHT + 12.0
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Отступы 12 слева/сверху/снизу; справа 0 — 12 px блока остаются под
	# вертикальную полосу прокрутки, чтобы сетка 3×96 не сжималась.
	var inner := _make_margin(12)
	inner.name = "CardsMargin"
	inner.add_theme_constant_override("margin_right", 0)
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	block.add_child(inner)

	var box := VBoxContainer.new()
	box.name = "CardsBox"
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(box)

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
	# Прокрутка только вертикальная: сетка карточек по ширине блока.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	_cards_grid = GridContainer.new()
	_cards_grid.name = "CardsGrid"
	_cards_grid.columns = CARD_COLUMNS
	_cards_grid.add_theme_constant_override("h_separation", CARD_GAP)
	_cards_grid.add_theme_constant_override("v_separation", CARD_GAP)
	_cards_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(_cards_grid)
	return block


## Правая верхняя панель: карточка юнита — название, квадрат стороны, строки
## характеристик, список оружия. Только чтение: мышь пропускает к вьюверу
## (mouse_filter IGNORE у контейнеров и Label).
func _build_right_block() -> Control:
	var block := Control.new()
	block.name = "RightBlock"
	block.anchor_left = 1.0
	block.anchor_top = 0.0
	block.anchor_right = 1.0
	block.anchor_bottom = 0.0
	block.offset_left = -(RIGHT_WIDTH + 12.0)
	block.offset_top = 12.0
	block.offset_right = -12.0
	block.offset_bottom = RIGHT_BLOCK_HEIGHT + 12.0
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := PanelContainer.new()
	panel.name = "RightPanel"
	panel.set_meta("no_corners", true)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	block.add_child(panel)

	var inner := _make_margin(12)
	inner.name = "RightMargin"
	panel.add_child(inner)

	var box := VBoxContainer.new()
	box.name = "RightBox"
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(box)

	_title_label = Label.new()
	_title_label.name = "SquadTitleLabel"
	_title_label.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	_title_label.clip_text = true
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_title_label)

	_role_label = Label.new()
	_role_label.name = "UnitRoleLabel"
	_role_label.add_theme_font_size_override("font_size", ROLE_FONT_SIZE)
	_role_label.add_theme_color_override("font_color", ROLE_COLOR)
	_role_label.clip_text = true
	_role_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_role_label)

	var side_image := TextureRect.new()
	side_image.name = "SideImage"
	side_image.custom_minimum_size = Vector2(FLAG_W, FLAG_H)
	side_image.texture = _side_texture(FLAG_W, FLAG_H)
	side_image.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	side_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(side_image)

	_card_box = VBoxContainer.new()
	_card_box.name = "CardBox"
	_card_box.add_theme_constant_override("separation", 4)
	_card_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_card_box)
	return block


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
	# Контейнеры панелей только оформление: мышь они не ловят.
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return margin


## Строка карточки — отдельный Label (многострочный текст не склеиваем в один).
func _make_line(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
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

## Карточка отряда: компактная Button CARD_W×CARD_H без текста, как плитка
## Wargame. Внутри — VBoxContainer на всю кнопку: сверху по центру цветной
## квадрат стороны CARD_ICON_W×CARD_ICON_H, под ним название (font_size 10,
## не длиннее 14 символов), внизу цена (font_size 9). base_id — в метаданных
## кнопки.
func _make_card(base_id: String) -> Button:
	var title := _squad_title(base_id)
	var price: int = _unit_price(base_id)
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


## Заполнить список карточек: disabled при нехватке очков, начальный выбор —
## первая доступная карточка (если все недоступны — первая).
func _fill_list() -> void:
	if _cards_grid == null:
		return
	_clear_children(_cards_grid)
	_card_buttons.clear()
	_disabled.clear()
	for base_id in candidates:
		var card := _make_card(base_id)
		card.pressed.connect(_on_card_pressed.bind(base_id))
		_cards_grid.add_child(card)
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


## Выбрать карточку: обновить рамки, правую панель и строй в центре.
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
		var selected: bool = base_id == _selected_base_id
		var enabled: bool = not _disabled.has(base_id)
		button.add_theme_stylebox_override("normal", _card_style(selected, enabled, false))
		button.add_theme_stylebox_override("hover", _card_style(selected, enabled, true))
		button.add_theme_stylebox_override("pressed", _card_style(selected, enabled, true))
		button.add_theme_stylebox_override("disabled", _card_style(selected, false, false))


## Обновить правую панель и строй в центре по base_id. Юнит без карточки отряда
## (заглушка) показывает нули (обзор 0, скрытность ×1), без оружия и без строя.
func _show_unit(base_id: String) -> void:
	if base_id == "":
		return
	var definition: Dictionary = ARMY_ROSTER._base_def(base_id)
	_title_label.text = _squad_title(base_id)
	_role_label.text = str(unit_roles.get(base_id, ""))
	_clear_card()
	if definition.size() == 0:
		_card_box.add_child(_make_line("Бойцов: 0"))
		_card_box.add_child(_make_line("Здоровье: 0"))
		_card_box.add_child(_make_line("Броня: 0"))
		_card_box.add_child(_make_line("Точность: 0 %"))
		_card_box.add_child(_make_line("Мораль: 0"))
		_card_box.add_child(_make_line("Скорость: 0 м/с"))
		_card_box.add_child(_make_line("Обзор: 0 м"))
		_card_box.add_child(_make_line("Скрытность: ×1"))
		_card_box.add_child(_make_line("Цена: %d очк." % _unit_price(base_id)))
		_clear_squad()
		return
	var raw_soldiers: Variant = definition["soldiers"] if "soldiers" in definition else []
	var soldiers: Array = raw_soldiers if typeof(raw_soldiers) == TYPE_ARRAY else []
	_card_box.add_child(_make_line("Бойцов: %d" % soldiers.size()))
	_card_box.add_child(_make_line("Здоровье: %s на бойца" % _format_value(_definition_value(definition, "soldier_hp"))))
	_card_box.add_child(_make_line("Броня: %s" % _format_value(_definition_value(definition, "armor"))))
	_card_box.add_child(_make_line("Точность: %s %%" % _format_value(_definition_value(definition, "base_accuracy"))))
	_card_box.add_child(_make_line("Мораль: %s" % _format_value(_definition_value(definition, "morale"))))
	_card_box.add_child(_make_line("Скорость: %s м/с" % _format_value(_definition_value(definition, "move_speed"))))
	# Обзор: в движении → в стойке при view_radius_moving, иначе постоянный
	# view_radius. Скрытность — множитель дальности обнаружения (если есть).
	if "view_radius_moving" in definition:
		_card_box.add_child(_make_line("Обзор: %s → %s м" % [
			_format_value(definition["view_radius_moving"]),
			_format_value(_definition_value(definition, "view_radius")),
		]))
	else:
		_card_box.add_child(_make_line("Обзор: %s м" % _format_value(_definition_value(definition, "view_radius"))))
	if "stealth" in definition:
		_card_box.add_child(_make_line("Скрытность: ×%s" % _format_value(definition["stealth"])))
	_card_box.add_child(_make_line("Цена: %d очк." % _unit_price(base_id)))
	var weapons_title: Label = Label.new()
	weapons_title.name = "WeaponsTitle"
	weapons_title.text = "ВООРУЖЕНИЕ:"
	weapons_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_box.add_child(weapons_title)
	for weapon_id in _weapon_ids(soldiers):
		var line: Label = _make_line(_weapon_title(weapon_id))
		line.name = "Weapon_%s" % weapon_id
		_card_box.add_child(line)
	show_squad(base_id)


## Очистить строй в центре (юнит без карточки отряда).
func _clear_squad() -> void:
	if _squad_root == null or is_instance_valid(_squad_root) == false:
		return
	_clear_children(_squad_root)


## Значение поля карточки отряда (нет поля — 0).
func _definition_value(definition: Dictionary, key: String) -> Variant:
	if key in definition:
		return definition[key]
	return 0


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


## Вьювер слушает мышь в пределах своего прямоугольника, кроме блока карточек
## и кнопок: клики по карточкам и кнопкам «ЗАКРЫТЬ» / «ДОБАВИТЬ В РОСТЕР»
## должны доходить до них. Правая панель мышь пропускает (IGNORE), поэтому
## над ней отряд по-прежнему вращается.
func _mouse_owns(event: InputEventMouseButton) -> bool:
	if _viewport_container == null or not is_instance_valid(_viewport_container):
		return false
	if not _viewport_container.get_global_rect().has_point(event.position):
		return false
	if _cards_block != null and is_instance_valid(_cards_block):
		if _cards_block.get_global_rect().has_point(event.position):
			return false
	if _buttons_row != null and is_instance_valid(_buttons_row):
		for child in _buttons_row.get_children():
			var button: Control = child as Control
			if button != null and button.get_global_rect().has_point(event.position):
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


## «ЗАКАЧКА...»: сообщить, что нужно окно закачки юнита этой ячейки.
## Кнопка активна только при cell_has_unit; пикер остаётся открытым.
func _on_loadout_pressed() -> void:
	if cell_has_unit == false:
		return
	loadout_requested.emit()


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

## Название отряда по base_id (таблица редактора; неизвестный id — сам id).
func _squad_title(base_id: String) -> String:
	var title: Variant = squad_titles.get(base_id, base_id)
	return str(title)


## Цена юнита: из unit_costs (id -> стоимость), иначе — штатная цена отряда.
## Для неизвестного id без unit_costs цена 0, RosterLoadout не вызывается.
func _unit_price(base_id: String) -> int:
	if base_id in unit_costs:
		return int(unit_costs[base_id])
	if ARMY_ROSTER._base_def(base_id).size() == 0:
		return 0
	return _squad_price(base_id)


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
