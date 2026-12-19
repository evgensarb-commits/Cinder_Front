class_name MapGen
extends RefCounted
## Чистые функции генерации пустоши. Без сцен и нод.
## Высоты — в метрах; карта квадратная size_m x size_m, пиксель (0,0) = мир (0,0).
## FLAT-1: рельеф и дюны УДАЛЕНЫ — карта ПЛОСКАЯ (высота 0.0 везде). Раскраска
## земли (albedo), ветер и миниатюра остаются; ветер по-прежнему уходит в
## map_meta.json и используется пылью/визуалом.

const VERSION := 1
const DEFAULT_SIZE_M := 2000.0
const DEFAULT_RES := 512
const THUMB_SIZE := 256

const BASE_AMPLITUDE := 0.5
const DUNE_AMPLITUDE := 0.3
const DUNE_WAVELENGTH := 80.0
const DUNE_ACROSS_SCALE := 1.0
const DUNE_ALONG_SCALE := 1.0
const WARP_AMPLITUDE := 5.0
const FINE_AMPLITUDE := 0.1
const ALBEDO_BASE := Color(0.541176, 0.498039, 0.360784, 1.0) # #8a7f5c


static func wind_dir_for_seed(map_seed: int) -> float:
	return float(absi(map_seed) % 360)


## FLAT-1: высотная карта ПЛОСКАЯ — высота 0.0 ВЕЗДЕ (решение автора: «удали на
## всех картах рельеф и дюны — пусть будут просто плоскими»). Ни дюн, ни
## FBM-подложки, ни мелкого шума: шумовые генераторы и их амплитуды больше не
## участвуют. Сигнатура и структура функции прежние (ветер, размер, разрешение,
## квадратный проход по пикселям): сид/размер/ветер по-прежнему принимаются и
## записываются генератором в map_meta.json, но на высоту не влияют.
static func generate_heightmap(
	map_seed: int,
	size_m: float = DEFAULT_SIZE_M,
	res: int = DEFAULT_RES,
	wind_dir_deg: float = -1.0
) -> Image:
	var image := Image.create_empty(res, res, false, Image.FORMAT_RF)
	var inv := 1.0 / float(maxi(res - 1, 1))
	for py in res:
		for px in res:
			# Координаты мира прежние (пиксель (0,0) = мир (0,0)) — оставлены для
			# совместимости раскладки; высота обнулена.
			var _wx := float(px) * inv * size_m
			var _wz := float(py) * inv * size_m
			var height := 0.0
			image.set_pixel(px, py, Color(height, 0.0, 0.0, 1.0))
	return image


## Нормали из высот (Sobel). RGB8: R=x, G=y, B=z.
## FLAT-1: у ПЛОСКОЙ карты все высоты равны, поэтому градиенты dx=dz=0 и нормаль
## ровно (0, 1, 0) — в RGB8 это (0.5, 1.0, 0.5). Деления на амплитуду/min-max
## здесь нет; шаг сетки spacing защищён от нуля (size_m=0 или res=1).
static func bake_normal(heightmap: Image, size_m: float = DEFAULT_SIZE_M) -> Image:
	var res := heightmap.get_width()
	var spacing := size_m / float(maxi(res - 1, 1))
	if spacing <= 0.0:
		spacing = 1.0
	var image := Image.create_empty(res, res, false, Image.FORMAT_RGB8)
	for py in res:
		for px in res:
			var h_lu := _h(heightmap, px - 1, py - 1)
			var h_u := _h(heightmap, px, py - 1)
			var h_ru := _h(heightmap, px + 1, py - 1)
			var h_l := _h(heightmap, px - 1, py)
			var h_r := _h(heightmap, px + 1, py)
			var h_ld := _h(heightmap, px - 1, py + 1)
			var h_d := _h(heightmap, px, py + 1)
			var h_rd := _h(heightmap, px + 1, py + 1)
			var dx := ((h_ru + 2.0 * h_r + h_rd) - (h_lu + 2.0 * h_l + h_ld)) / (8.0 * spacing)
			var dz := ((h_ld + 2.0 * h_d + h_rd) - (h_lu + 2.0 * h_u + h_ru)) / (8.0 * spacing)
			# Плоский участок (dx=dz=0) — нормаль строго вверх, без нормализации
			# вырожденного вектора.
			var n := Vector3(0.0, 1.0, 0.0)
			if absf(dx) > 0.000001 or absf(dz) > 0.000001:
				n = Vector3(-dx, 1.0, -dz).normalized()
			image.set_pixel(
				px, py,
				Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0)
			)
	return image


## Альбедо: серо-жёлтая база, моттлинг двумя шумами ±10%, тёмные слипфейсы,
## лёгкое осветление гребней. Никаких плоских заливок.
## FLAT-1: делений на амплитуду/min-max здесь нет (моттлинг — шум, высоты входят
## только в разность h−avg). На ПЛОСКОЙ карте нормали (0,1,0), поэтому
## «тень склонов» (steep) равна нулю и «осветление гребней» (ridge) — тоже:
## остаётся ровный цвет по ALBEDO_BASE с моттлингом. Ветка плоского участка
## вынесена явно, чтобы вырожденная нормаль (ny вне [-1,1]) не дала артефактов.
static func bake_albedo(heightmap: Image, normal: Image) -> Image:
	var res := heightmap.get_width()
	var image := Image.create_empty(res, res, false, Image.FORMAT_RGB8)

	var mottle_a := FastNoiseLite.new()
	mottle_a.seed = 7331
	mottle_a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mottle_a.fractal_type = FastNoiseLite.FRACTAL_FBM
	mottle_a.fractal_octaves = 3
	mottle_a.frequency = 1.0 / 160.0

	var mottle_b := FastNoiseLite.new()
	mottle_b.seed = 911
	mottle_b.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mottle_b.frequency = 1.0 / 42.0

	for py in res:
		for px in res:
			var h := heightmap.get_pixel(px, py).r
			var nrm := normal.get_pixel(px, py)
			var ny := nrm.g * 2.0 - 1.0
			# Моттлинг двумя шумами ±10%.
			var m := clampf(
				mottle_a.get_noise_2d(float(px), float(py)) * 0.6
				+ mottle_b.get_noise_2d(float(px), float(py)) * 0.4,
				-1.0,
				1.0
			)
			var c := ALBEDO_BASE * (1.0 + 0.10 * m)
			# Чуть десатурируем — держим серо-жёлтую семью.
			var luma := c.get_luminance()
			c = c.lerp(Color(luma, luma, luma, 1.0), 0.18)
			# FLAT-1: ровная поверхность (нормаль вверх, ny == 1) — «тень склонов»
			# и «осветление гребней» не считаем вовсе: цвет ровный по ALBEDO_BASE.
			if ny < 0.999999:
				# Крутые склоны (слипфейсы) темнее.
				var steep := clampf(1.0 - ny, 0.0, 1.0)
				var steep_f := smoothstep(0.12, 0.65, steep)
				c = c * (1.0 - 0.38 * steep_f)
				# Лёгкое осветление гребней (локальный максимум высоты).
				var avg := (
					_h(heightmap, px - 1, py) + _h(heightmap, px + 1, py)
					+ _h(heightmap, px, py - 1) + _h(heightmap, px, py + 1)
				) * 0.25
				var ridge := clampf((h - avg) * 0.6, 0.0, 0.14)
				c = c * (1.0 + ridge)
			image.set_pixel(
				px, py,
				Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0), 1.0)
			)
	return image


## Превью 256x256: альбедо + hillshade светом сверху.
static func bake_thumb(albedo: Image, normal: Image) -> Image:
	var albedo_small := albedo.duplicate() as Image
	albedo_small.resize(THUMB_SIZE, THUMB_SIZE, Image.INTERPOLATE_BILINEAR)
	var normal_small := normal.duplicate() as Image
	normal_small.resize(THUMB_SIZE, THUMB_SIZE, Image.INTERPOLATE_BILINEAR)
	var thumb := Image.create_empty(THUMB_SIZE, THUMB_SIZE, false, Image.FORMAT_RGB8)
	var light := Vector3(0.25, 0.90, 0.35).normalized()
	for py in THUMB_SIZE:
		for px in THUMB_SIZE:
			var nrm := normal_small.get_pixel(px, py)
			var n := Vector3(
				nrm.r * 2.0 - 1.0, nrm.g * 2.0 - 1.0, nrm.b * 2.0 - 1.0
			).normalized()
			var shade := clampf(n.dot(light), 0.0, 1.0)
			var c := albedo_small.get_pixel(px, py)
			var k := 0.40 + 0.60 * shade
			thumb.set_pixel(
				px, py,
				Color(clampf(c.r * k, 0.0, 1.0), clampf(c.g * k, 0.0, 1.0), clampf(c.b * k, 0.0, 1.0), 1.0)
			)
	return thumb


static func _h(heightmap: Image, px: int, py: int) -> float:
	var w := heightmap.get_width()
	var h := heightmap.get_height()
	return heightmap.get_pixel(clampi(px, 0, w - 1), clampi(py, 0, h - 1)).r
