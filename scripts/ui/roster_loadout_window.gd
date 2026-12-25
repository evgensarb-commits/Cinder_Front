extends Control
## Модальное окно закачки одного отряда (перед боем).
##
## Открывается из roster_setup.gd кнопкой «ЗАКАЧКА...» (запись отряда целиком,
## slot_index = -1) и из roster_editor.gd кликом по занятой ячейке формирования
## (slot_index >= 0 — номер ячейки entry["units"]). Работает с КОПИЕЙ закачки:
## «ГОТОВО» пишет её в запись ArmyRoster (запись отряда — entry["loadout"],
## ячейка формирования — ARMY_ROSTER.set_formation_unit_loadout), только если
## новая цена стороны не выходит за лимит (иначе сообщение, изменения не
## сохраняются). Esc — закрыть без сохранения. Кнопка удаления: в ячейке —
## «УБРАТЬ ИЗ ЯЧЕЙКИ» (ARMY_ROSTER.clear_formation_unit), у отряда —
## «УДАЛИТЬ ОТРЯД».
##
## Слоты — из data/roster_slots.json (RosterLoadout.slots_for):
##   • ОСНОВНОЕ ОРУЖИЕ — primary_pool;
##   • СУБ-СЛОТ — underbarrel_by_primary[primary] («— нет —» — пусто);
##   • СПЕЦОРУЖИЕ — special_count слотов из special_pool (дубликаты разрешены);
##     подпись строки — «Слот N» и carrier_role выбранного оружия (если поле есть).
## Цена и счётчик стороны считаются RosterLoadout.cost / ArmyRoster.total_cost.

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const ROSTER_COST := preload("res://scripts/data/roster_cost.gd")

signal saved
signal removed

## Заполняются вызывающим до add_child (см. roster_setup.gd, roster_editor.gd).
var side: int = 0
var entry_index: int = -1
## Номер ячейки формирования (entry["units"]); -1 — запись отряда целиком.
var slot_index: int = -1
var weapons: Dictionary = {}
var squad_title: String = ""

var _base_id := ""
var _loadout: Dictionary = {}
var _original_price := 0

var _primary_option: OptionButton = null
var _underbarrel_option: OptionButton = null
var _special_options: Array[OptionButton] = []
## Label строк слотов спецоружия: подпись обновляется с carrier_role оружия.
var _special_labels: Array[Label] = []
var _primary_ids: Array[String] = []
var _underbarrel_ids: Array[String] = []
var _special_ids: Array = []
var _price_label: Label = null
var _spent_label: Label = null
var _message_label: Label = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if weapons.is_empty():
		weapons = DataLoader.load_weapons()
	var entries := ARMY_ROSTER.entries(side)
	if entry_index < 0 or entry_index >= entries.size():
		queue_free()
		return
	var entry: Dictionary = entries[entry_index]
	var loadout: Dictionary = {}
	if slot_index >= 0:
		# Ячейка формирования: отряд — entry["units"][slot_index], закачка —
		# ARMY_ROSTER.formation_unit_loadout; пустой id — закрыться.
		var raw_units: Variant = entry.get("units", [])
		if typeof(raw_units) != TYPE_ARRAY or slot_index >= (raw_units as Array).size():
			queue_free()
			return
		_base_id = str((raw_units as Array)[slot_index])
		if _base_id.is_empty():
			queue_free()
			return
		var raw_cell_loadout: Variant = ARMY_ROSTER.formation_unit_loadout(entry, slot_index)
		loadout = raw_cell_loadout if typeof(raw_cell_loadout) == TYPE_DICTIONARY else {}
	else:
		_base_id = str(entry.get("base_id", ""))
		if _base_id.is_empty():
			queue_free()
			return
		var raw_loadout: Variant = entry.get("loadout", {})
		loadout = raw_loadout if typeof(raw_loadout) == TYPE_DICTIONARY else {}
	if squad_title.is_empty():
		squad_title = _base_id
	_loadout = ROSTER_LOADOUT.sanitize(loadout, _base_id)
	_original_price = ROSTER_LOADOUT.cost(_loadout, ARMY_ROSTER._base_def(_base_id), weapons)
	_build_ui()
	UISkin.decorate(self)
	_refresh_primary_options()
	_refresh_underbarrel_options()
	_refresh_special_options()
	_refresh_totals()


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
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(680, 520)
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
	header.text = "ЗАКАЧКА ОТРЯДА"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 24)
	box.add_child(header)

	var squad_label := Label.new()
	squad_label.name = "SquadLabel"
	squad_label.text = squad_title
	squad_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(squad_label)

	_primary_option = OptionButton.new()
	_primary_option.name = "PrimaryOption"
	_primary_option.item_selected.connect(_on_primary_selected)
	box.add_child(_make_row("ОСНОВНОЕ ОРУЖИЕ", _primary_option))

	_underbarrel_option = OptionButton.new()
	_underbarrel_option.name = "UnderbarrelOption"
	_underbarrel_option.item_selected.connect(_on_underbarrel_selected)
	box.add_child(_make_row("СУБ-СЛОТ", _underbarrel_option))

	var special_label := Label.new()
	special_label.name = "SpecialLabel"
	special_label.text = "СПЕЦОРУЖИЕ"
	box.add_child(special_label)

	var special_count := _special_count()
	for slot in range(special_count):
		var option := OptionButton.new()
		option.name = "SpecialOption%d" % slot
		option.item_selected.connect(_on_special_selected.bind(slot))
		_special_options.append(option)
		_special_ids.append([])
		var row := _make_row("Слот %d" % (slot + 1), option)
		# Первый ребёнок строки — Label подписи слота (см. _make_row).
		_special_labels.append(row.get_child(0) as Label)
		box.add_child(row)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	_price_label = Label.new()
	_price_label.name = "PriceLabel"
	box.add_child(_price_label)

	_spent_label = Label.new()
	_spent_label.name = "SpentLabel"
	box.add_child(_spent_label)

	_message_label = Label.new()
	_message_label.name = "MessageLabel"
	_message_label.visible = false
	_message_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
	box.add_child(_message_label)

	var buttons := HBoxContainer.new()
	buttons.name = "ButtonsRow"
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	var remove_button := Button.new()
	remove_button.name = "RemoveButton"
	remove_button.text = "УБРАТЬ ИЗ ЯЧЕЙКИ" if slot_index >= 0 else "УДАЛИТЬ ОТРЯД"
	remove_button.pressed.connect(_on_remove_pressed)
	buttons.add_child(remove_button)
	var done_button := Button.new()
	done_button.name = "DoneButton"
	done_button.text = "ГОТОВО"
	done_button.pressed.connect(_on_done_pressed)
	buttons.add_child(done_button)
	box.add_child(buttons)


func _make_row(text: String, option: OptionButton) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(220, 0)
	row.add_child(label)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(option)
	return row


# ==========================================================================
# СЛОТЫ
# ==========================================================================

func _refresh_primary_options() -> void:
	_primary_ids.clear()
	_primary_option.clear()
	var slots := ROSTER_LOADOUT.slots_for(_base_id)
	var pool := _string_list(slots.get("primary_pool", []))
	for weapon_id in pool:
		_primary_ids.append(weapon_id)
		_primary_option.add_item(_weapon_label(weapon_id))
	_select_option(_primary_option, _primary_ids, str(_loadout.get("primary", "")))


func _refresh_underbarrel_options() -> void:
	_underbarrel_ids.clear()
	_underbarrel_option.clear()
	_underbarrel_option.add_item("— нет —")
	_underbarrel_ids.append("")
	var primary := str(_loadout.get("primary", ""))
	for weapon_id in _underbarrel_pool(primary):
		_underbarrel_ids.append(weapon_id)
		_underbarrel_option.add_item(_weapon_label(weapon_id))
	_select_option(_underbarrel_option, _underbarrel_ids, str(_loadout.get("underbarrel", "")))


func _refresh_special_options() -> void:
	var slots := ROSTER_LOADOUT.slots_for(_base_id)
	var pool := _string_list(slots.get("special_pool", []))
	var special: Variant = _loadout.get("special", [])
	for slot in range(_special_options.size()):
		var option: OptionButton = _special_options[slot]
		var ids: Array[String] = [""]
		option.clear()
		option.add_item("— пусто —")
		for weapon_id in pool:
			ids.append(weapon_id)
			option.add_item(_weapon_label(weapon_id))
		_special_ids[slot] = ids
		var current := ""
		if typeof(special) == TYPE_ARRAY and slot < (special as Array).size():
			current = str((special as Array)[slot])
		_select_option(option, ids, current)
		# Подпись «Слот N — <carrier_role>» для реально выбранного пункта.
		var selected: int = option.selected
		var selected_id := ""
		if selected >= 0 and selected < ids.size():
			selected_id = ids[selected]
		_update_special_label(slot, selected_id)


## Подпись строки слота спецоружия: «Слот N» и carrier_role выбранного оружия
## из weapons (нет поля или оно пустое — без суффикса).
func _update_special_label(slot: int, weapon_id: String) -> void:
	if slot < 0 or slot >= _special_labels.size():
		return
	var text := "Слот %d" % (slot + 1)
	if not weapon_id.is_empty():
		var card: Variant = weapons.get(weapon_id, {})
		if typeof(card) == TYPE_DICTIONARY:
			var carrier_role := str((card as Dictionary).get("carrier_role", ""))
			if not carrier_role.is_empty():
				text = "%s — %s" % [text, carrier_role]
	_special_labels[slot].text = text


## Выбрать в OptionButton пункт, чей id == current (0 — «— нет —» / первый).
func _select_option(option: OptionButton, ids: Array[String], current: String) -> void:
	var selected := 0
	for index in range(ids.size()):
		if ids[index] == current:
			selected = index
			break
	option.select(selected)


func _on_primary_selected(index: int) -> void:
	if index < 0 or index >= _primary_ids.size():
		return
	_loadout = ROSTER_LOADOUT.set_primary(_loadout, _base_id, _primary_ids[index])
	_refresh_underbarrel_options()
	_refresh_totals()


func _on_underbarrel_selected(index: int) -> void:
	if index < 0 or index >= _underbarrel_ids.size():
		return
	_loadout = ROSTER_LOADOUT.set_underbarrel(_loadout, _base_id, _underbarrel_ids[index])
	_refresh_totals()


## item_index — пункт OptionButton; slot — номер слота спецоружия (bind).
func _on_special_selected(item_index: int, slot: int) -> void:
	if slot < 0 or slot >= _special_ids.size():
		return
	var ids: Array[String] = _special_ids[slot]
	if item_index < 0 or item_index >= ids.size():
		return
	_loadout = ROSTER_LOADOUT.set_special(_loadout, _base_id, slot, ids[item_index])
	# Подпись слота — с ролью носителя выбранного оружия.
	_update_special_label(slot, ids[item_index])
	_refresh_totals()


# ==========================================================================
# ЦЕНА И СОХРАНЕНИЕ
# ==========================================================================

func _refresh_totals() -> void:
	_message_label.visible = false
	_price_label.text = "Цена отряда: %d" % _current_price()
	_spent_label.text = "Потрачено / лимит: %d / %d" % [_side_total(), ARMY_ROSTER.limit]


func _current_price() -> int:
	return ROSTER_LOADOUT.cost(_loadout, ARMY_ROSTER._base_def(_base_id), weapons)


## Цена стороны с учётом новой закачки вместо старой.
func _side_total() -> int:
	return ARMY_ROSTER.total_cost(side, weapons) - _original_price + _current_price()


## Кнопка удаления: в ячейке формирования — «УБРАТЬ ИЗ ЯЧЕЙКИ»
## (ARMY_ROSTER.clear_formation_unit), у отряда — «УДАЛИТЬ ОТРЯД» (запись
## entry_index стороны side). В обоих случаях removed и закрытие окна (без
## сохранения закачки).
func _on_remove_pressed() -> void:
	var entries := ARMY_ROSTER.entries(side)
	if entry_index < 0 or entry_index >= entries.size():
		queue_free()
		return
	if slot_index >= 0:
		ARMY_ROSTER.clear_formation_unit(entries[entry_index], slot_index)
	else:
		entries.remove_at(entry_index)
	removed.emit()
	queue_free()


func _on_done_pressed() -> void:
	var total := _side_total()
	if total > ARMY_ROSTER.limit:
		_message_label.text = "Лимит превышен: %d / %d — изменения не сохранены" % [
			total, ARMY_ROSTER.limit
		]
		_message_label.visible = true
		return
	var entries := ARMY_ROSTER.entries(side)
	if entry_index < 0 or entry_index >= entries.size():
		queue_free()
		return
	if slot_index >= 0:
		# Ячейка формирования: закачка юнита в ячейку.
		ARMY_ROSTER.set_formation_unit_loadout(entries[entry_index], slot_index, _loadout.duplicate(true))
	else:
		var entry: Dictionary = entries[entry_index]
		entry["loadout"] = _loadout.duplicate(true)
	saved.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

func _special_count() -> int:
	var slots := ROSTER_LOADOUT.slots_for(_base_id)
	return maxi(int(slots.get("special_count", 0)), 0)


## Разрешённые варианты суб-слота для основного оружия primary.
func _underbarrel_pool(primary: String) -> Array[String]:
	var result: Array[String] = []
	var slots := ROSTER_LOADOUT.slots_for(_base_id)
	var by_primary: Variant = slots.get("underbarrel_by_primary", {})
	if typeof(by_primary) != TYPE_DICTIONARY:
		return result
	var allowed: Variant = (by_primary as Dictionary).get(primary, [])
	if typeof(allowed) != TYPE_ARRAY:
		return result
	for weapon_id in allowed:
		result.append(str(weapon_id))
	return result


## Пункт списка: название оружия (без суффикса «(placeholder)») + цена.
func _weapon_label(weapon_id: String) -> String:
	var title := weapon_id
	var card: Variant = weapons.get(weapon_id, {})
	if typeof(card) == TYPE_DICTIONARY:
		title = str((card as Dictionary).get("name", weapon_id))
	title = title.replace(" (placeholder)", "").replace("(placeholder)", "").strip_edges()
	return "%s — %d" % [title, ROSTER_COST.weapon_cost(weapon_id, weapons)]


## Список строк из значения JSON (не-массив — пустой).
func _string_list(raw: Variant) -> Array[String]:
	var result: Array[String] = []
	if typeof(raw) != TYPE_ARRAY:
		return result
	for value in raw:
		result.append(str(value))
	return result
