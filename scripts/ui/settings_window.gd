extends Control
## Окно настроек (v1). Вкладка «Графика» реально применяет настройки,
## вкладки «Звук» и «Управление» — заглушки WIP.
## Color grading и film grain обязательны и тумблеров не имеют.

const TAB_TITLES := ["Графика", "Звук", "Управление"]
const CUSTOM_PRESET_TITLE := "custom"
## CLEAN-1: значения теней в порядке пунктов OptionButton. "off" — из
## Settings.SHADOWS_OFF / пресета potato; раньше молча маппился в "low".
const SHADOW_ITEMS := ["low", "high", "off"]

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
## PERF-4: тумблер WORLD_THROTTLE (создаётся кодом, чтобы не менять .tscn).
var world_throttle_check: CheckBox = null
## Разрешение окна и эксклюзивный fullscreen (тоже создаются кодом).
var resolution_row: HBoxContainer = null
var resolution_option: OptionButton = null
var exclusive_fullscreen_check: CheckBox = null
## v14: режим нижнего UI (LEGACY/MODERN), создаётся кодом.
var ui_mode_row: HBoxContainer = null
var ui_mode_option: OptionButton = null
const UI_MODE_ITEMS := ["LEGACY", "MODERN"]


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

	_build_world_throttle_check()
	_build_window_controls()
	_build_ui_mode_row()
	_sync_from_settings()

	preset_option.item_selected.connect(_on_preset_selected)
	scale_slider.value_changed.connect(_on_scale_changed)
	shadows_option.item_selected.connect(_on_shadows_selected)
	vignette_check.toggled.connect(_on_vignette_toggled)
	scanlines_check.toggled.connect(_on_scanlines_toggled)
	chromatic_check.toggled.connect(_on_chromatic_toggled)
	vertex_snap_check.toggled.connect(_on_vertex_snap_toggled)
	if world_throttle_check != null:
		world_throttle_check.toggled.connect(_on_world_throttle_toggled)
	if resolution_option != null:
		resolution_option.item_selected.connect(_on_resolution_selected)
	if exclusive_fullscreen_check != null:
		exclusive_fullscreen_check.toggled.connect(_on_exclusive_fullscreen_toggled)
	if ui_mode_option != null:
		ui_mode_option.item_selected.connect(_on_ui_mode_selected)
	apply_button.pressed.connect(_on_apply_pressed)
	back_button.pressed.connect(_on_back_pressed)


## PERF-4: тумблер «Оптимизация мира (throttle)» в «Графике» (после Vertex snap).
## Создаётся кодом, чтобы PERF-4 не правил settings_window.tscn.
func _build_world_throttle_check() -> void:
	var graphics_tab := tabs.get_node_or_null("GraphicsTab") as VBoxContainer
	if graphics_tab == null:
		return
	world_throttle_check = CheckBox.new()
	world_throttle_check.name = "WorldThrottleCheck"
	world_throttle_check.text = "Оптимизация мира (throttle)"
	world_throttle_check.tooltip_text = "Мир перерисовывается только при движении камеры (в покое FPS выше)."
	graphics_tab.add_child(world_throttle_check)
	graphics_tab.move_child(world_throttle_check, vertex_snap_check.get_index() + 1)


## Разрешение окна (HBox Label + OptionButton) и чекбокс «Exclusive fullscreen»
## в «Графике» после world_throttle_check. Создаются кодом, .tscn не правим.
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

	# Ставим оба контрола сразу после тумблера throttle.
	var anchor_index := world_throttle_check.get_index() if world_throttle_check != null else -1
	if anchor_index >= 0:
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
	if world_throttle_check != null:
		world_throttle_check.set_pressed_no_signal(Settings.world_throttle)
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


func _on_vignette_toggled(pressed: bool) -> void:
	Settings.vignette = pressed


func _on_scanlines_toggled(pressed: bool) -> void:
	Settings.scanlines = pressed


func _on_chromatic_toggled(pressed: bool) -> void:
	Settings.chromatic = pressed


func _on_vertex_snap_toggled(pressed: bool) -> void:
	Settings.vertex_snap = pressed


## PERF-4: применяется сразу, как остальные опции (боёвка читает при старте).
func _on_world_throttle_toggled(pressed: bool) -> void:
	Settings.world_throttle = pressed


## Разрешение применяется сразу, чтобы изменение окна было видно.
func _on_resolution_selected(index: int) -> void:
	if resolution_option == null:
		return
	var resolutions: Array = Settings.RESOLUTIONS
	if index < 0 or index >= resolutions.size():
		return
	var resolution: Vector2i = resolutions[index]
	Settings.window_width = resolution.x
	Settings.window_height = resolution.y
	Settings.apply()


## Галочка эксклюзивного fullscreen; сохраняется на «Применить».
func _on_exclusive_fullscreen_toggled(pressed: bool) -> void:
	Settings.exclusive_fullscreen = pressed
	Settings.apply()


func _on_apply_pressed() -> void:
	Settings.apply()
	Settings.save_settings()


func _on_back_pressed() -> void:
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
