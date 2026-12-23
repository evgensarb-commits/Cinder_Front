extends Control
## Главное меню Cinder Front (v1).
## «Кампания» открывает экран-заглушку до появления режима; остальные пункты
## открывают окно настроек или экран-заглушку WIP. Геймплейной логики нет.

const SETTINGS_WINDOW_SCENE := preload("res://scenes/ui/settings_window.tscn")
const WIP_SCREEN_SCENE := preload("res://scenes/ui/wip_screen.tscn")
const ARMY_PAINTER_SCENE := preload("res://scenes/ui/army_painter.tscn")
const SKIRMISH_SETUP_SCENE := preload("res://scenes/ui/skirmish_setup.tscn")
const ROSTER_SETUP_SCENE := preload("res://scenes/ui/roster_setup.tscn")

@onready var continue_button: Button = %ContinueButton
@onready var skirmish_button: Button = %SkirmishButton
@onready var paint_button: Button = %PaintButton
@onready var settings_button: Button = %SettingsButton
@onready var quit_button: Button = %QuitButton


func _ready() -> void:
	UISkin.decorate(self)
	continue_button.pressed.connect(_on_continue_pressed)
	skirmish_button.pressed.connect(_open_skirmish)
	paint_button.pressed.connect(_open_army_painter)
	settings_button.pressed.connect(_open_settings)
	quit_button.pressed.connect(_on_quit_pressed)


func _on_continue_pressed() -> void:
	# Кампания: экран-заглушка до появления режима.
	_open_wip("КАМПАНИЯ")


func _open_wip(section_title: String) -> void:
	var wip := WIP_SCREEN_SCENE.instantiate()
	add_child(wip)
	if wip.has_method("set_title"):
		wip.set_title(section_title)


## Пункт меню «Армии»: экран roster_setup в режиме MODE_ARMIES (список
## сохранённых ростеров, сборка армии, встроенный просмотр бойца).
## Режим ставится ДО add_child — по нему строится интерфейс в _ready.
func _open_army_painter() -> void:
	var inst := ROSTER_SETUP_SCENE.instantiate()
	inst.set("mode", 1)
	add_child(inst)


func _open_settings() -> void:
	var window := SETTINGS_WINDOW_SCENE.instantiate()
	add_child(window)


func _open_skirmish() -> void:
	var setup := SKIRMISH_SETUP_SCENE.instantiate()
	add_child(setup)


func _on_quit_pressed() -> void:
	get_tree().quit()
