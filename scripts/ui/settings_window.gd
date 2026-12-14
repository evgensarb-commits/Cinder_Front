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
	_refresh_preset_selection()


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


func _on_apply_pressed() -> void:
	Settings.apply()
	Settings.save_settings()


func _on_back_pressed() -> void:
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
