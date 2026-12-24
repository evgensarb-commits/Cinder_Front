class_name RosterEditor
extends Control
## Оверлей редактора одного ростера (открывается из экрана «Армии»).
##
## Полноэкранное затемнение + панель по центру 900×600 с прежними элементами
## сборки: лимит очков (ArmyRoster.limit), вкладки сторон по альянсу ростера
## (КАСР — ШВАРЦВАЛЬДЕН / ПРОПАТРИЯ, Союзники — наоборот), список отрядов
## строками «<название> — <цена>», счётчик
## «<потрачено> / <лимит>» и кнопки ДОБАВИТЬ ОТРЯД / УДАЛИТЬ / ЗАКАЧКА...
##
## «СОХРАНИТЬ» пишет ArmyRoster в файл (RosterStorage.save) и шлёт сигнал saved.
## «НАЗАД» / Esc закрывают редактор без сохранения файла (изменения в
## ArmyRoster остаются). Имя ростера задаёт вызывающий до add_child: set("roster_name", имя).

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
const LIMIT_MIN := 500
const LIMIT_MAX := 10000
const LIMIT_STEP := 100

signal saved

## Имя ростера (задаётся вызывающим до add_child).
var roster_name: String = ""

var _weapons: Dictionary = {}
var _side := SIDE_PLAYER
var _selected_index := -1
var _loadout_window: Node = null

var _tabs: TabContainer = null
var _squad_list: ItemList = null
var _points_label: Label = null
var _limit_spin: SpinBox = null
var _add_button: Button = null
var _remove_button: Button = null
var _loadout_button: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Ростер загружается до построения интерфейса (лимит и списки сторон).
	if not roster_name.is_empty():
		ROSTER_STORAGE.load_into(roster_name)
	_weapons = DataLoader.load_weapons()
	_build_ui()
	UISkin.decorate(self)
	_refresh_side()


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
	panel.name = "EditorPanel"
	panel.custom_minimum_size = Vector2(900, 600)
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
	header.text = "СБОРКА РОСТЕРА"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 24)
	box.add_child(header)

	box.add_child(_build_limit_row())
	box.add_child(_build_sides_panel())
	box.add_child(_build_bottom_row())


## «ЛИМИТ ОЧКОВ»: SpinBox 500..10000, шаг 100; меняет ArmyRoster.limit.
func _build_limit_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "LimitRow"
	row.add_theme_constant_override("separation", 12)

	var label := Label.new()
	label.name = "LimitLabel"
	label.text = "ЛИМИТ ОЧКОВ"
	label.custom_minimum_size = Vector2(170, 0)
	row.add_child(label)

	_limit_spin = SpinBox.new()
	_limit_spin.name = "LimitSpinBox"
	_limit_spin.min_value = LIMIT_MIN
	_limit_spin.max_value = LIMIT_MAX
	_limit_spin.step = LIMIT_STEP
	_limit_spin.set_value_no_signal(ARMY_ROSTER.limit)
	_limit_spin.custom_minimum_size = Vector2(170, 0)
	_limit_spin.value_changed.connect(_on_limit_changed)
	row.add_child(_limit_spin)
	return row


func _build_sides_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "SidesPanel"
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.name = "PanelMargin"
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "SidesBox"
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var sides_label := Label.new()
	sides_label.name = "SidesLabel"
	sides_label.text = "СТОРОНЫ"
	box.add_child(sides_label)

	_tabs = TabContainer.new()
	_tabs.name = "SideTabs"
	_tabs.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var titles := _side_titles()
	for side in [SIDE_PLAYER, SIDE_ENEMY]:
		var page := VBoxContainer.new()
		page.name = "SideTab%d" % side
		_tabs.add_child(page)
		_tabs.set_tab_title(side, str(titles[side]))
	_tabs.current_tab = SIDE_PLAYER
	_tabs.tab_changed.connect(_on_tab_changed)
	box.add_child(_tabs)

	_squad_list = ItemList.new()
	_squad_list.name = "SquadList"
	_squad_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_squad_list.custom_minimum_size = Vector2(0, 220)
	_squad_list.item_selected.connect(_on_squad_selected)
	box.add_child(_squad_list)

	_points_label = Label.new()
	_points_label.name = "PointsLabel"
	box.add_child(_points_label)

	var actions := HBoxContainer.new()
	actions.name = "ActionsRow"
	actions.add_theme_constant_override("separation", 10)
	_add_button = _make_button("ДОБАВИТЬ ОТРЯД")
	_add_button.pressed.connect(_on_add_pressed)
	actions.add_child(_add_button)
	_remove_button = _make_button("УДАЛИТЬ")
	_remove_button.pressed.connect(_on_remove_pressed)
	actions.add_child(_remove_button)
	_loadout_button = _make_button("ЗАКАЧКА...")
	_loadout_button.pressed.connect(_on_loadout_pressed)
	actions.add_child(_loadout_button)
	box.add_child(actions)
	return panel


## Нижний ряд редактора: [spacer] [СОХРАНИТЬ] [НАЗАД].
func _build_bottom_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "BottomRow"
	row.add_theme_constant_override("separation", 12)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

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


# ==========================================================================
# СОСТОЯНИЕ СПИСКА
# ==========================================================================

func _on_tab_changed(tab: int) -> void:
	if tab < SIDE_PLAYER or tab > SIDE_ENEMY or tab == _side:
		return
	_side = tab
	_selected_index = -1
	_refresh_side()


## Перестроить список стороны, счётчик и доступность кнопок.
func _refresh_side() -> void:
	if _tabs.current_tab != _side:
		_tabs.current_tab = _side
	var keep := _selected_index
	_squad_list.clear()
	_selected_index = -1
	var entries := ARMY_ROSTER.entries(_side)
	for entry in entries:
		var base_id := str(entry.get("base_id", ""))
		var raw_loadout: Variant = entry.get("loadout", {})
		var loadout: Dictionary = raw_loadout if typeof(raw_loadout) == TYPE_DICTIONARY else {}
		var price := ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
		_squad_list.add_item("%s — %d" % [_squad_title(base_id), price])
	if keep >= 0 and keep < entries.size():
		_squad_list.select(keep)
		_selected_index = keep
	_refresh_points()
	_update_buttons()


func _refresh_points() -> void:
	_points_label.text = "%d / %d" % [ARMY_ROSTER.total_cost(_side, _weapons), ARMY_ROSTER.limit]


func _update_buttons() -> void:
	var has_selection := _selected_index >= 0 and _selected_index < ARMY_ROSTER.entries(_side).size()
	_remove_button.disabled = not has_selection
	_loadout_button.disabled = not has_selection
	_add_button.disabled = not _can_add_squad()


func _on_squad_selected(index: int) -> void:
	_selected_index = index
	_update_buttons()


## Можно ли добавить отряд стороны: у стороны есть доступный отряд и
## total_cost стороны + цена нового <= limit. Для сторон без отрядов — нельзя.
func _can_add_squad() -> bool:
	var base_id := _side_squad_id(_side)
	if base_id.is_empty():
		return false
	var loadout := ROSTER_LOADOUT.default_loadout(base_id)
	var price := ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
	return ARMY_ROSTER.total_cost(_side, _weapons) + price <= ARMY_ROSTER.limit


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

func _on_add_pressed() -> void:
	if not _can_add_squad():
		return
	var base_id := _side_squad_id(_side)
	var entries := ARMY_ROSTER.entries(_side)
	entries.append({
		"base_id": base_id,
		"loadout": ROSTER_LOADOUT.default_loadout(base_id),
	})
	_selected_index = entries.size() - 1
	_refresh_side()


func _on_remove_pressed() -> void:
	var entries := ARMY_ROSTER.entries(_side)
	if _selected_index < 0 or _selected_index >= entries.size():
		return
	entries.remove_at(_selected_index)
	_selected_index = -1
	_refresh_side()


func _on_loadout_pressed() -> void:
	var entries := ARMY_ROSTER.entries(_side)
	if _selected_index < 0 or _selected_index >= entries.size():
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	var base_id := str(entries[_selected_index].get("base_id", ""))
	var window: Node = LOADOUT_WINDOW_SCRIPT.new()
	window.set("side", _side)
	window.set("entry_index", _selected_index)
	window.set("weapons", _weapons)
	window.set("squad_title", _squad_title(base_id))
	window.connect("saved", _on_loadout_saved)
	window.tree_exited.connect(_on_loadout_window_closed)
	_loadout_window = window
	add_child(window)


func _on_loadout_saved() -> void:
	_refresh_side()


func _on_loadout_window_closed() -> void:
	_loadout_window = null


func _on_limit_changed(value: float) -> void:
	ARMY_ROSTER.limit = int(value)
	_refresh_side()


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
