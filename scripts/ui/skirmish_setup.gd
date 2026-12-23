extends Control
## Выбор карты для схватки (MAP-1). Сканирует res://maps/*/.
## Далее передаёт выбранную карту в MapSelection и открывает экран сборки
## ростера; в бой ведёт уже roster_setup.gd.

const MAPS_DIR := "res://maps"
const ROSTER_SETUP_SCENE := preload("res://scenes/ui/roster_setup.tscn")
const THUMB_FILE := "thumb.png"

@onready var map_list: ItemList = %MapList
@onready var no_maps_label: Label = %NoMapsLabel
@onready var wip_sides_label: Label = %WipSidesLabel
@onready var wip_roster_label: Label = %WipRosterLabel
@onready var next_button: Button = %NextButton
@onready var back_button: Button = %BackButton

var _map_dirs: Array[String] = []


func _ready() -> void:
	UISkin.decorate(self)
	back_button.pressed.connect(_on_back_pressed)
	next_button.pressed.connect(_on_next_pressed)
	map_list.item_selected.connect(_on_map_selected)
	_scan_maps()


func _scan_maps() -> void:
	_map_dirs.clear()
	map_list.clear()
	next_button.disabled = true
	var dir_names: Array = DirAccess.get_directories_at(MAPS_DIR)
	dir_names.sort()
	for dir_name in dir_names:
		var map_dir := MAPS_DIR.path_join(String(dir_name))
		if not FileAccess.file_exists(map_dir.path_join("map_meta.json")):
			continue
		var meta := MapMeta.load_meta(map_dir)
		var title := String(meta.get("name", dir_name))
		map_list.add_item(title, _load_thumb(map_dir))
		_map_dirs.append(map_dir)
	var has_maps := not _map_dirs.is_empty()
	map_list.visible = has_maps
	wip_sides_label.visible = has_maps
	wip_roster_label.visible = has_maps
	next_button.visible = has_maps
	no_maps_label.visible = not has_maps
	if has_maps:
		map_list.select(0)
		_on_map_selected(0)


func _load_thumb(map_dir: String) -> Texture2D:
	var thumb_path := map_dir.path_join(THUMB_FILE)
	if not FileAccess.file_exists(thumb_path):
		return null
	var img := Image.new()
	if img.load(thumb_path) != OK:
		return null
	return ImageTexture.create_from_image(img)


func _on_map_selected(index: int) -> void:
	next_button.disabled = index < 0


func _on_next_pressed() -> void:
	var selected := map_list.get_selected_items()
	if selected.is_empty():
		return
	var index := selected[0]
	if index < 0 or index >= _map_dirs.size():
		return
	MapSelection.selected_map_dir = _map_dirs[index]
	var roster := ROSTER_SETUP_SCENE.instantiate()
	add_child(roster)


func _on_back_pressed() -> void:
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
