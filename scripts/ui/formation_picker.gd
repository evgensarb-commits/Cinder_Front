extends Control
## Полноэкранное окно выбора формирования для строки раздела редактора ростера.
##
## Открывается из roster_editor.gd по «+» в строке раздела. Показывает карточки
## формирований из data/formations.json с section == section_code (взвод и рота
## разведки): название, немецкий подзаголовок, строка-девиз, схема структуры
## (StructureDiagram, _draw), стоимость и кнопка «ВЫБРАТЬ». «ВЫБРАТЬ» шлёт
## formation_chosen(id) и закрывает окно; «ОТМЕНА» и Esc шлют cancelled и
## закрывают. Открытие и закрытие — через SCREEN_ANIM (preload, без class_name).
##
## Поля section_code и section_title задаёт вызывающий до add_child. Уголки
## рамки главного окна — восемь обычных ColorRect (не top_level), позиции
## пересчитываются по NOTIFICATION_RESIZED. Панели-карточки помечены
## meta "no_corners": тема и шрифт Terminus задаются UISkin.decorate(self)
## в начале _ready.

signal formation_chosen(formation_id: String)
signal cancelled

const SCREEN_ANIM := preload("res://scripts/ui/screen_anim.gd")
const FORMATIONS_PATH := "res://data/formations.json"
const BORDER_COLOR := Color(0.243, 0.557, 0.388)
const ACCENT_COLOR := Color(0.784, 0.710, 0.376)
const PANEL_BG := Color(0.0, 0.05, 0.02, 0.85)
const TEXT_COLOR := Color(0.85, 1.0, 0.9)
const MUTED_COLOR := Color(0.6, 0.8, 0.7)
const CARD_WIDTH := 400.0
const DIAGRAM_HEIGHT := 220.0
const CORNER_LENGTH := 8.0
const CORNER_THICK := 2.0

## Задаются вызывающим до add_child.
var section_code: String = ""
var section_title: String = ""

var _closing: bool = false
var _main_panel: PanelContainer = null
var _corner_bars: Array = []
static var _data_cache: Dictionary = {}


func _ready() -> void:
	UISkin.decorate(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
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
static func formation_by_id(formation_id: String) -> Dictionary:
	var data: Dictionary = load_formations_data()
	if "formations" in data:
		var raw: Variant = data["formations"]
		if typeof(raw) == TYPE_ARRAY:
			for entry in raw:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var formation: Dictionary = entry
				if "id" in formation:
					if str(formation["id"]) == formation_id:
						return formation
	return {}


## Формирования раздела в порядке файла.
static func formations_for_section(section_code_value: String) -> Array:
	var result: Array = []
	var data: Dictionary = load_formations_data()
	if "formations" in data:
		var raw: Variant = data["formations"]
		if typeof(raw) == TYPE_ARRAY:
			for entry in raw:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var formation: Dictionary = entry
				if "section" in formation:
					if str(formation["section"]) == section_code_value:
						result.append(formation)
	return result


## Название формирования по id (неизвестный id — сам id).
static func formation_title(formation_id: String) -> String:
	var formation: Dictionary = formation_by_id(formation_id)
	if "title" in formation:
		return str(formation["title"])
	return formation_id


## Код раздела формирования по id ("" — записи нет).
static func formation_section(formation_id: String) -> String:
	var formation: Dictionary = formation_by_id(formation_id)
	if "section" in formation:
		return str(formation["section"])
	return ""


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
	_main_panel.name = "FormationPickerPanel"
	_main_panel.custom_minimum_size = Vector2(880, 0)
	_main_panel.set_meta("no_corners", true)
	_main_panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(_main_panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	_main_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	var header := _make_label("ВЫБОР ФОРМИРОВАНИЯ: %s" % section_title, 24, TEXT_COLOR, true)
	header.name = "HeaderLabel"
	header.clip_text = true
	box.add_child(header)

	var cards := HBoxContainer.new()
	cards.name = "CardsRow"
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	cards.add_theme_constant_override("separation", 16)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(cards)

	var formations: Array = formations_for_section(section_code)
	for entry in formations:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var formation: Dictionary = entry
		cards.add_child(_build_card(formation))
	if formations.size() == 0:
		var empty_label := _make_label("ДЛЯ ЭТОГО РАЗДЕЛА ФОРМИРОВАНИЯ НЕ ЗАДАНЫ", 14, MUTED_COLOR, true)
		empty_label.name = "EmptyLabel"
		cards.add_child(empty_label)

	var cancel_row := HBoxContainer.new()
	cancel_row.name = "CancelRow"
	cancel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(cancel_row)
	var cancel_button := _make_button("ОТМЕНА")
	cancel_button.name = "CancelButton"
	cancel_button.pressed.connect(_on_cancel_pressed)
	cancel_row.add_child(cancel_button)

	_build_corners()


## Карточка формирования: заголовок, подзаголовок, девиз, схема, стоимость и
## «ВЫБРАТЬ». Панель помечена no_corners; уголки есть только у главного окна.
func _build_card(formation: Dictionary) -> PanelContainer:
	var formation_id: String = _string_field(formation, "id", "")
	var card := PanelContainer.new()
	card.name = "FormationCard_%s" % formation_id
	card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.set_meta("no_corners", true)
	card.add_theme_stylebox_override("panel", _panel_style())
	var margin := MarginContainer.new()
	margin.name = "CardMargin"
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	card.add_child(margin)
	var box := VBoxContainer.new()
	box.name = "CardBox"
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title_label := _make_label(_string_field(formation, "title", formation_id), 18, TEXT_COLOR, true)
	title_label.name = "TitleLabel"
	title_label.clip_text = true
	box.add_child(title_label)

	var subtitle_label := _make_label(_string_field(formation, "subtitle_de", ""), 12, MUTED_COLOR, true)
	subtitle_label.name = "SubtitleLabel"
	subtitle_label.clip_text = true
	box.add_child(subtitle_label)

	var tagline_text: String = _string_field(formation, "tagline", "")
	var tagline_label := _make_label(tagline_text, 11, TEXT_COLOR, true)
	tagline_label.name = "TaglineLabel"
	tagline_label.clip_text = true
	tagline_label.tooltip_text = tagline_text
	box.add_child(tagline_label)

	var diagram := StructureDiagram.new()
	diagram.name = "StructureDiagram"
	diagram.custom_minimum_size = Vector2(0, DIAGRAM_HEIGHT)
	diagram.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diagram.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diagram.formation = formation
	box.add_child(diagram)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	var bottom := HBoxContainer.new()
	bottom.name = "BottomRow"
	bottom.add_theme_constant_override("separation", 10)
	box.add_child(bottom)

	var cost_label := _make_label("Стоимость: %d очк." % _formation_cost(formation), 12, ACCENT_COLOR, false)
	cost_label.name = "CostLabel"
	bottom.add_child(cost_label)
	var bottom_spacer := Control.new()
	bottom_spacer.name = "BottomSpacer"
	bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(bottom_spacer)
	var choose_button := _make_button("ВЫБРАТЬ")
	choose_button.name = "ChooseButton"
	choose_button.pressed.connect(_on_choose_pressed.bind(formation_id))
	bottom.add_child(choose_button)
	return card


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


func _formation_cost(formation: Dictionary) -> int:
	if "cost" in formation:
		return int(formation["cost"])
	return 0


func _string_field(source: Dictionary, key: String, fallback: String) -> String:
	if key in source:
		return str(source[key])
	return fallback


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


## Пересчитать позиции уголков по прямоугольнику главного окна. Позиция и размер
## панели берутся в координатах CenterContainer (он совпадает с началом окна),
## поэтому масштаб анимации открытия на расчёт не влияет.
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

func _on_choose_pressed(formation_id: String) -> void:
	if _closing == true:
		return
	formation_chosen.emit(formation_id)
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
# СХЕМА СТРУКТУРЫ (рисуется в _draw)
# ==========================================================================

## Схема дерева формирования: пунктирный штаб, командир и ячейки/взводы.
## Каждая надпись — отдельный draw_string; многострочность не используется.
class StructureDiagram extends Control:
	const C_BORDER := Color(0.243, 0.557, 0.388)
	const C_LINE := Color(0.243, 0.557, 0.388, 0.8)
	const C_RADIO := Color(0.784, 0.710, 0.376)
	const C_TEXT := Color(0.85, 1.0, 0.9)
	const C_BG := Color(0.0, 0.05, 0.02, 0.85)

	var formation: Dictionary = {}

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 120.0 or h < 140.0:
			return
		var font: Font = get_theme_default_font()
		if font == null:
			font = ThemeDB.fallback_font

		var hq_title: String = _text_field(formation, "hq_title", "ШТАБ БАТАЛЬОНА")
		var hq_w: float = minf(160.0, w * 0.48)
		var hq_rect: Rect2 = Rect2((w - hq_w) * 0.5, 8.0, hq_w, 22.0)
		_draw_fill(hq_rect, C_BG)
		_draw_dashed_rect(hq_rect, C_BORDER, 1.0)
		_draw_text_centered(font, hq_title, hq_rect, 8, C_TEXT)

		var commander: Dictionary = _dict_field(formation, "commander")
		var commander_title: String = _text_field(commander, "title", "КОМАНДИР")
		var cmd_w: float = minf(208.0, w - 24.0)
		var cmd_rect: Rect2 = Rect2((w - cmd_w) * 0.5, 64.0, cmd_w, 24.0)
		_draw_fill(cmd_rect, C_BG)
		_draw_frame(cmd_rect, C_BORDER, 1.0)
		_draw_text_centered(font, commander_title, cmd_rect, 8, C_TEXT)

		var radio_from: Vector2 = Vector2(hq_rect.position.x + hq_rect.size.x * 0.5, hq_rect.position.y + hq_rect.size.y)
		var radio_to: Vector2 = Vector2(cmd_rect.position.x + cmd_rect.size.x * 0.5, cmd_rect.position.y)
		draw_line(radio_from, radio_to, C_RADIO, 1.5)

		var kind: String = _text_field(formation, "kind", "platoon")
		if kind == "company":
			_draw_company(font, w, cmd_rect)
		else:
			_draw_platoon(font, w, cmd_rect)

	## Взвод: от командира четыре сплошные зелёные линии к четырём ячейкам.
	func _draw_platoon(font: Font, w: float, cmd_rect: Rect2) -> void:
		var slots: Array = _array_field(formation, "slots")
		var count: int = slots.size()
		if count <= 0:
			return
		var margin: float = 4.0
		var gap: float = 6.0
		var slot_w: float = (w - margin * 2.0 - gap * float(count - 1)) / float(count)
		var slot_h: float = 30.0
		var slot_y: float = 148.0
		var cmd_bottom: Vector2 = Vector2(cmd_rect.position.x + cmd_rect.size.x * 0.5, cmd_rect.position.y + cmd_rect.size.y)
		for index in range(count):
			var raw_slot: Variant = slots[index]
			if typeof(raw_slot) != TYPE_DICTIONARY:
				continue
			var slot: Dictionary = raw_slot
			var slot_rect: Rect2 = Rect2(margin + float(index) * (slot_w + gap), slot_y, slot_w, slot_h)
			var slot_top: Vector2 = Vector2(slot_rect.position.x + slot_rect.size.x * 0.5, slot_rect.position.y)
			draw_line(cmd_bottom, slot_top, C_LINE, 1.0)
			_draw_fill(slot_rect, C_BG)
			_draw_frame(slot_rect, C_BORDER, 1.0)
			_draw_text_centered(font, _text_field(slot, "title", ""), slot_rect, 8, C_TEXT)

	## Рота: три взвода по три маленьких отделения (пунктир) и слот придания.
	func _draw_company(font: Font, w: float, cmd_rect: Rect2) -> void:
		var platoons: Array = _array_field(formation, "platoons")
		var extra: Dictionary = _dict_field(formation, "extra")
		var has_extra: bool = "id" in extra
		var columns: int = platoons.size()
		if has_extra == true:
			columns += 1
		if columns <= 0:
			return
		var margin: float = 3.0
		var gap: float = 5.0
		var col_w: float = (w - margin * 2.0 - gap * float(columns - 1)) / float(columns)
		var top: float = 118.0
		var cmd_bottom: Vector2 = Vector2(cmd_rect.position.x + cmd_rect.size.x * 0.5, cmd_rect.position.y + cmd_rect.size.y)
		for index in range(platoons.size()):
			var raw_platoon: Variant = platoons[index]
			if typeof(raw_platoon) != TYPE_DICTIONARY:
				continue
			var platoon: Dictionary = raw_platoon
			var platoon_rect: Rect2 = Rect2(margin + float(index) * (col_w + gap), top, col_w, 22.0)
			draw_line(cmd_bottom, Vector2(platoon_rect.position.x + platoon_rect.size.x * 0.5, platoon_rect.position.y), C_LINE, 1.0)
			_draw_fill(platoon_rect, C_BG)
			_draw_frame(platoon_rect, C_BORDER, 1.0)
			_draw_text_centered(font, _text_field(platoon, "title", ""), platoon_rect, 8, C_TEXT)

			var squad_count: int = 3
			if "squads" in platoon:
				squad_count = int(platoon["squads"])
			if squad_count < 1:
				squad_count = 1
			var sub_w: float = 16.0
			var sub_h: float = 10.0
			var sub_gap: float = 4.0
			var sub_total: float = float(squad_count) * sub_w + float(squad_count - 1) * sub_gap
			var sub_start: float = platoon_rect.position.x + (platoon_rect.size.x - sub_total) * 0.5
			var platoon_bottom: Vector2 = Vector2(platoon_rect.position.x + platoon_rect.size.x * 0.5, platoon_rect.position.y + platoon_rect.size.y)
			for sub_index in range(squad_count):
				var sub_rect: Rect2 = Rect2(sub_start + float(sub_index) * (sub_w + sub_gap), 158.0, sub_w, sub_h)
				var sub_top: Vector2 = Vector2(sub_rect.position.x + sub_rect.size.x * 0.5, sub_rect.position.y)
				_draw_dashed_line(platoon_bottom, sub_top, C_LINE, 1.0, 2.0, 2.0)
				_draw_fill(sub_rect, C_BG)
				_draw_frame(sub_rect, C_BORDER, 1.0)
		if has_extra == true:
			var extra_index: int = platoons.size()
			var extra_rect: Rect2 = Rect2(margin + float(extra_index) * (col_w + gap), top, col_w, 34.0)
			draw_line(cmd_bottom, Vector2(extra_rect.position.x + extra_rect.size.x * 0.5, extra_rect.position.y), C_LINE, 1.0)
			_draw_fill(extra_rect, C_BG)
			_draw_frame(extra_rect, C_BORDER, 1.0)
			_draw_slash_title(font, _text_field(extra, "title", ""), extra_rect, 8, C_TEXT)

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

	func _draw_text_centered(font: Font, text: String, area: Rect2, font_size: int, color: Color) -> void:
		var baseline_y: float = area.position.y + (area.size.y + float(font_size) * 0.75) * 0.5
		draw_string(font, Vector2(area.position.x, baseline_y), text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x, font_size, color)

	## Заголовок слота придания с « / » рисуется двумя отдельными строками.
	func _draw_slash_title(font: Font, text: String, rect: Rect2, font_size: int, color: Color) -> void:
		var split_at: int = text.find(" / ")
		if split_at < 0:
			_draw_text_centered(font, text, rect, font_size, color)
			return
		var first: String = text.substr(0, split_at + 2)
		var second: String = text.substr(split_at + 3)
		var line_font: int = font_size - 1
		var half_h: float = rect.size.y * 0.5
		_draw_text_centered(font, first, Rect2(rect.position.x, rect.position.y, rect.size.x, half_h), line_font, color)
		_draw_text_centered(font, second, Rect2(rect.position.x, rect.position.y + half_h, rect.size.x, half_h), line_font, color)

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

	func _array_field(source: Dictionary, key: String) -> Array:
		if key in source:
			var raw: Variant = source[key]
			if typeof(raw) == TYPE_ARRAY:
				return raw
		return []
