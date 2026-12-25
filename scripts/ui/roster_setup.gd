extends Control
## Экран сборки ростера между выбором карты и боем, а также экран «Армии» из
## главного меню (режим mode).
##
## MODE_BEFORE_BATTLE: лимит очков (ArmyRoster.limit), вкладки ШВАРЦВАЛЬДЕН /
## ПРОПАТРИЯ со списком отрядов «<название> — <цена>», счётчик «<потрачено> /
## <лимит>» и кнопки ДОБАВИТЬ ОТРЯД / УДАЛИТЬ / ЗАКАЧКА...; внизу — СБРОС,
## НАЗАД, В БОЙ. Открывается из skirmish_setup.gd после выбора карты
## (MapSelection уже задан), «НАЗАД» возвращает к выбору карты. Ростер живёт в
## ArmyRoster (static) и остаётся заполненным при переходе в бой.
##
## MODE_ARMIES: открывается оверлеем из главного меню (main_menu.gd). Слева —
## панель «РОСТЕРЫ» (список файлов RosterStorage + кнопки АРСЕНАЛ, СОЗДАТЬ,
## РЕДАКТИРОВАТЬ, УДАЛИТЬ), справа — таблица ростеров (Tree с колонками
## КОНТИНГЕНТ / РОСТЕР / АЛЬЯНС / БОЕВОЙ СОСТАВ / ОЧКИ / РАСПРЕДЕЛЕНИЕ). «СОЗДАТЬ» открывает
## окно создания ростера (roster_create_dialog.gd), после него — редактор.
## Редактор ростера — отдельный оверлей (roster_editor.gd), открываемый по
## РЕДАКТИРОВАТЬ / двойному клику; «НАЗАД» просто закрывает экран.
##
## Отряды для добавления — по одному типу на сторону (в игре пока два отряда).

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const FORMATION_PICKER := preload("res://scripts/ui/formation_picker.gd")

const MODE_BEFORE_BATTLE := 0
const MODE_ARMIES := 1

const BATTLE_SCENE := "res://scenes/battle/battle.tscn"
const MAP_SETUP_SCENE := "res://scenes/ui/skirmish_setup.tscn"
const LOADOUT_WINDOW_SCRIPT := preload("res://scripts/ui/roster_loadout_window.gd")
const ROSTER_STORAGE := preload("res://scripts/world/roster_storage.gd")
const ROSTER_EDITOR := preload("res://scripts/ui/roster_editor.gd")
const ROSTER_CREATE_DIALOG := preload("res://scripts/ui/roster_create_dialog.gd")
const SCREEN_ANIM := preload("res://scripts/ui/screen_anim.gd")
## Имя ростера по умолчанию при создании (далее «Новый ростер 2», …).
const DEFAULT_ROSTER_NAME := "Новый ростер"

const SIDE_PLAYER := 0
const SIDE_ENEMY := 1
const SIDE_TITLES := ["ШВАРЦВАЛЬДЕН", "ПРОПАТРИЯ"]
## Цвета сторон для плейсхолдера флага в колонке «СТОРОНА»:
const SIDE_COLORS := [Color(0.36, 0.42, 0.28), Color(0.42, 0.28, 0.20)]
## Размер картинки-плейсхолдера флага (пропорции флага 8:5).
const FLAG_W := 64
const FLAG_H := 40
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

## Режим экрана: ставить до add_child (по умолчанию — как перед боем).
var mode: int = MODE_BEFORE_BATTLE

var _weapons: Dictionary = {}
var _side := SIDE_PLAYER
var _selected_index := -1
var _loadout_window: Node = null
## Имя текущего ростера (MODE_ARMIES: выбранный / созданный / открытый в редакторе).
var _roster_name: String = ""

var _tabs: TabContainer = null
var _squad_list: ItemList = null
var _points_label: Label = null
var _limit_spin: SpinBox = null
var _add_button: Button = null
var _remove_button: Button = null
var _loadout_button: Button = null
var _roster_list: ItemList = null
var _roster_table: Tree = null
var _edit_button: Button = null
var _delete_button: Button = null
## Открытый редактор ростера (MODE_ARMIES), окно создания ростера и кэш
## иконок сторон по коду стороны.
var _editor: Node = null
var _create_dialog: Node = null
var _side_icons: Dictionary = {}
## Защита от рекурсии при синхронном выделении списка ростеров и таблицы.
var _syncing_selection := false
## Идёт анимация закрытия экрана (повторно не запускать, Esc не обрабатывать).
var _closing: bool = false


func _ready() -> void:
	_weapons = DataLoader.load_weapons()
	_build_ui()
	UISkin.decorate(self)
	if mode == MODE_ARMIES:
		_refresh_roster_list()
		_refresh_roster_table()
	else:
		_refresh_side()
	_play_open.call_deferred()


## Открыть экран анимацией из точки в центре: отложенно, через кадр после
## построения интерфейса, когда размер корня уже назначен.
func _play_open() -> void:
	SCREEN_ANIM.open(self)


## Закрыть экран анимацией в точку в центре (затем queue_free).
func _play_close() -> void:
	if _closing:
		return
	_closing = true
	SCREEN_ANIM.close(self, queue_free)


# ==========================================================================
# ИНТЕРФЕЙС
# ==========================================================================

## Каркас экрана строится кодом: в .tscn только корневой Control.
func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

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
	title.text = "АРМИИ" if mode == MODE_ARMIES else "СБОРКА РОСТЕРА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	root_box.add_child(title)

	if mode != MODE_ARMIES:
		root_box.add_child(_build_limit_row())

	var main_row := HBoxContainer.new()
	main_row.name = "MainRow"
	main_row.add_theme_constant_override("separation", 12)
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_child(main_row)
	if mode == MODE_ARMIES:
		main_row.add_child(_build_rosters_panel())
		main_row.add_child(_build_roster_table_panel())
	else:
		main_row.add_child(_build_sides_panel())
		# Перед боем просмотра нет: «Filler» прижимает панели влево.
		var filler := Control.new()
		filler.name = "Filler"
		filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		main_row.add_child(filler)

	root_box.add_child(_build_bottom_row())


## Левая панель «РОСТЕРЫ» (MODE_ARMIES): список файлов RosterStorage и
## вертикальный ряд кнопок АРСЕНАЛ / СОЗДАТЬ / РЕДАКТИРОВАТЬ / УДАЛИТЬ.
## РЕДАКТИРОВАТЬ и УДАЛИТЬ видны только при выбранной строке; двойной клик = РЕДАКТИРОВАТЬ.
func _build_rosters_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "RostersPanel"
	panel.custom_minimum_size = Vector2(260, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.name = "PanelMargin"
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "RostersBox"
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var rosters_label := Label.new()
	rosters_label.name = "RostersLabel"
	rosters_label.text = "РОСТЕРЫ"
	box.add_child(rosters_label)

	_roster_list = ItemList.new()
	_roster_list.name = "RosterList"
	_roster_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster_list.custom_minimum_size = Vector2(0, 220)
	_roster_list.item_selected.connect(_on_roster_selected)
	_roster_list.item_activated.connect(_on_roster_activated)
	box.add_child(_roster_list)

	var actions := VBoxContainer.new()
	actions.name = "RosterActions"
	actions.add_theme_constant_override("separation", 10)
	box.add_child(actions)

	var arsenal_button := _make_button("АРСЕНАЛ")
	arsenal_button.pressed.connect(_on_arsenal_pressed)
	actions.add_child(arsenal_button)

	var create_button := _make_button("СОЗДАТЬ")
	create_button.pressed.connect(_on_roster_create_pressed)
	actions.add_child(create_button)

	_edit_button = _make_button("РЕДАКТИРОВАТЬ")
	_edit_button.visible = false
	_edit_button.pressed.connect(_on_roster_edit_pressed)
	actions.add_child(_edit_button)

	_delete_button = _make_button("УДАЛИТЬ")
	_delete_button.visible = false
	_delete_button.pressed.connect(_on_roster_delete_pressed)
	actions.add_child(_delete_button)
	return panel


## Правая панель (MODE_ARMIES): таблица ростеров «RosterTable» — Tree с
## колонками КОНТИНГЕНТ / РОСТЕР / АЛЬЯНС / БОЕВОЙ СОСТАВ / ОЧКИ / РАСПРЕДЕЛЕНИЕ.
func _build_roster_table_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "RosterTablePanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.name = "PanelMargin"
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	_roster_table = Tree.new()
	_roster_table.name = "RosterTable"
	_roster_table.columns = 6
	_roster_table.column_titles_visible = true
	_roster_table.hide_root = true
	# Клик в любом месте строки выделяет всю строку (а не одну ячейку).
	_roster_table.select_mode = Tree.SELECT_ROW
	_roster_table.set_column_title(0, "КОНТИНГЕНТ")
	_roster_table.set_column_title(1, "РОСТЕР")
	_roster_table.set_column_title(2, "АЛЬЯНС")
	_roster_table.set_column_title(3, "БОЕВОЙ СОСТАВ")
	_roster_table.set_column_title(4, "ОЧКИ")
	_roster_table.set_column_title(5, "РАСПРЕДЕЛЕНИЕ")
	_roster_table.set_column_expand(0, false)
	_roster_table.set_column_custom_minimum_width(0, FLAG_W + 24)
	_roster_table.set_column_expand(1, true)
	_roster_table.set_column_expand_ratio(1, 2)
	_roster_table.set_column_expand(2, false)
	_roster_table.set_column_custom_minimum_width(2, 100)
	_roster_table.set_column_expand(3, false)
	_roster_table.set_column_custom_minimum_width(3, 170)
	_roster_table.set_column_expand(4, false)
	_roster_table.set_column_custom_minimum_width(4, 130)
	_roster_table.set_column_expand(5, true)
	_roster_table.set_column_expand_ratio(5, 2)
	for col in range(_roster_table.columns):
		_roster_table.set_column_title_alignment(col, HORIZONTAL_ALIGNMENT_CENTER)
	_roster_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster_table.item_selected.connect(_on_roster_table_selected)
	_roster_table.item_activated.connect(_on_roster_table_activated)
	margin.add_child(_roster_table)
	return panel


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

	if mode != MODE_ARMIES:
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

	if mode != MODE_ARMIES:
		var fight_button := _make_button("В БОЙ")
		fight_button.pressed.connect(_on_fight_pressed)
		row.add_child(fight_button)
	return row


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	return button


# ==========================================================================
# СОСТОЯНИЕ СПИСКА (MODE_BEFORE_BATTLE)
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
	var has_selection: bool = _selected_index >= 0 and _selected_index < ARMY_ROSTER.entries(_side).size()
	var selected_formation: bool = false
	if has_selection:
		selected_formation = bool(ARMY_ROSTER.entries(_side)[_selected_index].get("formation", false))
	_remove_button.disabled = not has_selection
	_loadout_button.disabled = not has_selection or selected_formation
	_add_button.disabled = not _can_add_squad()


func _on_squad_selected(index: int) -> void:
	_selected_index = index
	_update_buttons()


## Можно ли добавить отряд стороны: total_cost стороны + цена нового <= limit.
func _can_add_squad() -> bool:
	var base_id: String = SIDE_SQUAD_IDS[_side]
	var loadout := ROSTER_LOADOUT.default_loadout(base_id)
	var price := ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
	return ARMY_ROSTER.total_cost(_side, _weapons) + price <= ARMY_ROSTER.limit


# ==========================================================================
# ДЕЙСТВИЯ (MODE_BEFORE_BATTLE)
# ==========================================================================

func _on_add_pressed() -> void:
	if not _can_add_squad():
		return
	var base_id: String = SIDE_SQUAD_IDS[_side]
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
	if bool(entries[_selected_index].get("formation", false)):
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


# ==========================================================================
# СОХРАНЁННЫЕ РОСТЕРЫ (MODE_ARMIES)
# ==========================================================================

## Перестроить список сохранённых ростеров и восстановить выделение по
## _roster_name в обоих списках.
## В списке — имена файлов (RosterStorage заменяет пробелы на «_»), поэтому
## _roster_name сравнивается в том же виде, что и путь файла.
func _refresh_roster_list() -> void:
	if _roster_list == null or not is_instance_valid(_roster_list):
		return
	_roster_list.clear()
	for item_name in ROSTER_STORAGE.list_names():
		_roster_list.add_item(item_name)
	_restore_roster_selection()


## Перестроить таблицу ростеров: по строке на файл RosterStorage.
## КОНТИНГЕНТ — иконка-флаг контингента (цвет по side-коду) и подсказка с названием
## контингента; РОСТЕР — поле "name" файла (иначе имя файла); АЛЬЯНС — название
## альянса; БОЕВОЙ СОСТАВ — «<основа> + <усиление>» батальонов; ОЧКИ — «<spent> / <limit>»;
## РАСПРЕДЕЛЕНИЕ — «0/<spent>/0/0/0/0/0». item_metadata: имя файла ростера.
func _refresh_roster_table() -> void:
	if _roster_table == null or not is_instance_valid(_roster_table):
		return
	_roster_table.clear()
	var root := _roster_table.create_item()
	for file_name in ROSTER_STORAGE.list_names():
		var summary := ROSTER_STORAGE.read_summary(file_name)
		var alliance := str(summary.get("alliance", "kasr"))
		var side_code := str(summary.get("side", "nsr_joint"))
		var core := str(summary.get("core", "motshutzen"))
		var support := str(summary.get("support", "motshutzen"))
		var display_name := str(summary.get("name", ""))
		if display_name.is_empty():
			display_name = file_name
		var limit := int(summary.get("limit", 0))
		var spent := int(summary.get("spent", 0))
		var item := _roster_table.create_item(root)
		for col in range(_roster_table.columns):
			item.set_text_alignment(col, HORIZONTAL_ALIGNMENT_CENTER)
		item.set_text(0, "")
		item.set_icon(0, _side_icon(side_code))
		item.set_icon_max_width(0, FLAG_W)
		item.set_tooltip_text(0, ROSTER_CREATE_DIALOG.side_title(alliance, side_code))
		item.set_text(1, display_name)
		item.set_text(2, ROSTER_CREATE_DIALOG.alliance_title(alliance))
		item.set_text(3, ROSTER_CREATE_DIALOG.battalion_titles(core, support))
		item.set_text(4, "%d / %d" % [spent, limit])
		item.set_text(5, "0/%d/0/0/0/0/0" % spent)
		item.set_metadata(0, file_name)
	_restore_roster_selection()


## Восстановить по _roster_name выделение в левом списке и в таблице (после их
## перестроения). _syncing_selection гасит встречные обработчики выбора.
func _restore_roster_selection() -> void:
	var was_syncing := _syncing_selection
	_syncing_selection = true
	var stored_name := ""
	if not _roster_name.is_empty():
		stored_name = ROSTER_STORAGE.path_for(_roster_name).get_file().get_basename()
	if not stored_name.is_empty():
		if _roster_list != null and is_instance_valid(_roster_list):
			for i in _roster_list.item_count:
				if _roster_list.get_item_text(i) == stored_name:
					_roster_list.select(i)
					_roster_list.ensure_current_is_visible()
					break
		if _roster_table != null and is_instance_valid(_roster_table):
			var root := _roster_table.get_root()
			if root != null:
				var it := root.get_first_child()
				while it != null:
					if str(it.get_metadata(0)) == stored_name:
						it.select(0)
						_roster_table.scroll_to_item(it)
						break
					it = it.get_next()
	_update_roster_buttons()
	_syncing_selection = was_syncing


## Имя выбранной строки списка ростеров ("" — строка не выбрана).
func _selected_roster_name() -> String:
	if _roster_list == null or not is_instance_valid(_roster_list):
		return ""
	var selected := _roster_list.get_selected_items()
	if selected.is_empty():
		return ""
	var index := selected[0]
	if index < 0 or index >= _roster_list.item_count:
		return ""
	return _roster_list.get_item_text(index)


## Клик по строке таблицы: выделить этот же ростер в левом списке.
## Tree.item_selected не передаёт аргументов, поэтому item может быть null —
## тогда берётся текущая выделенная строка таблицы.
func _on_roster_table_selected(item: TreeItem = null) -> void:
	if _syncing_selection:
		return
	if _roster_table == null or not is_instance_valid(_roster_table):
		return
	if item == null:
		item = _roster_table.get_selected()
	if item == null:
		return
	_syncing_selection = true
	var file_name := str(item.get_metadata(0))
	if _roster_list != null and is_instance_valid(_roster_list):
		for i in _roster_list.item_count:
			if _roster_list.get_item_text(i) == file_name:
				_roster_list.select(i)
				_roster_list.ensure_current_is_visible()
				break
	_update_roster_buttons()
	_syncing_selection = false


## Двойной клик по строке таблицы: как двойной клик слева — открыть редактор.
func _on_roster_table_activated(item: TreeItem = null) -> void:
	if _syncing_selection:
		return
	if _roster_table == null or not is_instance_valid(_roster_table):
		return
	if item == null:
		item = _roster_table.get_selected()
	if item == null:
		return
	_on_roster_table_selected(item)
	_on_roster_edit_pressed()


## Выбор в левом списке: выделить ту же строку в таблице.
func _on_roster_selected(index: int) -> void:
	if _syncing_selection:
		return
	if _roster_list == null or not is_instance_valid(_roster_list):
		return
	if index < 0 or index >= _roster_list.item_count:
		return
	_syncing_selection = true
	var file_name := _roster_list.get_item_text(index)
	if _roster_table != null and is_instance_valid(_roster_table):
		var root := _roster_table.get_root()
		if root != null:
			var it := root.get_first_child()
			while it != null:
				if str(it.get_metadata(0)) == file_name:
					it.select(0)
					_roster_table.scroll_to_item(it)
					break
				it = it.get_next()
	_update_roster_buttons()
	_syncing_selection = false


## РЕДАКТИРОВАТЬ и УДАЛИТЬ видны, только пока в списке выбран ростер.
func _update_roster_buttons() -> void:
	var has_selection: bool = not _selected_roster_name().is_empty()
	if _edit_button != null and is_instance_valid(_edit_button):
		_edit_button.visible = has_selection
	if _delete_button != null and is_instance_valid(_delete_button):
		_delete_button.visible = has_selection


## «АРСЕНАЛ»: заглушка раздела.
func _on_arsenal_pressed() -> void:
	print("[АРМИИ] Арсенал: раздел в разработке")


## Уникальное имя для нового ростера: «Новый ростер», затем «Новый ростер 2», …
func _unique_roster_name() -> String:
	var candidate := DEFAULT_ROSTER_NAME
	var counter := 2
	while ROSTER_STORAGE.exists(candidate):
		candidate = "%s %d" % [DEFAULT_ROSTER_NAME, counter]
		counter += 1
	return candidate


## «СОЗДАТЬ»: открыть окно создания ростера (имя, альянс, сторона, основа и
## усиление состава).
func _on_roster_create_pressed() -> void:
	if _create_dialog != null and is_instance_valid(_create_dialog):
		return
	var dialog: Node = ROSTER_CREATE_DIALOG.new()
	dialog.connect("confirmed", _on_roster_created)
	dialog.connect("cancelled", _on_roster_create_cancelled)
	dialog.tree_exited.connect(_on_create_dialog_closed)
	_create_dialog = dialog
	add_child(dialog)


func _on_create_dialog_closed() -> void:
	_create_dialog = null


## Отмена в окне создания: ничего не меняем и не обновляем.
func _on_roster_create_cancelled() -> void:
	pass


## Новый ростер из окна создания: пустое имя — «Новый ростер» (с номером, если
## занято), записать альянс/сторону/основу и усиление состава, сохранить файл и
## открыть редактор.
func _on_roster_created(alliance: String, side: String, core: String, support: String, roster_name: String) -> void:
	var final_name := roster_name.strip_edges()
	if final_name.is_empty():
		final_name = _unique_roster_name()
	ARMY_ROSTER.reset()
	ARMY_ROSTER.limit = 5000
	ARMY_ROSTER.set_identity(alliance, side, core, support)
	_roster_name = final_name
	if not ROSTER_STORAGE.save(final_name):
		return
	_refresh_roster_list()
	_refresh_roster_table()
	_open_roster_editor(final_name)


## «РЕДАКТИРОВАТЬ» / двойной клик: загрузить выбранный ростер и открыть редактор.
func _on_roster_edit_pressed() -> void:
	var roster_name := _selected_roster_name()
	if roster_name.is_empty():
		return
	if not ROSTER_STORAGE.load_into(roster_name):
		return
	_roster_name = roster_name
	_open_roster_editor(roster_name)


func _on_roster_activated(index: int) -> void:
	if index < 0 or index >= _roster_list.item_count:
		return
	_on_roster_edit_pressed()


## «УДАЛИТЬ»: стереть выбранный файл, очистить выбор и обновить таблицу.
func _on_roster_delete_pressed() -> void:
	var roster_name := _selected_roster_name()
	if roster_name.is_empty():
		return
	if not ROSTER_STORAGE.erase(roster_name):
		return
	if roster_name == _roster_name:
		ARMY_ROSTER.reset()
		_selected_index = -1
	_roster_name = ""
	_refresh_roster_list()
	_refresh_roster_table()


## Открыть редактор ростера оверлеем; после сохранения и закрытия — обновить таблицу.
func _open_roster_editor(roster_name: String) -> void:
	if _editor != null and is_instance_valid(_editor):
		return
	# Уголки панелей экрана «Армии» — ColorRect с top_level: непрозрачный фон
	# редактора их не закрывает, они рисуются поверх. Прячем на время редактора.
	_set_own_corners_visible(false)
	var editor: Node = ROSTER_EDITOR.new()
	editor.set("roster_name", roster_name)
	editor.connect("saved", _refresh_roster_table)
	editor.tree_exited.connect(_on_editor_closed)
	_editor = editor
	add_child(editor)


func _on_editor_closed() -> void:
	_editor = null
	_set_own_corners_visible(true)
	_refresh_roster_table()


## Показать/скрыть уголки всех панелей этого экрана (рекурсивно по дереву):
## редактор ростера — полноэкранный оверлей, его фон не закрывает top_level-
## уголки панелей экрана «Армии», поэтому на время редактора они скрываются.
func _set_own_corners_visible(show_corners: bool) -> void:
	_apply_corners_visible(self, show_corners)


func _apply_corners_visible(node: Node, show_corners: bool) -> void:
	if node.has_method("set_corners_visible"):
		node.set_corners_visible(show_corners)
	for child in node.get_children():
		_apply_corners_visible(child, show_corners)


## Иконка контингента для ячейки «КОНТИНГЕНТ»: плейсхолдер флага FLAG_W×FLAG_H —
## тёмная окантовка 2 px, светлая рамка 2 px, внутри цвет стороны по side-коду.
func _side_icon(side_code: String) -> Texture2D:
	if not _side_icons.has(side_code):
		var image := Image.create_empty(FLAG_W, FLAG_H, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.05, 0.08, 0.06))
		image.fill_rect(Rect2i(2, 2, FLAG_W - 4, FLAG_H - 4), Color(0.85, 1.0, 0.9))
		image.fill_rect(Rect2i(4, 4, FLAG_W - 8, FLAG_H - 8), _side_color(side_code))
		_side_icons[side_code] = ImageTexture.create_from_image(image)
	return _side_icons[side_code] as Texture2D


## Цвет флага стороны по side-коду: НСР — цвет Шварцвальдена, Пропатрия — свой;
## штурмовой корпус — тёмно-серый, наёмники — коричневый.
func _side_color(side_code: String) -> Color:
	if side_code == "sk":
		return Color(0.25, 0.25, 0.27)
	if side_code == "propatria" or side_code == "allies_joint":
		return SIDE_COLORS[1]
	if side_code == "mercenaries":
		return Color(0.45, 0.35, 0.15)
	return SIDE_COLORS[0]


func _on_reset_pressed() -> void:
	ARMY_ROSTER.reset()
	ARMY_ROSTER.default_army()
	_selected_index = -1
	_refresh_side()


func _on_fight_pressed() -> void:
	get_tree().change_scene_to_file(BATTLE_SCENE)


## «НАЗАД» — к выбору карты. Экран открыт оверлеем поверх выбора карты,
## поэтому достаточно освободить себя; при прямом запуске сцены — перейти
## обратно на экран выбора карты.
## В MODE_ARMIES экран открыт оверлеем из главного меню: просто закрыть.
func _on_back_pressed() -> void:
	if mode == MODE_ARMIES:
		_play_close()
		return
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file(MAP_SETUP_SCENE)
	else:
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if _closing:
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	if _editor != null and is_instance_valid(_editor):
		return
	if _create_dialog != null and is_instance_valid(_create_dialog):
		return
	get_viewport().set_input_as_handled()
	_on_back_pressed()


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

## Название отряда по base_id (неизвестный id — сам id); для формирования —
## название из data/formations.json.
func _squad_title(base_id: String) -> String:
	if FORMATION_PICKER.formation_section(base_id) != "":
		return FORMATION_PICKER.formation_title(base_id)
	var title: Variant = SQUAD_TITLES.get(base_id, base_id)
	return str(title)
