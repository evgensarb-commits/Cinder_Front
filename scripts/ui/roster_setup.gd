extends Control
## Экран сборки ростера между выбором карты и боем.
##
## Левая панель «СТОРОНЫ»: вкладки ШВАРЦВАЛЬДЕН / ПРОПАТРИЯ, список отрядов
## стороны строками «<название> — <цена>», счётчик «<потрачено> / <лимит>» и
## кнопки ДОБАВИТЬ ОТРЯД / УДАЛИТЬ / ЗАКАЧКА... Сверху — лимит очков
## (ArmyRoster.limit), внизу справа — В БОЙ, слева — СБРОС.
##
## Открывается из skirmish_setup.gd после выбора карты (MapSelection уже задан),
## «НАЗАД» возвращает к выбору карты. Ростер живёт в ArmyRoster (static) и
## остаётся заполненным при переходе в бой.
##
## Отряды для добавления — по одному типу на сторону (в игре пока два отряда).

const BATTLE_SCENE := "res://scenes/battle/battle.tscn"
const MAP_SETUP_SCENE := "res://scenes/ui/skirmish_setup.tscn"
const LOADOUT_WINDOW_SCRIPT := preload("res://scripts/ui/roster_loadout_window.gd")

const SIDE_PLAYER := 0
const SIDE_ENEMY := 1
const SIDE_TITLES := ["ШВАРЦВАЛЬДЕН", "ПРОПАТРИЯ"]
## Пока в игре два отряда: по одному доступному типу на сторону.
const SIDE_SQUAD_IDS := ["squad_nsr_rifle", "propatria_rifle_squad"]
## Названия отрядов для списка (id карточки -> название).
const SQUAD_TITLES := {
	"squad_nsr_rifle": "Стрелковое отделение НСР",
	"propatria_rifle_squad": "Пехотное отделение Пропатрии",
}
const LIMIT_MIN := 500
const LIMIT_MAX := 10000
const LIMIT_STEP := 100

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
	_weapons = DataLoader.load_weapons()
	_build_ui()
	UISkin.decorate(self)
	_refresh_side()


# ==========================================================================
# ИНТЕРФЕЙС
# ==========================================================================

## Каркас экрана строится кодом: в .tscn только корневой Control.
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

	var root_box := VBoxContainer.new()
	root_box.name = "RootBox"
	root_box.add_theme_constant_override("separation", 12)
	margin.add_child(root_box)

	var title := Label.new()
	title.name = "HeaderLabel"
	title.text = "СБОРКА РОСТЕРА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	root_box.add_child(title)

	root_box.add_child(_build_limit_row())

	var main_row := HBoxContainer.new()
	main_row.name = "MainRow"
	main_row.add_theme_constant_override("separation", 12)
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_child(main_row)
	main_row.add_child(_build_sides_panel())

	var filler := Control.new()
	filler.name = "Filler"
	filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_row.add_child(filler)

	root_box.add_child(_build_bottom_row())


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
	_limit_spin.set_value_no_signal(ArmyRoster.limit)
	_limit_spin.custom_minimum_size = Vector2(170, 0)
	_limit_spin.value_changed.connect(_on_limit_changed)
	row.add_child(_limit_spin)
	return row


func _build_sides_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "SidesPanel"
	panel.custom_minimum_size = Vector2(520, 0)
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
	for side in [SIDE_PLAYER, SIDE_ENEMY]:
		var page := VBoxContainer.new()
		page.name = "SideTab%d" % side
		_tabs.add_child(page)
		_tabs.set_tab_title(side, SIDE_TITLES[side])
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


func _build_bottom_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "BottomRow"
	row.add_theme_constant_override("separation", 12)

	var reset_button := _make_button("СБРОС")
	reset_button.pressed.connect(_on_reset_pressed)
	row.add_child(reset_button)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var back_button := _make_button("НАЗАД")
	back_button.pressed.connect(_on_back_pressed)
	row.add_child(back_button)

	var fight_button := _make_button("В БОЙ")
	fight_button.pressed.connect(_on_fight_pressed)
	row.add_child(fight_button)
	return row


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	return button


# ==========================================================================
# СОСТОЯНИЕ СПИСКА
# ==========================================================================

func _on_tab_changed(tab: int) -> void:
	if tab < 0 or tab >= SIDE_TITLES.size() or tab == _side:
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
	var entries := ArmyRoster.entries(_side)
	for entry in entries:
		var base_id := str(entry.get("base_id", ""))
		var raw_loadout: Variant = entry.get("loadout", {})
		var loadout: Dictionary = raw_loadout if typeof(raw_loadout) == TYPE_DICTIONARY else {}
		var price := RosterLoadout.cost(loadout, ArmyRoster._base_def(base_id), _weapons)
		_squad_list.add_item("%s — %d" % [_squad_title(base_id), price])
	if keep >= 0 and keep < entries.size():
		_squad_list.select(keep)
		_selected_index = keep
	_refresh_points()
	_update_buttons()


func _refresh_points() -> void:
	_points_label.text = "%d / %d" % [ArmyRoster.total_cost(_side, _weapons), ArmyRoster.limit]


func _update_buttons() -> void:
	var has_selection := _selected_index >= 0 and _selected_index < ArmyRoster.entries(_side).size()
	_remove_button.disabled = not has_selection
	_loadout_button.disabled = not has_selection
	_add_button.disabled = not _can_add_squad()


func _on_squad_selected(index: int) -> void:
	_selected_index = index
	_update_buttons()


## Можно ли добавить отряд стороны: total_cost стороны + цена нового <= limit.
func _can_add_squad() -> bool:
	var base_id: String = SIDE_SQUAD_IDS[_side]
	var loadout := RosterLoadout.default_loadout(base_id)
	var price := RosterLoadout.cost(loadout, ArmyRoster._base_def(base_id), _weapons)
	return ArmyRoster.total_cost(_side, _weapons) + price <= ArmyRoster.limit


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

func _on_add_pressed() -> void:
	if not _can_add_squad():
		return
	var base_id: String = SIDE_SQUAD_IDS[_side]
	var entries := ArmyRoster.entries(_side)
	entries.append({
		"base_id": base_id,
		"loadout": RosterLoadout.default_loadout(base_id),
	})
	_selected_index = entries.size() - 1
	_refresh_side()


func _on_remove_pressed() -> void:
	var entries := ArmyRoster.entries(_side)
	if _selected_index < 0 or _selected_index >= entries.size():
		return
	entries.remove_at(_selected_index)
	_selected_index = -1
	_refresh_side()


func _on_loadout_pressed() -> void:
	var entries := ArmyRoster.entries(_side)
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
	ArmyRoster.limit = int(value)
	_refresh_side()


func _on_reset_pressed() -> void:
	ArmyRoster.reset()
	ArmyRoster.default_army()
	_selected_index = -1
	_refresh_side()


func _on_fight_pressed() -> void:
	get_tree().change_scene_to_file(BATTLE_SCENE)


## «НАЗАД» — к выбору карты. Экран открыт оверлеем поверх выбора карты,
## поэтому достаточно освободить себя; при прямом запуске сцены — перейти
## обратно на экран выбора карты.
func _on_back_pressed() -> void:
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file(MAP_SETUP_SCENE)
	else:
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
