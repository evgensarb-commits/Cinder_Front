class_name SquadPanel
extends CanvasLayer

## HUD-окошечко отряда в левом нижнем углу (CONCEPT.md §4a — осмотр отряда).
## Показывает портрет командира (плейсхолдер) и статы отряда из data/*.json.
## Индивидуальные имена/статы бойцов — следующий шаг, здесь только командир + сводка.

const PORTRAIT_SIZE: int = 96
## Высота нижней панели отряда (SquadRosterBar). Старая панель поднимается над ней.
const ROSTER_BAR_HEIGHT: float = 206.0

var _panel: PanelContainer
var _portrait: TextureRect
var _name_label: Label
var _rank_label: Label
var _stats_label: Label
var _squad: Squad
var _fire_mode_button: Button
var _fire_mode_popup: PopupMenu
## POLY-1.5: кнопка окопки.
var _dig_button: Button
## INF-3: переключатель режима пулемёта.
var _mg_mode_button: Button


func _ready() -> void:
	_build()
	set_squad(null)


## Показать отряд в панели. null — пустое состояние.
func set_squad(squad: Squad) -> void:
	_squad = squad
	_refresh()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	# INF-1: снизу теперь нижняя панель отряда (SquadRosterBar, 206 px).
	# Старую панель поднимаем НАД ней, чтобы они не перекрывались.
	_panel.offset_left = 14.0
	_panel.offset_top = -178.0 - ROSTER_BAR_HEIGHT
	_panel.offset_right = 400.0
	_panel.offset_bottom = -14.0 - ROSTER_BAR_HEIGHT
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.07, 0.82)
	style.border_color = Color(0.55, 0.62, 0.42, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(row)

	_portrait = TextureRect.new()
	_portrait.name = "Portrait"
	_portrait.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.texture = ImageTexture.create_from_image(_make_portrait_image(PORTRAIT_SIZE))
	row.add_child(_portrait)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)

	_name_label = _make_label(18, Color(0.95, 0.93, 0.80))
	_name_label.name = "CommanderName"
	column.add_child(_name_label)

	_rank_label = _make_label(13, Color(0.72, 0.80, 0.60))
	_rank_label.name = "CommanderRank"
	column.add_child(_rank_label)

	_stats_label = _make_label(13, Color(0.85, 0.86, 0.76))
	_stats_label.name = "SquadStats"
	column.add_child(_stats_label)

	# INF-3 UI: переключатель режима огня перенесён в правый блок действий
	# (SquadActionPanel). Левая панель теперь только информация об отряде.


## INF-3 — переключатель режима пулемёта (длинные / короткие очереди).
## Показывается только если у отряда есть включённый пулемёт.
func _build_mg_mode_button(parent: Container) -> void:
	_mg_mode_button = Button.new()
	_mg_mode_button.name = "MgModeButton"
	_mg_mode_button.text = "Пулемёт: длинные ▸"
	_mg_mode_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_mg_mode_button.custom_minimum_size = Vector2(0, 24)
	_mg_mode_button.add_theme_font_size_override("font_size", 12)
	_mg_mode_button.tooltip_text = "Переключить режим: длинные (−20 точности, +подавление) / короткие (+10 точности)"
	_mg_mode_button.pressed.connect(_on_mg_mode_button_pressed)
	_mg_mode_button.visible = false
	parent.add_child(_mg_mode_button)


func _on_mg_mode_button_pressed() -> void:
	if _squad == null:
		return
	var mg: WeaponGroup = _squad.weapon_groups.get("mg")
	if mg == null:
		return
	mg.toggle_fire_mode()
	print("[ПУЛЕМЁТ] режим → %s (точность %+.0f пт)" % [
		mg.fire_mode_label(), mg.accuracy_modifier()])
	_mg_mode_button.text = "Пулемёт: %s ▸" % mg.fire_mode_label()


## POLY-1.5 — кнопка «Окопаться» / «Докопать».
## Окопка: 30 с, слотов = живых бойцов. «Докопать» — когда свободных слотов
## меньше живых бойцов. Прогресс показывается на нижней панели.
func _build_dig_button(parent: Container) -> void:
	_dig_button = Button.new()
	_dig_button.name = "DigButton"
	_dig_button.text = "Окопаться"
	_dig_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_dig_button.custom_minimum_size = Vector2(0, 24)
	_dig_button.add_theme_font_size_override("font_size", 12)
	_dig_button.pressed.connect(_on_dig_button_pressed)
	parent.add_child(_dig_button)


func _on_dig_button_pressed() -> void:
	if _squad == null:
		return
	if _squad.is_digging():
		_squad.cancel_digging("игрок")
		_refresh_dig_button()
		return
	# Если есть готовый окоп с нехваткой слотов — копаем дополнительно.
	var place: CoverPlace = _squad.current_cover_place()
	var needs_more := place != null and place.def != null \
		and place.def.id == "foxhole" and place.free_slots() < _squad.alive_count()
	if needs_more:
		_squad.start_digging_more()
	else:
		_squad.start_digging()
	_refresh_dig_button()


func _process(_delta: float) -> void:
	_refresh_dig_button()


func _refresh_dig_button() -> void:
	if _dig_button == null or _squad == null:
		return
	if _squad.is_digging():
		_dig_button.text = "Отменить окопку (%.0f%%)" % (_squad.dig_progress * 100.0)
		return
	var place: CoverPlace = _squad.current_cover_place()
	var needs_more := place != null and place.def != null \
		and place.def.id == "foxhole" and place.free_slots() < _squad.alive_count()
	_dig_button.text = "Докопать" if needs_more else "Окопаться"


## Кнопка-переключатель режима огня (M2.5, автор): выпадает ВВЕРХ списком
## ровно из трёх пунктов — огонь без приказа / ответный огонь / не стрелять.
func _build_fire_mode_button(parent: Container) -> void:
	var wrapper := Control.new()
	wrapper.name = "FireModeWrapper"
	wrapper.mouse_filter = Control.MOUSE_FILTER_STOP
	wrapper.custom_minimum_size = Vector2(0, 26)
	parent.add_child(wrapper)

	_fire_mode_button = Button.new()
	_fire_mode_button.name = "FireModeButton"
	_fire_mode_button.text = FirePolicy.label(FirePolicy.Mode.FIRE_AT_WILL) + " ▾"
	_fire_mode_button.flat = false
	_fire_mode_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_fire_mode_button.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_fire_mode_button.offset_bottom = 26.0
	_fire_mode_button.add_theme_font_size_override("font_size", 13)
	_fire_mode_button.pressed.connect(_on_fire_mode_button_pressed)
	wrapper.add_child(_fire_mode_button)

	# Попап-список: open_upward — выпадает ВВЕРХ, как просил автор.
	_fire_mode_popup = PopupMenu.new()
	_fire_mode_popup.name = "FireModePopup"
	_fire_mode_popup.add_theme_font_size_override("font_size", 13)
	for mode in FirePolicy.ORDER:
		_fire_mode_popup.add_item(FirePolicy.label(mode), mode)
	_fire_mode_popup.index_pressed.connect(_on_fire_mode_selected)
	add_child(_fire_mode_popup)


func _on_fire_mode_button_pressed() -> void:
	if _squad == null or _fire_mode_popup == null:
		return
	var button_rect := _fire_mode_button.get_global_rect()
	# Позиция так, чтобы список раскрылся НАД кнопкой.
	var popup_size := _fire_mode_popup.get_contents_minimum_size()
	var position := Vector2(button_rect.position.x, button_rect.position.y - popup_size.y)
	_fire_mode_popup.reset_size()
	_fire_mode_popup.popup(Rect2i(position, Vector2(button_rect.size.x, popup_size.y)))


func _on_fire_mode_selected(index: int) -> void:
	if _squad == null:
		return
	var mode := index as FirePolicy.Mode
	_squad.fire_mode = mode
	print("[РЕЖИМ ОГНЯ] '%s': %s" % [_squad.squad_id, FirePolicy.label(mode)])
	_refresh()


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _refresh() -> void:
	if _name_label == null:
		return
	if _squad == null:
		_name_label.text = "Отряд не выбран"
		_rank_label.text = "ЛКМ — рамка/клик по кругу или стрелке"
		_stats_label.text = ""

		if _dig_button != null:
			_dig_button.disabled = true
		return

	var summary: Dictionary = _squad.get_summary()
	_name_label.text = "Командир: %s" % _squad.get_commander_name()
	_rank_label.text = "Отделение '%s' · %d бойцов · %s" % [
		_squad.squad_id,
		int(summary.get("count", 0)),
		str(summary.get("armor_tier", "—"))
	]
	var range_text := "—"
	if _squad.weapons_set != null:
		range_text = "%.0f / %.0f м" % [
			_squad.weapons_set.range_vs_infantry,
			_squad.weapons_set.range_vs_vehicle if _squad.weapons_set.can_engage_vehicles else 0.0
		]
	_stats_label.text = "Точность %.2f   Реакция %.2f\nСкорость %.1f м/с   Обзор %.0f м\nДальность (пех/тех): %s" % [
		float(summary.get("accuracy", 0.0)),
		float(summary.get("reaction", 0.0)),
		float(summary.get("move_speed", 0.0)),
		float(summary.get("view_radius", 0.0)),
		range_text,
	]

	# ВАЖНО: снять disabled, иначе кнопка остаётся мёртвой после выбора отряда
	# (была отключена в ветке «отряд не выбран»).
	if _dig_button != null:
		_dig_button.disabled = false
	_refresh_dig_button()
	if _mg_mode_button != null:
		var mg: WeaponGroup = _squad.weapon_groups.get("mg")
		_mg_mode_button.visible = mg != null and mg.enabled
		if mg != null:
			_mg_mode_button.text = "Пулемёт: %s ▸" % mg.fire_mode_label()


func _set_fire_button_enabled(enabled: bool) -> void:
	if _fire_mode_button != null:
		_fire_mode_button.disabled = not enabled


## Плейсхолдер портрета: силуэт «лицо + плечи» в палитре полигона.
func _make_portrait_image(size: int) -> Image:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var background := Color(0.15, 0.15, 0.13, 1.0)
	var shoulder := Color(0.28, 0.31, 0.23, 1.0)
	var skin := Color(0.60, 0.53, 0.42, 1.0)
	var helmet := Color(0.34, 0.36, 0.26, 1.0)
	image.fill(background)

	# Плечи.
	var shoulder_top := int(size * 0.64)
	for y in range(shoulder_top, size):
		for x in range(int(size * 0.14), int(size * 0.86)):
			image.set_pixel(x, y, shoulder)

	# Голова.
	var cx := size / 2
	var cy := int(size * 0.42)
	var radius := int(size * 0.20)
	for y in range(size):
		for x in range(size):
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= radius * radius:
				image.set_pixel(x, y, skin)

	# Каска (верхняя половина головы) — читаемый силуэт без арта.
	for y in range(size):
		for x in range(size):
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= radius * radius and y < cy - int(radius * 0.15):
				image.set_pixel(x, y, helmet)

	# Рамка-плейсхолдер.
	var border := Color(0.55, 0.62, 0.42, 1.0)
	for i in range(size):
		image.set_pixel(i, 0, border)
		image.set_pixel(i, size - 1, border)
		image.set_pixel(0, i, border)
		image.set_pixel(size - 1, i, border)
	return image
