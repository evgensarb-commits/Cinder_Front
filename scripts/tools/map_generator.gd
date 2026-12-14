extends Node
## Генератор карты пустоши.
## Запуск: godot --headless --path <проект> res://scenes/tools/map_generator.tscn --seed 20261215 --out res://maps/wasteland_dunes

const MAP_NAME_FALLBACK := "wasteland_dunes"


func _ready() -> void:
	var args := _parse_args(OS.get_cmdline_args() + OS.get_cmdline_user_args())
	var map_seed := int(String(args.get("seed", "20261215")))
	var out_dir := String(args.get("out", "res://maps/" + MAP_NAME_FALLBACK))
	var started := Time.get_ticks_msec()

	var wind_deg := MapGen.wind_dir_for_seed(map_seed)
	var heightmap := MapGen.generate_heightmap(
		map_seed, MapGen.DEFAULT_SIZE_M, MapGen.DEFAULT_RES, wind_deg
	)
	var normal := MapGen.bake_normal(heightmap, MapGen.DEFAULT_SIZE_M)
	var albedo := MapGen.bake_albedo(heightmap, normal)
	var thumb := MapGen.bake_thumb(albedo, normal)
	var bounds := _height_bounds(heightmap)
	var elapsed_ms := Time.get_ticks_msec() - started

	var save_errors: Array[String] = []
	var dir_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		save_errors.append("mkdir %s err=%d" % [out_dir, dir_err])
	if ResourceSaver.save(heightmap, out_dir.path_join("heightmap.res")) != OK:
		save_errors.append("heightmap.res")
	if albedo.save_png(out_dir.path_join("terrain_albedo.png")) != OK:
		save_errors.append("terrain_albedo.png")
	if normal.save_png(out_dir.path_join("terrain_normal.png")) != OK:
		save_errors.append("terrain_normal.png")
	if thumb.save_png(out_dir.path_join("thumb.png")) != OK:
		save_errors.append("thumb.png")
	var meta := {
		"name": out_dir.get_file(),
		"seed": map_seed,
		"size_m": MapGen.DEFAULT_SIZE_M,
		"hm_res": MapGen.DEFAULT_RES,
		"height_min": bounds.x,
		"height_max": bounds.y,
		"wind_dir_deg": wind_deg,
		"version": MapMeta.VERSION,
	}
	if MapMeta.save_meta(out_dir, meta) != OK:
		save_errors.append("map_meta.json")

	print(
		"MAP_GEN out=%s seed=%d height_min=%.3f height_max=%.3f time_ms=%d"
		% [out_dir, map_seed, bounds.x, bounds.y, elapsed_ms]
	)
	if not save_errors.is_empty():
		printerr("MAP_GEN_SAVE_ERRORS: ", save_errors)
		get_tree().quit(1)
		return
	print("MAP_GEN_FILES: heightmap.res terrain_albedo.png terrain_normal.png thumb.png map_meta.json")
	get_tree().quit(0)


func _parse_args(all_args: PackedStringArray) -> Dictionary:
	var result := {}
	var i := 0
	while i < all_args.size():
		var arg := String(all_args[i])
		if arg == "--seed" and i + 1 < all_args.size():
			result["seed"] = String(all_args[i + 1])
			i += 2
			continue
		if arg == "--out" and i + 1 < all_args.size():
			result["out"] = String(all_args[i + 1])
			i += 2
			continue
		if arg.begins_with("--seed="):
			result["seed"] = arg.substr(7)
		elif arg.begins_with("--out="):
			result["out"] = arg.substr(6)
		i += 1
	return result


func _height_bounds(heightmap: Image) -> Vector2:
	var w := heightmap.get_width()
	var h := heightmap.get_height()
	var lo := INF
	var hi := -INF
	for y in h:
		for x in w:
			var v := heightmap.get_pixel(x, y).r
			lo = minf(lo, v)
			hi = maxf(hi, v)
	return Vector2(lo, hi)
