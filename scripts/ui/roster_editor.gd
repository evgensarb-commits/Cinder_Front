class_name RosterEditor
extends Control
## Полноэкранный редактор одного ростера (открывается из экрана «Армии»).
##
## Ростер — армия ОДНОЙ стороны: сторона и альянс выбраны при создании ростера,
## в редакторе набираются отряды только этой стороны; все записи лежат в
## ARMY_ROSTER.player_entries (side 0), вкладок сторон нет.
##
## Верхняя полоса: «РОСТЕР: <имя>», название стороны и альянса ростера
## («<сторона> · <альянс>»), счётчик «<потрачено> / <лимит> очков» (лимит
## ArmyRoster.limit задаётся при создании ростера и здесь не меняется) и кнопки
## [СОХРАНИТЬ] [НАЗАД].
##
## Ниже — строки разделов (SECTIONS), растянутые на всю высоту экрана: слева
## название раздела, справа сетка плиток (GridContainer SectionCells,
## TILES_PER_ROW колонок). Плитка — Button в ячейке-держателе (_wrap_tile),
## занимает 78 % её ширины и высоты и стоит по центру: занятая показывает
## отряд (два Label: название, цена), нажатие открывает окно закачки
## (roster_loadout_window.gd). Плитка записи формирования показывает название
## формирования и его стоимость (entry.cost) и окно закачки отряда не открывает.
## Пустая — крупный ярко-зелёный «+» с рамкой 2 px, нажатие открывает
## полноэкранное окно выбора формирования (formation_picker.gd), затем
## конструктор схемы (formation_builder.gd); «ПОДТВЕРДИТЬ» конструктора
## добавляет запись формирования в ростер. В строке всегда целое число рядов по
## TILES_PER_ROW плиток: отряды/формирования раздела
## (ARMY_ROSTER.entries(0)) + «+», чтобы последний ряд был заполнен целиком
## (total = ceil((count + 1) / TILES_PER_ROW) * TILES_PER_ROW). Клик ЛКМ по
## любому месту строки раздела (вне кнопок-плиток) открывает тот же выбор
## формирования: у кнопок-плиток mouse_filter = STOP, поэтому событие доходит до
## панели строки только если клик не съела кнопка. В обычном режиме все семь
## строк делят высоту экрана поровну (SIZE_EXPAND_FILL).
## Раздел без формирований в data/formations.json — строка та же, с плитками
## «+»; нажатие на «+» ничего не делает (_on_add_pressed выходит при пустом
## списке формирований раздела). unit_picker.gd остаётся в проекте, но в этом
## потоке не открывается.
##
## Фон экрана — непрозрачный процедурный шейдер (UISkin.add_roster_background):
## он закрывает экран «Армии» под редактором целиком. Уголки рамок ui_corner.gd
## этому экрану не нужны: self и все PanelContainer помечаются meta "no_corners"
## до UISkin.decorate() (ui_skin.gd пропускает такие панели). Строки разделов и
## ячейки-кнопки лежат на полупрозрачных тёмных подложках, чтобы читаться
## поверх зелёного фона.
##
## _refresh_grid() — единственная отрисовка строк: очищает и строит их заново
## (вызывается при подтверждении/отмене формирования, сохранении, удалении
## отряда и в _ready).
##
## «СОХРАНИТЬ» пишет ArmyRoster в файл (RosterStorage.save) и шлёт сигнал saved.
## «НАЗАД» / Esc закрывают на один шаг: окно закачки, затем окно выбора
## формирования/конструктор, затем сам редактор (без сохранения файла;
## изменения в ArmyRoster остаются). Имя ростера задаёт вызывающий до add_child:
## set("roster_name", имя).

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const ROSTER_STORAGE := preload("res://scripts/world/roster_storage.gd")
const LOADOUT_WINDOW_SCRIPT := preload("res://scripts/ui/roster_loadout_window.gd")
const FORMATION_PICKER := preload("res://scripts/ui/formation_picker.gd")
const FORMATION_BUILDER := preload("res://scripts/ui/formation_builder.gd")
## Названия стороны и альянса ростера (static side_title / alliance_title).
const ROSTER_CREATE_DIALOG := preload("res://scripts/ui/roster_create_dialog.gd")
const SCREEN_ANIM := preload("res://scripts/ui/screen_anim.gd")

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
## Размер прямоугольника отряда/«+» и ширина подписи раздела.
const CELL_SIZE := Vector2(120, 72)
## Плиток в строке раздела и отношение сторон плитки (высота / ширина).
const TILES_PER_ROW := 8
const TILE_RATIO := 0.75
## Зазор между ячейками в строке раздела и размер шрифта в ячейках.
const CELL_GAP := 12
const CELL_FONT_SIZE := 9
## «+» заметнее ячеек отрядов: крупный шрифт и ярко-зелёный цвет.
const ADD_FONT_SIZE := 28
const ADD_FONT_COLOR := Color(0.6, 1.0, 0.7)
const SECTION_LABEL_WIDTH := 150
## Анимация входа в выбор отряда: строка раздела начинает выше рабочей высоты
## (_picking_row_height() + ANIM_ROW_START_EXTRA) и сжимается до неё за
## ANIM_ROW_TIME, пока панель выбора проявляется за ANIM_PANEL_TIME.
const ANIM_ROW_START_EXTRA := 140.0
const ANIM_ROW_TIME := 0.3
const ANIM_PANEL_TIME := 0.25
## Полупрозрачные тёмные подложки ячеек-кнопок и строк поверх зелёного фона.
const CELL_BG := Color(0.0, 0.05, 0.02, 0.72)
const CELL_BG_HOVER := Color(0.06, 0.16, 0.09, 0.82)
const CELL_BORDER := Color(0.4, 1.0, 0.6, 1.0)
const CELL_BG_DISABLED := Color(0.0, 0.03, 0.015, 0.5)
const CELL_BORDER_DISABLED := Color(0.2, 0.5, 0.3, 1.0)
const ROW_BG := Color(0.0, 0.04, 0.018, 0.55)
const ROW_BORDER := Color(0.4, 1.0, 0.6, 0.35)

signal saved

## Имя ростера (задаётся вызывающим до add_child).
var roster_name: String = ""

var _weapons: Dictionary = {}
var _loadout_window: Node = null
## Открытое полноэкранное окно выбора формирования или конструктор схемы
## (formation_picker.gd / formation_builder.gd); null — закрыто.
var _picker: Node = null
## Устаревший слот встроенной панели unit_picker (в потоке формирований не
## используется; оставлен для совместимости старого кода).
var _picker_slot: Control = null
## Код раздела, строки которого только и показываются ("" — все разделы).
## Устаревший режим встроенной панели unit_picker; в потоке формирований пусто.
var _collapsed_section: String = ""
## Идёт анимация закрытия экрана (повторно не запускать, Esc не обрабатывать).
var _closing: bool = false
## Следующая _refresh_grid() в режиме выбора должна анимировать высоту строки
## (ставится в _on_add_pressed, сбрасывается после запуска анимации).
var _row_anim_pending: bool = false

var _points_label: Label = null
var _rows_box: VBoxContainer = null
## Кнопки строк по разделам (в порядке SECTIONS): Array[Array[Button]].
var _grid_buttons: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Ростер загружается до построения интерфейса (лимит и сторона ростера).
	if not roster_name.is_empty():
		ROSTER_STORAGE.load_into(roster_name)
	_weapons = DataLoader.load_weapons()
	_build_ui()
	UISkin.decorate(self)
	_refresh_grid()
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

func _build_ui() -> void:
	# Уголки рамок (ui_corner.gd) этому экрану не нужны: корень и все его
	# PanelContainer помечаются до UISkin.decorate() — _decorate_panel пропустит их.
	set_meta("no_corners", true)

	# Фон: непрозрачный процедурный шейдер (UISkin.add_roster_background) вместо
	# прежнего полупрозрачного Dim — закрывает экран «Армии» под редактором
	# целиком. Отдельный держатель: фон первым ребёнком, под всей разметкой.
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

	box.add_child(_build_top_bar())

	# Строки разделов — без ScrollContainer: в обычном режиме делят всю оставшуюся
	# высоту экрана (каждая строка получает SIZE_EXPAND_FILL в _refresh_grid()).
	_rows_box = VBoxContainer.new()
	_rows_box.name = "RowsBox"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 8)
	box.add_child(_rows_box)

	# Слот встроенной панели выбора отряда: под строками разделов, показывается
	# только в режиме выбора (_collapsed_section не пусто).
	_picker_slot = Control.new()
	_picker_slot.name = "PickerSlot"
	_picker_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picker_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picker_slot.clip_contents = true
	_picker_slot.visible = false
	box.add_child(_picker_slot)


## Верхняя полоса: заголовок, сторона и альянс ростера, счётчик очков,
## [СОХРАНИТЬ] [НАЗАД]. Подложка — тёмная полупрозрачная панель без уголков.
func _build_top_bar() -> PanelContainer:
	var row := HBoxContainer.new()
	row.name = "TopBar"
	row.add_theme_constant_override("separation", 12)

	var title := Label.new()
	title.name = "HeaderLabel"
	title.text = "РОСТЕР: %s" % roster_name
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	row.add_child(title)

	# Вместо вкладок сторон — сторона и альянс самого ростера.
	var identity := Label.new()
	identity.name = "IdentityLabel"
	identity.text = "%s · %s" % [
		_roster_side_title(),
		ROSTER_CREATE_DIALOG.alliance_title(ARMY_ROSTER.roster_alliance),
	]
	identity.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(identity)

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

	var panel := PanelContainer.new()
	panel.name = "TopBarPanel"
	panel.set_meta("no_corners", true)
	panel.add_theme_stylebox_override("panel", _panel_style())
	panel.add_child(row)
	return panel


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_stylebox_override("normal", _cell_style(CELL_BG, CELL_BORDER))
	button.add_theme_stylebox_override("hover", _cell_style(CELL_BG_HOVER, CELL_BORDER))
	button.add_theme_stylebox_override("pressed", _cell_style(CELL_BG_HOVER, CELL_BORDER))
	button.add_theme_stylebox_override("disabled", _cell_style(CELL_BG_DISABLED, CELL_BORDER_DISABLED))
	return button


## Стиль ячейки-кнопки: полупрозрачная тёмная подложка и рамка thickness px.
func _cell_style(bg: Color, border: Color, thickness: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(thickness)
	style.set_corner_radius_all(0)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


## Подложка строки раздела и верхней полосы поверх зелёного фона.
func _panel_style() -> StyleBoxFlat:
	var style := _cell_style(ROW_BG, ROW_BORDER)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style


## Плитка строки раздела: кладётся в держатель ячейки (_wrap_tile), где
## занимает 78 % её ширины и высоты (минимум 120×72 не задаётся — восемь
## ячеек делят строку поровну).
func _make_cell(text: String) -> Button:
	var button := _make_button(text)
	# Кнопка-плитка сама съедает клик: он не доходит до панели строки раздела
	# (иначе клик по занятой плитке открыл бы ещё и окно выбора отряда).
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.custom_minimum_size = Vector2(0, 0)
	button.add_theme_font_size_override("font_size", CELL_FONT_SIZE)
	return button


## Занятый прямоугольник: Button без текста, внутри VBoxContainer с двумя
## Label (название отряда, цена) на всю кнопку; мышь ловит только кнопка.
func _make_squad_cell(title: String, price: int) -> Button:
	var button := _make_cell("")
	button.tooltip_text = "%s — %d очк." % [title, price]
	var box := VBoxContainer.new()
	box.name = "CellText"
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(box)

	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = title
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", CELL_FONT_SIZE)
	box.add_child(name_label)

	var price_label := Label.new()
	price_label.name = "PriceLabel"
	price_label.text = "%d очк." % price
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	price_label.clip_text = true
	price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price_label.add_theme_font_size_override("font_size", CELL_FONT_SIZE)
	box.add_child(price_label)
	return button


## Обернуть плитку в ячейку-держатель: держатель растягивается на всю ячейку
## сетки, а плитка занимает 78 % его ширины и высоты и стоит по центру
## (якоря 0.11…0.89, смещения 0). Возвращает держатель для cells.add_child.
func _wrap_tile(tile: Button) -> Control:
	var holder := Control.new()
	holder.name = "TileHolder"
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.anchor_left = 0.11
	tile.anchor_top = 0.11
	tile.anchor_right = 0.89
	tile.anchor_bottom = 0.89
	tile.offset_left = 0
	tile.offset_top = 0
	tile.offset_right = 0
	tile.offset_bottom = 0
	holder.add_child(tile)
	return holder


# ==========================================================================
# ОТРИСОВКА СТРОК
# ==========================================================================

## Высота строки раздела в режиме выбора: 1/9 высоты видимой области экрана,
## но не меньше 64 px.
func _picking_row_height() -> float:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	return maxf(vp.y / 9.0, 64.0)


## Единственная отрисовка: очищает строки и строит их заново для стороны ростера.
func _refresh_grid() -> void:
	if _rows_box == null or not is_instance_valid(_rows_box):
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_grid_buttons.clear()
	_refresh_points()
	# Режим выбора: в сетке одна строка раздела высотой 1/9 экрана, под ней —
	# панель выбора отряда (_picker_slot). Обычный режим: строки делят всю высоту.
	var picking: bool = not _collapsed_section.is_empty()
	if picking:
		_rows_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	else:
		_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if _picker_slot != null:
			_picker_slot.visible = false
	for section in SECTIONS:
		var section_code := str(section[0])
		if picking and section_code != _collapsed_section:
			# Пока открыта панель выбора юнита, другие строки скрыты.
			continue
		var section_title := str(section[1])

		var row := HBoxContainer.new()
		row.name = "SectionRow_%s" % section_code
		row.add_theme_constant_override("separation", 10)
		# Строка и подпись — только отображение: клик по ним должен дойти до
		# панели строки (клик открывает панель выбора отряда).
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE

		# Тёмная полупрозрачная подложка строки; панель без уголков. В обычном
		# режиме строка растягивается на свою долю высоты экрана — все равны.
		# Клик ЛКМ по любому месту панели (вне кнопок-ячеек) — выбор отряда.
		var row_panel := PanelContainer.new()
		row_panel.name = "SectionPanel_%s" % section_code
		row_panel.set_meta("no_corners", true)
		if picking:
			# В режиме выбора строка — 1/9 высоты экрана; под ней панель выбора.
			row_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			if _row_anim_pending:
				row_panel.custom_minimum_size = Vector2(0, _picking_row_height() + ANIM_ROW_START_EXTRA)
			else:
				row_panel.custom_minimum_size = Vector2(0, _picking_row_height())
		else:
			row_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		row_panel.add_theme_stylebox_override("panel", _panel_style())
		row_panel.gui_input.connect(_on_section_row_input.bind(section_code))
		row_panel.add_child(row)
		_rows_box.add_child(row_panel)
		if _row_anim_pending:
			_row_anim_pending = false
			var t: Tween = row_panel.create_tween()
			t.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			t.tween_property(row_panel, "custom_minimum_size:y", _picking_row_height(), ANIM_ROW_TIME)

		var label := Label.new()
		label.name = "SectionLabel"
		label.text = section_title
		label.custom_minimum_size = Vector2(SECTION_LABEL_WIDTH, 0)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(label)

		var section_buttons: Array = []
		# Сетка плиток на всю ширину строки: TILES_PER_ROW колонок, ячейки-держатели
		# делят ширину поровну и растягиваются на высоту ряда, плитка внутри — 78 %.
		var cells := GridContainer.new()
		cells.name = "SectionCells"
		cells.columns = TILES_PER_ROW
		cells.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cells.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_theme_constant_override("h_separation", CELL_GAP)
		cells.add_theme_constant_override("v_separation", CELL_GAP)
		row.add_child(cells)
		var entry_indices: Array = _section_entry_indices(section_code)
		for entry_index in entry_indices:
			var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
			var entry: Dictionary = entries[entry_index]
			var base_id: String = ""
			if "base_id" in entry:
				base_id = str(entry["base_id"])
			var formation_entry: bool = _is_formation_entry(entry)
			var cell_title: String = _squad_title(base_id)
			var price: int = 0
			if formation_entry == true:
				cell_title = FORMATION_PICKER.formation_title(base_id)
				if "cost" in entry:
					price = int(entry["cost"])
			else:
				var loadout: Dictionary = {}
				if "loadout" in entry:
					var raw_loadout: Variant = entry["loadout"]
					if typeof(raw_loadout) == TYPE_DICTIONARY:
						loadout = raw_loadout
				price = ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
			var cell: Button = _make_squad_cell(cell_title, price)
			cell.name = "SquadCell%d" % entry_index
			if formation_entry == false:
				cell.pressed.connect(_open_loadout.bind(entry_index))
			cells.add_child(_wrap_tile(cell))
			section_buttons.append(cell)
		# Пустые плитки — «+»: всего в строке целое число рядов по TILES_PER_ROW
		# плиток, последний ряд заполняется целиком (+1 — хотя бы одна «+»).
		var tile_count: int = entry_indices.size()
		var total_tiles: int = int(ceil(float(tile_count + 1) / float(TILES_PER_ROW))) * TILES_PER_ROW
		for add_index in range(total_tiles - tile_count):
			var add_cell := _make_cell("+")
			add_cell.name = "AddCell%d" % add_index
			add_cell.tooltip_text = "Добавить отряд"
			# «+» заметнее плиток отрядов: крупный ярко-зелёный и рамка 2 px.
			add_cell.add_theme_font_size_override("font_size", ADD_FONT_SIZE)
			add_cell.add_theme_color_override("font_color", ADD_FONT_COLOR)
			add_cell.add_theme_color_override("font_hover_color", ADD_FONT_COLOR)
			add_cell.add_theme_color_override("font_pressed_color", ADD_FONT_COLOR)
			add_cell.add_theme_stylebox_override("normal", _cell_style(CELL_BG, CELL_BORDER, 2))
			add_cell.add_theme_stylebox_override("hover", _cell_style(CELL_BG_HOVER, CELL_BORDER, 2))
			add_cell.add_theme_stylebox_override("pressed", _cell_style(CELL_BG_HOVER, CELL_BORDER, 2))
			# Кнопка не disabled (плюс виден ярко): в разделе без формирований
			# _on_add_pressed сам ничего не делает — списков формирований нет.
			add_cell.disabled = false
			add_cell.pressed.connect(_on_add_pressed.bind(section_code))
			cells.add_child(_wrap_tile(add_cell))
			section_buttons.append(add_cell)
		_grid_buttons.append(section_buttons)


func _refresh_points() -> void:
	_points_label.text = "%d / %d очков" % [ARMY_ROSTER.total_cost(0, _weapons), ARMY_ROSTER.limit]


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

## Клик ЛКМ по строке раздела (вне кнопок-ячеек): то же, что «+» — выбор
## формирования. Кнопки-ячейки с mouse_filter = STOP съедают свой клик, поэтому
## сюда он не доходит. accept_event() — чтобы событие не обработалось дважды.
func _on_section_row_input(event: InputEvent, section_code: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index != MOUSE_BUTTON_LEFT or not mouse.pressed:
		return
	accept_event()
	_on_add_pressed(section_code)


## Нажатие на «+» или клик по строке: открыть полноэкранное окно выбора
## формирования раздела. Раздел без формирований — ничего не делать.
func _on_add_pressed(section_code: String) -> void:
	if _picker != null and is_instance_valid(_picker):
		return
	var formations: Array = FORMATION_PICKER.formations_for_section(section_code)
	if formations.size() == 0:
		return
	var picker: Node = FORMATION_PICKER.new()
	picker.set("section_code", section_code)
	picker.set("section_title", _section_title(section_code))
	picker.connect("formation_chosen", _on_formation_chosen)
	picker.connect("cancelled", _on_picker_cancelled)
	picker.tree_exited.connect(_on_picker_closed.bind(picker))
	_picker = picker
	add_child(picker)


## Выбрано формирование: закрыть пикер и открыть конструктор схемы.
func _on_formation_chosen(formation_id: String) -> void:
	var old_picker: Node = _picker
	if old_picker != null and is_instance_valid(old_picker):
		old_picker.queue_free()
	_open_formation_builder(formation_id)


## Открыть конструктор схемы выбранного формирования.
func _open_formation_builder(formation_id: String) -> void:
	var builder: Node = FORMATION_BUILDER.new()
	builder.set("formation_id", formation_id)
	builder.connect("confirmed", _on_formation_confirmed)
	builder.connect("cancelled", _on_picker_cancelled)
	builder.tree_exited.connect(_on_picker_closed.bind(builder))
	_picker = builder
	add_child(builder)


## Конструктор подтверждён: добавить формирование в ростер стороны со слотами,
## транспортом и стоимостью. Сетка обновится по tree_exited конструктора.
func _on_formation_confirmed(formation_id: String, slots: Dictionary, transport_id: String, total_cost: int) -> void:
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	entries.append({
		"base_id": formation_id,
		"loadout": {},
		"formation": true,
		"slots": slots,
		"transport": transport_id,
		"cost": total_cost,
	})


## Окно выбора или конструктор отменено: освободить его (очистку и обновление
## сетки выполнит _on_picker_closed по tree_exited).
func _on_picker_cancelled() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()


## Прежний путь встроенной панели unit_picker: добавить отряд в ростер стороны со
## штатной закачкой. В потоке формирований не используется.
func _on_unit_picked(base_id: String) -> void:
	var entries := ARMY_ROSTER.entries(0)
	entries.append({
		"base_id": base_id,
		"loadout": ROSTER_LOADOUT.default_loadout(base_id),
	})
	_collapsed_section = ""
	_refresh_grid()


## Окно выбора/конструктор закрыто: освободить устаревший слот, снять ссылку и
## обновить сетку. picker — узел, чьё tree_exited пришло (закрытие старого окна
## не должно сбрасывать уже открытое следующее).
func _on_picker_closed(picker: Node = null) -> void:
	if picker != null and _picker != picker:
		return
	for child in _picker_slot.get_children():
		child.queue_free()
	_picker_slot.visible = false
	_picker = null
	_collapsed_section = ""
	_refresh_grid()


## Закрыть окно выбора/конструктор (шаг «НАЗАД» / Esc): освободить его; очистку
## слота и обновление сетки выполнит _on_picker_closed по tree_exited (или
## сразу, если окна уже нет).
func _close_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	else:
		_on_picker_closed()


## Нажатие на занятый прямоугольник: окно закачки этого отряда.
func _open_loadout(entry_index: int) -> void:
	var entries := ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	var base_id := str(entries[entry_index].get("base_id", ""))
	var window: Node = LOADOUT_WINDOW_SCRIPT.new()
	window.set("side", 0)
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


## «НАЗАД» / Esc: закрыть на один шаг — окно закачки, затем окно выбора
## формирования/конструктор, затем сам редактор (без сохранения файла).
func _on_back_pressed() -> void:
	if _closing:
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		_loadout_window.queue_free()
		_loadout_window = null
		return
	if _picker != null and is_instance_valid(_picker):
		_close_picker()
		return
	_play_close()


func _unhandled_input(event: InputEvent) -> void:
	if _closing:
		return
	if not event.is_action_pressed("ui_cancel"):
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


## Название раздела по коду из SECTIONS (неизвестный код — сам код).
func _section_title(section_code: String) -> String:
	for section in SECTIONS:
		if str(section[0]) == section_code:
			return str(section[1])
	return section_code


## Отряды, которые ростер может взять в раздел: единственный доступный отряд
## стороны ростера (_side_squad_id), если его unit_kind совпадает с кодом
## раздела. Иначе — пустой список.
func _section_candidates(section_code: String) -> Array[String]:
	var result: Array[String] = []
	var base_id := _side_squad_id()
	if not base_id.is_empty() and _squad_kind(base_id) == section_code:
		result.append(base_id)
	return result


## Доступен ли раздел ростеру: у стороны ростера есть отряд
## (_side_squad_id != "") и его unit_kind совпадает с кодом раздела.
func _section_available(section_code: String) -> bool:
	var base_id := _side_squad_id()
	if base_id.is_empty():
		return false
	return _squad_kind(base_id) == section_code


## Запись ростера — сформированное подразделение ("formation": true).
func _is_formation_entry(entry: Dictionary) -> bool:
	if "formation" in entry:
		return bool(entry["formation"])
	return false


## Индексы отрядов и формирований ростера (ARMY_ROSTER.entries(0)),
## относящихся к разделу.
func _section_entry_indices(section_code: String) -> Array:
	var result: Array = []
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	for index in range(entries.size()):
		var entry: Dictionary = entries[index]
		var base_id: String = ""
		if "base_id" in entry:
			base_id = str(entry["base_id"])
		if _is_formation_entry(entry) == true:
			if FORMATION_PICKER.formation_section(base_id) == section_code:
				result.append(index)
		elif _squad_kind(base_id) == section_code:
			result.append(index)
	return result


## Можно ли добавить отряд стороны: у стороны есть доступный отряд и
## total_cost стороны + цена нового <= limit. Для сторон без отрядов — нельзя.
func _can_add_squad() -> bool:
	var base_id := _side_squad_id()
	if base_id.is_empty():
		return false
	var loadout := ROSTER_LOADOUT.default_loadout(base_id)
	var price := ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
	return ARMY_ROSTER.total_cost(0, _weapons) + price <= ARMY_ROSTER.limit


## Название стороны ростера (альянс и код стороны — из ArmyRoster).
func _roster_side_title() -> String:
	return ROSTER_CREATE_DIALOG.side_title(ARMY_ROSTER.roster_alliance, ARMY_ROSTER.roster_side)


## Доступный отряд стороны ростера (ARMY_ROSTER.roster_side: nsr/nsr_joint →
## НСР, propatria/allies_joint → Пропатрия, иначе отрядов нет).
## "" — у стороны ростера нет доступных отрядов.
func _side_squad_id() -> String:
	if ARMY_ROSTER.roster_side == "nsr" or ARMY_ROSTER.roster_side == "nsr_joint":
		return "squad_nsr_rifle"
	if ARMY_ROSTER.roster_side == "propatria" or ARMY_ROSTER.roster_side == "allies_joint":
		return "propatria_rifle_squad"
	return ""
