extends Node3D
## Чанковый рельеф из сгенерированной карты (map_gen): ArrayMesh + текстуры.
## Шаг сэмпла 2, чанк 64x64 сэмпла. Каждый кадр отключает чанки вне фрустума
## и дальше CULL_DISTANCE от камеры. height_at(x, z) — билинейно по Image.

const HEIGHTMAP_FILE := "heightmap.res"
const ALBEDO_FILE := "terrain_albedo.png"
const NORMAL_FILE := "terrain_normal.png"
const SAMPLE_STEP := 2
const CHUNK_SAMPLES := 64
const CULL_DISTANCE := 2600.0

var map_dir := ""
var meta: Dictionary = {}
var heightmap: Image
var size_m := 2000.0
var hm_res := 512
var wind_dir_deg := 0.0
var chunk_count := 0
var vertex_count := 0
var material: StandardMaterial3D
var _chunks: Array[Dictionary] = []


func _ready() -> void:
	set_process(true)


## Публичное имя из ТЗ; load_map — то же самое.
func load(map_dir_arg: String) -> void:
	load_map(map_dir_arg)


func load_map(map_dir_arg: String) -> void:
	_clear()
	map_dir = map_dir_arg
	meta = MapMeta.load_meta(map_dir)
	if meta.is_empty():
		push_warning("Terrain: map_meta.json не найден в " + map_dir)
		return
	size_m = float(meta.get("size_m", 2000.0))
	hm_res = int(meta.get("hm_res", 512))
	wind_dir_deg = float(meta.get("wind_dir_deg", 0.0))
	var heightmap_path := map_dir.path_join(HEIGHTMAP_FILE)
	if not ResourceLoader.exists(heightmap_path):
		push_warning("Terrain: heightmap не найден: " + heightmap_path)
		return
	var res = ResourceLoader.load(heightmap_path)
	if not (res is Image):
		push_warning("Terrain: heightmap.res не является Image")
		return
	heightmap = res as Image
	hm_res = heightmap.get_width()
	material = _build_material()
	_build_chunks()


func _clear() -> void:
	for entry in _chunks:
		var node: MeshInstance3D = entry["node"]
		if is_instance_valid(node):
			node.queue_free()
	_chunks.clear()
	chunk_count = 0
	vertex_count = 0
	heightmap = null


func _build_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	# Загружаем текстуры через ResourceLoader (импортированные .res)
	var albedo_res := ResourceLoader.load(map_dir.path_join(ALBEDO_FILE))
	if albedo_res is Texture2D:
		mat.albedo_texture = albedo_res
	var normal_res := ResourceLoader.load(map_dir.path_join(NORMAL_FILE))
	if normal_res is Texture2D:
		mat.normal_enabled = true
		mat.normal_texture = normal_res
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	return mat


func _build_chunks() -> void:
	var res := heightmap.get_width()
	var spacing := size_m / float(maxi(res - 1, 1))
	for start_x in range(0, res - 1, CHUNK_SAMPLES):
		for start_z in range(0, res - 1, CHUNK_SAMPLES):
			var end_x := mini(start_x + CHUNK_SAMPLES, res - 1)
			var end_z := mini(start_z + CHUNK_SAMPLES, res - 1)
			_add_chunk(start_x, end_x, start_z, end_z, res, spacing)


func _add_chunk(
	sx: int, ex: int, sz: int, ez: int, res: int, spacing: float
) -> void:
	var xs: Array[int] = []
	for x in range(sx, ex, SAMPLE_STEP):
		xs.append(x)
	if xs.is_empty() or xs[xs.size() - 1] != ex:
		xs.append(ex)
	var zs: Array[int] = []
	for z in range(sz, ez, SAMPLE_STEP):
		zs.append(z)
	if zs.is_empty() or zs[zs.size() - 1] != ez:
		zs.append(ez)

	var nx := xs.size()
	var nz := zs.size()
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(nx * nz)
	normals.resize(nx * nz)
	uvs.resize(nx * nz)
	for j in nz:
		var z := zs[j]
		for i in nx:
			var x := xs[i]
			var h := heightmap.get_pixel(x, z).r
			var idx := j * nx + i
			verts[idx] = Vector3(float(x) * spacing, h, float(z) * spacing)
			normals[idx] = _normal_at(x, z, res, spacing)
			uvs[idx] = Vector2(float(x) / float(res - 1), float(z) / float(res - 1))

	var indices := PackedInt32Array()
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			var b := a + 1
			var c := a + nx
			var d := c + 1
			indices.append(a)
			indices.append(c)
			indices.append(b)
			indices.append(b)
			indices.append(c)
			indices.append(d)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var instance := MeshInstance3D.new()
	instance.name = "Chunk_%d_%d" % [sx, sz]
	instance.mesh = mesh
	instance.material_override = material
	add_child(instance)

	var aabb := mesh.get_aabb()
	_chunks.append({
		"node": instance,
		"center": aabb.get_center(),
		"half": aabb.size * 0.5,
		"radius": aabb.size.length() * 0.5,
	})
	chunk_count += 1
	vertex_count += verts.size()


func _normal_at(px: int, pz: int, res: int, spacing: float) -> Vector3:
	var hl := heightmap.get_pixel(maxi(px - 1, 0), pz).r
	var hr := heightmap.get_pixel(mini(px + 1, res - 1), pz).r
	var hu := heightmap.get_pixel(px, maxi(pz - 1, 0)).r
	var hd := heightmap.get_pixel(px, mini(pz + 1, res - 1)).r
	var dx := (hr - hl) / (2.0 * spacing)
	var dz := (hd - hu) / (2.0 * spacing)
	return Vector3(-dx, 1.0, -dz).normalized()


## Билинейная выборка высоты в мировых координатах (0..size_m по x и z).
func height_at(x: float, z: float) -> float:
	if heightmap == null:
		return 0.0
	var res := heightmap.get_width()
	var fx := clampf(x / size_m, 0.0, 1.0) * float(res - 1)
	var fz := clampf(z / size_m, 0.0, 1.0) * float(res - 1)
	var x0 := int(floor(fx))
	var z0 := int(floor(fz))
	var x1 := mini(x0 + 1, res - 1)
	var z1 := mini(z0 + 1, res - 1)
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	var h00 := heightmap.get_pixel(x0, z0).r
	var h10 := heightmap.get_pixel(x1, z0).r
	var h01 := heightmap.get_pixel(x0, z1).r
	var h11 := heightmap.get_pixel(x1, z1).r
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func _process(_delta: float) -> void:
	_update_chunk_visibility()


func _update_chunk_visibility() -> void:
	if _chunks.is_empty():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var planes: Array = camera.get_frustum()
	var cam_pos := camera.global_position
	for entry in _chunks:
		var node: MeshInstance3D = entry["node"]
		if not is_instance_valid(node):
			continue
		# Используем глобальный центр AABB через трансформацию узла
		var global_center: Vector3 = node.global_transform * entry["center"]
		var half: Vector3 = entry["half"]
		var radius: float = float(entry["radius"])
		var keep := true
		if global_center.distance_to(cam_pos) - radius > CULL_DISTANCE:
			keep = false
		elif not _aabb_visible(AABB(global_center - half, half * 2.0), planes):
			keep = false
		node.visible = keep


func _aabb_visible(aabb: AABB, planes: Array) -> bool:
	for plane in planes:
		var p: Plane = plane
		var positive := Vector3(
			aabb.end.x if p.normal.x >= 0.0 else aabb.position.x,
			aabb.end.y if p.normal.y >= 0.0 else aabb.position.y,
			aabb.end.z if p.normal.z >= 0.0 else aabb.position.z
		)
		if not p.is_point_over(positive):
			return false
	return true
