extends Control
## Оверлей окна создания нового ростера (экран «Армии» → СОЗДАТЬ).
##
## Полноэкранное затемнение + панель по центру 640×0: имя ростера (LineEdit),
## альянс (КАСР / Союзники), контингент (список зависит от альянса) и боевой
## состав — сетка из шести батальонов (data/battalions.json): первым кликом
## выбирается основа, вторым — усиление, третий клик начинает выбор заново.
## Бокс — кнопка без текста; внутри VBoxContainer BoxText с названием
## (TitleLabel) и строкой слотов (SlotsLabel, ROSTER_LIMITS.slots_text).
## В строке состояния при выбранных основе и усилении выводятся слоты состава
## (ROSTER_LIMITS.roster_slots_text).
## «СОЗДАТЬ» шлёт confirmed(альянс, сторона, основа, усиление, имя) и
## закрывается, «ОТМЕНА» / Esc — cancelled и закрывается.
##
## Коды альянса и стороны — те же, что пишутся в файл ростера
## (RosterStorage: "alliance", "side"), коды основы и усиления — "core"/"support".
## id пунктов OptionButton альянса — индекс в ALLIANCE_CODES, контингента — индекс
## в списке SIDES_BY_ALLIANCE[альянс].

signal confirmed(alliance: String, side: String, core: String, support: String, roster_name: String)
signal cancelled

const ALLIANCE_CODES := ["kasr", "allies"]
const ALLIANCE_TITLES := ["КАСР", "Союзники"]
const SIDES_BY_ALLIANCE := {
	"kasr": [["Сводный", "nsr_joint"], ["Армия НСР", "nsr"], ["Штурмовой корпус", "sk"]],
	"allies": [["Сводный", "allies_joint"], ["Армия Пропатрии", "propatria"], ["Наёмники Сан-Ауэра", "mercenaries"]],
}
const SCREEN_ANIM := preload("res://scripts/ui/screen_anim.gd")
const ROSTER_LIMITS := preload("res://scripts/data/roster_limits.gd")
const BATTALIONS_PATH := "res://data/battalions.json"
## Стили боксов батальонов: основа — ярко-зелёная рамка 2 px, усиление —
## рамка 2 px другого оттенка, невыбранный — тусклая рамка 1 px.
const BOX_BG := Color(0.0, 0.05, 0.02, 0.72)
const BOX_BORDER := Color(0.4, 1.0, 0.6, 0.35)
const BOX_BORDER_WIDTH := 1
const CORE_BG := Color(0.0, 0.08, 0.03, 0.9)
const CORE_BORDER := Color(0.4, 1.0, 0.6)
const SUPPORT_BG := Color(0.10, 0.10, 0.02, 0.9)
const SUPPORT_BORDER := Color(0.85, 1.0, 0.55)
const SELECTED_BORDER_WIDTH := 2
## Размеры шрифтов бокса: название и строка слотов.
const BOX_TITLE_FONT_SIZE := 14
const BOX_SLOTS_FONT_SIZE := 12
## Приглушённый цвет подписи слотов; выбранный бокс — COMPOSE_COLOR.
const MUTED_COLOR := Color(0.6, 0.8, 0.7)
## Цвет надписи состояния состава: обычный и тревожный (не выбрано всё).
const COMPOSE_COLOR := Color(0.85, 1.0, 0.9)
const COMPOSE_ALARM_COLOR := Color(1.0, 0.5, 0.3)

var _name_edit: LineEdit = null
var _alliance_option: OptionButton = null
var _side_option: OptionButton = null
## Выбранные основа и усиление состава (id батальонов; "" — не выбрано).
var _core_id: String = ""
var _support_id: String = ""
var _composition_label: Label = null
## Кнопки-боксы батальонов в порядке data/battalions.json.
var _battalion_buttons: Array[Button] = []
## Подписи слотов боксов (SlotsLabel) в том же порядке, что _battalion_buttons.
var _battalion_slot_labels: Array[Label] = []
## Коды сторон текущего альянса (id пункта OptionButton = индекс здесь).
var _side_codes: Array[String] = []
## Идёт анимация закрытия окна (повторно не запускать, Esc не обрабатывать).
var _closing: bool = false
## Кэш батальонов из data/battalions.json (на процесс).
static var _battalions_cache: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	UISkin.decorate(self)
	_refresh_sides()
	_play_open.call_deferred()


## Открыть окно анимацией из точки в центре: отложенно, через кадр после
## построения интерфейса, когда размер корня уже назначен.
func _play_open() -> void:
	SCREEN_ANIM.open(self)


## Закрыть окно анимацией в точку в центре (затем queue_free).
func _play_close() -> void:
	if _closing:
		return
	_closing = true
	SCREEN_ANIM.close(self, queue_free)


# ==========================================================================
# ИНТЕРФЕЙС
# ==========================================================================

func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.01, 0.015, 0.012, 0.92)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.name = "CenterContainer"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.name = "CreatePanel"
	panel.custom_minimum_size = Vector2(640, 0)
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	var header := Label.new()
	header.name = "HeaderLabel"
	header.text = "НОВЫЙ РОСТЕР"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 24)
	box.add_child(header)

	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.placeholder_text = "Новый ростер"
	box.add_child(_make_row("ИМЯ РОСТЕРА", _name_edit))

	_alliance_option = OptionButton.new()
	_alliance_option.name = "AllianceOption"
	for index in range(ALLIANCE_CODES.size()):
		_alliance_option.add_item(str(ALLIANCE_TITLES[index]), index)
	_alliance_option.select(0)
	_alliance_option.item_selected.connect(_on_alliance_selected)
	box.add_child(_make_row("АЛЬЯНС", _alliance_option))

	_side_option = OptionButton.new()
	_side_option.name = "SideOption"
	box.add_child(_make_row("КОНТИНГЕНТ", _side_option))

	var composition_title := Label.new()
	composition_title.name = "CompositionTitle"
	composition_title.text = "БОЕВОЙ СОСТАВ"
	box.add_child(composition_title)

	_composition_label = Label.new()
	_composition_label.name = "CompositionLabel"
	_composition_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_composition_label)

	var grid := GridContainer.new()
	grid.name = "BattalionGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for entry in load_battalions():
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var battalion: Dictionary = entry
		var id := str(battalion.get("id", ""))
		if id.is_empty():
			continue
		var title := str(battalion.get("title", id))
		var button := Button.new()
		button.name = "BattalionBox_%s" % id
		button.text = ""
		button.custom_minimum_size = Vector2(0, 58)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = false
		button.set_meta("id", id)
		button.pressed.connect(_on_battalion_pressed.bind(id))
		grid.add_child(button)

		# Внутри кнопки — название и строка слотов; мышь ловит только кнопка.
		var box_text := VBoxContainer.new()
		box_text.name = "BoxText"
		box_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box_text.alignment = BoxContainer.ALIGNMENT_CENTER
		box_text.add_theme_constant_override("separation", 2)
		box_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(box_text)

		var title_label := Label.new()
		title_label.name = "TitleLabel"
		title_label.text = title
		title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.add_theme_font_size_override("font_size", BOX_TITLE_FONT_SIZE)
		title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box_text.add_child(title_label)

		var slots_label := Label.new()
		slots_label.name = "SlotsLabel"
		slots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slots_label.add_theme_font_size_override("font_size", BOX_SLOTS_FONT_SIZE)
		slots_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box_text.add_child(slots_label)

		_battalion_buttons.append(button)
		_battalion_slot_labels.append(slots_label)
	_refresh_battalions()

	var buttons := HBoxContainer.new()
	buttons.name = "ButtonsRow"
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)

	var cancel_button := Button.new()
	cancel_button.name = "CancelButton"
	cancel_button.text = "ОТМЕНА"
	cancel_button.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_button)

	var create_button := Button.new()
	create_button.name = "CreateButton"
	create_button.text = "СОЗДАТЬ"
	create_button.pressed.connect(_on_create_pressed)
	buttons.add_child(create_button)

	box.add_child(buttons)


## Строка «подпись — поле»: Label фиксированной ширины + поле на всю строку.
func _make_row(text: String, field: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(170, 0)
	row.add_child(label)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	return row


# ==========================================================================
# ВЫБОР
# ==========================================================================

## Перестроить список сторон под выбранный альянс (выбрана первая строка).
func _refresh_sides() -> void:
	var alliance := _selected_code(_alliance_option, ALLIANCE_CODES)
	_side_codes.clear()
	_side_option.clear()
	var sides: Array = SIDES_BY_ALLIANCE.get(alliance, [])
	for index in range(sides.size()):
		_side_option.add_item(str(sides[index][0]), index)
		_side_codes.append(str(sides[index][1]))
	_side_option.select(0)


func _on_alliance_selected(_index: int) -> void:
	_refresh_sides()


## Код по id выбранного пункта OptionButton (нет выбора — первый код).
func _selected_code(option: OptionButton, codes: Array) -> String:
	var id := option.get_selected_id()
	if id < 0 or id >= codes.size():
		return str(codes[0])
	return str(codes[id])


## Код выбранной стороны ("" — список пуст).
func _selected_side() -> String:
	var id := _side_option.get_selected_id()
	if id < 0 or id >= _side_codes.size():
		return ""
	return _side_codes[id]


## Клик по боксу батальона: 1-й — основа, 2-й — усиление (можно тот же
## батальон), 3-й — сброс и новая основа (выбор начинается заново).
func _on_battalion_pressed(id: String) -> void:
	var has_core: bool = not _core_id.is_empty()
	var has_support: bool = not _support_id.is_empty()
	if not has_core:
		_core_id = id
	elif not has_support:
		_support_id = id
	else:
		_core_id = id
		_support_id = ""
	_refresh_battalions()


## Роль бокса для ROSTER_LIMITS.slots_text: "core" или "support". Совпавший
## с выбранной основой — core, с усилением — support; для невыбранного —
## core, пока основа пуста, затем support, пока пусто усиление, иначе core.
func _tile_role(id: String) -> String:
	if id == _core_id:
		return "core"
	if id == _support_id:
		return "support"
	if _core_id.is_empty():
		return "core"
	if _support_id.is_empty():
		return "support"
	return "core"


## Перерисовать боксы под текущий выбор и обновить надпись состояния.
func _refresh_battalions() -> void:
	for index in range(_battalion_buttons.size()):
		var button: Button = _battalion_buttons[index]
		var id := str(button.get_meta("id", ""))
		var is_core: bool = (id == _core_id) and (not _core_id.is_empty())
		var is_support: bool = (id == _support_id) and (not _support_id.is_empty())
		var bg := BOX_BG
		var border := BOX_BORDER
		var width := BOX_BORDER_WIDTH
		if is_core:
			# Один и тот же батальон в основе и усилении — рамка основы.
			bg = CORE_BG
			border = CORE_BORDER
			width = SELECTED_BORDER_WIDTH
		elif is_support:
			bg = SUPPORT_BG
			border = SUPPORT_BORDER
			width = SELECTED_BORDER_WIDTH
		for state in ["normal", "hover", "pressed", "disabled"]:
			button.add_theme_stylebox_override(str(state), _battalion_style(bg, border, width))
		# Строка слотов: выбранный бокс ярче, остальные приглушены.
		var slots_label: Label = _battalion_slot_labels[index]
		slots_label.text = ROSTER_LIMITS.slots_text(id, _tile_role(id), _core_id)
		if is_core or is_support:
			slots_label.add_theme_color_override("font_color", COMPOSE_COLOR)
		else:
			slots_label.add_theme_color_override("font_color", MUTED_COLOR)
	_update_composition_label()


## Стиль бокса батальона: подложка bg и рамка width px цвета border.
func _battalion_style(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(0)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


## Надпись состояния выбора: что выбрано и что делать дальше.
func _update_composition_label() -> void:
	if _core_id.is_empty():
		_composition_label.text = "Выберите основу (70 % лимитов)"
	elif _support_id.is_empty():
		_composition_label.text = "Основа: %s. Выберите усиление (30 %% лимитов)" % battalion_title(_core_id)
	else:
		_composition_label.text = "Основа: %s · Усиление: %s · Слоты: %s. Кликните бокс, чтобы начать заново" % [
			battalion_title(_core_id),
			battalion_title(_support_id),
			ROSTER_LIMITS.roster_slots_text(_core_id, _support_id),
		]
	_composition_label.add_theme_color_override("font_color", COMPOSE_COLOR)


## «СОЗДАТЬ»: без основы и усиления не создавать (подсказка тревожным цветом);
## иначе сообщить выбранные альянс, сторону, состав и имя ростера и закрыться.
func _on_create_pressed() -> void:
	var has_core: bool = not _core_id.is_empty()
	var has_support: bool = not _support_id.is_empty()
	if not has_core or not has_support:
		_composition_label.text = "Выберите основу и усиление"
		_composition_label.add_theme_color_override("font_color", COMPOSE_ALARM_COLOR)
		return
	var alliance := _selected_code(_alliance_option, ALLIANCE_CODES)
	var side := _selected_side()
	confirmed.emit(alliance, side, _core_id, _support_id, _name_edit.text.strip_edges())
	_play_close()


## «ОТМЕНА»: сообщить об отмене и закрыться.
func _on_cancel_pressed() -> void:
	cancelled.emit()
	_play_close()


## Esc — как «ОТМЕНА».
func _unhandled_input(event: InputEvent) -> void:
	if _closing:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel_pressed()


# ==========================================================================
# НАЗВАНИЯ ПО КОДАМ (для таблицы ростеров)
# ==========================================================================

## Название альянса по коду (неизвестный код — сам код).
static func alliance_title(code: String) -> String:
	var index := ALLIANCE_CODES.find(code)
	if index < 0:
		return code
	return str(ALLIANCE_TITLES[index])


## Название стороны по коду внутри альянса (неизвестный код — сам код).
static func side_title(alliance: String, side_code: String) -> String:
	var sides: Array = SIDES_BY_ALLIANCE.get(alliance, [])
	for pair in sides:
		if typeof(pair) == TYPE_ARRAY and pair.size() >= 2 and str(pair[1]) == side_code:
			return str(pair[0])
	return side_code


## Батальоны из data/battalions.json в порядке файла (кэш на процесс).
## Пусто — файла нет или он не читается как JSON-объект с массивом "battalions".
static func load_battalions() -> Array:
	if not _battalions_cache.is_empty():
		return _battalions_cache
	if not FileAccess.file_exists(BATTALIONS_PATH):
		return _battalions_cache
	var text := FileAccess.get_file_as_string(BATTALIONS_PATH)
	if text.is_empty():
		return _battalions_cache
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return _battalions_cache
	var data: Dictionary = parsed
	var raw: Variant = data.get("battalions", [])
	if typeof(raw) != TYPE_ARRAY:
		return _battalions_cache
	var entries: Array = raw
	for entry in entries:
		if typeof(entry) == TYPE_DICTIONARY:
			_battalions_cache.append(entry)
	return _battalions_cache


## Подпись батальона по коду (неизвестный код — сам код).
static func battalion_title(id: String) -> String:
	for entry in load_battalions():
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var battalion: Dictionary = entry
		if str(battalion.get("id", "")) == id:
			return str(battalion.get("title", id))
	return id


## Подписи основы и усиления для таблицы ростеров: "<основа> + <усиление>".
static func battalion_titles(core: String, support: String) -> String:
	return "%s + %s" % [battalion_title(core), battalion_title(support)]
