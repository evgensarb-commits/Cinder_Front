extends Control
## Полноэкранное окно конструктора схемы подразделения (Order of Battle).
##
## Открывается из roster_editor.gd после выбора формирования. Поля formation_id
## задаёт вызывающий до add_child. Схема (BuilderDiagram, _draw) повторяет дерево
## из data/formations.json: пунктирный штаб, командир (кликабельный узел) и
## ячейки — у взвода 4 штатные ячейки, у роты 3 взвода по 3 отделения и слот
## придания. Клик по командиру или ячейке отмечает её янтарной рамкой 2 px и
## открывает справа панель выбора (ширина 320): кнопки-строки юнитов с ценой,
## ниже «ТРАНСПОРТ ВЗВОДА:» и кнопки-строки транспорта. Транспорт один на всё
## формирование. Назначенный юнит рисуется внутри ячейки: название, тактический
## символ (прямоугольник 18×12 с диагональю) и цена; транспорт — иконкой в узле
## командира. Стоимость (формирование + юниты + транспорт) — в углу схемы.
##
## Кнопки внизу: [ОТМЕНА] [СБРОСИТЬ] [ПОДТВЕРДИТЬ]. «ПОДТВЕРДИТЬ» шлёт
## confirmed(formation_id, slots, transport_id, total_cost) и закрывает окно;
## «СБРОСИТЬ» очищает ячейки и ставит транспорт "foot"; «ОТМЕНА» и Esc шлют
## cancelled и закрывают. Открытие и закрытие — через SCREEN_ANIM (preload).
## Уголки главного окна — восемь обычных ColorRect (не top_level), позиции
## пересчитываются по NOTIFICATION_RESIZED. UISkin.decorate(self) вызывается
## в начале _ready, чтобы тема Terminus уже действовала при отрисовке.

signal confirmed(formation_id: String, slots: Dictionary, transport_id: String, total_cost: int)
signal cancelled

const SCREEN_ANIM := preload("res://scripts/ui/screen_anim.gd")
const FORMATIONS_PATH := "res://data/formations.json"
const BORDER_COLOR := Color(0.243, 0.557, 0.388)
const ACCENT_COLOR := Color(0.784, 0.710, 0.376)
const PANEL_BG := Color(0.0, 0.05, 0.02, 0.85)
const TEXT_COLOR := Color(0.85, 1.0, 0.9)
const MAIN_PANEL_SIZE := Vector2(1120, 600)
const DIAGRAM_MIN_SIZE := Vector2(720, 420)
const RIGHT_PANEL_WIDTH := 320.0
const UNIT_ROW_HEIGHT := 32.0
const CORNER_LENGTH := 8.0
const CORNER_THICK := 2.0

## Задаётся вызывающим до add_child.
var formation_id: String = ""

var _closing: bool = false
var _formation: Dictionary = {}
var _layout: Dictionary = {}
var _slot_entries: Array = []
var _units: Array = []
var _transports: Array = []
var _costs: Dictionary = {}
var _slots: Dictionary = {}
var _transport_id: String = "foot"
var _selected_slot_id: String = ""
var _main_panel: PanelContainer = null
var _diagram: BuilderDiagram = null
var _right_panel: PanelContainer = null
var _unit_buttons: Dictionary = {}
var _transport_buttons: Dictionary = {}
var _corner_bars: Array = []
static var _data_cache: Dictionary = {}


func _ready() -> void:
	UISkin.decorate(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_load_formation_data()
	_build_ui()
	_layout_corners.call_deferred()
	_play_open.call_deferred()


func _play_open() -> void:
	SCREEN_ANIM.open(self)


func _play_close() -> void:
	if _closing == true:
		return
	_closing = true
	SCREEN_ANIM.close(self, queue_free)


# ==========================================================================
# ДАННЫЕ
# ==========================================================================

## Словарь data/formations.json (кэш на процесс; пустой — файла нет или ошибка).
static func load_formations_data() -> Dictionary:
	if _data_cache.size() > 0:
		return _data_cache
	if FileAccess.file_exists(FORMATIONS_PATH) == false:
		return _data_cache
	var text: String = FileAccess.get_file_as_string(FORMATIONS_PATH)
	if text == "":
		return _data_cache
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return _data_cache
	var data: Dictionary = parsed
	_data_cache = data
	return _data_cache


## Запись формирования по id (пусто — записи нет).
static func formation_by_id(formation_id_value: String) -> Dictionary:
	var data: Dictionary = load_formations_data()
	if "formations" in data:
		var raw: Variant = data["formations"]
		if typeof(raw) == TYPE_ARRAY:
			for entry in raw:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var formation: Dictionary = entry
				if "id" in formation:
					if str(formation["id"]) == formation_id_value:
						return formation
	return {}


func _load_formation_data() -> void:
	var data: Dictionary = load_formations_data()
	_units = _field_array(data, "units")
	_transports = _field_array(data, "transports")
	_costs = _field_dict(data, "costs")
	_formation = formation_by_id(formation_id)
	_layout = _build_layout(_formation)
	_slot_entries = _slot_entries_for_layout(_layout)


## Разбор структуры формирования в плоский набор данных для схемы и панели.
func _build_layout(formation: Dictionary) -> Dictionary:
	var layout: Dictionary = {
		"kind": "platoon",
		"hq_title": "ШТАБ БАТАЛЬОНА",
		"commander": {"id": "cmd", "title": "КОМАНДИР"},
		"platoon_slots": [],
		"platoons": [],
		"extra": {},
	}
	if "kind" in formation:
		layout["kind"] = str(formation["kind"])
	if "hq_title" in formation:
		layout["hq_title"] = str(formation["hq_title"])
	var commander_out: Dictionary = {"id": "cmd", "title": "КОМАНДИР"}
	var commander_data: Dictionary = _field_dict(formation, "commander")
	if "id" in commander_data:
		commander_out["id"] = str(commander_data["id"])
	layout["commander"] = commander_out

	if str(layout["kind"]) == "company":
		var platoons_out: Array = []
		var raw_platoons: Array = _field_array(formation, "platoons")
		var platoon_index: int = 0
		for raw_platoon in raw_platoons:
			if typeof(raw_platoon) != TYPE_DICTIONARY:
				continue
			var platoon: Dictionary = raw_platoon
			var platoon_id: String = "p%d" % (platoon_index + 1)
			if "id" in platoon:
				platoon_id = str(platoon["id"])
			var platoon_title: String = platoon_id
			if "title" in platoon:
				platoon_title = str(platoon["title"])
			var squad_count: int = 0
			if "squads" in platoon:
				squad_count = int(platoon["squads"])
			if squad_count < 1:
				squad_count = 1
			var squads_out: Array = []
			for squad_index in range(squad_count):
				squads_out.append({
					"id": "%s_s%d" % [platoon_id, squad_index + 1],
					"title": "%s · %d" % [platoon_title, squad_index + 1],
				})
			platoons_out.append({"id": platoon_id, "title": platoon_title, "squads": squads_out})
			platoon_index += 1
		layout["platoons"] = platoons_out

		var extra_data: Dictionary = _field_dict(formation, "extra")
		if "id" in extra_data:
			var extra_out: Dictionary = {"id": "x1", "title": ""}
			extra_out["id"] = str(extra_data["id"])
			if "title" in extra_data:
				extra_out["title"] = str(extra_data["title"])
			layout["extra"] = extra_out
	else:
		var slots_out: Array = []
		var raw_slots: Array = _field_array(formation, "slots")
		for raw_slot in raw_slots:
			if typeof(raw_slot) != TYPE_DICTIONARY:
				continue
			var slot: Dictionary = raw_slot
			var slot_out: Dictionary = {"id": "s%d" % (slots_out.size() + 1), "title": "", "kind": "squad"}
			if "id" in slot:
				slot_out["id"] = str(slot["id"])
			if "title" in slot:
				slot_out["title"] = str(slot["title"])
			if "kind" in slot:
				slot_out["kind"] = str(slot["kind"])
			slots_out.append(slot_out)
		layout["platoon_slots"] = slots_out
	return layout


## Плоский список ячеек (без командира): id, title, kind.
func _slot_entries_for_layout(layout: Dictionary) -> Array:
	var result: Array = []
	var kind: String = _string_field(layout, "kind", "platoon")
	if kind == "company":
		var platoons: Array = _field_array(layout, "platoons")
		for raw_platoon in platoons:
			if typeof(raw_platoon) != TYPE_DICTIONARY:
				continue
			var platoon: Dictionary = raw_platoon
			var squads: Array = _field_array(platoon, "squads")
			for raw_squad in squads:
				if typeof(raw_squad) != TYPE_DICTIONARY:
					continue
				var squad: Dictionary = raw_squad
				result.append({
					"id": _string_field(squad, "id", ""),
					"title": _string_field(squad, "title", ""),
					"kind": "squad",
				})
		var extra: Dictionary = _field_dict(layout, "extra")
		if "id" in extra:
			result.append({
				"id": _string_field(extra, "id", "x1"),
				"title": _string_field(extra, "title", ""),
				"kind": "attach",
			})
	else:
		var slots: Array = _field_array(layout, "platoon_slots")
		for raw_slot in slots:
			if typeof(raw_slot) != TYPE_DICTIONARY:
				continue
			var slot: Dictionary = raw_slot
			result.append({
				"id": _string_field(slot, "id", ""),
				"title": _string_field(slot, "title", ""),
				"kind": _string_field(slot, "kind", "squad"),
			})
	return result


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

	_main_panel = PanelContainer.new()
	_main_panel.name = "FormationBuilderPanel"
	_main_panel.custom_minimum_size = MAIN_PANEL_SIZE
	_main_panel.set_meta("no_corners", true)
	_main_panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(_main_panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	_main_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	var header := _make_label("СБОРКА: %s" % _string_field(_formation, "title", formation_id), 24, TEXT_COLOR, true)
	header.name = "HeaderLabel"
	header.clip_text = true
	box.add_child(header)

	var body := HBoxContainer.new()
	body.name = "BodyRow"
	body.add_theme_constant_override("separation", 12)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(body)

	var diagram_frame := PanelContainer.new()
	diagram_frame.name = "DiagramFrame"
	diagram_frame.set_meta("no_corners", true)
	diagram_frame.add_theme_stylebox_override("panel", _panel_style())
	diagram_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diagram_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(diagram_frame)

	var diagram_margin := MarginContainer.new()
	diagram_margin.name = "DiagramMargin"
	diagram_margin.add_theme_constant_override("margin_left", 10)
	diagram_margin.add_theme_constant_override("margin_top", 10)
	diagram_margin.add_theme_constant_override("margin_right", 10)
	diagram_margin.add_theme_constant_override("margin_bottom", 10)
	diagram_frame.add_child(diagram_margin)

	_diagram = BuilderDiagram.new()
	_diagram.name = "BuilderDiagram"
	_diagram.custom_minimum_size = DIAGRAM_MIN_SIZE
	_diagram.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagram.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diagram.mouse_filter = Control.MOUSE_FILTER_STOP
	_diagram.layout = _layout
	_diagram.slot_entries = _slot_entries
	_diagram.units = _units
	_diagram.costs = _costs
	_diagram.slots = _slots
	_diagram.transport_id = _transport_id
	_diagram.selected_slot_id = _selected_slot_id
	_diagram.total_cost = _total_cost()
	_diagram.slot_clicked.connect(_on_slot_clicked)
	diagram_margin.add_child(_diagram)

	_right_panel = _build_right_panel()
	_right_panel.visible = false
	body.add_child(_right_panel)

	var buttons := HBoxContainer.new()
	buttons.name = "ButtonsRow"
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)

	var cancel_button := _make_button("ОТМЕНА")
	cancel_button.name = "CancelButton"
	cancel_button.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_button)

	var reset_button := _make_button("СБРОСИТЬ")
	reset_button.name = "ResetButton"
	reset_button.pressed.connect(_on_reset_pressed)
	buttons.add_child(reset_button)

	var confirm_button := _make_button("ПОДТВЕРДИТЬ")
	confirm_button.name = "ConfirmButton"
	confirm_button.pressed.connect(_on_confirm_pressed)
	buttons.add_child(confirm_button)

	_refresh_choice_styles()
	_build_corners()


## Правая панель выбора: юниты с ценой, затем транспорт с ценой. Только
## кнопки-строки, без LineEdit/OptionButton.
func _build_right_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "ChoicePanel"
	panel.custom_minimum_size = Vector2(RIGHT_PANEL_WIDTH, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _panel_style())
	var margin := MarginContainer.new()
	margin.name = "ChoiceMargin"
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.name = "ChoiceBox"
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	for raw_unit in _units:
		if typeof(raw_unit) != TYPE_DICTIONARY:
			continue
		var unit: Dictionary = raw_unit
		var unit_id: String = _string_field(unit, "id", "")
		if unit_id == "":
			continue
		var unit_title: String = _string_field(unit, "title", unit_id)
		var unit_price: int = _cost_of(_costs, unit_id)
		var unit_button := _make_choice_button("%s — %d очк." % [unit_title, unit_price])
		unit_button.name = "UnitButton_%s" % unit_id
		unit_button.pressed.connect(_on_unit_pressed.bind(unit_id))
		box.add_child(unit_button)
		_unit_buttons[unit_id] = unit_button

	var transport_label := _make_label("ТРАНСПОРТ ВЗВОДА:", 12, ACCENT_COLOR, false)
	transport_label.name = "TransportLabel"
	box.add_child(transport_label)

	for raw_transport in _transports:
		if typeof(raw_transport) != TYPE_DICTIONARY:
			continue
		var transport: Dictionary = raw_transport
		var transport_id_value: String = _string_field(transport, "id", "")
		if transport_id_value == "":
			continue
		var transport_title: String = _string_field(transport, "title", transport_id_value)
		var transport_price: int = _cost_of(_costs, "transport_" + transport_id_value)
		var transport_button := _make_choice_button("%s — %d очк." % [transport_title, transport_price])
		transport_button.name = "TransportButton_%s" % transport_id_value
		transport_button.pressed.connect(_on_transport_pressed.bind(transport_id_value))
		box.add_child(transport_button)
		_transport_buttons[transport_id_value] = transport_button
	return panel


func _make_label(text: String, font_size: int, color: Color, centered: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if centered == true:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_stylebox_override("normal", _button_style(false))
	button.add_theme_stylebox_override("hover", _button_style(true))
	button.add_theme_stylebox_override("pressed", _button_style(true))
	button.add_theme_color_override("font_color", TEXT_COLOR)
	button.add_theme_color_override("font_hover_color", ACCENT_COLOR)
	button.add_theme_color_override("font_pressed_color", ACCENT_COLOR)
	return button


func _make_choice_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, UNIT_ROW_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_color_override("font_color", TEXT_COLOR)
	button.add_theme_color_override("font_hover_color", ACCENT_COLOR)
	button.add_theme_color_override("font_pressed_color", ACCENT_COLOR)
	_apply_choice_style(button, false)
	return button


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.border_color = BORDER_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _button_style(hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG if hover == false else Color(0.06, 0.16, 0.09, 0.9)
	style.border_color = BORDER_COLOR if hover == false else ACCENT_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _choice_style(selected: bool, hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	if hover == true:
		style.bg_color = Color(0.06, 0.16, 0.09, 0.9)
	style.border_color = BORDER_COLOR
	if selected == true:
		style.border_color = ACCENT_COLOR
		style.set_border_width_all(2)
	else:
		style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style


func _apply_choice_style(button: Button, selected: bool) -> void:
	button.add_theme_stylebox_override("normal", _choice_style(selected, false))
	button.add_theme_stylebox_override("hover", _choice_style(selected, true))
	button.add_theme_stylebox_override("pressed", _choice_style(selected, true))


func _refresh_choice_styles() -> void:
	var selected_unit_id: String = ""
	if _selected_slot_id != "":
		if _selected_slot_id in _slots:
			selected_unit_id = str(_slots[_selected_slot_id])
	for unit_id in _unit_buttons:
		var unit_button: Button = _unit_buttons[unit_id]
		if is_instance_valid(unit_button) == false:
			continue
		var unit_selected: bool = str(unit_id) == selected_unit_id
		_apply_choice_style(unit_button, unit_selected)
	for transport_id in _transport_buttons:
		var transport_button: Button = _transport_buttons[transport_id]
		if is_instance_valid(transport_button) == false:
			continue
		var transport_selected: bool = str(transport_id) == _transport_id
		_apply_choice_style(transport_button, transport_selected)


func _refresh_diagram() -> void:
	if _diagram == null or is_instance_valid(_diagram) == false:
		return
	_diagram.slots = _slots
	_diagram.transport_id = _transport_id
	_diagram.selected_slot_id = _selected_slot_id
	_diagram.total_cost = _total_cost()
	_diagram.queue_redraw()
	_refresh_choice_styles()


# ==========================================================================
# УГОЛКИ РАМКИ ГЛАВНОГО ОКНА
# ==========================================================================

## Восемь обычных дочерних ColorRect (не top_level): 4 угла по 2 полоски 8×2 и 2×8.
func _build_corners() -> void:
	for index in range(8):
		var bar := ColorRect.new()
		bar.name = "Corner_%d" % index
		bar.color = BORDER_COLOR
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.top_level = false
		if index % 2 == 0:
			bar.size = Vector2(CORNER_LENGTH, CORNER_THICK)
		else:
			bar.size = Vector2(CORNER_THICK, CORNER_LENGTH)
		add_child(bar)
		_corner_bars.append(bar)


## Пересчитать позиции уголков по прямоугольнику главного окна (позиция и
## размер панели в координатах CenterContainer, масштаб анимации не влияет).
func _layout_corners() -> void:
	if _main_panel == null or is_instance_valid(_main_panel) == false:
		return
	if _corner_bars.size() != 8:
		return
	var rect: Rect2 = Rect2(_main_panel.position, _main_panel.size)
	var left: float = rect.position.x
	var top: float = rect.position.y
	var right: float = rect.position.x + rect.size.x
	var bottom: float = rect.position.y + rect.size.y
	var positions: Array = [
		Vector2(left, top),
		Vector2(left, top),
		Vector2(right - CORNER_LENGTH, top),
		Vector2(right - CORNER_THICK, top),
		Vector2(left, bottom - CORNER_THICK),
		Vector2(left, bottom - CORNER_LENGTH),
		Vector2(right - CORNER_LENGTH, bottom - CORNER_THICK),
		Vector2(right - CORNER_THICK, bottom - CORNER_LENGTH),
	]
	for index in range(_corner_bars.size()):
		var bar: ColorRect = _corner_bars[index]
		var bar_pos: Vector2 = positions[index]
		bar.position = bar_pos


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_corners.call_deferred()


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

func _on_slot_clicked(slot_id: String) -> void:
	if _closing == true:
		return
	_selected_slot_id = slot_id
	_right_panel.visible = true
	_refresh_diagram()


func _on_unit_pressed(unit_id: String) -> void:
	if _selected_slot_id == "":
		return
	_slots[_selected_slot_id] = unit_id
	_refresh_diagram()


func _on_transport_pressed(transport_id_value: String) -> void:
	_transport_id = transport_id_value
	_refresh_diagram()


func _on_reset_pressed() -> void:
	_slots.clear()
	_transport_id = "foot"
	_refresh_diagram()


func _on_confirm_pressed() -> void:
	if _closing == true:
		return
	var total_cost: int = _total_cost()
	confirmed.emit(formation_id, _slots.duplicate(), _transport_id, total_cost)
	_play_close()


func _on_cancel_pressed() -> void:
	if _closing == true:
		return
	cancelled.emit()
	_play_close()


func _unhandled_input(event: InputEvent) -> void:
	if _closing == true:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel_pressed()


# ==========================================================================
# СТОИМОСТЬ И ДАННЫЕ
# ==========================================================================

## Цена формирования + назначенные юниты + транспорт (стоимость из data).
func _total_cost() -> int:
	var total: int = _cost_of(_formation, "cost")
	for slot_id in _slots:
		var unit_id: String = str(_slots[slot_id])
		total += _cost_of(_costs, unit_id)
	total += _cost_of(_costs, "transport_" + _transport_id)
	return total


func _cost_of(source: Dictionary, key: String) -> int:
	if key in source:
		return int(source[key])
	return 0


func _string_field(source: Dictionary, key: String, fallback: String) -> String:
	if key in source:
		return str(source[key])
	return fallback


func _field_dict(source: Dictionary, key: String) -> Dictionary:
	if key in source:
		var raw: Variant = source[key]
		if typeof(raw) == TYPE_DICTIONARY:
			return raw
	return {}


func _field_array(source: Dictionary, key: String) -> Array:
	if key in source:
		var raw: Variant = source[key]
		if typeof(raw) == TYPE_ARRAY:
			return raw
	return []


# ==========================================================================
# СХЕМА ПОДРАЗДЕЛЕНИЯ (рисуется в _draw)
# ==========================================================================

## Дерево формирования: штаб (пунктир, не кликабелен), командир (кликабелен),
## ячейки. Клик по командиру/ячейке поднимает slot_clicked; выделенная ячейка
## обводится янтарной рамкой 2 px. Внутри назначенной ячейки — название юнита,
## тактический символ 18×12 с диагональю и цена. У командира — иконка
## транспорта; в левом верхнем углу — стоимость формирования.
class BuilderDiagram extends Control:
	signal slot_clicked(slot_id: String)

	const C_BORDER := Color(0.243, 0.557, 0.388)
	const C_ACCENT := Color(0.784, 0.710, 0.376)
	const C_LINE := Color(0.243, 0.557, 0.388, 0.8)
	const C_TEXT := Color(0.85, 1.0, 0.9)
	const C_MUTED := Color(0.6, 0.8, 0.7)
	const C_BG := Color(0.0, 0.05, 0.02, 0.85)

	var layout: Dictionary = {}
	var slot_entries: Array = []
	var units: Array = []
	var costs: Dictionary = {}
	var slots: Dictionary = {}
	var selected_slot_id: String = ""
	var transport_id: String = "foot"
	var total_cost: int = 0

	var _hq_rect: Rect2 = Rect2()
	var _commander_rect: Rect2 = Rect2()
	var _platoon_slot_rects: Array = []
	var _platoon_headers: Array = []
	var _extra_rect: Rect2 = Rect2()
	var _extra_id: String = ""
	var _slot_rects: Dictionary = {}

	func _draw() -> void:
		_compute_geometry()
		var w: float = size.x
		var h: float = size.y
		if w < 200.0 or h < 200.0:
			return
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font

		_draw_text_left(font, "СТОИМОСТЬ: %d очк." % total_cost, Vector2(12.0, 28.0), 12, C_ACCENT)

		_draw_fill(_hq_rect, C_BG)
		_draw_dashed_rect(_hq_rect, C_BORDER, 1.0)
		_draw_text_centered(font, _text_field(layout, "hq_title", "ШТАБ БАТАЛЬОНА"), _hq_rect, 10, C_TEXT)

		var radio_from: Vector2 = Vector2(_hq_rect.position.x + _hq_rect.size.x * 0.5, _hq_rect.position.y + _hq_rect.size.y)
		var radio_to: Vector2 = Vector2(_commander_rect.position.x + _commander_rect.size.x * 0.5, _commander_rect.position.y)
		draw_line(radio_from, radio_to, C_ACCENT, 1.5)

		var entries_by_id: Dictionary = _entry_map()
		var kind: String = _text_field(layout, "kind", "platoon")
		if kind == "company":
			_draw_company(font, entries_by_id)
		else:
			_draw_platoon(font, entries_by_id)

	func _draw_platoon(font: Font, entries_by_id: Dictionary) -> void:
		var cmd_bottom: Vector2 = Vector2(_commander_rect.position.x + _commander_rect.size.x * 0.5, _commander_rect.position.y + _commander_rect.size.y)
		for raw_item in _platoon_slot_rects:
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var slot_rect: Rect2 = item["rect"]
			var slot_top: Vector2 = Vector2(slot_rect.position.x + slot_rect.size.x * 0.5, slot_rect.position.y)
			draw_line(cmd_bottom, slot_top, C_LINE, 1.5)
		_draw_commander(font)
		for raw_item in _platoon_slot_rects:
			if typeof(raw_item) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = raw_item
			var slot_id: String = str(item["id"])
			var slot_rect: Rect2 = item["rect"]
			var entry: Dictionary = {}
			if slot_id in entries_by_id:
				entry = entries_by_id[slot_id]
			_draw_cell(font, entry, slot_rect)

	func _draw_company(font: Font, entries_by_id: Dictionary) -> void:
		var cmd_bottom: Vector2 = Vector2(_commander_rect.position.x + _commander_rect.size.x * 0.5, _commander_rect.position.y + _commander_rect.size.y)
		for raw_header in _platoon_headers:
			if typeof(raw_header) != TYPE_DICTIONARY:
				continue
			var header_item: Dictionary = raw_header
			var header_rect: Rect2 = header_item["rect"]
			draw_line(cmd_bottom, Vector2(header_rect.position.x + header_rect.size.x * 0.5, header_rect.position.y), C_LINE, 1.5)
		if _extra_id != "":
			draw_line(cmd_bottom, Vector2(_extra_rect.position.x + _extra_rect.size.x * 0.5, _extra_rect.position.y), C_LINE, 1.5)
		_draw_commander(font)
		for raw_header in _platoon_headers:
			if typeof(raw_header) != TYPE_DICTIONARY:
				continue
			var header_item: Dictionary = raw_header
			var header_rect: Rect2 = header_item["rect"]
			_draw_fill(header_rect, C_BG)
			_draw_frame(header_rect, C_BORDER, 1.0)
			_draw_text_centered(font, "ЮНИТ", header_rect, 10, C_TEXT)
			var header_bottom: Vector2 = Vector2(header_rect.position.x + header_rect.size.x * 0.5, header_rect.position.y + header_rect.size.y)
			var squads: Array = header_item["squads"]
			for raw_squad in squads:
				if typeof(raw_squad) != TYPE_DICTIONARY:
					continue
				var squad_item: Dictionary = raw_squad
				var squad_rect: Rect2 = squad_item["rect"]
				var squad_id: String = str(squad_item["id"])
				_draw_dashed_line(header_bottom, Vector2(squad_rect.position.x + squad_rect.size.x * 0.5, squad_rect.position.y), C_LINE, 1.0, 4.0, 3.0)
				var entry: Dictionary = {}
				if squad_id in entries_by_id:
					entry = entries_by_id[squad_id]
				_draw_cell(font, entry, squad_rect)
		if _extra_id != "":
			var extra_entry: Dictionary = {}
			if _extra_id in entries_by_id:
				extra_entry = entries_by_id[_extra_id]
			_draw_cell(font, extra_entry, _extra_rect)

	func _draw_commander(font: Font) -> void:
		var commander_id: String = _commander_id()
		var selected: bool = selected_slot_id == commander_id
		_draw_fill(_commander_rect, C_BG)
		_draw_frame(_commander_rect, C_ACCENT if selected == true else C_BORDER, 2.0 if selected == true else 1.0)
		_draw_text_left(font, "КОМАНДИР", Vector2(_commander_rect.position.x + 8.0, _commander_rect.position.y + 16.0), 9, C_TEXT)
		var icon_rect: Rect2 = Rect2(_commander_rect.position.x + _commander_rect.size.x - 28.0, _commander_rect.position.y + 6.0, 18.0, 12.0)
		_draw_transport_icon(icon_rect, transport_id)
		var unit_id: String = ""
		if commander_id in slots:
			unit_id = str(slots[commander_id])
		if unit_id == "":
			return
		_draw_text_left(font, _unit_title(unit_id), Vector2(_commander_rect.position.x + 8.0, _commander_rect.position.y + 34.0), 9, C_TEXT)
		var symbol_rect: Rect2 = Rect2(_commander_rect.position.x + 8.0, _commander_rect.position.y + 40.0, 18.0, 12.0)
		_draw_unit_symbol(symbol_rect)
		_draw_text_left(font, "%d очк." % _unit_cost(unit_id), Vector2(symbol_rect.position.x + 24.0, symbol_rect.position.y + 10.0), 9, C_TEXT)

	func _draw_cell(font: Font, entry: Dictionary, rect: Rect2) -> void:
		var slot_id: String = _text_field(entry, "id", "")
		var title: String = "ЮНИТ"
		var selected: bool = selected_slot_id == slot_id
		_draw_fill(rect, C_BG)
		_draw_frame(rect, C_ACCENT if selected == true else C_BORDER, 2.0 if selected == true else 1.0)
		var unit_id: String = ""
		if slot_id != "":
			if slot_id in slots:
				unit_id = str(slots[slot_id])
		var tall: bool = rect.size.y >= 56.0
		if unit_id == "":
			_draw_text_centered(font, title, rect, 9 if tall == true else 8, C_MUTED)
			return
		var title_font: int = 9 if tall == true else 7
		var unit_font: int = 10 if tall == true else 8
		var title_area_h: float = 18.0 if tall == true else 12.0
		var unit_area_h: float = float(unit_font) + 4.0
		_draw_text_left(font, title, Vector2(rect.position.x + 6.0, rect.position.y + 2.0 + float(title_font)), title_font, C_MUTED)
		var unit_top: float = rect.position.y + title_area_h + 2.0
		_draw_text_centered(font, _unit_title(unit_id), Rect2(rect.position.x + 6.0, unit_top, rect.size.x - 12.0, unit_area_h), unit_font, C_TEXT)
		var symbol_top: float = unit_top + unit_area_h + 2.0
		var symbol_rect: Rect2 = Rect2(rect.position.x + 8.0, symbol_top, 18.0, 12.0)
		_draw_unit_symbol(symbol_rect)
		_draw_text_left(font, "%d очк." % _unit_cost(unit_id), Vector2(symbol_rect.position.x + 24.0, symbol_top + 10.0), 9 if tall == true else 8, C_TEXT)

	# --- геометрия ---

	func _commander_id() -> String:
		return _text_field(_dict_field(layout, "commander"), "id", "cmd")

	func _compute_geometry() -> void:
		_slot_rects.clear()
		_platoon_slot_rects.clear()
		_platoon_headers.clear()
		_extra_rect = Rect2()
		_extra_id = ""
		var w: float = size.x
		var h: float = size.y
		if w < 200.0 or h < 200.0:
			_hq_rect = Rect2()
			_commander_rect = Rect2()
			return
		var margin: float = 18.0
		var hq_w: float = minf(220.0, w * 0.34)
		_hq_rect = Rect2((w - hq_w) * 0.5, 14.0, hq_w, 30.0)
		var cmd_w: float = minf(340.0, w * 0.56)
		_commander_rect = Rect2((w - cmd_w) * 0.5, 76.0, cmd_w, 56.0)
		_slot_rects[_commander_id()] = _commander_rect
		var kind: String = _text_field(layout, "kind", "platoon")
		if kind == "company":
			_compute_company(w, h, margin)
		else:
			_compute_platoon(w, h, margin)

	func _compute_platoon(w: float, h: float, margin: float) -> void:
		var slots_data: Array = _field_array_local(layout, "platoon_slots")
		var count: int = slots_data.size()
		if count <= 0:
			return
		var gap: float = 16.0
		var slot_w: float = (w - margin * 2.0 - gap * float(count - 1)) / float(count)
		var top: float = 214.0
		var bottom: float = h - 24.0
		var slot_h: float = bottom - top
		if slot_h < 90.0:
			slot_h = 90.0
		for index in range(count):
			var raw_slot: Variant = slots_data[index]
			if typeof(raw_slot) != TYPE_DICTIONARY:
				continue
			var slot: Dictionary = raw_slot
			var slot_id: String = _text_field(slot, "id", "")
			var slot_rect: Rect2 = Rect2(margin + float(index) * (slot_w + gap), top, slot_w, slot_h)
			_platoon_slot_rects.append({"id": slot_id, "rect": slot_rect})
			if slot_id != "":
				_slot_rects[slot_id] = slot_rect

	func _compute_company(w: float, h: float, margin: float) -> void:
		var platoons: Array = _field_array_local(layout, "platoons")
		var extra: Dictionary = _dict_field(layout, "extra")
		var has_extra: bool = "id" in extra
		var columns: int = platoons.size()
		if has_extra == true:
			columns += 1
		if columns <= 0:
			return
		var gap: float = 14.0
		var col_w: float = (w - margin * 2.0 - gap * float(columns - 1)) / float(columns)
		var top: float = 204.0
		var header_h: float = 26.0
		var squads_top: float = top + header_h + 16.0
		var bottom: float = h - 22.0
		for index in range(platoons.size()):
			var raw_platoon: Variant = platoons[index]
			if typeof(raw_platoon) != TYPE_DICTIONARY:
				continue
			var platoon: Dictionary = raw_platoon
			var platoon_id: String = _text_field(platoon, "id", "")
			var platoon_title: String = _text_field(platoon, "title", platoon_id)
			var header_rect: Rect2 = Rect2(margin + float(index) * (col_w + gap), top, col_w, header_h)
			var squads: Array = _field_array_local(platoon, "squads")
			var squad_count: int = squads.size()
			var squad_gap: float = 8.0
			var squad_h: float = 0.0
			if squad_count > 0:
				squad_h = (bottom - squads_top - squad_gap * float(squad_count - 1)) / float(squad_count)
				if squad_h < 34.0:
					squad_h = 34.0
			var squads_out: Array = []
			for squad_index in range(squad_count):
				var raw_squad: Variant = squads[squad_index]
				if typeof(raw_squad) != TYPE_DICTIONARY:
					continue
				var squad: Dictionary = raw_squad
				var squad_id: String = _text_field(squad, "id", "")
				var squad_rect: Rect2 = Rect2(header_rect.position.x, squads_top + float(squad_index) * (squad_h + squad_gap), col_w, squad_h)
				squads_out.append({"id": squad_id, "rect": squad_rect})
				if squad_id != "":
					_slot_rects[squad_id] = squad_rect
			_platoon_headers.append({
				"id": platoon_id,
				"title": platoon_title,
				"rect": header_rect,
				"squads": squads_out,
			})
		if has_extra == true:
			var extra_rect: Rect2 = Rect2(margin + float(platoons.size()) * (col_w + gap), top, col_w, bottom - top)
			_extra_id = _text_field(extra, "id", "")
			_extra_rect = extra_rect
			if _extra_id != "":
				_slot_rects[_extra_id] = extra_rect

	# --- ввод ---

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mouse: InputEventMouseButton = event
			if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed == true:
				_compute_geometry()
				var hit_id: String = _slot_at(mouse.position)
				if hit_id != "":
					slot_clicked.emit(hit_id)
					accept_event()

	func _slot_at(pos: Vector2) -> String:
		for slot_id in _slot_rects:
			var slot_rect: Rect2 = _slot_rects[slot_id]
			if slot_rect.has_point(pos):
				return str(slot_id)
		return ""

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	# --- юниты и данные ---

	func _entry_map() -> Dictionary:
		var result: Dictionary = {}
		for raw_entry in slot_entries:
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			if "id" in entry:
				result[str(entry["id"])] = entry
		return result

	func _unit_by_id(unit_id: String) -> Dictionary:
		for raw_unit in units:
			if typeof(raw_unit) != TYPE_DICTIONARY:
				continue
			var unit: Dictionary = raw_unit
			if "id" in unit:
				if str(unit["id"]) == unit_id:
					return unit
		return {}

	func _unit_title(unit_id: String) -> String:
		var unit: Dictionary = _unit_by_id(unit_id)
		return _text_field(unit, "title", unit_id)

	func _unit_cost(unit_id: String) -> int:
		if unit_id in costs:
			return int(costs[unit_id])
		return 0

	# --- рисование ---

	func _draw_unit_symbol(rect: Rect2) -> void:
		_draw_fill(rect, C_BG)
		draw_rect(rect, C_BORDER, false, 1.5)
		draw_line(rect.position, Vector2(rect.position.x + rect.size.x, rect.position.y + rect.size.y), C_BORDER, 1.0)

	func _draw_transport_icon(rect: Rect2, id: String) -> void:
		if id == "motorcycles":
			draw_rect(Rect2(rect.position.x, rect.position.y + 7.0, 5.0, 5.0), C_ACCENT, false, 1.0)
			draw_rect(Rect2(rect.position.x + 13.0, rect.position.y + 7.0, 5.0, 5.0), C_ACCENT, false, 1.0)
			draw_line(Vector2(rect.position.x + 5.0, rect.position.y + 9.0), Vector2(rect.position.x + 10.0, rect.position.y + 3.0), C_ACCENT, 1.0)
			draw_line(Vector2(rect.position.x + 10.0, rect.position.y + 3.0), Vector2(rect.position.x + 13.0, rect.position.y + 9.0), C_ACCENT, 1.0)
		elif id == "brdm":
			draw_rect(Rect2(rect.position.x + 1.0, rect.position.y + 3.0, 16.0, 6.0), C_ACCENT, false, 1.0)
			draw_rect(Rect2(rect.position.x + 3.0, rect.position.y + 9.0, 4.0, 3.0), C_ACCENT, false, 1.0)
			draw_rect(Rect2(rect.position.x + 11.0, rect.position.y + 9.0, 4.0, 3.0), C_ACCENT, false, 1.0)
		else:
			draw_line(Vector2(rect.position.x + 4.0, rect.position.y + 2.0), Vector2(rect.position.x + 7.0, rect.position.y + 10.0), C_ACCENT, 1.0)
			draw_line(Vector2(rect.position.x + 13.0, rect.position.y + 2.0), Vector2(rect.position.x + 10.0, rect.position.y + 10.0), C_ACCENT, 1.0)
			draw_line(Vector2(rect.position.x + 2.0, rect.position.y + 11.0), Vector2(rect.position.x + 16.0, rect.position.y + 11.0), C_ACCENT, 1.0)

	func _draw_fill(rect: Rect2, color: Color) -> void:
		draw_rect(rect, color, true)

	func _draw_frame(rect: Rect2, color: Color, width: float) -> void:
		draw_rect(rect, color, false, width)

	func _draw_dashed_rect(rect: Rect2, color: Color, width: float) -> void:
		var tl: Vector2 = rect.position
		var tr: Vector2 = Vector2(rect.position.x + rect.size.x, rect.position.y)
		var bl: Vector2 = Vector2(rect.position.x, rect.position.y + rect.size.y)
		var br: Vector2 = Vector2(rect.position.x + rect.size.x, rect.position.y + rect.size.y)
		_draw_dashed_line(tl, tr, color, width, 4.0, 3.0)
		_draw_dashed_line(tr, br, color, width, 4.0, 3.0)
		_draw_dashed_line(br, bl, color, width, 4.0, 3.0)
		_draw_dashed_line(bl, tl, color, width, 4.0, 3.0)

	func _draw_dashed_line(from: Vector2, to: Vector2, color: Color, width: float, dash: float, gap: float) -> void:
		var dx: float = to.x - from.x
		var dy: float = to.y - from.y
		var total_x: float = absf(dx)
		var total_y: float = absf(dy)
		var total: float = total_x if total_x >= total_y else total_y
		if total <= 0.01:
			return
		var dir_x: float = dx / total
		var dir_y: float = dy / total
		var pos: float = 0.0
		while pos < total:
			var seg_end: float = minf(pos + dash, total)
			draw_line(
				Vector2(from.x + dir_x * pos, from.y + dir_y * pos),
				Vector2(from.x + dir_x * seg_end, from.y + dir_y * seg_end),
				color, width
			)
			pos += dash + gap

	func _draw_text_left(font: Font, text: String, pos: Vector2, font_size: int, color: Color) -> void:
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

	func _draw_text_centered(font: Font, text: String, area: Rect2, font_size: int, color: Color) -> void:
		var baseline_y: float = area.position.y + (area.size.y + float(font_size) * 0.75) * 0.5
		draw_string(font, Vector2(area.position.x, baseline_y), text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x, font_size, color)

	func _text_field(source: Dictionary, key: String, fallback: String) -> String:
		if key in source:
			return str(source[key])
		return fallback

	func _dict_field(source: Dictionary, key: String) -> Dictionary:
		if key in source:
			var raw: Variant = source[key]
			if typeof(raw) == TYPE_DICTIONARY:
				return raw
		return {}

	func _field_array(source: Dictionary, key: String) -> Array:
		if key in source:
			var raw: Variant = source[key]
			if typeof(raw) == TYPE_ARRAY:
				return raw
		return []

	func _field_array_local(source: Dictionary, key: String) -> Array:
		if key in source:
			var raw: Variant = source[key]
			if typeof(raw) == TYPE_ARRAY:
				return raw
		return []
