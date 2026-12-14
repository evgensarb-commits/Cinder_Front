extends Control
## Боевой HUD «командный центр»: карта, миникарта, координаты, подсказки.

@onready var menu_button: Button = %MenuButton
@onready var map_label: Label = %MapLabel
@onready var coords_label: Label = %CoordsLabel
@onready var minimap: TextureRect = %Minimap
@onready var camera_marker: ColorRect = %CameraMarker
@onready var minimap_box: Control = %MinimapBox

var _camera: Camera3D = null
var _map_size := 2000.0


func _ready() -> void:
	UISkin.decorate(self)
	menu_button.pressed.connect(_on_menu_pressed)
	await get_tree().process_frame
	_camera = get_viewport().get_camera_3d()


func setup(map_name: String, terrain: Node) -> void:
	map_label.text = "КАРТА: " + map_name
	if terrain == null:
		return
	_map_size = float(terrain.get("size_m"))
	var map_dir := String(terrain.get("map_dir"))
	var thumb_path := map_dir.path_join("thumb.png")
	if ResourceLoader.exists(thumb_path):
		var tex = load(thumb_path)
		if tex is Texture2D:
			minimap.texture = tex


func _process(_delta: float) -> void:
	if _camera == null:
		return
	var p := _camera.global_position
	coords_label.text = "%.0f, %.0f, %.0f" % [p.x, p.y, p.z]
	var target = _camera.get("target")
	if target is Vector3 and minimap_box != null:
		var box_size := minimap_box.size
		var marker_size := camera_marker.size
		var pos := Vector2(target.x, target.z) / maxf(_map_size, 1.0)
		pos = pos * box_size - marker_size * 0.5
		camera_marker.position = pos.clamp(Vector2.ZERO, box_size - marker_size)


func _on_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
