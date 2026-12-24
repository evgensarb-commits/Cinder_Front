extends Control
## Окно выбора юнита — полноэкранный оверлей редактора ростера (roster_editor.gd).
##
## Открывается по «+» в строке раздела. Три колонки:
##   ЛЕВАЯ (260): список доступных отрядов раздела — по строке на отряд
##     «<название> — <цена> очк.»; отряд, на который не хватает очков
##     (цена + потраченное > лимит), — disabled с текстом «... — не хватает очков»;
##     item_metadata строки — base_id отряда.
##   ЦЕНТР: встроенный 3D-вьювер бойца (scenes/ui/army_painter.tscn, embedded = true).
##   ПРАВАЯ (360): карточка выбранного отряда — название, квадрат-«изображение»
##     цвета стороны, строки характеристик из ARMY_ROSTER._base_def(base_id) и
##     уникальные виды оружия бойцов (названия из карточек оружия).
## Внизу справа: [ОТМЕНА] [ДОБАВИТЬ В РОСТЕР]. Выбор строки обновляет карточку
## и цвет бойца (painter.set_paint_color). «ДОБАВИТЬ В РОСТЕР» шлёт picked(base_id)
## и закрывается; выбранная disabled-строка ничего не делает. «ОТМЕНА» / Esc шлют
## cancelled и закрываются.
##
## Поля side, section_code, section_title, side_title, weapons, limit_points,
## spent_points, candidates и squad_titles задаёт вызывающий (roster_editor.gd)
## ДО add_child. candidates — доступные отряды раздела у стороны ростера (одна
## сторона — ростер), side_title — название стороны ростера для заголовка.
##
## ArmyRoster / RosterLoadout подключаются preload-константами, а не class_name.

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const PAINTER_SCENE := preload("res://scenes/ui/army_painter.tscn")

signal picked(base_id: String)
signal cancelled

const SIDE_PLAYER := 0
## Цвета сторон: Шварцвальден — цвет НСР, Пропатрия — свой (как в roster_setup.gd).
const SIDE_COLORS := [Color(0.36, 0.42, 0.28), Color(0.42, 0.28, 0.20)]
## Размер картинки-плейсхолдера (пропорции флага 8:5, как в roster_setup.gd).
const FLAG_W := 64
const FLAG_H := 40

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

var _unit_list: ItemList = null
var _title_label: Label = null
var _card_box: VBoxContainer = null
## Встроенный вьювер бойца (army_painter.tscn, embedded = true).
var _painter: Control = null
## Индексы disabled-строк UnitList (на них не хватает очков).
var _disabled: Dictionary = {}
var _side_color: Color = SIDE_COLORS[0]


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

	var header := Label.new()
	header.name = "HeaderLabel"
	header.text = "%s — %s" % [section_title, side_title]
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 24)
	box.add_child(header)

	var columns := HBoxContainer.new()
	columns.name = "Columns"
	columns.add_theme_constant_override("separation", 12)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(columns)

	columns.add_child(_build_left_column())

	# Центр: встроенный 3D-вьювер бойца (как панель army_painter, embedded = true
	# ставится ДО add_child — по нему строится интерфейс вьювера в _ready).
	_painter = PAINTER_SCENE.instantiate() as Control
	_painter.set("embedded", true)
	# Рамка вьювера (Panel Frame) тоже без уголков: вьювер декорирует себя сам
	# в _ready при add_child, поэтому meta ставится до add_child.
	var painter_frame := _painter.get_node_or_null("Frame")
	if painter_frame != null:
		painter_frame.set_meta("no_corners", true)
	columns.add_child(_painter)
	_painter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_painter.size_flags_vertical = Control.SIZE_EXPAND_FILL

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


## Левая колонка: «ДОСТУПНЫЕ ОТРЯДЫ» и список UnitList.
func _build_left_column() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "LeftPanel"
	panel.custom_minimum_size = Vector2(260, 0)
	panel.set_meta("no_corners", true)
	var inner := _make_margin(12)
	panel.add_child(inner)
	var box := VBoxContainer.new()
	box.name = "LeftBox"
	box.add_theme_constant_override("separation", 8)
	inner.add_child(box)
	var label := Label.new()
	label.name = "ListTitle"
	label.text = "ДОСТУПНЫЕ ОТРЯДЫ"
	box.add_child(label)
	_unit_list = ItemList.new()
	_unit_list.name = "UnitList"
	_unit_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unit_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_unit_list.item_selected.connect(_on_unit_selected)
	box.add_child(_unit_list)
	return panel


## Правая колонка: карточка юнита — название, изображение, строки характеристик.
func _build_right_column() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "RightPanel"
	panel.custom_minimum_size = Vector2(360, 0)
	panel.set_meta("no_corners", true)
	var inner := _make_margin(12)
	panel.add_child(inner)
	var box := VBoxContainer.new()
	box.name = "RightBox"
	box.add_theme_constant_override("separation", 8)
	inner.add_child(box)
	_title_label = Label.new()
	_title_label.name = "SquadTitleLabel"
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.clip_text = true
	box.add_child(_title_label)
	var image := TextureRect.new()
	image.name = "SideImage"
	image.custom_minimum_size = Vector2(FLAG_W, FLAG_H)
	image.texture = _side_texture()
	image.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(image)
	_card_box = VBoxContainer.new()
	_card_box.name = "CardBox"
	_card_box.add_theme_constant_override("separation", 4)
	_card_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_card_box)
	return panel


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


## Плейсхолдер-«изображение» стороны FLAG_W×FLAG_H: тёмная окантовка 2 px,
## светлая рамка 2 px, внутри цвет стороны (та же логика, что _side_icon
## в roster_setup.gd).
func _side_texture() -> Texture2D:
	var image := Image.create_empty(FLAG_W, FLAG_H, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.05, 0.08, 0.06))
	image.fill_rect(Rect2i(2, 2, FLAG_W - 4, FLAG_H - 4), Color(0.85, 1.0, 0.9))
	image.fill_rect(Rect2i(4, 4, FLAG_W - 8, FLAG_H - 8), _side_color)
	return ImageTexture.create_from_image(image)


# ==========================================================================
# СПИСОК И КАРТОЧКА
# ==========================================================================

## Заполнить список отрядов: текст, base_id в metadata, disabled при нехватке очков.
func _fill_list() -> void:
	if _unit_list == null:
		return
	_unit_list.clear()
	_disabled.clear()
	for base_id in candidates:
		var title := _squad_title(base_id)
		var price := _squad_price(base_id)
		if price + spent_points <= limit_points:
			_unit_list.add_item("%s — %d очк." % [title, price])
		else:
			_unit_list.add_item("%s — не хватает очков" % title)
		var row_index := _unit_list.item_count - 1
		_unit_list.set_item_metadata(row_index, base_id)
		if price + spent_points > limit_points:
			_unit_list.set_item_disabled(row_index, true)
			_disabled[row_index] = true
	# Начальное выделение — первый доступный отряд (если все недоступны — первый).
	var initial := -1
	for index in range(_unit_list.item_count):
		if not _disabled.has(index):
			initial = index
			break
	if initial < 0 and _unit_list.item_count > 0:
		initial = 0
	if initial >= 0:
		_unit_list.select(initial)
		_show_unit(initial)
	else:
		_title_label.text = ""
		_paint_side_color()


func _on_unit_selected(index: int) -> void:
	_show_unit(index)


## Обновить карточку справа по строке index и цвет бойца в центре.
func _show_unit(index: int) -> void:
	if _unit_list == null or index < 0 or index >= _unit_list.item_count:
		return
	var base_id := str(_unit_list.get_item_metadata(index))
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
	_paint_side_color()


func _clear_card() -> void:
	if _card_box == null:
		return
	for child in _card_box.get_children():
		_card_box.remove_child(child)
		child.queue_free()


## Цвет бойца во встроенном вьювере — цвет стороны.
func _paint_side_color() -> void:
	if _painter != null and is_instance_valid(_painter):
		_painter.set_paint_color(_side_color)


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

## «ДОБАВИТЬ В РОСТЕР»: сообщить base_id выбранной строки и закрыться.
## Выбранная disabled-строка (не хватает очков) — ничего не делать.
func _on_add_pressed() -> void:
	if _unit_list == null:
		return
	var selected := _unit_list.get_selected_items()
	if selected.is_empty():
		return
	var index := selected[0]
	if index < 0 or index >= _unit_list.item_count:
		return
	if _disabled.has(index):
		return
	var base_id := str(_unit_list.get_item_metadata(index))
	if base_id.is_empty():
		return
	picked.emit(base_id)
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
