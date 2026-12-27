extends Control
## Окно настроек (v1). Вкладка «Графика» реально применяет настройки,
## вкладки «Звук» и «Управление» — заглушки WIP.
## Color grading и film grain обязательны и тумблеров не имеют.
## Рендерер (Forward+ / Compatibility) применяется только перезапуском игры;
## сглаживание 3D (MSAA/TAA) применяется к Viewport через Settings.apply_viewport_aa().

const TAB_TITLES := ["Графика", "Звук", "Управление"]
const CUSTOM_PRESET_TITLE := "custom"
## CLEAN-1: значения теней в порядке пунктов OptionButton. "off" — из
## Settings.SHADOWS_OFF / пресета potato; раньше молча маппился в "low".
const SHADOW_ITEMS := ["low", "high", "off"]

## Рендерер: значения Settings.renderer в порядке пунктов OptionButton.
const RENDERER_ITEMS := ["forward_plus", "gl_compatibility"]
const RENDERER_TITLES := {
	"forward_plus": "Forward+ (Vulkan)",
	"gl_compatibility": "Compatibility (OpenGL)",
}
const RENDERER_TOOLTIP := "Применяется после перезапуска игры"
## Сглаживание: подписи пунктов по значениям Settings.anti_aliasing
## (порядок — Settings.AA_ITEMS, в конце «Выкл» / Settings.AA_OFF).
const AA_TITLES := {
	"msaa2": "MSAA 2×",
	"msaa4": "MSAA 4×",
	"msaa8": "MSAA 8×",
	"taa": "TAA",
	"off": "Выкл",
}
const TAA_TOOLTIP := "TAA: сглаживание в движении, слегка смягчает картинку"

@onready var tabs: TabContainer = %Tabs
@onready var preset_option: OptionButton = %PresetOption
@onready var scale_slider: HSlider = %RenderScaleSlider
@onready var scale_value_label: Label = %RenderScaleValue
@onready var shadows_option: OptionButton = %ShadowsOption
@onready var vignette_check: CheckBox = %VignetteCheck
@onready var scanlines_check: CheckBox = %ScanlinesCheck
@onready var chromatic_check: CheckBox = %ChromaticCheck
@onready var vertex_snap_check: CheckBox = %VertexSnapCheck
@onready var apply_button: Button = %ApplyButton
@onready var back_button: Button = %BackButton
## Разрешение окна и эксклюзивный fullscreen (создаются кодом).
var resolution_row: HBoxContainer = null
var resolution_option: OptionButton = null
var exclusive_fullscreen_check: CheckBox = null
## v14: режим нижнего UI (LEGACY/MODERN), создаётся кодом.
var ui_mode_row: HBoxContainer = null
var ui_mode_option: OptionButton = null
const UI_MODE_ITEMS := ["LEGACY", "MODERN"]
## Рендерер и сглаживание 3D (создаются кодом).
var renderer_row: HBoxContainer = null
var renderer_option: OptionButton = null
var aa_row: HBoxContainer = null
var aa_option: OptionButton = null
## Подтверждение смены рендерера (перезапуск игры), создаётся кодом.
var renderer_confirm: AcceptDialog = null


func _ready() -> void:
	UISkin.decorate(self)
	for i in TAB_TITLES.size():
		tabs.set_tab_title(i, TAB_TITLES[i])

	for preset_name in Settings.get_preset_names():
		preset_option.add_item(preset_name)
	preset_option.add_item(CUSTOM_PRESET_TITLE)

	shadows_option.add_item("low")
	shadows_option.add_item("high")
	shadows_option.add_item("off")

	_build_window_controls()
	_build_ui_mode_row()
	_build_renderer_controls()
	_sync_from_settings()

	preset_option.item_selected.connect(_on_preset_selected)
	scale_slider.value_changed.connect(_on_scale_changed)
	shadows_option.item_selected.connect(_on_shadows_selected)
	vignette_check.toggled.connect(_on_vignette_toggled)
	scanlines_check.toggled.connect(_on_scanlines_toggled)
	chromatic_check.toggled.connect(_on_chromatic_toggled)
	vertex_snap_check.toggled.connect(_on_vertex_snap_toggled)
	if renderer_option != null:
		renderer_option.item_selected.connect(_on_renderer_selected)
	if aa_option != null:
		aa_option.item_selected.connect(_on_aa_selected)
	if resolution_option != null:
		resolution_option.item_selected.connect(_on_resolution_selected)
	if exclusive_fullscreen_check != null:
		exclusive_fullscreen_check.toggled.connect(_on_exclusive_fullscreen_toggled)
	if ui_mode_option != null:
		ui_mode_option.item_selected.connect(_on_ui_mode_selected)
	apply_button.pressed.connect(_on_apply_pressed)
	back_button.pressed.connect(_on_back_pressed)


## Разрешение окна (HBox Label + OptionButton) и чекбокс «Exclusive fullscreen»
## в «Графике» после Vertex snap. Создаются кодом, .tscn не правим.
func _build_window_controls() -> void:
	var graphics_tab := tabs.get_node_or_null("GraphicsTab") as VBoxContainer
	if graphics_tab == null:
		return

	resolution_row = HBoxContainer.new()
	resolution_row.name = "ResolutionRow"
	resolution_row.add_theme_constant_override("separation", 12)

	var resolution_label := Label.new()
	resolution_label.name = "ResolutionLabel"
	resolution_label.text = "Разрешение"
	resolution_label.custom_minimum_size = Vector2(200, 0)
	resolution_row.add_child(resolution_label)

	resolution_option = OptionButton.new()
	resolution_option.name = "ResolutionOption"
	resolution_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resolution_row.add_child(resolution_option)

	for resolution in Settings.RESOLUTIONS:
		resolution_option.add_item("%d x %d" % [resolution.x, resolution.y])

	graphics_tab.add_child(resolution_row)

	exclusive_fullscreen_check = CheckBox.new()
	exclusive_fullscreen_check.name = "ExclusiveFullscreenCheck"
	exclusive_fullscreen_check.text = "Exclusive fullscreen"
	exclusive_fullscreen_check.tooltip_text = (
		"Запускать игру в эксклюзивном полноэкранном режиме "
		+ "(разрешение берётся из списка выше)."
	)
	graphics_tab.add_child(exclusive_fullscreen_check)

	# Юнит-2: тумблера «Оптимизация мира» больше нет — оба контрола ставим
	# сразу после Vertex snap (единственный тумблер эффектов над ними).
	var anchor_index := vertex_snap_check.get_index()
	graphics_tab.move_child(resolution_row, anchor_index + 1)
	graphics_tab.move_child(exclusive_fullscreen_check, anchor_index + 2)


## v14: строка «ИНТЕРФЕЙС: LEGACY / MODERN». Создаётся кодом, .tscn не правим.
## Применяется сразу (сигнал Settings.ui_mode_changed → battle_hud перестраивает
## нижнюю панель без перезапуска сцены).
func _build_ui_mode_row() -> void:
	var graphics_tab := tabs.get_node_or_null("GraphicsTab") as VBoxContainer
	if graphics_tab == null:
		return
	ui_mode_row = HBoxContainer.new()
	ui_mode_row.name = "UiModeRow"
	ui_mode_row.add_theme_constant_override("separation", 12)

	var ui_label := Label.new()
	ui_label.name = "UiModeLabel"
	ui_label.text = "ИНТЕРФЕЙС"
	ui_label.custom_minimum_size = Vector2(200, 0)
	ui_mode_row.add_child(ui_label)

	ui_mode_option = OptionButton.new()
	ui_mode_option.name = "UiModeOption"
	ui_mode_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in UI_MODE_ITEMS:
		ui_mode_option.add_item(item)
	ui_mode_row.add_child(ui_mode_option)
	graphics_tab.add_child(ui_mode_row)
	# После exclusive fullscreen (anchor — последний из window-контролов).
	var anchor_index := exclusive_fullscreen_check.get_index() if exclusive_fullscreen_check != null else -1
	if anchor_index >= 0:
		graphics_tab.move_child(ui_mode_row, anchor_index + 1)


## Строки «РЕНДЕРЕР» и «СГЛАЖИВАНИЕ» в «Графике» сразу после пресета.
## Создаются кодом, .tscn не правим.
func _build_renderer_controls() -> void:
	var graphics_tab := tabs.get_node_or_null("GraphicsTab") as VBoxContainer
	if graphics_tab == null:
		return

	renderer_row = HBoxContainer.new()
	renderer_row.name = "RendererRow"
	renderer_row.add_theme_constant_override("separation", 12)

	var renderer_label := Label.new()
	renderer_label.name = "RendererLabel"
	renderer_label.text = "РЕНДЕРЕР"
	renderer_label.custom_minimum_size = Vector2(200, 0)
	renderer_row.add_child(renderer_label)

	renderer_option = OptionButton.new()
	renderer_option.name = "RendererOption"
	renderer_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	renderer_option.tooltip_text = RENDERER_TOOLTIP
	for renderer_id in RENDERER_ITEMS:
		renderer_option.add_item(String(RENDERER_TITLES.get(renderer_id, renderer_id)))
	renderer_row.add_child(renderer_option)
	graphics_tab.add_child(renderer_row)

	aa_row = HBoxContainer.new()
	aa_row.name = "AntiAliasingRow"
	aa_row.add_theme_constant_override("separation", 12)

	var aa_label := Label.new()
	aa_label.name = "AntiAliasingLabel"
	aa_label.text = "СГЛАЖИВАНИЕ"
	aa_label.custom_minimum_size = Vector2(200, 0)
	aa_row.add_child(aa_label)

	aa_option = OptionButton.new()
	aa_option.name = "AntiAliasingOption"
	aa_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var aa_values := _aa_option_values()
	for aa_id in aa_values:
		aa_option.add_item(String(AA_TITLES.get(aa_id, aa_id)))
	var taa_index := aa_values.find("taa")
	if taa_index >= 0:
		aa_option.set_item_tooltip(taa_index, TAA_TOOLTIP)
	aa_row.add_child(aa_option)
	graphics_tab.add_child(aa_row)

	# Оба ряда — сразу после пресета (в начало вкладки «Графика»).
	var preset_row := graphics_tab.get_node_or_null("PresetRow")
	if preset_row != null:
		var preset_index := preset_row.get_index()
		graphics_tab.move_child(renderer_row, preset_index + 1)
		graphics_tab.move_child(aa_row, preset_index + 2)


## Значения пунктов «СГЛАЖИВАНИЕ»: Settings.AA_ITEMS, затем «Выкл» (AA_OFF).
func _aa_option_values() -> Array:
	var values: Array = Settings.AA_ITEMS.duplicate()
	values.append(Settings.AA_OFF)
	return values


## Подсказка про TAA: у пункта списка и у контрола, когда TAA выбран.
func _update_aa_tooltip() -> void:
	if aa_option == null:
		return
	aa_option.tooltip_text = TAA_TOOLTIP if Settings.anti_aliasing == "taa" else ""


func _on_ui_mode_selected(index: int) -> void:
	if index < 0 or index >= UI_MODE_ITEMS.size():
		return
	Settings.set_ui_mode(
		Settings.UI_MODE_LEGACY if UI_MODE_ITEMS[index] == "LEGACY" else Settings.UI_MODE_MODERN
	)


func _sync_from_settings() -> void:
	scale_slider.set_value_no_signal(Settings.render_scale)
	_update_scale_label()
	var shadow_index := SHADOW_ITEMS.find(Settings.shadows)
	shadows_option.select(shadow_index if shadow_index >= 0 else 0)
	vignette_check.set_pressed_no_signal(Settings.vignette)
	scanlines_check.set_pressed_no_signal(Settings.scanlines)
	chromatic_check.set_pressed_no_signal(Settings.chromatic)
	vertex_snap_check.set_pressed_no_signal(Settings.vertex_snap)
	if resolution_option != null:
		var index := _find_resolution_index(Settings.window_width, Settings.window_height)
		if index < 0:
			index = _find_resolution_index(
				Settings.WINDOW_WIDTH_DEFAULT,
				Settings.WINDOW_HEIGHT_DEFAULT
			)
		resolution_option.select(index if index >= 0 else 0)
	if exclusive_fullscreen_check != null:
		exclusive_fullscreen_check.set_pressed_no_signal(Settings.exclusive_fullscreen)
	if ui_mode_option != null:
		ui_mode_option.select(
			0 if Settings.ui_mode == Settings.UI_MODE_LEGACY else 1
		)
	if renderer_option != null:
		var renderer_index := RENDERER_ITEMS.find(Settings.renderer)
		renderer_option.select(renderer_index if renderer_index >= 0 else 0)
	if aa_option != null:
		var aa_values := _aa_option_values()
		var aa_index := aa_values.find(Settings.anti_aliasing)
		if aa_index < 0:
			aa_index = aa_values.find(Settings.AA_DEFAULT)
		aa_option.select(aa_index)
		_update_aa_tooltip()
	_refresh_preset_selection()


## Индекс разрешения в Settings.RESOLUTIONS или -1.
func _find_resolution_index(width: int, height: int) -> int:
	var resolutions: Array = Settings.RESOLUTIONS
	for i in resolutions.size():
		var resolution: Vector2i = resolutions[i]
		if resolution.x == width and resolution.y == height:
			return i
	return -1


func _refresh_preset_selection() -> void:
	var preset_names: Array = Settings.get_preset_names()
	var matched: String = Settings.find_matching_preset()
	var index := preset_names.size() # индекс "custom" — последний пункт
	if matched != "":
		for i in preset_names.size():
			if String(preset_names[i]) == matched:
				index = i
				break
	preset_option.select(index)


func _update_scale_label() -> void:
	scale_value_label.text = "%.2f" % scale_slider.value


func _on_preset_selected(index: int) -> void:
	var preset_name := preset_option.get_item_text(index)
	if preset_name == CUSTOM_PRESET_TITLE:
		return
	if Settings.apply_preset(preset_name):
		_sync_from_settings()


func _on_scale_changed(value: float) -> void:
	Settings.render_scale = value
	_update_scale_label()
	_refresh_preset_selection()


func _on_shadows_selected(index: int) -> void:
	if index < 0 or index >= SHADOW_ITEMS.size():
		return
	Settings.shadows = SHADOW_ITEMS[index]
	_refresh_preset_selection()


## Рендерер только запоминается: применяется перезапуском на «Применить».
func _on_renderer_selected(index: int) -> void:
	if index < 0 or index >= RENDERER_ITEMS.size():
		return
	Settings.renderer = String(RENDERER_ITEMS[index])


func _on_aa_selected(index: int) -> void:
	var aa_values := _aa_option_values()
	if index < 0 or index >= aa_values.size():
		return
	Settings.anti_aliasing = String(aa_values[index])
	_update_aa_tooltip()
	_refresh_preset_selection()


func _on_vignette_toggled(pressed: bool) -> void:
	Settings.vignette = pressed


func _on_scanlines_toggled(pressed: bool) -> void:
	Settings.scanlines = pressed


func _on_chromatic_toggled(pressed: bool) -> void:
	Settings.chromatic = pressed


func _on_vertex_snap_toggled(pressed: bool) -> void:
	Settings.vertex_snap = pressed


## Разрешение применяется сразу, чтобы изменение окна было видно. Перезапуск
## рендерера здесь не нужен: он подтверждается только на «Применить».
func _on_resolution_selected(index: int) -> void:
	if resolution_option == null:
		return
	var resolutions: Array = Settings.RESOLUTIONS
	if index < 0 or index >= resolutions.size():
		return
	var resolution: Vector2i = resolutions[index]
	Settings.window_width = resolution.x
	Settings.window_height = resolution.y
	Settings.apply(false)


## Галочка эксклюзивного fullscreen; сохраняется на «Применить».
func _on_exclusive_fullscreen_toggled(pressed: bool) -> void:
	Settings.exclusive_fullscreen = pressed
	Settings.apply(false)


func _on_apply_pressed() -> void:
	# Смена рендерера возможна только перезапуском — спрашиваем подтверждение.
	if Settings.renderer != Settings.get_active_renderer():
		_show_renderer_confirm()
		return
	Settings.apply()
	Settings.save_settings()


## Диалог подтверждения перезапуска для смены рендерера.
func _show_renderer_confirm() -> void:
	if renderer_confirm != null and renderer_confirm.visible:
		return
	if renderer_confirm == null:
		renderer_confirm = AcceptDialog.new()
		renderer_confirm.name = "RendererRestartDialog"
		renderer_confirm.title = "Смена рендерера"
		renderer_confirm.dialog_text = "Для смены рендерера игра перезапустится. Продолжить?"
		renderer_confirm.ok_button_text = "ОК"
		renderer_confirm.add_cancel_button("Отмена")
		renderer_confirm.exclusive = true
		renderer_confirm.theme = theme
		renderer_confirm.confirmed.connect(_on_renderer_restart_confirmed)
		renderer_confirm.canceled.connect(_on_renderer_restart_canceled)
		add_child(renderer_confirm)
	renderer_confirm.popup_centered()


## «ОК»: сохраняем выбор до перезапуска (новый процесс читает settings.cfg)
## и применяем — Settings.apply() перезапустит игру с новым рендерером.
func _on_renderer_restart_confirmed() -> void:
	Settings.save_settings()
	Settings.apply()


## «Отмена»: возвращаем в списке рендерер, с которым игра уже запущена.
func _on_renderer_restart_canceled() -> void:
	Settings.renderer = Settings.get_active_renderer()
	_sync_from_settings()


func _on_back_pressed() -> void:
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
