class_name RosterEditor
extends Control
## Полноэкранный редактор одного ростера (открывается из экрана «Армии»).
##
## Верхняя полоса: «РОСТЕР: <имя>», вкладки сторон по альянсу ростера
## (КАСР — ШВАРЦВАЛЬДЕН / ПРОПАТРИЯ, Союзники — наоборот), счётчик
## «<потрачено> / <лимит> очков» (лимит ArmyRoster.limit задаётся при создании
## ростера и здесь не меняется) и кнопки [СОХРАНИТЬ] [НАЗАД].
##
## Ниже — строки разделов (SECTIONS): слева название раздела, справа
## прямоугольники 150×90. Занятый прямоугольник — Button с названием отряда и
## ценой; нажатие открывает окно закачки (roster_loadout_window.gd). Пустой
## прямоугольник «+» — заглушка выбора юнита (шаг 2). Раздел без доступных
## отрядов (не "infantry") или сторона без отрядов (_side_squad_id == "") —
## один disabled-прямоугольник «—». Число прямоугольников — отряды раздела у
## текущей стороны (ARMY_ROSTER.entries(side)) + «+», пока раздел доступен и
## лимит не исчерпан.
##
## _refresh_grid() — единственная отрисовка строк: очищает и строит их заново
## (вызывается при смене вкладки, сохранении, удалении отряда и в _ready).
##
## «СОХРАНИТЬ» пишет ArmyRoster в файл (RosterStorage.save) и шлёт сигнал saved.
## «НАЗАД» / Esc закрывают редактор без сохранения файла (изменения в
## ArmyRoster остаются). Имя ростера задаёт вызывающий до add_child:
## set("roster_name", имя).

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const ROSTER_STORAGE := preload("res://scripts/world/roster_storage.gd")
const LOADOUT_WINDOW_SCRIPT := preload("res://scripts/ui/roster_loadout_window.gd")

const SIDE_PLAYER := 0
const SIDE_ENEMY := 1
## Названия отрядов для списка (id карточки -> название).
const SQUAD_TITLES := {
	"squad_nsr_rifle": "Стрелковое отделение НСР",
	"propatria_rifle_squad": "Пехотное отделение Пропатрии",
}
## Разделы-строки экрана: [код раздела (unit_kind карточки), название].
const SECTIONS := [
	["recon", "РАЗВЕДКА"],
	["infantry", "ПЕХОТА"],
	["support", "ПОДДЕРЖКА"],
	["armor", "БРОНЕТЕХНИКА"],
	["helicopters", "ВЕРТОЛЁТЫ"],
	["aircraft", "САМОЛЁТЫ"],
	["supply", "СНАБЖЕНИЕ"],
]
## Размер прямоугольника отряда/«+»/«—» и ширина подписи раздела.
const CELL_SIZE := Vector2(150, 90)
const SECTION_LABEL_WIDTH := 150

signal saved

## Имя ростера (задаётся вызывающим до add_child).
var roster_name: String = ""

var _weapons: Dictionary = {}
var _side := SIDE_PLAYER
var _loadout_window: Node = null

var _tabs: TabContainer = null
var _points_label: Label = null
var _rows_box: VBoxContainer = null
## Кнопки строк по разделам (в порядке SECTIONS): Array[Array[Button]].
var _grid_buttons: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Ростер загружается до построения интерфейса (лимит и списки сторон).
	if not roster_name.is_empty():
		ROSTER_STORAGE.load_into(roster_name)
	_weapons = DataLoader.load_weapons()
	_build_ui()
	UISkin.decorate(self)
	_refresh_grid()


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

	box.add_child(_build_top_bar())

	_rows_box = VBoxContainer.new()
	_rows_box.name = "RowsBox"
	_rows_box.add_theme_constant_override("separation", 8)
	_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_rows_box)


## Верхняя полоса: заголовок, вкладки сторон, счётчик очков, [СОХРАНИТЬ] [НАЗАД].
func _build_top_bar() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "TopBar"
	row.add_theme_constant_override("separation", 12)

	var title := Label.new()
	title.name = "HeaderLabel"
	title.text = "РОСТЕР: %s" % roster_name
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	row.add_child(title)

	_tabs = TabContainer.new()
	_tabs.name = "SideTabs"
	var titles := _side_titles()
	for side in [SIDE_PLAYER, SIDE_ENEMY]:
		var page := Control.new()
		page.name = "SideTab%d" % side
		_tabs.add_child(page)
		_tabs.set_tab_title(side, str(titles[side]))
	_tabs.current_tab = SIDE_PLAYER
	_tabs.tab_changed.connect(_on_tab_changed)
	row.add_child(_tabs)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_points_label = Label.new()
	_points_label.name = "PointsLabel"
	_points_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_points_label)

	var save_button := _make_button("СОХРАНИТЬ")
	save_button.pressed.connect(_on_save_pressed)
	row.add_child(save_button)

	var back_button := _make_button("НАЗАД")
	back_button.pressed.connect(_on_back_pressed)
	row.add_child(back_button)
	return row


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	return button


## Прямоугольник строки раздела 150×90.
func _make_cell(text: String) -> Button:
	var button := _make_button(text)
	button.custom_minimum_size = CELL_SIZE
	return button


# ==========================================================================
# ОТРИСОВКА СТРОК
# ==========================================================================

func _on_tab_changed(tab: int) -> void:
	if tab < SIDE_PLAYER or tab > SIDE_ENEMY or tab == _side:
		return
	_side = tab
	_refresh_grid()


## Единственная отрисовка: очищает строки и строит их заново для текущей стороны.
func _refresh_grid() -> void:
	if _rows_box == null or not is_instance_valid(_rows_box):
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_grid_buttons.clear()
	_refresh_points()
	for section in SECTIONS:
		var section_code := str(section[0])
		var section_title := str(section[1])
		var row := HBoxContainer.new()
		row.name = "SectionRow_%s" % section_code
		row.add_theme_constant_override("separation", 10)

		var label := Label.new()
		label.name = "SectionLabel"
		label.text = section_title
		label.custom_minimum_size = Vector2(SECTION_LABEL_WIDTH, 0)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)

		var cells := HBoxContainer.new()
		cells.name = "SectionCells"
		cells.add_theme_constant_override("separation", 8)
		row.add_child(cells)

		var section_buttons: Array = []
		if not _section_available(section_code):
			# Раздел без доступных отрядов или сторона без отрядов.
			var dash := _make_cell("—")
			dash.name = "UnavailableCell"
			dash.disabled = true
			cells.add_child(dash)
			section_buttons.append(dash)
		else:
			for entry_index in _section_entry_indices(section_code):
				var entries := ARMY_ROSTER.entries(_side)
				var base_id := str(entries[entry_index].get("base_id", ""))
				var raw_loadout: Variant = entries[entry_index].get("loadout", {})
				var loadout: Dictionary = raw_loadout if typeof(raw_loadout) == TYPE_DICTIONARY else {}
				var price := ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
				var cell := _make_cell("%s\n%d очк." % [_squad_title(base_id), price])
				cell.name = "SquadCell%d" % entry_index
				cell.tooltip_text = cell.text
				cell.pressed.connect(_open_loadout.bind(entry_index))
				cells.add_child(cell)
				section_buttons.append(cell)
			if _can_add_squad():
				var add_cell := _make_cell("+")
				add_cell.name = "AddCell"
				add_cell.tooltip_text = "Добавить отряд"
				add_cell.pressed.connect(_on_add_pressed.bind(section_code))
				cells.add_child(add_cell)
				section_buttons.append(add_cell)
		_grid_buttons.append(section_buttons)
		_rows_box.add_child(row)


func _refresh_points() -> void:
	_points_label.text = "%d / %d очков" % [ARMY_ROSTER.total_cost(_side, _weapons), ARMY_ROSTER.limit]


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

## Нажатие на «+»: заглушка выбора юнита (шаг 2 заменит на окно выбора).
func _on_add_pressed(section_code: String) -> void:
	print("[РОСТЕР] выбор юнита: раздел %s" % section_code)


## Нажатие на занятый прямоугольник: окно закачки этого отряда.
func _open_loadout(entry_index: int) -> void:
	var entries := ARMY_ROSTER.entries(_side)
	if entry_index < 0 or entry_index >= entries.size():
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	var base_id := str(entries[entry_index].get("base_id", ""))
	var window: Node = LOADOUT_WINDOW_SCRIPT.new()
	window.set("side", _side)
	window.set("entry_index", entry_index)
	window.set("weapons", _weapons)
	window.set("squad_title", _squad_title(base_id))
	window.connect("saved", _refresh_grid)
	window.connect("removed", _refresh_grid)
	window.tree_exited.connect(_on_loadout_window_closed)
	_loadout_window = window
	add_child(window)


func _on_loadout_window_closed() -> void:
	_loadout_window = null


## «СОХРАНИТЬ»: записать ArmyRoster в файл ростера и сообщить вызывающему.
func _on_save_pressed() -> void:
	if ROSTER_STORAGE.save(roster_name):
		saved.emit()


## «НАЗАД» / Esc: закрыть редактор без сохранения файла.
func _on_back_pressed() -> void:
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	get_viewport().set_input_as_handled()
	_on_back_pressed()


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

## Название отряда по base_id (неизвестный id — сам id).
func _squad_title(base_id: String) -> String:
	var title: Variant = SQUAD_TITLES.get(base_id, base_id)
	return str(title)


## unit_kind карточки отряда ("" — карточки нет или поля нет).
func _squad_kind(base_id: String) -> String:
	return str(ARMY_ROSTER._base_def(base_id).get("unit_kind", ""))


## Доступен ли раздел текущей стороне: у стороны есть отряд
## (_side_squad_id != "") и его unit_kind совпадает с кодом раздела.
func _section_available(section_code: String) -> bool:
	var base_id := _side_squad_id(_side)
	if base_id.is_empty():
		return false
	return _squad_kind(base_id) == section_code


## Индексы отрядов стороны (ARMY_ROSTER.entries(side)), относящихся к разделу.
func _section_entry_indices(section_code: String) -> Array:
	var result: Array = []
	var entries := ARMY_ROSTER.entries(_side)
	for index in range(entries.size()):
		var base_id := str(entries[index].get("base_id", ""))
		if _squad_kind(base_id) == section_code:
			result.append(index)
	return result


## Можно ли добавить отряд стороны: у стороны есть доступный отряд и
## total_cost стороны + цена нового <= limit. Для сторон без отрядов — нельзя.
func _can_add_squad() -> bool:
	var base_id := _side_squad_id(_side)
	if base_id.is_empty():
		return false
	var loadout := ROSTER_LOADOUT.default_loadout(base_id)
	var price := ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
	return ARMY_ROSTER.total_cost(_side, _weapons) + price <= ARMY_ROSTER.limit


## Заголовки вкладок сторон по альянсу ростера: вкладка игрока — его альянс,
## вкладка врага — противоположный (КАСР → ШВАРЦВАЛЬДЕН / ПРОПАТРИЯ,
## Союзники → ПРОПАТРИЯ / ШВАРЦВАЛЬДЕН).
func _side_titles() -> Array:
	if ARMY_ROSTER.roster_alliance == "allies":
		return ["ПРОПАТРИЯ", "ШВАРЦВАЛЬДЕН"]
	return ["ШВАРЦВАЛЬДЕН", "ПРОПАТРИЯ"]


## Доступный отряд стороны. Игроку — по стороне ростера (ARMY_ROSTER.roster_side:
## nsr/nsr_joint → НСР, propatria/allies_joint → Пропатрия, иначе отрядов нет);
## врагу — из отрядов противоположного альянса (kasr → Пропатрия, allies → НСР).
## "" — у стороны нет доступных отрядов.
func _side_squad_id(side: int) -> String:
	if side == SIDE_ENEMY:
		if ARMY_ROSTER.roster_alliance == "allies":
			return "squad_nsr_rifle"
		return "propatria_rifle_squad"
	if ARMY_ROSTER.roster_side == "nsr" or ARMY_ROSTER.roster_side == "nsr_joint":
		return "squad_nsr_rifle"
	if ARMY_ROSTER.roster_side == "propatria" or ARMY_ROSTER.roster_side == "allies_joint":
		return "propatria_rifle_squad"
	return ""
