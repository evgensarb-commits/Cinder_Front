extends Node3D
class_name Terrain

const DEFAULT_MAP_DIR := "res://maps/wasteland_dunes"
const DEFAULT_MAP_SIZE := 2000.0
const TEX_SIZE := 512

var map_size: float = DEFAULT_MAP_SIZE
var _mesh_instance: MeshInstance3D
var _built := false
## MAP-REBUILD: путь карты, по которой построен текущий меш земли. Нужен, чтобы
## load_map для ДРУГОЙ карты перестроил видимую плоскость (иначе _built=true
## блокировал _build, и на карте 500×500 оставалась плоскость 2000×2000).
var _built_map_dir := ""

func _ready() -> void:
	load_map(DEFAULT_MAP_DIR)

func load_map(map_dir: String) -> void:
	_read_meta(map_dir)
	# Повторный вызов с ТОЙ ЖЕ картой — без лишней перестройки.
	if _built and map_dir == _built_map_dir:
		return
	_built_map_dir = map_dir
	_build()

func _read_meta(map_dir: String) -> void:
	var meta_path := map_dir + "/map_meta.json"
	if not FileAccess.file_exists(meta_path):
		return
	var f := FileAccess.open(meta_path, FileAccess.READ)
	if f == null:
		return
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	f.close()
	if err != OK:
		return
	var data: Dictionary = json.data
	if data.has("size_m"):
		map_size = float(data["size_m"])

func _build() -> void:
	_built = true
	# MAP-REBUILD: перестройка на другую карту — старый меш убираем из дерева
	# сразу (не ждём queue_free в конце кадра), иначе на кадр остались бы две
	# плоскости разного размера.
	if _mesh_instance != null and is_instance_valid(_mesh_instance):
		remove_child(_mesh_instance)
		_mesh_instance.queue_free()
	var plane := PlaneMesh.new()
	plane.size = Vector2(map_size, map_size)
	plane.subdivide_width = 0
	plane.subdivide_depth = 0
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _gen_texture()
	mat.roughness = 1.0
	mat.metallic = 0.0
	# FLAT-1: nearest-фильтр и повтор текстуры задаются на материале
	# (у ImageTexture в Godot 4 таких свойств нет).
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.texture_repeat = true
	var shadows := "low"
	var s := get_node_or_null("/root/Settings")
	if s and "shadows" in s:
		shadows = s.shadows
	if shadows == "high":
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	else:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = plane
	_mesh_instance.material_override = mat
	_mesh_instance.transform.origin = Vector3(map_size / 2.0, 0.0, map_size / 2.0)
	add_child(_mesh_instance)

func _gen_texture() -> ImageTexture:
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var n1 := FastNoiseLite.new()
	n1.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n1.frequency = 0.02
	n1.seed = 20261215
	var n2 := FastNoiseLite.new()
	n2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n2.frequency = 0.05
	n2.seed = 20261216
	# Чуть более серая база, чем исходные 0.541/0.498/0.361 (десатурация ~20%
	# к luma): мир стал немного менее жёлтым, UI не затронут.
	var br := 0.532
	var bg := 0.498
	var bb := 0.388
	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var v1 := n1.get_noise_2d(x, y) * 0.10
			var v2 := n2.get_noise_2d(x, y) * 0.06
			img.set_pixel(x, y, Color(
				clampf(br + v1 + v2, 0.0, 1.0),
				clampf(bg + v1 * 0.9 + v2 * 0.8, 0.0, 1.0),
				clampf(bb + v1 * 0.7 + v2 * 0.5, 0.0, 1.0)
			))
	var tex := ImageTexture.create_from_image(img)
	# FLAT-1 fix: у ImageTexture нет filter/repeat — они живут на материале
	# (задаются в _build: mat.texture_filter / mat.texture_repeat).
	return tex

func height_at(_x: float, _z: float) -> float:
	return 0.0
