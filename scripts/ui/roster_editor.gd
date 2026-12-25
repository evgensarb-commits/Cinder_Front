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
## (roster_loadout_window.gd). Запись формирования («formation»: true) показана
## сложенной карточкой (_make_formation_card): StackArt (стопка рамок с
## тактическим символом) и два Label — название и немецкое название; окно
## закачки отряда она не открывает. Пустая плитка — крупный ярко-зелёный «+» с
## рамкой 2 px: нажатие открывает полноэкранное окно выбора формирования
## (formation_picker.gd), «ВЫБРАТЬ» которого сразу добавляет запись
## формирования с пустыми ячейками (unit_slots) в ростер. Клик по сложенной
## карточке открывает ЭКРАН ФОРМИРОВАНИЯ (режим с пикером, _collapsed_section !=
## ""): заголовок строки — название формирования (с номером «№N», если в
## ростере несколько формирований с тем же base_id), плитки — ТОЛЬКО ячейки
## юнитов (карточки формирования на экране нет), после ячеек — кнопка «УДАЛИТЬ
## ФОРМИРОВАНИЕ». Пустая ячейка — «+», занятая — название юнита без цены; клик
## по любой ячейке (в том числе занятой) закрывает текущий пикер и открывает
## unit_picker.gd в слоте _picker_slot для этой ячейки; окно закачки по клику не
## открывается (его открывает кнопка «ЗАКАЧКА...» пикера). В пикер юнита
## попадают только кандидаты, прошедшие _unit_allowed (requires_battalions).
## Командирская ячейка формирования (command_slot): пустая показывает «+» и
## звание командира (command_rank), занятая — название юнита и то же звание;
## подсказка обеих — «Командирский юнит: Gruppenführer заменяется на <звание>».
## Вход на экран формирования анимирован: прочие строки разделов уезжают вниз
## за край экрана и гаснут; прочие плитки этой строки гаснут; из карточки вправо
## по очереди выдвигаются ячейки юнитов; сразу после этого пикер открывается
## для первой пустой ячейки (пустых нет — для ячейки 0). После выбора юнита
## пикер сам открывается для следующей пустой ячейки (по кругу; пустых не
## осталось — для той же ячейки): экран формирования сам не закрывается.
## Закрытие пикера (Esc, «ЗАКРЫТЬ», «НАЗАД»): прочие строки возвращаются на
## место снизу, и одновременно запускается свёртывание (_collapse_formation):
## ячейки убираются влево в карточку и гаснут, кнопка «УДАЛИТЬ ФОРМИРОВАНИЕ»
## гаснет, строка перестраивается в обычную, карточка переезжает на своё место
## среди плиток, остальные плитки строки проявляются; ввод блокирован до конца
## обеих анимаций. Если формирования уже нет (удалено) — только возврат строк.
## Промежуточная раскладка «раскрытая строка с карточкой и ячейками, без
## пикера» существует только внутри этой анимации закрытия. В строке всегда
## целое число рядов по TILES_PER_ROW плиток. Для
## лимитированных разделов (ROSTER_LIMITS.is_slotted) — занятые записи
## (ARMY_ROSTER.entries(0)), плитки «+» по числу свободных слотов и пустые
## держатели до конца ряда; при нулевой ёмкости без записей — одна
## заблокированная плитка «+», а в конце строки счётчик «занято/всего» (только в
## обычной строке). Для остальных разделов — записи + «+»
## (total = ceil((count + 1) / TILES_PER_ROW) * TILES_PER_ROW). Клик по строке
## раздела вне плиток ничего не делает. В обычном режиме все семь строк делят
## высоту экрана поровну (SIZE_EXPAND_FILL).
## Раздел без формирований в data/formations.json — строка та же, с плитками
## «+»; нажатие на «+» ничего не делает (_on_add_pressed выходит при пустом
## списке формирований раздела или отсутствии свободных слотов).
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
## отряда/формирования, выборе юнита и в _ready). Флаги _slots_slide_pending,
## _rows_return_pending и _tiles_fade_in_pending говорят следующей отрисовке,
## какую анимацию она готовит (см. их описание).
##
## «СОХРАНИТЬ» пишет ArmyRoster в файл (RosterStorage.save) и шлёт сигнал saved.
## «НАЗАД» / Esc закрывают на один шаг: окно закачки, затем пикер юнита/
## формирования, затем раскрытая строка формирования (анимированное свёртывание
## _collapse_formation), затем сам редактор (без сохранения файла; изменения в
## ArmyRoster остаются). Имя ростера задаёт вызывающий до add_child:
## set("roster_name", имя).

const ARMY_ROSTER := preload("res://scripts/world/army_roster.gd")
const ROSTER_LOADOUT := preload("res://scripts/data/roster_loadout.gd")
const ROSTER_STORAGE := preload("res://scripts/world/roster_storage.gd")
const ROSTER_LIMITS := preload("res://scripts/data/roster_limits.gd")
const LOADOUT_WINDOW_SCRIPT := preload("res://scripts/ui/roster_loadout_window.gd")
const FORMATION_PICKER := preload("res://scripts/ui/formation_picker.gd")
const UNIT_PICKER := preload("res://scripts/ui/unit_picker.gd")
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
## Подсказка заблокированной плитки «+»: основа и усиление не дают слотов.
const NO_SLOTS_TOOLTIP := "Основа и усиление ростера не дают слотов в этот раздел"
const SECTION_LABEL_WIDTH := 150
## Анимация строк и панелей: строка раздела раскрывается/возвращается за
## ANIM_ROW_TIME, ячейки и пикер — за ANIM_PANEL_TIME; задержка i-й ячейки и
## i-й строки — ANIM_SLOT_STAGGER и ANIM_ROW_STAGGER; проявление/гашение плиток
## — ANIM_FADE_TIME, переезд карточки формирования — ANIM_CARD_TIME.
const ANIM_ROW_TIME := 0.3
const ANIM_PANEL_TIME := 0.25
const ANIM_SLOT_STAGGER := 0.05
const ANIM_ROW_STAGGER := 0.02
const ANIM_FADE_TIME := 0.15
const ANIM_CARD_TIME := 0.2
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
## Открытое полноэкранное окно выбора формирования (formation_picker.gd) или
## встроенный пикер юнита в _picker_slot (unit_picker.gd); null — закрыто.
var _picker: Node = null
## Слот встроенного пикера юнита: показывается только в режиме выбора
## (_collapsed_section не пусто).
var _picker_slot: Control = null
## Код раздела, строка которого только и показывается ("" — все разделы).
## Экран формирования: показана одна строка формирования (её высота —
## _picking_row_height() на ряд ячеек), под ней — пикер юнита в _picker_slot.
var _collapsed_section: String = ""
## Индекс раскрытой записи формирования в ARMY_ROSTER.entries(0) (-1 — строки
## разделов обычные: плитки — карточки формирований и отряды). В режиме
## формирования строка показывает ячейки юнитов; в промежуточной раскладке
## закрытия (без пикера) — карточку и ячейки.
var _expanded_formation_index: int = -1
## Идёт анимация закрытия экрана (повторно не запускать, Esc не обрабатывать).
var _closing: bool = false
## Идёт анимация раскрытия/свёртывания формирования (ввод игнорируется).
var _animating: bool = false
## Флаги «следующая _refresh_grid() готовит анимацию»: ячейки выдвигаются из
## карточки (_slide_slots_out); прочие строки возвращаются снизу (_slide_rows_back);
## плитки строки проявляются после свёртывания (кроме карточки формирования).
var _slots_slide_pending: bool = false
var _rows_return_pending: bool = false
var _tiles_fade_in_pending: bool = false
## Откуда въезжает карточка формирования (глобальная позиция до перестроения).
var _card_from := Vector2.INF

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
## Label (название отряда и вторая строка — цена или звание командира) на всю
## кнопку; мышь ловит только кнопка. Цена 0 не выводится — строка цены остаётся
## пустой. note — звание командира командирской ячейки: вторая строка (PriceLabel)
## показывает его в верхнем регистре шрифтом 8 приглушённым зелёным, подсказка —
## «Командирский юнит: Gruppenführer заменяется на <note>».
func _make_squad_cell(title: String, price: int, note: String = "") -> Button:
	var button := _make_cell("")
	var tooltip: String = title
	if note != "":
		tooltip = "Командирский юнит: Gruppenführer заменяется на %s" % note
	elif price != 0:
		tooltip = "%s — %d очк." % [title, price]
	button.tooltip_text = tooltip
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
	price_label.text = ""
	if note != "":
		price_label.text = note.to_upper()
		price_label.add_theme_font_size_override("font_size", 8)
		price_label.add_theme_color_override("font_color", Color(0.6, 0.8, 0.7))
	elif price != 0:
		price_label.text = "%d очк." % price
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	price_label.clip_text = true
	price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if note == "":
		price_label.add_theme_font_size_override("font_size", CELL_FONT_SIZE)
	box.add_child(price_label)
	return button


## Сложенная карточка формирования: Button без текста; внутри VBoxContainer —
## StackArt (стопка рамок с тактическим символом, 30×20) и два Label по центру:
## название формирования (шрифт 9) и немецкое название (шрифт 7, приглушённое),
## длинные строки обрезаются многоточием. Клик по карточке раскрывает строку
## ячеек (connect делает _refresh_grid).
func _make_formation_card(entry: Dictionary) -> Button:
	var base_id: String = ""
	if "base_id" in entry:
		base_id = str(entry["base_id"])
	var title: String = FORMATION_PICKER.formation_title(base_id)
	var subtitle: String = FORMATION_PICKER.formation_subtitle(base_id)
	var button := _make_cell("")
	button.tooltip_text = "%s — %s" % [title, subtitle]
	var row := VBoxContainer.new()
	row.name = "FormationCardRow"
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 1)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)

	var art := StackArt.new()
	art.name = "StackArt"
	art.custom_minimum_size = Vector2(30, 20)
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.back_border = Color(CELL_BORDER.r, CELL_BORDER.g, CELL_BORDER.b, 0.5)
	art.front_border = CELL_BORDER
	art.front_bg = CELL_BG
	art.symbol_color = Color(0.85, 1.0, 0.9)
	row.add_child(art)

	var title_label := Label.new()
	title_label.name = "FormationTitleLabel"
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_label.add_theme_font_size_override("font_size", 9)
	title_label.add_theme_color_override("font_color", Color(0.85, 1.0, 0.9))
	row.add_child(title_label)

	var subtitle_label := Label.new()
	subtitle_label.name = "FormationSubtitleLabel"
	subtitle_label.text = subtitle
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.clip_text = true
	subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_label.add_theme_font_size_override("font_size", 7)
	subtitle_label.add_theme_color_override("font_color", Color(0.6, 0.8, 0.7))
	row.add_child(subtitle_label)
	return button


## Плитка «+»: крупный ярко-зелёный плюс и рамка 2 px. Нажатие подключает
## вызывающий (выбор формирования раздела или выбор юнита в ячейке).
func _make_add_cell() -> Button:
	var add_cell := _make_cell("+")
	add_cell.tooltip_text = "Добавить отряд"
	add_cell.add_theme_font_size_override("font_size", ADD_FONT_SIZE)
	add_cell.add_theme_color_override("font_color", ADD_FONT_COLOR)
	add_cell.add_theme_color_override("font_hover_color", ADD_FONT_COLOR)
	add_cell.add_theme_color_override("font_pressed_color", ADD_FONT_COLOR)
	add_cell.add_theme_stylebox_override("normal", _cell_style(CELL_BG, CELL_BORDER, 2))
	add_cell.add_theme_stylebox_override("hover", _cell_style(CELL_BG_HOVER, CELL_BORDER, 2))
	add_cell.add_theme_stylebox_override("pressed", _cell_style(CELL_BG_HOVER, CELL_BORDER, 2))
	add_cell.disabled = false
	return add_cell


## Пустая командирская ячейка взвода: как _make_add_cell (те же стили и рамка),
## но text = "", а внутри VBoxContainer — «+» (шрифт ADD_FONT_SIZE, цвет
## ADD_FONT_COLOR) и звание командира в верхнем регистре (шрифт 8, приглушённый
## зелёный, обрезка). Подсказка — «Командирский юнит: Gruppenführer заменяется
## на <rank>». Нажатие подключает вызывающий.
func _make_command_add_cell(rank: String) -> Button:
	var add_cell := _make_add_cell()
	add_cell.text = ""
	add_cell.tooltip_text = "Командирский юнит: Gruppenführer заменяется на %s" % rank
	var box := VBoxContainer.new()
	box.name = "CellText"
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_cell.add_child(box)

	var plus_label := Label.new()
	plus_label.name = "PlusLabel"
	plus_label.text = "+"
	plus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plus_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plus_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plus_label.add_theme_font_size_override("font_size", ADD_FONT_SIZE)
	plus_label.add_theme_color_override("font_color", ADD_FONT_COLOR)
	box.add_child(plus_label)

	var rank_label := Label.new()
	rank_label.name = "RankLabel"
	rank_label.text = rank.to_upper()
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rank_label.clip_text = true
	rank_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank_label.add_theme_font_size_override("font_size", 8)
	rank_label.add_theme_color_override("font_color", Color(0.6, 0.8, 0.7))
	box.add_child(rank_label)
	return add_cell


## Заблокированная плитка «+»: раздел не получает слотов от основы и усиления.
func _make_locked_add_cell(tooltip: String) -> Button:
	var add_cell := _make_add_cell()
	add_cell.disabled = true
	add_cell.add_theme_stylebox_override("disabled", _cell_style(CELL_BG_DISABLED, CELL_BORDER_DISABLED, 2))
	add_cell.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7, 0.35))
	add_cell.add_theme_color_override("font_disabled_color", Color(0.6, 1.0, 0.7, 0.35))
	add_cell.tooltip_text = tooltip
	return add_cell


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


## Пустой держатель ячейки (как в _wrap_tile, но без плитки): добирает ряд.
func _make_empty_holder() -> Control:
	var holder := Control.new()
	holder.name = "TileHolder"
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
## Флаги _slots_slide_pending, _rows_return_pending и _tiles_fade_in_pending
## говорят, какую анимацию готовит эта отрисовка (см. их описание).
func _refresh_grid() -> void:
	if _rows_box == null or not is_instance_valid(_rows_box):
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_grid_buttons.clear()
	_refresh_points()
	# Флаги анимаций читаются и сбрасываются в начале отрисовки.
	var slots_slide: bool = _slots_slide_pending
	var rows_return: bool = _rows_return_pending
	var fade_entry: int = -1
	if _tiles_fade_in_pending == true:
		# Строка свёрнутого формирования уже обычная: её плитки, кроме карточки
		# этого формирования (FormationCard<fade_entry>), строятся невидимыми.
		fade_entry = _expanded_formation_index
		_expanded_formation_index = -1
	_slots_slide_pending = false
	_rows_return_pending = false
	_tiles_fade_in_pending = false
	# Режим выбора: в сетке одна строка раздела, под ней — пикер юнита
	# (_picker_slot). Обычный режим: строки делят всю высоту.
	var picking: bool = _collapsed_section != ""
	if picking == true:
		_rows_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	else:
		_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if _picker_slot != null:
			_picker_slot.visible = false
	# Раскрытое формирование: его раздел показывает строку ячеек юнитов.
	var expanded_base_id: String = _expanded_formation_base_id()
	var expanded_section: String = ""
	if expanded_base_id != "":
		expanded_section = FORMATION_PICKER.formation_section(expanded_base_id)
	# Строка свёрнутого формирования проявляется: её плитки, кроме карточки этого
	# формирования, строятся невидимыми (их проявит _collapse_formation).
	var fade_section: String = ""
	if fade_entry >= 0:
		var fade_entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
		if fade_entry < fade_entries.size():
			var fade_target: Dictionary = fade_entries[fade_entry]
			if _is_formation_entry(fade_target) == true:
				fade_section = FORMATION_PICKER.formation_section(
					str(fade_target.get("base_id", ""))
				)
	for section in SECTIONS:
		var section_code := str(section[0])
		if picking and section_code != _collapsed_section:
			# Пока открыт пикер юнита, другие строки скрыты.
			continue
		var section_title := str(section[1])
		var formation_expanded: bool = expanded_base_id != "" and section_code == expanded_section
		# Минимальная высота строки формирования: на экране формирования (с
		# пикером) — _picking_row_height() на ряд ячеек юнитов; в промежуточной
		# раскладке закрытия (карточка + ячейки, без пикера) — ещё и с карточкой.
		var formation_row_height: float = 0.0
		if formation_expanded == true:
			var formation_cells: int = _formation_units(_expanded_formation_index).size()
			var formation_tiles: int = formation_cells + (0 if picking == true else 1)
			formation_row_height = _picking_row_height() * ceil(
				float(formation_tiles) / float(TILES_PER_ROW)
			)
		# Плитки этой строки проявляются после свёртывания формирования.
		var hide_tiles: bool = fade_section != "" and section_code == fade_section

		var row := HBoxContainer.new()
		row.name = "SectionRow_%s" % section_code
		row.add_theme_constant_override("separation", 10)
		# Строка и подпись — только отображение: клик по ним ничего не делает.
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE

		# Тёмная полупрозрачная подложка строки; панель без уголков. В обычном
		# режиме строка растягивается на свою долю высоты экрана — все равны.
		var row_panel := PanelContainer.new()
		row_panel.name = "SectionPanel_%s" % section_code
		row_panel.set_meta("no_corners", true)
		if picking == true:
			# В режиме выбора строка — 1/9 высоты экрана на ряд плиток; под ней
			# пикер юнита.
			row_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			if formation_expanded == true:
				row_panel.custom_minimum_size = Vector2(0, formation_row_height)
			else:
				row_panel.custom_minimum_size = Vector2(0, _picking_row_height())
		else:
			row_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
			if formation_expanded == true:
				row_panel.custom_minimum_size = Vector2(0, formation_row_height)
		# Строки, возвращающиеся после закрытия пикера, строятся невидимыми:
		# их проявит и поднимет снизу _slide_rows_back.
		if rows_return == true and section_code != expanded_section:
			row_panel.modulate.a = 0.0
		row_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		row_panel.add_theme_stylebox_override("panel", _panel_style())
		row_panel.add_child(row)
		_rows_box.add_child(row_panel)

		var label := Label.new()
		label.name = "SectionLabel"
		label.text = section_title
		if picking == true and formation_expanded == true:
			# Экран формирования: заголовок — название формирования (с номером,
			# если таких формирований в ростере несколько).
			label.text = _formation_row_title(_expanded_formation_index)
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
		if formation_expanded == true:
			var expanded_index: int = _expanded_formation_index
			# Командирская ячейка раскрытого формирования: её индекс и звание
			# командира (-1 и "" — командирской ячейки нет).
			var cmd_slot: int = FORMATION_PICKER.formation_command_slot(expanded_base_id)
			var cmd_rank: String = FORMATION_PICKER.formation_command_rank(expanded_base_id)
			# Карточка формирования — только в промежуточной раскладке закрытия
			# (без пикера): на экране формирования плитки — только ячейки юнитов.
			if picking == false:
				var expanded_entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
				var card: Button = _make_formation_card(expanded_entries[expanded_index])
				card.name = "FormationCard%d" % expanded_index
				cells.add_child(_wrap_tile(card))
				section_buttons.append(card)
			# Строка ячеек формирования: по плитке на элемент entry["units"].
			var slot_units: Array = _formation_units(expanded_index)
			for slot_index in range(slot_units.size()):
				var unit_id: String = str(slot_units[slot_index])
				var slot_cell: Button
				# Командирская ячейка (slot_index == command_slot) помечается
				# званием командира: пустая — «+» и звание, занятая — юнит и звание.
				var is_command_slot: bool = cmd_rank != "" and slot_index == cmd_slot
				if unit_id == "":
					if is_command_slot == true:
						slot_cell = _make_command_add_cell(cmd_rank)
					else:
						slot_cell = _make_add_cell()
				else:
					if is_command_slot == true:
						slot_cell = _make_squad_cell(
							FORMATION_PICKER.unit_title(unit_id), 0, cmd_rank
						)
					else:
						slot_cell = _make_squad_cell(FORMATION_PICKER.unit_title(unit_id), 0)
				slot_cell.name = "UnitSlotCell%d" % slot_index
				slot_cell.pressed.connect(_on_unit_slot_pressed.bind(expanded_index, slot_index))
				# Ячейки выдвинутся из карточки (_slide_slots_out).
				if slots_slide == true:
					slot_cell.modulate.a = 0.0
				cells.add_child(_wrap_tile(slot_cell))
				section_buttons.append(slot_cell)
			# Кнопка удаления — и на экране формирования (с пикером), и в
			# промежуточной раскладке закрытия.
			var remove_button := _make_button("УДАЛИТЬ ФОРМИРОВАНИЕ")
			remove_button.name = "RemoveFormationButton"
			remove_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			remove_button.pressed.connect(_on_remove_formation_pressed.bind(expanded_index))
			row.add_child(remove_button)
		else:
			var entry_indices: Array = _section_entry_indices(section_code)
			for entry_index in entry_indices:
				var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
				var entry: Dictionary = entries[entry_index]
				var base_id: String = ""
				if "base_id" in entry:
					base_id = str(entry["base_id"])
				var formation_entry: bool = _is_formation_entry(entry)
				if formation_entry == true:
					var card: Button = _make_formation_card(entry)
					card.name = "FormationCard%d" % entry_index
					card.pressed.connect(_collapse_section_to_formation.bind(entry_index))
					if hide_tiles == true and entry_index != fade_entry:
						card.modulate.a = 0.0
					cells.add_child(_wrap_tile(card))
					section_buttons.append(card)
				else:
					var loadout: Dictionary = {}
					if "loadout" in entry:
						var raw_loadout: Variant = entry["loadout"]
						if typeof(raw_loadout) == TYPE_DICTIONARY:
							loadout = raw_loadout
					var price: int = ROSTER_LOADOUT.cost(loadout, ARMY_ROSTER._base_def(base_id), _weapons)
					var cell: Button = _make_squad_cell(_squad_title(base_id), price)
					cell.name = "SquadCell%d" % entry_index
					cell.pressed.connect(_open_loadout.bind(entry_index))
					if hide_tiles == true:
						cell.modulate.a = 0.0
					cells.add_child(_wrap_tile(cell))
					section_buttons.append(cell)
			var capacity: int = _section_capacity(section_code)
			var used: int = entry_indices.size()
			if capacity < 0:
				# Нелимитированный раздел: записи + «+», последний ряд целиком.
				var total_tiles: int = int(ceil(float(used + 1) / float(TILES_PER_ROW))) * TILES_PER_ROW
				for add_index in range(total_tiles - used):
					var add_cell: Button = _make_add_cell()
					add_cell.name = "AddCell%d" % add_index
					add_cell.pressed.connect(_on_add_pressed.bind(section_code))
					if hide_tiles == true:
						add_cell.modulate.a = 0.0
					cells.add_child(_wrap_tile(add_cell))
					section_buttons.append(add_cell)
			else:
				var add_tile_count: int = 0
				if capacity == 0 and used == 0:
					var locked_cell: Button = _make_locked_add_cell(NO_SLOTS_TOOLTIP)
					locked_cell.name = "AddCellLocked"
					if hide_tiles == true:
						locked_cell.modulate.a = 0.0
					cells.add_child(_wrap_tile(locked_cell))
					section_buttons.append(locked_cell)
					add_tile_count = 1
				else:
					var free_slots: int = maxi(capacity - used, 0)
					for add_index in range(free_slots):
						var free_cell: Button = _make_add_cell()
						free_cell.name = "AddCell%d" % add_index
						free_cell.pressed.connect(_on_add_pressed.bind(section_code))
						if hide_tiles == true:
							free_cell.modulate.a = 0.0
						cells.add_child(_wrap_tile(free_cell))
						section_buttons.append(free_cell)
					add_tile_count = free_slots
				# Пустые держатели добирают ряд до целого числа плиток.
				var row_fill: int = (TILES_PER_ROW - ((used + add_tile_count) % TILES_PER_ROW)) % TILES_PER_ROW
				for _index in range(row_fill):
					cells.add_child(_make_empty_holder())
				var slot_counter := Label.new()
				slot_counter.name = "SlotCounter"
				slot_counter.text = "%d/%d" % [used, capacity]
				slot_counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				slot_counter.mouse_filter = Control.MOUSE_FILTER_IGNORE
				slot_counter.tooltip_text = "Занято / всего слотов раздела"
				slot_counter.add_theme_color_override(
					"font_color",
					Color(1.0, 0.5, 0.3) if used > capacity else Color(0.85, 1.0, 0.9)
				)
				row.add_child(slot_counter)
		_grid_buttons.append(section_buttons)


func _refresh_points() -> void:
	_points_label.text = "%d / %d очков" % [ARMY_ROSTER.total_cost(0, _weapons), ARMY_ROSTER.limit]


# ==========================================================================
# ДЕЙСТВИЯ
# ==========================================================================

## Нажатие на «+» в строке раздела: открыть полноэкранное окно выбора
## формирования раздела. Раздел без формирований или без свободных слотов —
## ничего не делать.
func _on_add_pressed(section_code: String) -> void:
	if _animating:
		return
	if _picker != null and is_instance_valid(_picker):
		return
	if _section_free(section_code) == 0:
		return
	var formations: Array = FORMATION_PICKER.formations_for_section(section_code)
	if formations.size() == 0:
		return
	var picker: Node = FORMATION_PICKER.new()
	picker.set("section_code", section_code)
	picker.set("section_title", _section_title(section_code))
	picker.set("locks", _formation_locks(section_code))
	picker.connect("formation_chosen", _on_formation_chosen)
	picker.connect("cancelled", _on_picker_cancelled)
	picker.tree_exited.connect(_on_picker_closed.bind(picker))
	_picker = picker
	add_child(picker)


## Выбрано формирование: если свободных слотов раздела нет или формирование
## заблокировано лимитами — ничего не добавлять (пикер закрывается сам); иначе
## закрыть пикер, сразу добавить запись формирования в ростер (пустые ячейки по
## unit_slots) и обновить сетку.
func _on_formation_chosen(formation_id: String) -> void:
	var section_code: String = FORMATION_PICKER.formation_section(formation_id)
	if _section_free(section_code) == 0:
		return
	var lock_reason: String = ROSTER_LIMITS.formation_lock_reason(
		formation_id, ARMY_ROSTER.roster_core, ARMY_ROSTER.roster_support, ARMY_ROSTER.entries(0)
	)
	if not lock_reason.is_empty():
		return
	var old_picker: Node = _picker
	if old_picker != null and is_instance_valid(old_picker):
		old_picker.queue_free()
	var unit_count: int = FORMATION_PICKER.formation_unit_slots(formation_id)
	var units: Array = []
	for slot_index in range(unit_count):
		units.append("")
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	entries.append({
		"base_id": formation_id,
		"loadout": {},
		"formation": true,
		"units": units,
	})
	_refresh_grid()


## Окно выбора формирования отменено: освободить его (очистку и обновление
## сетки выполнит _on_picker_closed по tree_exited).
func _on_picker_cancelled() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()


## Клик по ячейке на экране формирования: если это тот же экран формирования —
## закрыть текущий пикер (queue_free; его tree_exited не тронет новый — см.
## проверку _picker != picker в _on_picker_closed) и открыть пикер для этой
## ячейки, в том числе для занятой. Окно закачки по клику больше не открывается
## (его открывает кнопка «ЗАКАЧКА...» пикера). Вне экрана формирования — общий
## вход в выбор юнита (_enter_picking). Пока идёт анимация или открыто окно
## закачки — выход.
func _on_unit_slot_pressed(entry_index: int, slot_index: int) -> void:
	if _animating:
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	if _collapsed_section != "" and _expanded_formation_index == entry_index:
		if _picker != null and is_instance_valid(_picker):
			_picker.queue_free()
		_open_unit_picker(entry_index, slot_index)
		return
	_enter_picking(entry_index, slot_index)


## Выбран юнит: записать его в entry["units"][slot_index] (закачка ячейки
## сбрасывается: ARMY_ROSTER.set_formation_unit_loadout с пустым словарём) и
## обновить строку. Затем пикер открывается для следующей пустой ячейки (после
## slot_index, затем с начала, исключая текущую); пустых не осталось — для той
## же ячейки. Экран формирования сам не закрывается. Старый пикер сам делает
## queue_free: новый уже записан в _picker, и _on_picker_closed старого выходит
## по проверке _picker != picker.
func _on_unit_slot_picked(base_id: String, entry_index: int, slot_index: int) -> void:
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if entry_index >= 0 and entry_index < entries.size():
		var entry: Dictionary = entries[entry_index]
		if "units" in entry:
			var raw_units: Variant = entry["units"]
			if typeof(raw_units) == TYPE_ARRAY:
				var units: Array = raw_units
				if slot_index >= 0 and slot_index < units.size():
					units[slot_index] = base_id
					ARMY_ROSTER.set_formation_unit_loadout(entry, slot_index, {})
	_refresh_grid()
	var next_slot: int = _next_empty_slot(entry_index, slot_index)
	if next_slot < 0:
		next_slot = slot_index
	_open_unit_picker(entry_index, next_slot)


## Открыть экран формирования по индексу записи в ARMY_ROSTER.entries(0)
## (клик по карточке; вход — _enter_picking(..., -1): пикер для первой пустой
## ячейки, пустых нет — для ячейки 0).
func _collapse_section_to_formation(formation_entry_index: int) -> void:
	_enter_picking(formation_entry_index, -1)


## Удалить запись формирования по индексу (кнопка «УДАЛИТЬ ФОРМИРОВАНИЕ»).
## Индекс проверяется; не-формирование не удаляется. Если пикер открыт —
## закрыть его (_on_picker_closed вернёт строки; свёртывать уже нечего), иначе —
## сразу обновить сетку.
func _on_remove_formation_pressed(entry_index: int) -> void:
	if _animating:
		return
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return
	if _is_formation_entry(entries[entry_index]) == false:
		return
	entries.remove_at(entry_index)
	_expanded_formation_index = -1
	if _picker != null and is_instance_valid(_picker):
		_close_picker()
	else:
		_refresh_grid()


## Пикер (юнита в _picker_slot или окно выбора формирования) закрыт: освободить
## слот, снять ссылку и обновить сетку. picker — узел, чьё tree_exited пришло
## (закрытие старого окна не должно сбрасывать уже открытое следующее).
## _collapsed_section сбрасывается: строка формирования остаётся раскрытой (в
## промежуточной раскладке с карточкой, без пикера), а прочие строки, уехавшие
## вниз при открытии пикера, возвращаются на место снизу. Одновременно с
## возвратом строк запускается _collapse_formation(): ячейки убираются в
## карточку, кнопка «УДАЛИТЬ ФОРМИРОВАНИЕ» гаснет, строка перестраивается в
## обычную, карточка переезжает на место, плитки проявляются. Ввод блокирован
## (_animating) до конца обеих анимаций. Если формирования уже нет (удалено) —
## только возврат строк.
func _on_picker_closed(picker: Node = null) -> void:
	if picker != null and _picker != picker:
		return
	for child in _picker_slot.get_children():
		child.queue_free()
	_picker_slot.visible = false
	_picker = null
	var was_picking: bool = _collapsed_section != ""
	var section: String = ""
	var expanded_base_id: String = _expanded_formation_base_id()
	if expanded_base_id != "":
		section = FORMATION_PICKER.formation_section(expanded_base_id)
	_collapsed_section = ""
	if was_picking == true:
		_rows_return_pending = true
	_refresh_grid()
	if was_picking == true:
		_animating = true
		var laid_out: bool = await _await_layout()
		if laid_out == false:
			return
		_slide_rows_back(section)
		if section != "" and _expanded_formation_index >= 0 \
				and _rows_box.find_child("FormationCard%d" % _expanded_formation_index, true, false) != null:
			await _collapse_formation()
		else:
			await get_tree().create_timer(ANIM_ROW_TIME + 8 * ANIM_ROW_STAGGER + 0.05).timeout
		if not is_inside_tree():
			return
		_animating = false


## Закрыть пикер (шаг «НАЗАД» / Esc): освободить его; очистку слота и
## обновление сетки выполнит _on_picker_closed по tree_exited (или сразу, если
## пикера уже нет).
func _close_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	else:
		_on_picker_closed()


## Открыть пикер юнита для ячейки slot_index формирования entry_index в слоте
## _picker_slot (без перестроения сетки: строку уже построила _refresh_grid).
func _open_unit_picker(entry_index: int, slot_index: int) -> void:
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return
	var entry: Dictionary = entries[entry_index]
	var base_id: String = ""
	if "base_id" in entry:
		base_id = str(entry["base_id"])
	var section_code: String = FORMATION_PICKER.formation_section(base_id)
	if section_code == "":
		return
	var picker: Node = UNIT_PICKER.new()
	picker.set("side", 0)
	picker.set("section_code", section_code)
	picker.set("section_title", FORMATION_PICKER.formation_title(base_id))
	picker.set("side_title", _roster_side_title())
	picker.set("weapons", _weapons)
	picker.set("limit_points", ARMY_ROSTER.limit)
	picker.set("spent_points", ARMY_ROSTER.total_cost(0, _weapons))
	# Кандидаты — только юниты, разрешённые основе/усилению ростера
	# (_unit_allowed). Названия и роли — только для них. Цена из unit_costs нужна
	# лишь юнитам без карточки отряда: настоящим отрядам пикер считает цену сам.
	var candidate_ids: Array[String] = []
	for unit_id in FORMATION_PICKER.unit_ids():
		if _unit_allowed(unit_id) == true:
			candidate_ids.append(unit_id)
	var all_titles: Dictionary = FORMATION_PICKER.unit_titles()
	var all_costs: Dictionary = FORMATION_PICKER.unit_costs()
	var squad_titles: Dictionary = {}
	var unit_costs: Dictionary = {}
	var unit_roles: Dictionary = {}
	for unit_id in candidate_ids:
		squad_titles[unit_id] = all_titles.get(unit_id, unit_id)
		if ARMY_ROSTER._base_def(unit_id).is_empty():
			unit_costs[unit_id] = int(all_costs[unit_id])
		unit_roles[unit_id] = str(FORMATION_PICKER.unit_by_id(unit_id).get("role", ""))
	picker.set("candidates", candidate_ids)
	picker.set("squad_titles", squad_titles)
	picker.set("unit_costs", unit_costs)
	picker.set("unit_roles", unit_roles)
	# Кнопка «ЗАКАЧКА...» активна, только если в выбранной ячейке уже есть юнит.
	var units: Array = _formation_units(entry_index)
	var cell_has_unit: bool = false
	if slot_index >= 0 and slot_index < units.size():
		cell_has_unit = str(units[slot_index]) != ""
	picker.set("cell_has_unit", cell_has_unit)
	picker.connect("picked", _on_unit_slot_picked.bind(entry_index, slot_index))
	picker.connect("loadout_requested", _on_unit_loadout_requested.bind(entry_index, slot_index))
	picker.connect("cancelled", _on_picker_closed)
	picker.tree_exited.connect(_on_picker_closed.bind(picker))
	_picker = picker
	_picker_slot.visible = true
	picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker_slot.add_child(picker)
	picker.modulate.a = 0.0
	var pt: Tween = picker.create_tween()
	pt.tween_property(picker, "modulate:a", 1.0, ANIM_PANEL_TIME)


## «ЗАКАЧКА...» в пикере юнита: открыть окно закачки юнита этой ячейки
## (roster_loadout_window.gd, slot_index = номер ячейки). Пикер остаётся
## открытым под окном.
func _on_unit_loadout_requested(entry_index: int, slot_index: int) -> void:
	_open_cell_loadout(entry_index, slot_index)


## Общий вход на экран формирования: из _collapse_section_to_formation
## (slot_index = -1, клик по карточке) и _on_unit_slot_pressed (клик по ячейке
## вне экрана формирования). Экран формирования открывается всегда: прочие
## строки уезжают вниз за край экрана, прочие плитки строки гаснут, из карточки
## вправо по очереди выдвигаются ячейки юнитов (карточки на экране нет), после
## чего пикер открывается для первой пустой ячейки (пустых нет — для ячейки 0)
## или для нажатой ячейки (slot_index >= 0).
func _enter_picking(entry_index: int, slot_index: int) -> void:
	if _animating:
		return
	if _picker != null and is_instance_valid(_picker):
		return
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return
	var entry: Dictionary = entries[entry_index]
	if _is_formation_entry(entry) == false:
		return
	var base_id: String = ""
	if "base_id" in entry:
		base_id = str(entry["base_id"])
	var section_code: String = FORMATION_PICKER.formation_section(base_id)
	if section_code == "":
		return
	_animating = true
	_slots_slide_pending = true
	# Откуда выдвигаются ячейки: место карточки формирования в обычной строке.
	_card_from = Vector2.INF
	var card_name: String = "FormationCard%d" % entry_index
	var row_panel: Node = _rows_box.get_node_or_null("SectionPanel_%s" % section_code)
	var old_card: Button = null
	if row_panel != null:
		old_card = row_panel.find_child(card_name, true, false) as Button
	if old_card != null:
		_card_from = old_card.global_position
		# Прочие плитки этой строки отпускаем и гасим: на экране формирования
		# останутся только ячейки юнитов.
		var card_holder: Node = old_card.get_parent()
		var cells: Node = card_holder.get_parent()
		if cells != null:
			for child in cells.get_children():
				if child == card_holder:
					continue
				var holder: Control = child as Control
				if holder == null:
					continue
				_detach(holder)
				var ft: Tween = holder.create_tween()
				ft.tween_property(holder, "modulate:a", 0.0, ANIM_FADE_TIME)
				ft.tween_callback(holder.queue_free)
	_slide_rows_away(section_code)
	_expanded_formation_index = entry_index
	_collapsed_section = section_code
	_refresh_grid()
	var laid_out: bool = await _await_layout()
	if laid_out == false:
		return
	_slide_slots_out(null)
	await get_tree().create_timer(ANIM_PANEL_TIME + 7 * ANIM_SLOT_STAGGER + 0.05).timeout
	if not is_inside_tree():
		return
	_animating = false
	var slot: int = slot_index
	if slot < 0:
		# Клик по карточке: первая пустая ячейка, пустых нет — ячейка 0.
		slot = _first_empty_slot(entry_index, 0)
	if slot < 0:
		slot = 0
	_open_unit_picker(entry_index, slot)


## Свернуть строку формирования обратно в обычную строку раздела: ячейки
## убираются влево в карточку и гаснут, кнопка «УДАЛИТЬ ФОРМИРОВАНИЕ» гаснет;
## затем строка становится обычной: карточка переезжает на своё место среди
## плиток, остальные плитки строки проявляются. Вызывается из _on_picker_closed
## (одновременно с возвратом прочих строк) и из _on_back_pressed, когда
## раскрытая строка осталась без пикера.
func _collapse_formation() -> void:
	var formation_index: int = _expanded_formation_index
	if formation_index < 0:
		return
	var base_id: String = _expanded_formation_base_id()
	var section_code: String = FORMATION_PICKER.formation_section(base_id)
	var card_name: String = "FormationCard%d" % formation_index
	var card_tile: Button = _rows_box.find_child(card_name, true, false) as Button
	if card_tile == null:
		_expanded_formation_index = -1
		_refresh_grid()
		return
	_animating = true
	_slide_slots_in(card_tile)
	var remove_button: Button = _rows_box.find_child("RemoveFormationButton", true, false) as Button
	if remove_button != null:
		var rt: Tween = remove_button.create_tween()
		rt.tween_property(remove_button, "modulate:a", 0.0, ANIM_FADE_TIME)
	await get_tree().create_timer(ANIM_PANEL_TIME + 7 * ANIM_SLOT_STAGGER + 0.05).timeout
	if not is_inside_tree():
		return
	_card_from = card_tile.global_position
	_tiles_fade_in_pending = true
	_refresh_grid()
	var laid_out: bool = await _await_layout()
	if laid_out == false:
		return
	_move_card(_rows_box.find_child(card_name, true, false) as Button)
	# Остальные плитки строки проявляются.
	var row_panel: Node = _rows_box.get_node_or_null("SectionPanel_%s" % section_code)
	if row_panel != null:
		for tile in row_panel.find_children("*", "Button", true, false):
			if str(tile.name) == card_name:
				continue
			var ft: Tween = tile.create_tween()
			ft.tween_property(tile, "modulate:a", 1.0, ANIM_FADE_TIME)
	await get_tree().create_timer(ANIM_FADE_TIME + 0.05).timeout
	if not is_inside_tree():
		return
	_animating = false


## Нажатие на занятый прямоугольник: окно закачки этого отряда.
func _open_loadout(entry_index: int) -> void:
	if _animating:
		return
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


## Окно закачки юнита ячейки формирования (slot_index — номер ячейки,
## entry_index — индекс записи формирования): открывается кнопкой «ЗАКАЧКА...»
## пикера юнита (_on_unit_loadout_requested). Заголовок окна — название юнита
## этой ячейки.
func _open_cell_loadout(entry_index: int, slot_index: int) -> void:
	if _animating:
		return
	var entries := ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		return
	var units: Array = _formation_units(entry_index)
	if slot_index < 0 or slot_index >= units.size():
		return
	var unit_id: String = str(units[slot_index])
	if unit_id.is_empty():
		return
	var window: Node = LOADOUT_WINDOW_SCRIPT.new()
	window.set("side", 0)
	window.set("entry_index", entry_index)
	window.set("slot_index", slot_index)
	window.set("weapons", _weapons)
	window.set("squad_title", FORMATION_PICKER.unit_title(unit_id))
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


## «НАЗАД» / Esc: закрыть на один шаг — окно закачки, затем пикер (юнита или
## формирования), затем раскрытую строку формирования (анимированное
## свёртывание), затем сам редактор (без сохранения файла).
func _on_back_pressed() -> void:
	if _closing or _animating:
		return
	if _loadout_window != null and is_instance_valid(_loadout_window):
		_loadout_window.queue_free()
		_loadout_window = null
		return
	if _picker != null and is_instance_valid(_picker):
		_close_picker()
		return
	if _expanded_formation_index >= 0:
		_collapse_formation()
		return
	_play_close()


func _unhandled_input(event: InputEvent) -> void:
	if _closing or _animating:
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	_on_back_pressed()


# ==========================================================================
# АНИМАЦИЯ РАСКРЫТИЯ/СВЁРТЫВАНИЯ ФОРМИРОВАНИЯ
# ==========================================================================

## Отпустить узел из текущего родителя, оставив его на том же месте экрана
## (новый родитель — сам редактор): прямоугольник запоминается до переноса.
func _detach(node: Control) -> void:
	var rect := Rect2(node.global_position, node.size)
	node.get_parent().remove_child(node)
	add_child(node)
	node.position = rect.position - global_position
	node.size = rect.size


## Дождаться раскладки (два кадра) и сообщить, что редактор ещё в дереве.
func _await_layout() -> bool:
	await get_tree().process_frame
	if not is_inside_tree():
		return false
	await get_tree().process_frame
	return is_inside_tree()


## Увести прочие строки разделов вниз за край экрана и погасить; по завершении
## панели освобождаются.
func _slide_rows_away(section_code: String) -> void:
	var off_y: float = size.y + 16.0
	var target_name: String = "SectionPanel_%s" % section_code
	for child in _rows_box.get_children():
		if str(child.name) == target_name:
			continue
		var panel: Control = child as Control
		if panel == null:
			continue
		_detach(panel)
		var t: Tween = panel.create_tween()
		t.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.tween_property(panel, "position:y", off_y, ANIM_ROW_TIME)
		t.parallel().tween_property(panel, "modulate:a", 0.0, ANIM_ROW_TIME)
		t.tween_callback(panel.queue_free)


## Вернуть прочие строки разделов на место снизу: каждая стартует за нижним
## краем экрана и с нулевой прозрачностью, едет к своей позиции с задержкой
## index * ANIM_ROW_STAGGER.
func _slide_rows_back(section_code: String) -> void:
	var off_y: float = size.y + 16.0
	var target_name: String = "SectionPanel_%s" % section_code
	var index: int = 0
	for child in _rows_box.get_children():
		if str(child.name) == target_name:
			continue
		var panel: Control = child as Control
		if panel == null:
			continue
		var base_y: float = panel.position.y
		panel.position.y = off_y
		panel.modulate.a = 0.0
		var t: Tween = panel.create_tween()
		t.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_interval(index * ANIM_ROW_STAGGER)
		t.tween_property(panel, "position:y", base_y, ANIM_ROW_TIME)
		t.parallel().tween_property(panel, "modulate:a", 1.0, ANIM_ROW_TIME)
		index += 1


## Выдвинуть ячейки юнитов вправо из карточки: каждая стартует на месте
## карточки (_card_from — позиция карточки до перестроения; если её нет, то из
## card_tile) и переезжает в свою позицию, проявляясь (задержка по индексу).
## На экране формирования карточки в строке нет, поэтому card_tile = null, а
## старт берётся из _card_from; после запуска _card_from сбрасывается.
func _slide_slots_out(card_tile: Control) -> void:
	var from_pos: Vector2 = _card_from
	if from_pos == Vector2.INF and card_tile != null:
		from_pos = card_tile.global_position
	var has_origin: bool = from_pos != Vector2.INF
	var slot_units: Array = _formation_units(_expanded_formation_index)
	for slot_index in range(slot_units.size()):
		var tile: Button = _rows_box.find_child("UnitSlotCell%d" % slot_index, true, false) as Button
		if tile == null:
			continue
		var target_x: float = tile.position.x
		if has_origin == true:
			tile.position.x += from_pos.x - tile.global_position.x
		tile.modulate.a = 0.0
		var t: Tween = tile.create_tween()
		t.tween_interval(mini(slot_index, TILES_PER_ROW - 1) * ANIM_SLOT_STAGGER)
		t.tween_property(tile, "position:x", target_x, ANIM_PANEL_TIME)
		t.parallel().tween_property(tile, "modulate:a", 1.0, ANIM_PANEL_TIME)
	_card_from = Vector2.INF


## Убрать ячейки юнитов влево в карточку и погасить (задержка по индексу).
func _slide_slots_in(card_tile: Control) -> void:
	if card_tile == null:
		return
	var slot_units: Array = _formation_units(_expanded_formation_index)
	for slot_index in range(slot_units.size()):
		var tile: Button = _rows_box.find_child("UnitSlotCell%d" % slot_index, true, false) as Button
		if tile == null:
			continue
		var target_x: float = card_tile.global_position.x - tile.global_position.x + tile.position.x
		var t: Tween = tile.create_tween()
		t.tween_interval(mini(slot_index, TILES_PER_ROW - 1) * ANIM_SLOT_STAGGER)
		t.tween_property(tile, "position:x", target_x, ANIM_PANEL_TIME)
		t.parallel().tween_property(tile, "modulate:a", 0.0, ANIM_PANEL_TIME)


## Переезд карточки формирования: если запомнено, откуда она въезжает, сдвинуть
## её туда и плавно вернуть на место за ANIM_CARD_TIME; _card_from сбросить.
func _move_card(card_tile: Control) -> void:
	if _card_from == Vector2.INF or card_tile == null:
		_card_from = Vector2.INF
		return
	var delta: Vector2 = _card_from - card_tile.global_position
	if delta.length() > 1.0:
		var target: Vector2 = card_tile.position
		card_tile.position += delta
		var t: Tween = card_tile.create_tween()
		t.tween_property(card_tile, "position", target, ANIM_CARD_TIME)
	_card_from = Vector2.INF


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


## Ёмкость раздела по слотам (ROSTER_LIMITS): -1 — раздел не лимитируется.
func _section_capacity(section_code: String) -> int:
	if ROSTER_LIMITS.is_slotted(section_code) == false:
		return -1
	return ROSTER_LIMITS.section_capacity(
		ARMY_ROSTER.roster_core, ARMY_ROSTER.roster_support, section_code
	)


## Сколько ещё записей раздел может взять: -1 — раздел не лимитируется.
func _section_free(section_code: String) -> int:
	var capacity: int = _section_capacity(section_code)
	if capacity < 0:
		return -1
	return maxi(capacity - _section_entry_indices(section_code).size(), 0)


## Причины блокировки формирований раздела лимитами: {id: причина} только для
## недоступных (пустая причина — доступно).
func _formation_locks(section_code: String) -> Dictionary:
	var locks: Dictionary = {}
	for entry in FORMATION_PICKER.formations_for_section(section_code):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var formation: Dictionary = entry
		var id: String = str(formation.get("id", ""))
		if id.is_empty():
			continue
		var reason: String = ROSTER_LIMITS.formation_lock_reason(
			id, ARMY_ROSTER.roster_core, ARMY_ROSTER.roster_support, ARMY_ROSTER.entries(0)
		)
		if not reason.is_empty():
			locks[id] = reason
	return locks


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


## Доступен ли юнит в ячейке формирования: если у записи юнита
## (FORMATION_PICKER.unit_by_id) непустой массив requires_battalions и в нём нет
## ни основы, ни усиления ростера — false, иначе true.
func _unit_allowed(unit_id: String) -> bool:
	var unit: Dictionary = FORMATION_PICKER.unit_by_id(unit_id)
	var raw_requires: Variant = unit.get("requires_battalions", [])
	if typeof(raw_requires) != TYPE_ARRAY:
		return true
	var requires: Array = raw_requires
	if requires.is_empty():
		return true
	if requires.has(ARMY_ROSTER.roster_core) or requires.has(ARMY_ROSTER.roster_support):
		return true
	return false


## base_id раскрытой записи формирования ("" — строка не раскрыта или запись
## больше не формирование).
func _expanded_formation_base_id() -> String:
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if _expanded_formation_index < 0 or _expanded_formation_index >= entries.size():
		return ""
	var entry: Dictionary = entries[_expanded_formation_index]
	if _is_formation_entry(entry) == false:
		return ""
	if "base_id" in entry:
		return str(entry["base_id"])
	return ""


## Массив units записи формирования (по одной ячейке на элемент; "" — пустая
## ячейка). Индекс вне списка или поля нет — пустой массив.
func _formation_units(entry_index: int) -> Array:
	var result: Array = []
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return result
	var entry: Dictionary = entries[entry_index]
	if "units" in entry:
		var raw_units: Variant = entry["units"]
		if typeof(raw_units) == TYPE_ARRAY:
			result = raw_units
	return result


## Индекс первой пустой ячейки ("" в entry["units"]) начиная с from_slot; -1 —
## пустых ячеек нет.
func _first_empty_slot(entry_index: int, from_slot: int) -> int:
	var units: Array = _formation_units(entry_index)
	for slot_index in range(maxi(from_slot, 0), units.size()):
		if str(units[slot_index]) == "":
			return slot_index
	return -1


## Индекс следующей пустой ячейки после slot_index: сначала дальше по списку,
## затем с начала, исключая саму slot_index; -1 — других пустых ячеек нет.
func _next_empty_slot(entry_index: int, slot_index: int) -> int:
	var units: Array = _formation_units(entry_index)
	var count: int = units.size()
	if count <= 1 or slot_index < 0 or slot_index >= count:
		return -1
	for step in range(1, count):
		var index: int = (slot_index + step) % count
		if str(units[index]) == "":
			return index
	return -1


## Название формирования для заголовка строки на экране формирования:
## «<название> №<номер>», если в ARMY_ROSTER.entries(0) несколько формирований
## с тем же base_id (номер — порядок среди них, с 1); иначе — просто название.
func _formation_row_title(entry_index: int) -> String:
	var entries: Array[Dictionary] = ARMY_ROSTER.entries(0)
	if entry_index < 0 or entry_index >= entries.size():
		return ""
	var entry: Dictionary = entries[entry_index]
	var base_id: String = ""
	if "base_id" in entry:
		base_id = str(entry["base_id"])
	var title: String = FORMATION_PICKER.formation_title(base_id)
	var same_count: int = 0
	var number: int = 0
	for index in range(entries.size()):
		var other: Dictionary = entries[index]
		if _is_formation_entry(other) == false:
			continue
		if str(other.get("base_id", "")) != base_id:
			continue
		same_count += 1
		if index <= entry_index:
			number += 1
	if same_count > 1:
		return "%s №%d" % [title, number]
	return title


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


# ==========================================================================
# СЛОЖЕННАЯ КАРТОЧКА ФОРМИРОВАНИЯ (рисуется в _draw)
# ==========================================================================

## Стопка из трёх наложенных прямоугольников со смещением 4 px по диагонали:
## два задних — только рамка 1 px (приглушённая), передний — рамка 2 px и
## заливка; внутри переднего — тактический символ: рамка и диагональ из левого
## нижнего угла в правый верхний. Внутренний класс не вызывает методы внешнего:
## цвета приходят полями, рисует только draw_rect / draw_line.
class StackArt extends Control:
	const OFFSET_STEP := 4.0

	var back_border: Color = Color(0.4, 1.0, 0.6, 0.5)
	var front_border: Color = Color(0.4, 1.0, 0.6, 1.0)
	var front_bg: Color = Color(0.0, 0.05, 0.02, 0.72)
	var symbol_color: Color = Color(0.85, 1.0, 0.9)

	func _draw() -> void:
		var step: float = OFFSET_STEP
		var rect_w: float = size.x - step * 2.0
		var rect_h: float = size.y - step * 2.0
		if rect_w <= 0.0 or rect_h <= 0.0:
			return
		# Задние прямоугольники: только рамка 1 px, со сдвигом 0 и 4 px.
		for index in range(2):
			var offset: float = step * float(index)
			draw_rect(Rect2(offset, offset, rect_w, rect_h), back_border, false, 1.0)
		# Передний: заливка и рамка 2 px, со сдвигом 8 px.
		var front: Rect2 = Rect2(step * 2.0, step * 2.0, rect_w, rect_h)
		draw_rect(front, front_bg, true)
		draw_rect(front, front_border, false, 2.0)
		# Тактический символ внутри переднего прямоугольника.
		var inset: float = 4.0
		var inner: Rect2 = Rect2(
			front.position.x + inset,
			front.position.y + inset,
			front.size.x - inset * 2.0,
			front.size.y - inset * 2.0
		)
		if inner.size.x <= 0.0 or inner.size.y <= 0.0:
			return
		draw_rect(inner, symbol_color, false, 1.0)
		draw_line(
			Vector2(inner.position.x, inner.position.y + inner.size.y),
			Vector2(inner.position.x + inner.size.x, inner.position.y),
			symbol_color, 1.0
		)
