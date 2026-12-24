extends Control
## Оверлей окна создания нового ростера (экран «Армии» → СОЗДАТЬ).
##
## Полноэкранное затемнение + панель по центру 520×0: имя ростера (LineEdit),
## альянс (КАСР / Союзники), сторона (список зависит от альянса) и тип
## подразделения. «СОЗДАТЬ» шлёт confirmed(альянс, сторона, тип, имя) и
## закрывается, «ОТМЕНА» / Esc — cancelled и закрывается.
##
## Коды альянса, стороны и типа — те же, что пишутся в файл ростера
## (RosterStorage: "alliance", "side", "kind") и читаются таблицей ростеров.
## id пунктов OptionButton альянса — индекс в ALLIANCE_CODES, стороны — индекс
## в списке SIDES_BY_ALLIANCE[альянс], типа — индекс в KINDS.

signal confirmed(alliance: String, side: String, kind: String, roster_name: String)
signal cancelled

const ALLIANCE_CODES := ["kasr", "allies"]
const ALLIANCE_TITLES := ["КАСР", "Союзники"]
const SIDES_BY_ALLIANCE := {
	"kasr": [["Объединённое подразделение", "nsr_joint"], ["Армия НСР", "nsr"], ["Штурмовой корпус", "sk"]],
	"allies": [["Объединённое подразделение", "allies_joint"], ["Армия Пропатрии", "propatria"], ["Наёмники Сан-Ауэра", "mercenaries"]],
}
const KINDS := [["Смешанное", "mixed"], ["Мотострелковое", "motor"], ["Механизированное", "mech"], ["Бронетанковое", "armor"], ["Поддержки", "support"]]
const SCREEN_ANIM := preload("res://scripts/ui/screen_anim.gd")

var _name_edit: LineEdit = null
var _alliance_option: OptionButton = null
var _side_option: OptionButton = null
var _kind_option: OptionButton = null
## Коды сторон текущего альянса (id пункта OptionButton = индекс здесь).
var _side_codes: Array[String] = []
## Идёт анимация закрытия окна (повторно не запускать, Esc не обрабатывать).
var _closing: bool = false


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
	panel.custom_minimum_size = Vector2(520, 0)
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
	box.add_child(_make_row("СТОРОНА", _side_option))

	_kind_option = OptionButton.new()
	_kind_option.name = "KindOption"
	for index in range(KINDS.size()):
		_kind_option.add_item(str(KINDS[index][0]), index)
	_kind_option.select(0)
	box.add_child(_make_row("ТИП ПОДРАЗДЕЛЕНИЯ", _kind_option))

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


## Код выбранного типа подразделения (нет выбора — первый тип).
func _selected_kind() -> String:
	var id := _kind_option.get_selected_id()
	if id < 0 or id >= KINDS.size():
		return str(KINDS[0][1])
	return str(KINDS[id][1])


## «СОЗДАТЬ»: сообщить выбранные альянс, сторону, тип и имя ростера и закрыться.
func _on_create_pressed() -> void:
	var alliance := _selected_code(_alliance_option, ALLIANCE_CODES)
	var side := _selected_side()
	var kind := _selected_kind()
	confirmed.emit(alliance, side, kind, _name_edit.text.strip_edges())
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


## Название типа подразделения по коду (неизвестный код — сам код).
static func kind_title(code: String) -> String:
	for pair in KINDS:
		if typeof(pair) == TYPE_ARRAY and pair.size() >= 2 and str(pair[1]) == code:
			return str(pair[0])
	return code
