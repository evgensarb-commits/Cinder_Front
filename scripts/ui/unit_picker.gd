extends Control
## Встроенная под строку формирования панель выбора юнита (roster_editor.gd)
## по референсу «Арсенал» (Wargame): экран юнита из трёх колонок — слева
## список юнитов (и выдвижной столбец транспорта), в центре 3D-вьювер отряда,
## справа карточка юнита.
##
## Разметка — три колонки; ширины — доли ширины панели: LEFT_SHARE (1/5),
## VIEWER_SHARE (3/5), RIGHT_SHARE (1/5); подложка панелей отступает от их краёв
## на PANEL_MARGIN (expand-поля стиля, размер самой панели — ровно её доля):
##   ВЬЮВЕР (центр, x от LEFT_SHARE до LEFT_SHARE + VIEWER_SHARE, на всю высоту):
##     3D-вьювер ВСЕГО отряда в строю. Построен
##     программно: SubViewportContainer (stretch) + SubViewport (own_world_3d,
##     UPDATE_ALWAYS) + WorldEnvironment (пустыня: фон Color(0.72, 0.70, 0.64),
##     туман 0.0035, ambient 0.6) + DirectionalLight3D + Ground (PlaneMesh
##     60×60 на y=0, цвет песка) + Scenery (дюны, камни, сухие кусты) + SquadRoot
##     + Camera3D (перспектива, fov 50).
##     Бойцы — заглушки-боксы 0.6×1.75×0.45 (как SOLDIER_SIZE в
##     infantry_visual.gd) цвета стороны; строй по formation карточки (columns,
##     spacing, rank_gap), центр строя в origin. ЛМБ-драг — вращение SquadRoot
##     по Y, колесо — дистанция камеры ×(1 ± 0.1) в пределах [0.5×, 2×]
##     исходной, R — сброс. Курсор захватывается только на время драга (как в
##     army_painter.gd). Мышь над левой или правой панелью отряд не вращает.
##   СЛЕВА (панель «зелёное стекло», x 0..LEFT_SHARE, на всю высоту): VBox:
##     заголовок раздела section_title (font_size 12), затем ScrollContainer с
##     HBox из ДВУХ столбцов. ПЕРВЫМ (слева) — столбец транспорта (VBox): по
##     умолчанию скрыт (visible = false, modulate.a = 0); по клику на карточку
##     юнита выдвигается за 0.2 с — tween modulate:a 0→1 и
##     custom_minimum_size.x 0→40 % ширины левой колонки. Внутри — заголовок
##     «ТРАНСПОРТ» (font_size 9) и кнопки вариантов (font_size 10, по одной в
##     строке): «Пешее» (id "") первой, далее поле "transports" корня
##     data/formations.json (FORMATION_PICKER.load_formations_data()). Нажатие
##     пишет ARMY_ROSTER.set_formation_unit_transport(entry, slot_index, id),
##     помечает выбранный вариант рамкой 2 px (по
##     ARMY_ROSTER.formation_unit_transport) и показывает во вьювере: «Пешее»
##     (id "") — снова отряд текущего выбранного юнита, иначе — транспорт.
##     ВТОРЫМ (справа) — столбец юнитов: для каждого батальона из
##     data/battalions.json заголовок группы (font_size 14) и GridContainer в
##     CARD_COLUMNS (2) колонки карточек, затем группа «ПРОЧИЕ» для юнитов без
##     requires_battalions. Карточка — Button без текста: цветной квадрат
##     стороны 40×25 сверху по центру, название (font_size 10, не длиннее 14
##     символов) и цена «<N> очк.» (font_size 9). Карточка, на которую не
##     хватает очков (цена + потраченное > лимит), — disabled с текстом «не
##     хватает очков». У выбранной карточки рамка 2 px ярко-зелёная, у остальных
##     1 px тусклая. base_id лежит в метаданных кнопки. Клик по карточке: выбор
##     юнита, выдвижение столбца транспорта и показ во вьювере отряда (или
##     транспорта, если ячейке задан транспорт); повторный клик по выбранной
##     карточке — снова показ (выбор транспорта и ствола не сбрасывается,
##     позывной не перекатывается).
##     Под списком — нижняя зона левой колонки (синий блок) из трёх кнопок
##     (font_size 10): «ОРУЖИЕ» (подсказка «Смена закачки — позже», нажатие
##     ничего не делает), «АНАЛИЗ БРОНИ» (disabled, подсказка «Только у
##     техники»), «ПОКРАСКА» (подсказка «Покраска — позже»).
##   СПРАВА (такое же стекло, x от LEFT_SHARE + VIEWER_SHARE до 1) с прокруткой:
##     строка 1 — «картинка юнита» UnitImage (Control высотой 90 px:
##     заглушка-ColorRect цвета стороны потемнее с рамкой, поверх в правом
##     верхнем углу — PriceLabel цены «<N> очк.»; подсказка «Изображение
##     юнита — заглушка»);
##     строка 2 — позывной: LineEdit CallsignEdit (placeholder «Позывной»,
##     растягивается) и Button CallsignRoll «↻» (подсказка «Случайный
##     позывной», 32×32). При показе юнита поле заполняется сохранённым
##     позывным ячейки, иначе случайным из списка "callsigns" карточки
##     (RandomNumberGenerator; он сразу записывается в ячейку); text_changed и
##     «↻» пишут ARMY_ROSTER.set_formation_unit_callsign(entry, slot_index, ...);
##     строки 3–5 — StatsGrid (3 колонки, 9 блоков «Stat_<код>»: Состав,
##     Здоровье, Мораль, Броня, Точность, Скорость, Обзор, Скрытность и пустая
##     плитка Stat_empty; только числа);
##     ниже — HBox из двух столбиков: слева WeaponBlocks (40 % ширины, VBox
##     кнопок WeaponBlock_<id>: заглушка-ствол 34×14 цвета
##     Color(0.55, 1.0, 0.75, 0.35) и подпись названия шрифтом 8 с обрезкой;
##     выбранный блок — рамка 2 px яркая), справа WeaponStats (60 %, VBox: первой
##     строкой — название выбранного ствола, далее строки «<подпись>: <значение>»
##     шрифтом 9). По умолчанию выбран
##     первый ствол списка — основное оружие (самое многочисленное). Статы
##     ствола — поля карточки оружия, только те, что есть: «Носители» (число
##     носителей в отряде), «Калибр», «Очередь» (шт.), «Темп» (выстр./мин),
##     «Прицеливание» (с), «Пауза» (с), «Урон», «Пробитие», «Дальность» (м),
##     «Боезапас» (на бойца / на носителя); у ugl/rpg вместо «Очередь/Темп» —
##     «Взрыв» (м) и «Урон взрыва».
##     Внизу — [ЗАКРЫТЬ] [ДОБАВИТЬ В РОСТЕР].
## «ДОБАВИТЬ» шлёт picked(base_id) и закрывается (disabled-карточка — ничего не
## делает); «ЗАКРЫТЬ» / Esc шлют cancelled и закрываются. Начальный выбор —
## первая доступная карточка (если все недоступны — первая); столбец
## транспорта при этом остаётся скрытым.
##
## Список пикер строит сам: все юниты из data/formations.json, у которых есть
## карточка отряда (ARMY_ROSTER._base_def не пуста), доступные по
## requires_battalions (пусто или пересекается с roster_core/roster_support),
## сгруппированные по батальонам в порядке data/battalions.json. Юнит с
## requires_battalions попадает в каждую группу своего батальона; юнит без
## requires_battalions — в последнюю группу «ПРОЧИЕ».
##
## Поля side, section_code, section_title, side_title, weapons, limit_points,
## spent_points, unit_roles, unit_loadout, entry и slot_index задаёт вызывающий
## (roster_editor.gd) ДО add_child. unit_roles — {id юнита: роль} (нет роли —
## пусто). Цена — ARMY_ROSTER.unit_price. unit_loadout — закачка ячейки
## формирования ({} — штатная закачка); при непустой закачке оружие и число
## носителей строятся по ROSTER_LOADOUT.build_definition, характеристики — по
## исходной карточке. entry — запись формирования, slot_index — номер ячейки:
## позывной и транспорт пишутся в entry через ARMY_ROSTER (та же запись, что в
## ARMY_ROSTER.entries(0)).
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
## Раскладка пикера: доли ширины панели — левая колонка, окно просмотра,
## правая колонка; отступ панелей «зелёное стекло» от краёв пикера.
const LEFT_SHARE := 0.2
const VIEWER_SHARE := 0.6
const RIGHT_SHARE := 0.2
const PANEL_MARGIN := 8.0
## Панели «зелёное стекло»: подложка, рамка, внутренние поля и зазор VBox.
const PANEL_BG := Color(0.0, 0.07, 0.035, 0.72)
const PANEL_BORDER := Color(0.4, 1.0, 0.6, 0.55)
const PANEL_BORDER_WIDTH := 1
const PANEL_PADDING := 12
const PANEL_SEPARATION := 8
## Сетка карточек в левой панели: 2 колонки, карточка 96×60, зазор 6.
const CARD_COLUMNS := 2
const CARD_W := 96
const CARD_H := 60
const CARD_GAP := 6
const CARD_NAME_FONT_SIZE := 10
const CARD_PRICE_FONT_SIZE := 9
## Заголовки: раздела (слева) и группы батальона.
const SECTION_TITLE_FONT_SIZE := 12
const GROUP_TITLE_FONT_SIZE := 14
const GROUP_TITLE_COLOR := Color(0.85, 1.0, 0.9)
## Зазор между заголовком группы и её сеткой (и между группами).
const GROUP_TITLE_SEPARATION := 6
const TITLE_COLOR := Color(0.85, 1.0, 0.9)
## Цена юнита в правой колонке (в углу «картинки юнита»): шрифт и цвет.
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
## Столбец транспорта в левой колонке: доля ширины левой колонки, время
## выдвижения, минимальная ширина (уже — только с горизонтальной прокруткой),
## заголовок, шрифты и зазор списка.
const TRANSPORT_SHARE := 0.4
const TRANSPORT_ANIM_TIME := 0.2
const TRANSPORT_MIN_WIDTH := 72.0
const TRANSPORT_TITLE_TEXT := "ТРАНСПОРТ"
const TRANSPORT_TITLE_FONT_SIZE := 9
const TRANSPORT_FONT_SIZE := 10
const TRANSPORT_SEPARATION := 2
## Вариант «Пешее» (id "") — всегда первым в списке транспорта.
const TRANSPORT_FOOT_TEXT := "Пешее"
## Нижняя зона левой колонки (синий блок): подложка, рамка, поля, зазор и шрифт
## трёх кнопок-заглушек.
const ACTIONS_BG := Color(0.04, 0.09, 0.16, 0.78)
const ACTIONS_BORDER := Color(0.35, 0.55, 0.9, 0.5)
const ACTIONS_PADDING := 4
const ACTIONS_SEPARATION := 4
const ACTION_FONT_SIZE := 10
const WEAPON_ACTION_NAME := "WeaponButton"
const WEAPON_ACTION_TEXT := "ОРУЖИЕ"
const WEAPON_ACTION_TOOLTIP := "Смена закачки — позже"
const ARMOR_ACTION_NAME := "ArmorAnalysisButton"
const ARMOR_ACTION_TEXT := "АНАЛИЗ БРОНИ"
const ARMOR_ACTION_TOOLTIP := "Только у техники"
const PAINT_ACTION_NAME := "PaintButton"
const PAINT_ACTION_TEXT := "ПОКРАСКА"
const PAINT_ACTION_TOOLTIP := "Покраска — позже"
## «Картинка юнита» в правой колонке: высота, затемнение цвета стороны, рамка
## и подсказка.
const UNIT_IMAGE_HEIGHT := 90.0
const UNIT_IMAGE_DARKEN := 0.35
const UNIT_IMAGE_BORDER_COLOR := Color(0.4, 1.0, 0.6, 0.55)
const UNIT_IMAGE_TOOLTIP := "Изображение юнита — заглушка"
## Позывной: подсказка-заполнитель поля, кнопка «↻» и её размер.
const CALLSIGN_PLACEHOLDER := "Позывной"
const CALLSIGN_ROLL_TEXT := "↻"
const CALLSIGN_ROLL_TOOLTIP := "Случайный позывной"
const CALLSIGN_ROLL_SIZE := 32
## Блоки оружия: доли ширины двух столбиков, заглушка ствола 34×14, шрифты.
const WEAPON_BLOCKS_SHARE := 0.4
const WEAPON_STATS_SHARE := 0.6
const WEAPON_BLOCK_HEIGHT := 38.0
const WEAPON_BARREL_SIZE := Vector2(34, 14)
const WEAPON_BARREL_COLOR := Color(0.55, 1.0, 0.75, 0.35)
const WEAPON_BLOCK_FONT_SIZE := 8
const WEAPON_STAT_FONT_SIZE := 9
const WEAPON_STAT_COLOR := Color(0.85, 1.0, 0.9)
## Имя девятой (пустой) плитки StatsGrid.
const STAT_EMPTY_NAME := "Stat_empty"
## Заголовок группы юнитов без requires_battalions.
const OTHER_GROUP_TITLE := "ПРОЧИЕ"
## Кнопки внизу правой колонки.
const CANCEL_TEXT := "ЗАКРЫТЬ"
const ADD_TEXT := "ДОБАВИТЬ В РОСТЕР"
const BUTTONS_SEPARATION := 12
## Шрифт кнопок внизу правой колонки: как у кнопок слева, чтобы строка
## помещалась в 1/5 ширины панели.
const BOTTOM_BUTTON_FONT_SIZE := 10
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
const GROUND_SIZE := 60.0
const GROUND_COLOR := Color(0.62, 0.56, 0.42)
const GROUND_ROUGHNESS := 1.0
## Миниатюрная пустошь: детерминированные декорации (SCENERY_SEED) — дюны по
## краям площадки, камни и сухие кусты; дети узла Scenery, не вращаются с отрядом.
const SCENERY_SEED := 1977
const DUNE_COLOR := Color(0.56, 0.50, 0.38)
const DUNE_COUNT_MIN := 5
const DUNE_COUNT_MAX := 7
const DUNE_RADIUS_MIN := 18.0
const DUNE_RADIUS_MAX := 26.0
const DUNE_SCALE_X_MIN := 3.0
const DUNE_SCALE_X_MAX := 6.0
const DUNE_SCALE_Y_MIN := 0.6
const DUNE_SCALE_Y_MAX := 1.2
const DUNE_SCALE_Z_MIN := 2.0
const DUNE_SCALE_Z_MAX := 4.0
const ROCK_COLOR := Color(0.38, 0.35, 0.30)
const ROCK_COUNT_MIN := 6
const ROCK_COUNT_MAX := 9
const ROCK_RADIUS_MIN := 8.0
const ROCK_RADIUS_MAX := 24.0
const ROCK_SCALE_MIN := 0.4
const ROCK_SCALE_MAX := 1.6
const BUSH_COLOR := Color(0.36, 0.28, 0.16)
const BUSH_COUNT_MIN := 8
const BUSH_COUNT_MAX := 12
const BUSH_RADIUS_MIN := 6.0
const BUSH_RADIUS_MAX := 26.0
const BUSH_THICKNESS := 0.06
const BUSH_LENGTH_MIN := 0.5
const BUSH_LENGTH_MAX := 0.9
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
## Транспорт-заглушка: бокс цвета стороны 2.2×1.8×4.8 на четырёх колёсах
## (CylinderMesh радиус 0.45, высота 0.35, повёрнуты по Z на 90°).
const TRANSPORT_BODY_SIZE := Vector3(2.2, 1.8, 4.8)
const TRANSPORT_WHEEL_RADIUS := 0.45
const TRANSPORT_WHEEL_HEIGHT := 0.35
const TRANSPORT_WHEEL_COLOR := Color(0.18, 0.18, 0.18)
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
## Роли юнитов (id -> роль): задаёт roster_editor.gd; в текущей раскладке не
## показываются (поле оставлено).
var unit_roles: Dictionary = {}
## Закачка ячейки формирования ({} — штатная закачка); задаёт roster_editor.gd.
var unit_loadout: Dictionary = {}
## Запись формирования и номер ячейки; задаёт roster_editor.gd. Позывной и
## транспорт пишутся в entry через ARMY_ROSTER (та же запись, что в ростере).
var entry: Dictionary = {}
var slot_index: int = 0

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
## base_id выбранной карточки и показанного юнита (второй — чтобы отличить
## смену юнита от повторного клика по той же карточке).
var _selected_base_id: String = ""
var _shown_base_id: String = ""
## Цена выбранного юнита (Label в углу «картинки юнита»).
var _price_label: Label = null
## Значения блоков характеристик: код блока -> Label (StatValue).
var _stat_values: Dictionary = {}
## Поле позывного и защита от записи при программной установке текста.
var _callsign_edit: LineEdit = null
var _setting_callsign: bool = false
## Генератор случайных позывных.
var _rng := RandomNumberGenerator.new()
## Столбец транспорта (скрыт до клика по юниту) и его кнопки.
var _transport_column: VBoxContainer = null
var _transport_buttons: Array = []
## Столбики оружия: блоки стволов и строки статов выбранного ствола.
var _weapon_blocks: VBoxContainer = null
var _weapon_stats: VBoxContainer = null
## Кнопки блоков оружия: id ствола -> Button; число носителей по стволам.
var _weapon_block_buttons: Dictionary = {}
var _weapon_carriers: Dictionary = {}
## Выбранный ствол ("" — ещё не выбран; берётся первый из списка).
var _selected_weapon_id: String = ""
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
	_rng.randomize()
	_build_ui()
	_fill_list()


# ==========================================================================
# ИНТЕРФЕЙС
# ==========================================================================

func _build_ui() -> void:
	# Панель встроена под строку раздела: уголки рамок этой панели не нужны.
	set_meta("no_corners", true)

	# Три колонки: слева список юнитов (с выдвижным столбцом транспорта), в
	# центре — 3D-вьювер отряда, справа — карточка юнита. Ширины — доли ширины
	# панели: LEFT_SHARE, VIEWER_SHARE, RIGHT_SHARE.
	var viewer := _build_viewer()
	viewer.anchor_left = LEFT_SHARE
	viewer.anchor_top = 0.0
	viewer.anchor_right = LEFT_SHARE + VIEWER_SHARE
	viewer.anchor_bottom = 1.0
	viewer.offset_left = 0.0
	viewer.offset_top = 0.0
	viewer.offset_right = 0.0
	viewer.offset_bottom = 0.0
	add_child(viewer)

	_cards_block = _build_cards_block()
	add_child(_cards_block)

	_right_block = _build_right_block()
	add_child(_right_block)


## Стиль панели «зелёное стекло»: тёмная подложка, рамка 1 px, углы 0,
## внутренние поля PANEL_PADDING. Подложка и рамка отступают от краёв панели на
## PANEL_MARGIN (отрицательные expand-поля), поэтому сама панель занимает ровно
## свою долю ширины, а стекло стоит с зазором; поля содержимого — PANEL_PADDING
## плюс тот же отступ.
func _glass_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.border_color = PANEL_BORDER
	style.set_border_width_all(PANEL_BORDER_WIDTH)
	style.set_corner_radius_all(0)
	style.expand_margin_left = -PANEL_MARGIN
	style.expand_margin_right = -PANEL_MARGIN
	style.expand_margin_top = -PANEL_MARGIN
	style.expand_margin_bottom = -PANEL_MARGIN
	style.content_margin_left = float(PANEL_PADDING + PANEL_MARGIN)
	style.content_margin_right = float(PANEL_PADDING + PANEL_MARGIN)
	style.content_margin_top = float(PANEL_PADDING + PANEL_MARGIN)
	style.content_margin_bottom = float(PANEL_PADDING + PANEL_MARGIN)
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


## Стиль нижней зоны левой колонки (синий блок): тёмно-синяя подложка, синяя
## рамка 1 px, внутренние поля ACTIONS_PADDING.
func _actions_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = ACTIONS_BG
	style.border_color = ACTIONS_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	style.content_margin_left = float(ACTIONS_PADDING)
	style.content_margin_right = float(ACTIONS_PADDING)
	style.content_margin_top = float(ACTIONS_PADDING)
	style.content_margin_bottom = float(ACTIONS_PADDING)
	return style


## Рамка «картинки юнита»: прозрачная подложка и рамка 1 px.
func _image_frame_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = UNIT_IMAGE_BORDER_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	return style


## Левая панель на всю высоту (доля LEFT_SHARE): заголовок раздела, затем
## прокручиваемая строка из ДВУХ столбцов — транспорт (слева, скрыт до клика
## по юниту) и список юнитов по батальонам (справа); под списком — нижняя зона
## из трёх кнопок. Прямоугольник панели мышь не пропускает к вьюверу
## (_mouse_owns).
func _build_cards_block() -> Control:
	var panel := PanelContainer.new()
	panel.name = "LeftPanel"
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _glass_style())
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = LEFT_SHARE
	panel.anchor_bottom = 1.0
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0

	var box := VBoxContainer.new()
	box.name = "LeftBox"
	box.add_theme_constant_override("separation", PANEL_SEPARATION)
	panel.add_child(box)

	# Заголовок раздела — над обоими столбцами, в том числе над юнитами.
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
	# Прокрутка вертикальная всегда; горизонтальная — только если столбцы
	# (транспорт + сетка карточек) не влезли по ширине.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	box.add_child(scroll)

	# Столбцы: транспорт — ПЕРВЫМ (слева), список юнитов — вторым.
	var columns := HBoxContainer.new()
	columns.name = "LeftColumns"
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", CARD_GAP)
	scroll.add_child(columns)

	_transport_column = _build_transport_column()
	columns.add_child(_transport_column)

	_cards_list = VBoxContainer.new()
	_cards_list.name = "CardsList"
	_cards_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_list.add_theme_constant_override("separation", GROUP_TITLE_SEPARATION)
	columns.add_child(_cards_list)

	box.add_child(_build_left_actions())
	return panel


## Нижняя зона левой колонки (синий блок): «ОРУЖИЕ» (нажатие ничего не делает),
## «АНАЛИЗ БРОНИ» (заглушка — disabled) и «ПОКРАСКА» (нажатие ничего не делает).
func _build_left_actions() -> Control:
	var panel := PanelContainer.new()
	panel.name = "LeftActions"
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _actions_style())

	var row := HBoxContainer.new()
	row.name = "LeftActionsRow"
	row.add_theme_constant_override("separation", ACTIONS_SEPARATION)
	panel.add_child(row)

	row.add_child(_make_action_button(WEAPON_ACTION_NAME, WEAPON_ACTION_TEXT, WEAPON_ACTION_TOOLTIP))
	var armor_button := _make_action_button(ARMOR_ACTION_NAME, ARMOR_ACTION_TEXT, ARMOR_ACTION_TOOLTIP)
	armor_button.disabled = true
	row.add_child(armor_button)
	row.add_child(_make_action_button(PAINT_ACTION_NAME, PAINT_ACTION_TEXT, PAINT_ACTION_TOOLTIP))
	return panel


## Кнопка нижней зоны левой колонки: шрифт ACTION_FONT_SIZE, подсказка, обрезка
## текста, растягивается на свою долю ширины строки.
func _make_action_button(node_name: String, text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.tooltip_text = tooltip
	button.clip_text = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", ACTION_FONT_SIZE)
	return button


## Столбец транспорта: скрыт по умолчанию (visible = false, modulate.a = 0).
## Внутри — заголовок «ТРАНСПОРТ» и вертикальный список кнопок: первым «Пешее»
## (id ""), затем варианты из поля "transports" корня data/formations.json.
func _build_transport_column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.name = "TransportColumn"
	column.visible = false
	column.modulate.a = 0.0
	column.custom_minimum_size = Vector2(0.0, 0.0)
	column.clip_contents = true
	column.add_theme_constant_override("separation", TRANSPORT_SEPARATION)

	var title := _make_label("TransportTitle", TRANSPORT_TITLE_FONT_SIZE, TITLE_COLOR)
	title.text = TRANSPORT_TITLE_TEXT
	column.add_child(title)

	_transport_buttons.clear()
	for option in _transport_list():
		if typeof(option) != TYPE_DICTIONARY:
			continue
		var transport: Dictionary = option
		var transport_id := str(transport.get("id", ""))
		var transport_title := str(transport.get("title", transport_id))
		var button := Button.new()
		button.name = "Transport_foot" if transport_id.is_empty() else ("Transport_%s" % transport_id)
		button.text = transport_title
		button.tooltip_text = transport_title
		button.clip_text = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", TRANSPORT_FONT_SIZE)
		button.set_meta("transport_id", transport_id)
		button.pressed.connect(_on_transport_pressed.bind(transport_id))
		column.add_child(button)
		_transport_buttons.append(button)
	return column


## Варианты транспорта: «Пешее» (id "") первым, затем записи поля "transports"
## корня data/formations.json ({"id", "title"}). Пустой id и повторы из файла
## пропускаются. Массив словарей {"id", "title"}.
func _transport_list() -> Array:
	var result: Array = [{"id": "", "title": TRANSPORT_FOOT_TEXT}]
	var seen: Dictionary = {"": true}
	var data: Dictionary = FORMATION_PICKER.load_formations_data()
	var raw: Variant = data.get("transports", [])
	if typeof(raw) != TYPE_ARRAY:
		return result
	for option in (raw as Array):
		if typeof(option) != TYPE_DICTIONARY:
			continue
		var transport_id := str((option as Dictionary).get("id", ""))
		if transport_id.is_empty() or seen.has(transport_id):
			continue
		seen[transport_id] = true
		var transport_title := str((option as Dictionary).get("title", transport_id))
		if transport_title.is_empty():
			transport_title = transport_id
		result.append({"id": transport_id, "title": transport_title})
	return result


## Минимальная ширина сетки юнитов: CARD_COLUMNS карточек CARD_W и зазоры
## CARD_GAP между ними.
func _units_min_width() -> float:
	return float(CARD_COLUMNS) * float(CARD_W) + float(CARD_COLUMNS - 1) * float(CARD_GAP)


## Выдвинуть столбец транспорта слева от списка юнитов (по клику на карточку
## юнита): visible = true, tween modulate:a 0→1 и custom_minimum_size.x
## 0→TRANSPORT_SHARE (40 %) ширины левой колонки (или остатка, чтобы сетка
## юнитов в две колонки влезла) за TRANSPORT_ANIM_TIME. Уже открытый столбец не
## трогается.
func _reveal_transport() -> void:
	if _transport_column == null or not is_instance_valid(_transport_column):
		return
	if _transport_column.visible:
		return
	# Ширина до выдвижения: список юнитов один занимает всю левую колонку.
	var base_width: float = _cards_list.size.x if _cards_list != null else 0.0
	if base_width <= 0.0 and _cards_block != null:
		# Панель занимает всю левую долю, а содержимое — с полями стекла.
		base_width = maxf(
			_cards_block.size.x - 2.0 * (float(PANEL_PADDING) + PANEL_MARGIN), 0.0
		)
	if base_width <= 0.0:
		# Раскладка ещё не посчитана — оценка по ширине всей панели пикера.
		base_width = maxf(
			size.x * LEFT_SHARE - 2.0 * PANEL_MARGIN - 2.0 * float(PANEL_PADDING), 0.0
		)
	var target_width: float = base_width * TRANSPORT_SHARE
	# Если сетка юнитов в две колонки ещё влезает, транспорт ужимается до
	# остатка колонки (1 px запаса от округления), иначе появилась бы
	# горизонтальная прокрутка. Слишком узкая колонка — транспорт остаётся
	# 40 %, список прокручивается по ширине.
	var fit_width: float = base_width - float(CARD_GAP) - _units_min_width() - 1.0
	if fit_width >= target_width:
		pass
	elif fit_width >= TRANSPORT_MIN_WIDTH:
		target_width = fit_width
	_transport_column.custom_minimum_size = Vector2(0.0, 0.0)
	_transport_column.modulate.a = 0.0
	_transport_column.visible = true
	var tween := _transport_column.create_tween()
	tween.set_parallel(true)
	tween.tween_property(_transport_column, "modulate:a", 1.0, TRANSPORT_ANIM_TIME)
	tween.tween_property(
		_transport_column, "custom_minimum_size:x", target_width, TRANSPORT_ANIM_TIME
	)


## Нажатие на вариант транспорта: записать id в ячейку формирования, пометить
## выбранный вариант и показать во вьювере: «Пешее» (id "") — снова отряд
## текущего выбранного юнита, иначе — транспорт-заглушку.
func _on_transport_pressed(transport_id: String) -> void:
	ARMY_ROSTER.set_formation_unit_transport(entry, slot_index, transport_id)
	_update_transport_styles()
	# Пеший вариант (id "") возвращает во вьювер весь отряд, а не заглушку.
	if transport_id.is_empty():
		show_squad(_shown_base_id)
	else:
		show_transport()


## Пометить выбранный вариант транспорта рамкой 2 px: выбранный — тот, что
## возвращает ARMY_ROSTER.formation_unit_transport(entry, slot_index) («Пешее» —
## пустая строка).
func _update_transport_styles() -> void:
	var selected_id: String = ARMY_ROSTER.formation_unit_transport(entry, slot_index)
	for node in _transport_buttons:
		var button: Button = node as Button
		if button == null or not is_instance_valid(button):
			continue
		var selected: bool = str(button.get_meta("transport_id", "")) == selected_id
		button.add_theme_stylebox_override("normal", _card_style(selected, true, false))
		button.add_theme_stylebox_override("hover", _card_style(selected, true, true))
		button.add_theme_stylebox_override("pressed", _card_style(selected, true, true))
		button.add_theme_stylebox_override("disabled", _card_style(selected, false, false))


## Правая колонка на всю высоту (доля RIGHT_SHARE, x от LEFT_SHARE +
## VIEWER_SHARE до 1): в ScrollContainer — «картинка юнита» с ценой, позывной,
## таблица характеристик, столбики оружия (блоки стволов и статы выбранного
## ствола); внизу — [ЗАКРЫТЬ] [ДОБАВИТЬ В РОСТЕР].
func _build_right_block() -> Control:
	var panel := PanelContainer.new()
	panel.name = "RightPanel"
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _glass_style())
	panel.anchor_left = 1.0 - RIGHT_SHARE
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0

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

	box.add_child(_build_unit_image())
	box.add_child(_build_callsign_row())
	box.add_child(_build_stats_grid())
	box.add_child(_build_weapon_columns())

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
	cancel_button.add_theme_font_size_override("font_size", BOTTOM_BUTTON_FONT_SIZE)
	cancel_button.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_button)

	var add_button := Button.new()
	add_button.name = "AddButton"
	add_button.text = ADD_TEXT
	add_button.add_theme_font_size_override("font_size", BOTTOM_BUTTON_FONT_SIZE)
	add_button.pressed.connect(_on_add_pressed)
	buttons.add_child(add_button)
	return panel


## Строка 1 правой колонки — «картинка юнита»: Control высотой UNIT_IMAGE_HEIGHT
## с заглушкой-ColorRect цвета стороны (потемнее) и рамкой; поверх в правом
## верхнем углу — цена «<N> очк.» (PriceLabel). Подсказка — UNIT_IMAGE_TOOLTIP.
func _build_unit_image() -> Control:
	var image := Control.new()
	image.name = "UnitImage"
	image.custom_minimum_size = Vector2(0.0, UNIT_IMAGE_HEIGHT)
	image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	image.tooltip_text = UNIT_IMAGE_TOOLTIP
	# PASS: подсказка работает, а колесо мыши над «картинкой» прокручивает
	# правую колонку (событие не обработано и уходит родителю).
	image.mouse_filter = Control.MOUSE_FILTER_PASS

	var fill := ColorRect.new()
	fill.name = "UnitImageFill"
	fill.color = _side_color.darkened(UNIT_IMAGE_DARKEN)
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.add_child(fill)

	var frame := Panel.new()
	frame.name = "UnitImageFrame"
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", _image_frame_style())
	image.add_child(frame)

	_price_label = _make_label("PriceLabel", PRICE_FONT_SIZE, PRICE_COLOR)
	_price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_price_label.anchor_left = 1.0
	_price_label.anchor_top = 0.0
	_price_label.anchor_right = 1.0
	_price_label.anchor_bottom = 0.0
	_price_label.offset_left = -160.0
	_price_label.offset_right = -6.0
	_price_label.offset_top = 4.0
	_price_label.offset_bottom = 26.0
	image.add_child(_price_label)
	return image


## Строка 2 правой колонки — позывной: поле LineEdit CallsignEdit (placeholder
## CALLSIGN_PLACEHOLDER, растягивается) и кнопка CallsignRoll «↻» 32×32 с
## подсказкой CALLSIGN_ROLL_TOOLTIP.
func _build_callsign_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "CallsignRow"
	row.add_theme_constant_override("separation", CARD_GAP)

	_callsign_edit = LineEdit.new()
	_callsign_edit.name = "CallsignEdit"
	_callsign_edit.placeholder_text = CALLSIGN_PLACEHOLDER
	_callsign_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_callsign_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_callsign_edit.text_changed.connect(_on_callsign_text_changed)
	row.add_child(_callsign_edit)

	var roll_button := Button.new()
	roll_button.name = "CallsignRoll"
	roll_button.text = CALLSIGN_ROLL_TEXT
	roll_button.tooltip_text = CALLSIGN_ROLL_TOOLTIP
	roll_button.custom_minimum_size = Vector2(CALLSIGN_ROLL_SIZE, CALLSIGN_ROLL_SIZE)
	roll_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	roll_button.pressed.connect(_on_callsign_roll_pressed)
	row.add_child(roll_button)
	return row


## Столбики оружия под таблицей характеристик: слева «WeaponBlocks» (40 % —
## кнопки стволов), справа «WeaponStats» (60 % — строки статов выбранного
## ствола).
func _build_weapon_columns() -> HBoxContainer:
	var columns := HBoxContainer.new()
	columns.name = "WeaponColumns"
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", CARD_GAP)

	_weapon_blocks = VBoxContainer.new()
	_weapon_blocks.name = "WeaponBlocks"
	_weapon_blocks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_blocks.size_flags_stretch_ratio = WEAPON_BLOCKS_SHARE
	_weapon_blocks.add_theme_constant_override("separation", CARD_GAP)
	columns.add_child(_weapon_blocks)

	_weapon_stats = VBoxContainer.new()
	_weapon_stats.name = "WeaponStats"
	_weapon_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_stats.size_flags_stretch_ratio = WEAPON_STATS_SHARE
	_weapon_stats.add_theme_constant_override("separation", 2)
	columns.add_child(_weapon_stats)
	return columns


## Таблица характеристик: 8 блоков «Stat_<код>» и девятая пустая плитка
## (STAT_EMPTY_NAME) в STAT_COLUMNS колонок. Блок — PanelContainer с VBox:
## заголовок (StatLabel) и значение (StatValue) по центру.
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
	# Девятый блок — пустая плитка без текста (замыкает третий ряд).
	var empty_block := PanelContainer.new()
	empty_block.name = STAT_EMPTY_NAME
	empty_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	empty_block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_block.add_theme_stylebox_override("panel", _stat_style())
	grid.add_child(empty_block)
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

	# Земля пустыни: миниатюрная площадка 60×60 на y=0 (не вращается вместе
	# с отрядом).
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

	# Миниатюрная пустошь: дюны, камни и сухие кусты — дети Scenery, вне
	# SquadRoot, поэтому не вращаются вместе с отрядом.
	var scenery := Node3D.new()
	scenery.name = "Scenery"
	viewport.add_child(scenery)
	_build_scenery(scenery)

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


## Детерминированная миниатюрная пустошь вокруг площадки: сплюснутые дюны по
## краям, камни и перекрещенные сухие кусты. Все узлы — дети Scenery; seed
## фиксирован (SCENERY_SEED), чтобы картинка не менялась при повторном открытии.
func _build_scenery(scenery: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SCENERY_SEED

	# Дюны: сплюснутые сферы по краям площадки (радиус 18–26 м от центра).
	var dune_material := StandardMaterial3D.new()
	dune_material.albedo_color = DUNE_COLOR
	dune_material.roughness = GROUND_ROUGHNESS
	var dune_mesh := SphereMesh.new()
	dune_mesh.radius = 0.5
	dune_mesh.height = 1.0
	dune_mesh.material = dune_material
	var dune_count := rng.randi_range(DUNE_COUNT_MIN, DUNE_COUNT_MAX)
	for index in range(dune_count):
		var dune_scale := Vector3(
			rng.randf_range(DUNE_SCALE_X_MIN, DUNE_SCALE_X_MAX),
			rng.randf_range(DUNE_SCALE_Y_MIN, DUNE_SCALE_Y_MAX),
			rng.randf_range(DUNE_SCALE_Z_MIN, DUNE_SCALE_Z_MAX)
		)
		var dune := MeshInstance3D.new()
		dune.name = "Dune_%d" % (index + 1)
		dune.mesh = dune_mesh
		dune.material_override = dune_material
		dune.scale = dune_scale
		dune.position = _scenery_position(rng, DUNE_RADIUS_MIN, DUNE_RADIUS_MAX, dune_scale.y * 0.5)
		scenery.add_child(dune)

	# Камни: боксы 0.4–1.6 м со случайным поворотом в радиусе 8–24 м (не ближе
	# 6 м к отряду в центре).
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = ROCK_COLOR
	rock_material.roughness = GROUND_ROUGHNESS
	var rock_mesh := BoxMesh.new()
	rock_mesh.size = Vector3.ONE
	rock_mesh.material = rock_material
	var rock_count := rng.randi_range(ROCK_COUNT_MIN, ROCK_COUNT_MAX)
	for index in range(rock_count):
		var rock_scale := Vector3(
			rng.randf_range(ROCK_SCALE_MIN, ROCK_SCALE_MAX),
			rng.randf_range(ROCK_SCALE_MIN, ROCK_SCALE_MAX),
			rng.randf_range(ROCK_SCALE_MIN, ROCK_SCALE_MAX)
		)
		var rock := MeshInstance3D.new()
		rock.name = "Rock_%d" % (index + 1)
		rock.mesh = rock_mesh
		rock.material_override = rock_material
		rock.scale = rock_scale
		rock.rotation_degrees = Vector3(
			rng.randf_range(-18.0, 18.0),
			rng.randf_range(0.0, 360.0),
			rng.randf_range(-18.0, 18.0)
		)
		rock.position = _scenery_position(rng, ROCK_RADIUS_MIN, ROCK_RADIUS_MAX, rock_scale.y * 0.5)
		scenery.add_child(rock)

	# Сухие кусты: два перекрещенных вертикальных тонких бокса (толщина 0.06,
	# длина 0.5–0.9 м) в радиусе 6–26 м.
	var bush_material := StandardMaterial3D.new()
	bush_material.albedo_color = BUSH_COLOR
	bush_material.roughness = GROUND_ROUGHNESS
	var bush_count := rng.randi_range(BUSH_COUNT_MIN, BUSH_COUNT_MAX)
	for index in range(bush_count):
		var bush_position := _scenery_position(rng, BUSH_RADIUS_MIN, BUSH_RADIUS_MAX, 0.0)
		var bush_yaw := rng.randf_range(0.0, 90.0)
		for part in range(2):
			var stick_length := rng.randf_range(BUSH_LENGTH_MIN, BUSH_LENGTH_MAX)
			var bush_mesh := BoxMesh.new()
			bush_mesh.size = Vector3(BUSH_THICKNESS, stick_length, BUSH_THICKNESS)
			bush_mesh.material = bush_material
			var stick := MeshInstance3D.new()
			stick.name = "Bush_%d_%d" % [index + 1, part + 1]
			stick.mesh = bush_mesh
			stick.material_override = bush_material
			stick.position = bush_position + Vector3(0.0, stick_length * 0.5, 0.0)
			stick.rotation_degrees = Vector3(0.0, bush_yaw + 90.0 * float(part), 0.0)
			scenery.add_child(stick)


## Случайная точка на кольце [min_radius, max_radius] вокруг центра площадки.
func _scenery_position(
	rng: RandomNumberGenerator, min_radius: float, max_radius: float, y: float
) -> Vector3:
	var angle := rng.randf_range(0.0, TAU)
	var radius := rng.randf_range(min_radius, max_radius)
	return Vector3(cos(angle) * radius, y, sin(angle) * radius)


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
	for battalion_entry in ROSTER_CREATE_DIALOG.load_battalions():
		if typeof(battalion_entry) != TYPE_DICTIONARY:
			continue
		var battalion: Dictionary = battalion_entry
		var battalion_id := str(battalion.get("id", ""))
		if battalion_id.is_empty() or titles.has(battalion_id):
			continue
		titles[battalion_id] = str(battalion.get("title", battalion_id))
		order.append(battalion_id)

	var grouped: Dictionary = {}
	var others: Array[String] = []
	var seen: Dictionary = {}
	for unit_entry in FORMATION_PICKER.units_list():
		if typeof(unit_entry) != TYPE_DICTIONARY:
			continue
		var unit: Dictionary = unit_entry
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
	# Выбор юнита (с обновлением карточки и вьювера) и выдвижение столбца
	# транспорта; повторный клик по выбранной карточке снова обновляет окно.
	_select_candidate(base_id)
	_reveal_transport()


## Выбрать карточку: обновить рамки, правую панель и вьювер (отряд или
## транспорт — по транспорту ячейки).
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


## Показать юнита по base_id: цена в «картинке юнита», позывной, таблица
## характеристик, блоки оружия со статами выбранного ствола, отметка
## транспорта и вьювер: отряд, если транспорт ячейки не задан (""), иначе —
## транспорт-заглушка. Оружие и число носителей — по карточке с
## закачкой ячейки (unit_loadout), характеристики — по исходной карточке.
func _show_unit(base_id: String) -> void:
	if base_id == "":
		return
	var base_definition: Dictionary = ARMY_ROSTER._base_def(base_id)
	var definition: Dictionary = base_definition
	if not unit_loadout.is_empty():
		definition = ROSTER_LOADOUT.build_definition(base_id, unit_loadout, base_definition, weapons)
	var unit_changed: bool = base_id != _shown_base_id
	_shown_base_id = base_id
	_price_label.text = "%d очк." % ARMY_ROSTER.unit_price(base_id)
	_update_stats(base_definition)
	# У нового юнита выбран первый ствол (самый многочисленный); повторный
	# клик по тому же юниту сохраняет выбранный блок оружия и позывной.
	if unit_changed:
		_selected_weapon_id = ""
	_update_weapon_blocks(definition)
	_update_callsign(base_id)
	_update_transport_styles()
	# Транспорт ячейки не задан ("") — показываем отряд; задан — заглушку.
	if ARMY_ROSTER.formation_unit_transport(entry, slot_index).is_empty():
		show_squad(base_id)
	else:
		show_transport()


## Пустая карточка юнита (список пуст): пустые поля, нули и без оружия.
func _reset_unit_card() -> void:
	_price_label.text = ""
	_set_callsign_text("")
	_shown_base_id = ""
	_selected_weapon_id = ""
	_update_stats({})
	_weapon_carriers = {}
	_clear_children(_weapon_blocks)
	_weapon_block_buttons.clear()
	_clear_children(_weapon_stats)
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


# ==========================================================================
# ПОЗЫВНОЙ
# ==========================================================================

## Позывные карточки отряда (поле "callsigns"; нет поля — пустой список).
func _unit_callsigns(base_id: String) -> Array[String]:
	var result: Array[String] = []
	var raw: Variant = ARMY_ROSTER._base_def(base_id).get("callsigns", [])
	if typeof(raw) != TYPE_ARRAY:
		return result
	for value in (raw as Array):
		var callsign := str(value)
		if not callsign.is_empty():
			result.append(callsign)
	return result


## Случайный позывной из списка карточки base_id (exclude — не выбирать его
## снова, если в списке есть другие). Пустой список — "".
func _roll_callsign(base_id: String, exclude: String = "") -> String:
	var callsigns := _unit_callsigns(base_id)
	if callsigns.is_empty():
		return ""
	var candidates: Array[String] = []
	for callsign in callsigns:
		if callsign != exclude:
			candidates.append(callsign)
	if candidates.is_empty():
		candidates = callsigns
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


## Позывной при показе юнита: сохранённый в ячейке (ARMY_ROSTER), иначе
## случайный из списка "callsigns" карточки — он сразу записывается в ячейку
## (позывной ячейки хранит сам пикер, roster_editor ничего не дописывает).
func _update_callsign(base_id: String) -> void:
	var callsign: String = ARMY_ROSTER.formation_unit_callsign(entry, slot_index)
	if callsign.is_empty():
		callsign = _roll_callsign(base_id)
		if not callsign.is_empty():
			ARMY_ROSTER.set_formation_unit_callsign(entry, slot_index, callsign)
	_set_callsign_text(callsign)


## Показать позывной в поле (без записи в ячейку: программная установка текста
## не должна затирать сохранённый позывной).
func _set_callsign_text(text: String) -> void:
	if _callsign_edit == null or not is_instance_valid(_callsign_edit):
		return
	_setting_callsign = true
	_callsign_edit.text = text
	_setting_callsign = false


## Пользователь изменил позывной: записать его в ячейку формирования.
func _on_callsign_text_changed(new_text: String) -> void:
	if _setting_callsign:
		return
	ARMY_ROSTER.set_formation_unit_callsign(entry, slot_index, new_text)


## «↻»: новый случайный позывной из списка карточки выбранного юнита —
## записать в ячейку и показать в поле.
func _on_callsign_roll_pressed() -> void:
	if _selected_base_id.is_empty():
		return
	var current: String = _callsign_edit.text if _callsign_edit != null else ""
	var callsign := _roll_callsign(_selected_base_id, current)
	if callsign.is_empty():
		return
	ARMY_ROSTER.set_formation_unit_callsign(entry, slot_index, callsign)
	_set_callsign_text(callsign)


# ==========================================================================
# ОРУЖИЕ: БЛОКИ СТВОЛОВ И СТАТЫ
# ==========================================================================

## Использование оружия в отряде (definition — карточка отряда, возможно с
## закачкой): число носителей по стволам и отсортированный список id. Первым в
## "sorted" — основное оружие (id с наибольшим числом появлений; при равенстве
## — первый встреченный), остальные — в порядке появления.
func _weapon_usage(definition: Dictionary) -> Dictionary:
	var raw_soldiers: Variant = definition.get("soldiers", [])
	var soldiers: Array = raw_soldiers if typeof(raw_soldiers) == TYPE_ARRAY else []
	var order: Array[String] = []
	var occurrences: Dictionary = {}
	var carriers: Dictionary = {}
	for soldier in soldiers:
		if typeof(soldier) != TYPE_DICTIONARY:
			continue
		var raw: Variant = (soldier as Dictionary).get("weapons", [])
		if typeof(raw) != TYPE_ARRAY:
			continue
		var seen: Dictionary = {}
		for value in (raw as Array):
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
	var sorted_ids: Array[String] = []
	if not order.is_empty():
		var primary: String = order[0]
		for weapon_id in order:
			if int(occurrences[weapon_id]) > int(occurrences[primary]):
				primary = weapon_id
		sorted_ids.append(primary)
		for weapon_id in order:
			if weapon_id != primary:
				sorted_ids.append(weapon_id)
	return {"carriers": carriers, "sorted": sorted_ids}


## Перестроить блоки оружия («WeaponBlocks») выбранного юнита: по кнопке на
## каждый вид оружия, первым — основное. Выбор блока — _selected_weapon_id
## (пусто или нет такого ствола — берётся первый). Затем обновляются статы
## выбранного ствола.
func _update_weapon_blocks(definition: Dictionary) -> void:
	_clear_children(_weapon_blocks)
	_weapon_block_buttons.clear()
	var usage: Dictionary = _weapon_usage(definition)
	_weapon_carriers = usage["carriers"]
	var sorted_ids: Array = usage["sorted"]
	if sorted_ids.is_empty():
		_selected_weapon_id = ""
		_update_weapon_stats("")
		return
	if _selected_weapon_id.is_empty() or not sorted_ids.has(_selected_weapon_id):
		_selected_weapon_id = str(sorted_ids[0])
	for id_value in sorted_ids:
		var weapon_id := str(id_value)
		var block := _make_weapon_block(weapon_id)
		_weapon_blocks.add_child(block)
		_weapon_block_buttons[weapon_id] = block
	_update_weapon_block_styles()
	_update_weapon_stats(_selected_weapon_id)


## Кнопка-блок оружия «WeaponBlock_<id>»: заглушка-«картинка ствола» 34×14 и
## подпись-название оружия (шрифт 8, обрезка). Рамку (2 px у выбранного)
## задаёт _update_weapon_block_styles.
func _make_weapon_block(weapon_id: String) -> Button:
	var block := Button.new()
	block.name = "WeaponBlock_%s" % weapon_id
	block.text = ""
	block.tooltip_text = _weapon_title(weapon_id)
	block.custom_minimum_size = Vector2(0.0, WEAPON_BLOCK_HEIGHT)
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.pressed.connect(_on_weapon_block_pressed.bind(weapon_id))

	var content := VBoxContainer.new()
	content.name = "WeaponBlockContent"
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	block.add_child(content)

	var barrel := ColorRect.new()
	barrel.name = "WeaponBarrel"
	barrel.color = WEAPON_BARREL_COLOR
	barrel.custom_minimum_size = WEAPON_BARREL_SIZE
	barrel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	barrel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(barrel)

	var caption := Label.new()
	caption.name = "WeaponBlockLabel"
	caption.text = _weapon_title(weapon_id)
	caption.clip_text = true
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_font_size_override("font_size", WEAPON_BLOCK_FONT_SIZE)
	content.add_child(caption)
	return block


## Рамки блоков оружия: выбранный — 2 px ярко-зелёная, остальные — 1 px.
func _update_weapon_block_styles() -> void:
	for id_value in _weapon_block_buttons:
		var weapon_id := str(id_value)
		var block: Button = _weapon_block_buttons[id_value] as Button
		if block == null or not is_instance_valid(block):
			continue
		var selected: bool = weapon_id == _selected_weapon_id
		block.add_theme_stylebox_override("normal", _card_style(selected, true, false))
		block.add_theme_stylebox_override("hover", _card_style(selected, true, true))
		block.add_theme_stylebox_override("pressed", _card_style(selected, true, true))


## Нажатие на блок оружия: выбрать ствол, обновить рамки и его статы.
func _on_weapon_block_pressed(weapon_id: String) -> void:
	if not _weapon_block_buttons.has(weapon_id):
		return
	_selected_weapon_id = weapon_id
	_update_weapon_block_styles()
	_update_weapon_stats(weapon_id)


## Статы выбранного ствола в «WeaponStats»: первая строка — название ствола,
## далее строки «<подпись>: <значение>» (шрифт 9) по полям карточки оружия —
## только тем, что есть. После названия первой всегда «Носители» (число
## носителей в отряде). Для ugl/rpg вместо «Очередь/Темп» — «Взрыв» и «Урон
## взрыва».
func _update_weapon_stats(weapon_id: String) -> void:
	_clear_children(_weapon_stats)
	if weapon_id.is_empty():
		return
	# Первая строка — название выбранного ствола.
	var title_row := _make_line(_weapon_title(weapon_id))
	title_row.name = "WeaponStat_title"
	title_row.add_theme_font_size_override("font_size", WEAPON_STAT_FONT_SIZE)
	title_row.add_theme_color_override("font_color", WEAPON_STAT_COLOR)
	_weapon_stats.add_child(title_row)
	var card: Dictionary = {}
	var raw: Variant = weapons.get(weapon_id, {})
	if typeof(raw) == TYPE_DICTIONARY:
		card = raw
	_add_weapon_stat_row(
		"carriers", "Носители", str(int(_weapon_carriers.get(weapon_id, 0)))
	)
	if "caliber" in card:
		_add_weapon_stat_row("caliber", "Калибр", str(card["caliber"]))
	var weapon_type: String = str(card.get("type", ""))
	var explosive: bool = weapon_type == "ugl" or weapon_type == "rpg"
	if explosive:
		if "blast_radius" in card:
			_add_weapon_stat_row("blast", "Взрыв", "%s м" % _format_value(card["blast_radius"]))
		if "blast_damage" in card:
			_add_weapon_stat_row("blast_damage", "Урон взрыва", _format_value(card["blast_damage"]))
	else:
		if "burst_rounds" in card:
			_add_weapon_stat_row("burst", "Очередь", "%s шт." % _format_value(card["burst_rounds"]))
		if "fire_rate_rpm" in card:
			_add_weapon_stat_row(
				"rate", "Темп", "%s выстр./мин" % _format_value(card["fire_rate_rpm"])
			)
	if "aim_time" in card:
		_add_weapon_stat_row("aim", "Прицеливание", "%s с" % _format_value(card["aim_time"]))
	if "burst_pause_min" in card or "burst_pause_max" in card:
		var pause_text := ""
		if "burst_pause_min" in card and "burst_pause_max" in card:
			pause_text = "%s–%s с" % [
				_format_value(card["burst_pause_min"]),
				_format_value(card["burst_pause_max"]),
			]
		elif "burst_pause_min" in card:
			pause_text = "%s с" % _format_value(card["burst_pause_min"])
		else:
			pause_text = "%s с" % _format_value(card["burst_pause_max"])
		_add_weapon_stat_row("pause", "Пауза", pause_text)
	if "damage_per_round" in card:
		_add_weapon_stat_row("damage", "Урон", _format_value(card["damage_per_round"]))
	if "ap" in card:
		_add_weapon_stat_row("ap", "Пробитие", _format_value(card["ap"]))
	if "range_max" in card:
		_add_weapon_stat_row("range", "Дальность", "%s м" % _format_value(card["range_max"]))
	if "ammo_per_soldier" in card:
		_add_weapon_stat_row(
			"ammo", "Боезапас", "%s на бойца" % _format_value(card["ammo_per_soldier"])
		)
	elif "own_ammo" in card:
		_add_weapon_stat_row(
			"ammo", "Боезапас", "%s на носителя" % _format_value(card["own_ammo"])
		)


## Строка стата ствола: «<подпись>: <значение>», шрифт WEAPON_STAT_FONT_SIZE.
func _add_weapon_stat_row(key: String, title: String, value: String) -> void:
	var row := _make_line("%s: %s" % [title, value])
	row.name = "WeaponStat_%s" % key
	row.add_theme_font_size_override("font_size", WEAPON_STAT_FONT_SIZE)
	row.add_theme_color_override("font_color", WEAPON_STAT_COLOR)
	_weapon_stats.add_child(row)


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

## Очистить корень строя/транспорта (_squad_root): снять всех текущих детей.
func _clear_squad() -> void:
	if _squad_root == null or not is_instance_valid(_squad_root):
		return
	_clear_children(_squad_root)


## Дистанция камеры по габаритам объекта: ширина по X, глубина по Z, высота —
## SOLDIER_SIZE.y * 2.0 (объект занимает ~60 % высоты вьювера). Центр объекта
## остаётся в origin (и в центре вьювера).
func _set_camera_distance(width: float, depth: float) -> void:
	var height: float = SOLDIER_SIZE.y * 2.0
	_base_distance = maxf(CAMERA_DIST_MIN, CAMERA_DIST_SPAN * maxf(maxf(width, depth), height) + CAMERA_DIST_MARGIN)


## Построить ВЕСЬ отряд в строю по карточке отряда: число бойцов =
## length(definition.soldiers), ряды по formation.columns, шаг по ряду spacing,
## между рядами rank_gap; центр строя — в origin. Бойцы — боксы-заглушки цвета
## стороны. Камера ставится по размеру строя.
func show_squad(base_id: String) -> void:
	if _squad_root == null or not is_instance_valid(_squad_root):
		return
	_clear_squad()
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
	_set_camera_distance(width, depth)
	_reset_view()


## Заглушка: транспортных моделей в игре нет
## Вместо отряда — бокс 2.2×1.8×4.8 цвета стороны на четырёх колёсах;
## камера — по габаритам транспорта, как для отряда из 8 бойцов.
func show_transport() -> void:
	if _squad_root == null or not is_instance_valid(_squad_root):
		return
	_clear_squad()

	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = _side_color
	body_material.roughness = SOLDIER_ROUGHNESS
	var body_mesh := BoxMesh.new()
	body_mesh.size = TRANSPORT_BODY_SIZE
	body_mesh.material = body_material
	var body := MeshInstance3D.new()
	body.name = "TransportBody"
	body.mesh = body_mesh
	body.material_override = body_material
	body.position = Vector3(
		0.0, TRANSPORT_WHEEL_RADIUS * 2.0 + TRANSPORT_BODY_SIZE.y * 0.5, 0.0
	)
	_squad_root.add_child(body)

	var wheel_material := StandardMaterial3D.new()
	wheel_material.albedo_color = TRANSPORT_WHEEL_COLOR
	wheel_material.roughness = SOLDIER_ROUGHNESS
	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = TRANSPORT_WHEEL_RADIUS
	wheel_mesh.bottom_radius = TRANSPORT_WHEEL_RADIUS
	wheel_mesh.height = TRANSPORT_WHEEL_HEIGHT
	wheel_mesh.material = wheel_material
	# Колёса под кузовом: передняя/задняя ось и левый/правый борт; ось
	# цилиндра — по X (поворот по Z на 90°).
	var wheel_x := TRANSPORT_BODY_SIZE.x * 0.5
	var wheel_z := TRANSPORT_BODY_SIZE.z * 0.5 - TRANSPORT_WHEEL_RADIUS
	for index in range(4):
		var wheel := MeshInstance3D.new()
		wheel.name = "Wheel_%d" % (index + 1)
		wheel.mesh = wheel_mesh
		wheel.material_override = wheel_material
		wheel.position = Vector3(
			wheel_x if index % 2 == 0 else -wheel_x,
			TRANSPORT_WHEEL_RADIUS,
			wheel_z if index < 2 else -wheel_z
		)
		wheel.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		_squad_root.add_child(wheel)

	# Камера — как для отряда из 8 бойцов: дистанция по габаритам транспорта.
	_set_camera_distance(TRANSPORT_BODY_SIZE.x, TRANSPORT_BODY_SIZE.z)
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

## «ДОБАВИТЬ В РОСТЕР»: записать показанный позывной (если он ещё не записан
## правкой поля или «↻»), сообщить base_id выбранной карточки и закрыться.
## Выбранная disabled-карточка (не хватает очков) — ничего не делать.
func _on_add_pressed() -> void:
	if _selected_base_id.is_empty():
		return
	if _disabled.has(_selected_base_id):
		return
	if not _card_buttons.has(_selected_base_id):
		return
	if _callsign_edit != null and is_instance_valid(_callsign_edit):
		ARMY_ROSTER.set_formation_unit_callsign(entry, slot_index, _callsign_edit.text)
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
