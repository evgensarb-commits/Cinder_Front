extends Node
## Генератор карты пустоши.
## Запуск: godot --headless --path <проект> res://scenes/tools/map_generator.tscn \
##   --seed 20261219 --size 500 --wind 55 --out res://maps/wasteland_small
##
## Аргументы (обе формы записи: "--size 500" и "--size=500"):
##   --seed N   сид карты (по умолчанию 20261215);
##   --size M   сторона КВАДРАТНОЙ карты в метрах (по умолчанию 2000 — прежняя
##              большая карта: старый запуск без --size даёт ту же карту, что и
##              раньше). Размер уходит в map_meta.json (size_m) и во ВСЕ расчёты
##              (generate_heightmap, bake_normal — шаг нормалей считается по нему);
##   --wind D   направление ветра в градусах, 0…360 (по умолчанию — из сида:
##              MapGen.wind_dir_for_seed(seed) = seed % 360). Нужен, когда автору
##              нужен конкретный ветер, а не выведенный из сида (55° для 500×500);
##   --out PATH каталог карты (по умолчанию res://maps/wasteland_dunes).

const MAP_NAME_FALLBACK := "wasteland_dunes"
## Разрешение карты высот (пикселей на сторону). 512 — то же, что у большой
## карты: для 500×500 это та же детализация на метр. Конкретных размеров
## bake_* не требуют (читают res из самой heightmap), поэтому значение одно
## для любого --size.
const HM_RES := MapGen.DEFAULT_RES


func _ready() -> void:
	var args := _parse_args(OS.get_cmdline_args() + OS.get_cmdline_user_args())
	var map_seed := int(String(args.get("seed", "20261215")))
	var out_dir := String(args.get("out", "res://maps/" + MAP_NAME_FALLBACK))
	var size_m := _arg_float(args, "size", MapGen.DEFAULT_SIZE_M, 1.0)
	var started := Time.get_ticks_msec()

	# Ветер: явный --wind переопределяет направление из сида (у 20261219 сид даёт
	# 20261219 % 360 = 59°, а автору нужен 55°).
	var wind_deg := MapGen.wind_dir_for_seed(map_seed)
	if args.has("wind"):
		wind_deg = fposmod(_arg_float(args, "wind", wind_deg, 0.0), 360.0)

	var heightmap := MapGen.generate_heightmap(map_seed, size_m, HM_RES, wind_deg)
	var normal := MapGen.bake_normal(heightmap, size_m)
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
		"size_m": size_m,
		"hm_res": HM_RES,
		"height_min": bounds.x,
		"height_max": bounds.y,
		"wind_dir_deg": wind_deg,
		"version": MapMeta.VERSION,
	}
	if MapMeta.save_meta(out_dir, meta) != OK:
		save_errors.append("map_meta.json")

	print(
		"MAP_GEN out=%s seed=%d size_m=%.1f wind_deg=%.1f height_min=%.3f height_max=%.3f time_ms=%d"
		% [out_dir, map_seed, size_m, wind_deg, bounds.x, bounds.y, elapsed_ms]
	)
	if not save_errors.is_empty():
		printerr("MAP_GEN_SAVE_ERRORS: ", save_errors)
		get_tree().quit(1)
		return
	print("MAP_GEN_FILES: heightmap.res terrain_albedo.png terrain_normal.png thumb.png map_meta.json")
	get_tree().quit(0)


## Разбор аргументов. Поддерживаются обе формы каждого ключа: "--seed 1" и
## "--seed=1" (ключи: seed, size, wind, out). Индекс двигается в ЛЮБОЙ ветке:
## иначе форма "--key=value" зацикливала бы разбор.
func _parse_args(all_args: PackedStringArray) -> Dictionary:
	var result := {}
	var keys: Array[String] = ["seed", "out", "size", "wind"]
	var i := 0
	while i < all_args.size():
		var arg := String(all_args[i])
		var step := 1
		for key in keys:
			var flag := "--" + key
			if arg == flag and i + 1 < all_args.size():
				result[key] = String(all_args[i + 1])
				step = 2
				break
			if arg.begins_with(flag + "="):
				result[key] = arg.substr(flag.length() + 1)
				break
		i += step
	return result


## Числовой аргумент с минимумом: битое/отсутствующее значение — fallback.
func _arg_float(args: Dictionary, key: String, fallback: float, minimum: float) -> float:
	if not args.has(key):
		return fallback
	var value := String(args[key]).to_float()
	if not is_finite(value) or value < minimum:
		push_warning("map_generator: аргумент --%s='%s' неверен — беру %s"
			% [key, args[key], str(fallback)])
		return fallback
	return value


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
