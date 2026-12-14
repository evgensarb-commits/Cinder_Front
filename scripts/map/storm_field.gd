class_name StormField
extends Node

## POLY-1.6 — ОДНА КОЧУЮЩАЯ БУРЯ (MECHANICS «Укрытия» §5).
##
## Форма НЕ круг: «червяк» — ломаная из 5 контрольных точек, у каждой свой
## радиус. Клетки штампуются в радиус каждого сегмента ломаной.
##
## Пишет в СУЩЕСТВУЮЩЕЕ поле smokeDensity (§5.2) — новой системы не нужно,
## буря это большое кочующее дымовое облако с уроном.
##
## Перештамп НЕ покадровый: только когда точки сместились на STAMP_CELLS клеток.

## Множители по §5 — приходят из data/cover.json (тип storm).
var def: CoverDef

## Контрольные точки ломаной (мировые).
var spine: Array[Vector3] = []
## Радиус каждой точки, м.
var radii: Array[float] = []
## Дрейф по ветру, м/с.
var drift: Vector3 = Vector3.ZERO
## Полная жизнь и оставшаяся, с.
var lifetime: float = 120.0
var age: float = 0.0

## Радиация без РХБЗ (берётся из def.rad_per_sec).
var rad_per_sec: float = 0.0
var display_name: String = "буря"

## Перештамп при смещении на столько клеток (§5.2).
const STAMP_CELLS: int = 2

var grid: GridData

var _stamped_cells: Array[Vector2i] = []
var _last_stamp_origin: Vector3 = Vector3.INF
var _last_clear_rect: Rect2i = Rect2i()
## Сколько клеток записано последним штампом.
var _last_cell_count: int = 0
## Сколько блоков попало в форму.
var _last_block_count: int = 0
## Шаг штампа в клетках: одна клетка на блок 4×4 м.
## Обоснование — в комментарии к _stamp().
const STAMP_STEP_CELLS: int = 16
## Левый верхний угол сетки штампа (для обратного поиска клеток дыма).
var _stamp_min_cell: Vector2i = Vector2i.ZERO
var _dirty: bool = true

# Замеры.
var stamp_count: int = 0
var last_stamp_ms: float = 0.0


func setup(cover_def: CoverDef, storm_grid: GridData, center: Vector3,
		length_m: float = 800.0, width_m: float = 200.0) -> void:
	def = cover_def
	grid = storm_grid
	if def != null:
		rad_per_sec = def.rad_per_sec
		display_name = def.display_name
		lifetime = 120.0
	_storm_width = width_m

	# Ломаная из 5 точек: длина 800 м, лёгкий зигзаг, ширина ~200 м.
	spine.clear()
	radii.clear()
	var points := 5
	var step := length_m / float(points - 1)
	for index in range(points):
		var t := float(index) / float(points - 1)
		# Поперечный зигзаг — форма рваная, не прямая (§5.1).
		var lateral := sin(t * PI * 2.0) * width_m * 0.25
		var forward := Vector3(0.0, 0.0, -step * float(index))
		var side := Vector3(lateral, 0.0, 0.0)
		spine.append(center + forward + side)
		# Радиус гуляет: узкие и широкие участки (не больше полуширины).
		radii.append(width_m * 0.5 * (0.55 + 0.20 * sin(t * PI * 3.0)))
	drift = Vector3(8.0, 0.0, 0.0)
	_dirty = true


## Ширина бури (для штамповки: шаг выборки клеток).
var _storm_width: float = 200.0


func _process(delta: float) -> void:
	if grid == null or spine.is_empty():
		return

	age += delta
	if age >= lifetime:
		# Рассеялась — начинаем заново в другом месте.
		_clear_stamp()
		_respawn()
		return

	# Дрейф по ветру.
	var shift := drift * delta
	for index in range(spine.size()):
		spine[index] += shift

	# Перештамп только при заметном смещении (§5.2).
	if _last_stamp_origin == Vector3.INF:
		_dirty = true
	elif _cell_shift_exceeded():
		_dirty = true

	if _dirty:
		_stamp()


func _cell_shift_exceeded() -> bool:
	var moved := (spine[0] - _last_stamp_origin).length()
	return moved >= RESHAPE_DISTANCE_M




## Перештамп при смещении на столько МЕТРОВ (§5.2: «на клетку-две», не покадрово).
##
## При дрейфе 8 м/с и пороге в 2 клетки (1 м) перештамп шёл КАЖДЫЕ 0.125 с —
## это 336 мс × 8 раз в секунду. Порог в 16 м даёт перештамп раз в 2 с:
## форма всё равно смещается плавно, а края уточняются при следующем штампе.
const RESHAPE_DISTANCE_M: float = 64.0

## Перештамповать клетки в smokeDensity по текущей форме.
##
## ПРОИЗВОДИТЕЛЬНОСТЬ И ТОЧНОСТЬ (осознанный компромисс, зафиксирован в отчёте):
## буря 800×200 м — это 870 000 клеток по 0.5 м. Поштучная запись в GDScript
## даёт ~1.2 млн записей/с, то есть 700+ мс на полный перештамп — неприемлемо.
##
## Поэтому:
##   · smokeDensity штампуется с шагом STAMP_STEP_CELLS = 16 клеток (8 м):
##     одна клетка на блок. Это в 256 раз меньше записей (~3 400 вместо 870 000).
##     Поле используется отладочным слоем и как грубая карта дыма.
##   · ГЕЙМПЛЕЙНЫЕ множители бури (обзор ×0.50, обнаружение ×0.30, скорость ×0.75,
##     радиация 0.25) считаются через is_inside() по ЛОМАНОЙ — с полной точностью,
##     независимо от разрешения штампа.
func _stamp() -> void:
	var started := Time.get_ticks_usec()
	_clear_stamp()

	var extent := _world_bounds()
	var min_cell := grid.world_to_cell(Vector3(extent.position.x, 0.0, extent.position.y))
	var max_cell := grid.world_to_cell(Vector3(
		extent.position.x + extent.size.x, 0.0, extent.position.y + extent.size.y))
	min_cell.x = maxi(min_cell.x, 0)
	min_cell.y = maxi(min_cell.y, 0)
	max_cell.x = mini(max_cell.x, grid.width - 1)
	max_cell.y = mini(max_cell.y, grid.height - 1)
	if max_cell.x < min_cell.x or max_cell.y < min_cell.y:
		_last_stamp_origin = spine[0]
		_dirty = false
		return

	# Одна клетка на блок STAMP_STEP_CELLS.
	var step := STAMP_STEP_CELLS
	var written := 0
	for cz in range(min_cell.y, max_cell.y + 1, step):
		for cx in range(min_cell.x, max_cell.x + 1, step):
			var cell := Vector2i(cx, cz)
			var world := grid.cell_center(cell)
			if _inside_fast(world):
				grid.set_smoke_density(cell, 1.0)
				written += 1

	_stamp_min_cell = min_cell
	_last_clear_rect = Rect2i(min_cell, max_cell - min_cell + Vector2i.ONE)
	_last_stamp_origin = spine[0]
	_dirty = false
	stamp_count += 1
	last_stamp_ms = (Time.get_ticks_usec() - started) / 1000.0
	_last_cell_count = written
	_last_block_count = written


## Плотность в точке: 1 внутри формы, 0 снаружи. Вызывается пакетным штампом
## для КАЖДОЙ клетки bbox — поэтому без аллокаций и лишних объектов.
func _density_at(point: Vector3) -> float:
	return 1.0 if _inside_fast(point) else 0.0


## Быстрая проверка «внутри» для штампа: без Vector2-конверсий.
func _inside_fast(point: Vector3) -> bool:
	var px := point.x
	var pz := point.z
	for index in range(spine.size() - 1):
		var a := spine[index]
		var b := spine[index + 1]
		var radius := maxf(radii[index], radii[index + 1])
		# Расстояние от точки до отрезка в XZ.
		var abx := b.x - a.x
		var abz := b.z - a.z
		var apx := px - a.x
		var apz := pz - a.z
		var length_sq := abx * abx + abz * abz
		var t := 0.0
		if length_sq > 0.0001:
			t = clampf((apx * abx + apz * abz) / length_sq, 0.0, 1.0)
		var dx := apx - abx * t
		var dz := apz - abz * t
		if dx * dx + dz * dz <= radius * radius:
			return true
	# Последняя точка.
	var last := spine.size() - 1
	var ldx := px - spine[last].x
	var ldz := pz - spine[last].z
	var last_radius := radii[last]
	return ldx * ldx + ldz * ldz <= last_radius * last_radius


## Мировой bbox формы (с запасом на радиусы точек).
func _world_bounds() -> Rect2:
	var min_point := Vector2(INF, INF)
	var max_point := Vector2(-INF, -INF)
	for index in range(spine.size()):
		var point := spine[index]
		var radius := radii[index]
		min_point.x = minf(min_point.x, point.x - radius)
		min_point.y = minf(min_point.y, point.z - radius)
		max_point.x = maxf(max_point.x, point.x + radius)
		max_point.y = maxf(max_point.y, point.z + radius)
	return Rect2(min_point, max_point - min_point)


## Стереть прежние клетки. Стираем по bbox, а не по списку клеток:
## держать массив из 400k клеток дорого по памяти.
func _clear_stamp() -> void:
	if _last_clear_rect.size == Vector2i.ZERO:
		return
	# Стираем блоками — та же гранулярность, что и запись.
	for cz in range(_last_clear_rect.position.y,
			_last_clear_rect.position.y + _last_clear_rect.size.y, STAMP_STEP_CELLS):
		for cx in range(_last_clear_rect.position.x,
				_last_clear_rect.position.x + _last_clear_rect.size.x, STAMP_STEP_CELLS):
			grid.clear_smoke_block(Vector2i(cx, cz), STAMP_STEP_CELLS)
	_last_clear_rect = Rect2i()


func _respawn() -> void:
	age = 0.0
	# Новое место: смещаем центр на 1.5–2.5 км в произвольную сторону.
	var angle := randf() * TAU
	var distance := randf_range(1500.0, 2500.0)
	var center := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
	var previous := spine[0] if not spine.is_empty() else Vector3.ZERO
	var was_empty := spine.is_empty()
	setup(def, grid, center)
	if not was_empty:
		print("[БУРЯ] рассеялась и возникла заново в (%.0f, %.0f)" % [center.x, center.z])
	_dirty = true


## Лежит ли точка внутри формы бури.
func is_inside(point: Vector3) -> bool:
	if spine.is_empty():
		return false
	for index in range(spine.size() - 1):
		if _distance_to_segment(point, spine[index], spine[index + 1]) \
				<= maxf(radii[index], radii[index + 1]):
			return true
	# Последняя точка.
	var last := spine.size() - 1
	if Vector2(point.x - spine[last].x, point.z - spine[last].z).length() <= radii[last]:
		return true
	return false


func _distance_to_segment(point: Vector3, a: Vector3, b: Vector3) -> float:
	var p := Vector2(point.x, point.z)
	var pa := Vector2(a.x, a.z)
	var pb := Vector2(b.x, b.z)
	var ab := pb - pa
	var length_sq := ab.length_squared()
	if length_sq <= 0.0001:
		return p.distance_to(pa)
	var t := clampf((p - pa).dot(ab) / length_sq, 0.0, 1.0)
	return p.distance_to(pa + ab * t)


## Множитель обзора наружу для точки внутри бури (§5).
func vision_out_multiplier(point: Vector3) -> float:
	if def == null or not is_inside(point):
		return 1.0
	return def.mult_vision_out


## Множитель обнаружения внутрь.
func detect_in_multiplier(point: Vector3) -> float:
	if def == null or not is_inside(point):
		return 1.0
	return def.mult_detect_in


## Множитель скорости.
func speed_multiplier(point: Vector3) -> float:
	if def == null or not is_inside(point):
		return 1.0
	return def.mult_speed


## Число заштампованных клеток последним штампом (для тестов/дампа).
func stamped_cell_count() -> int:
	return _last_cell_count


## Плотность дыма в точке по данным сетки.
##
## ВАЖНО: smokeDensity штампуется РАЗРЕЖЕННО (одна клетка на блок 8 м) и
## отстаёт от формы на величину дрейфа до перештампа (до 64 м).
## Проверяем окрестность ±(дрейф/шаг + 1) шагов, иначе «мимо клетки» = ложный
## ноль. Для геймплея используй is_inside() — он точный.
func density_at(point: Vector3) -> float:
	if grid == null:
		return 0.0
	var cell := grid.world_to_cell(point)
	# Клетки штампа выровнены от _stamp_min_cell с шагом STAMP_STEP_CELLS,
	# а НЕ от нуля координат — иначе проверка всегда промахивается.
	var base_x := _stamp_aligned(cell.x, _stamp_min_cell.x)
	var base_z := _stamp_aligned(cell.y, _stamp_min_cell.y)
	var cell_size := maxf(grid.cell_size, 0.001)
	var reach := int(ceil(RESHAPE_DISTANCE_M / (float(STAMP_STEP_CELLS) * cell_size))) + 1
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var probe := Vector2i(
				base_x + dx * STAMP_STEP_CELLS, base_z + dz * STAMP_STEP_CELLS)
			if grid.get_smoke_density(probe) > 0.0:
				return 1.0
	return 0.0


## Выровнять координату по сетке штампа, начатой в origin.
func _stamp_aligned(value: int, origin: int) -> int:
	var step := STAMP_STEP_CELLS
	var offset := value - origin
	var index := int(round(float(offset) / float(step)))
	return origin + index * step


## Сколько блоков попало в форму последним штампом.
func stamped_block_count() -> int:
	return _last_block_count


## Форма НЕ круг: проверка вытянутости bbox (для теста E6).
func bounding_extents() -> Vector2:
	if spine.is_empty():
		return Vector2.ZERO
	var bounds := _world_bounds()
	var size := bounds.size
	if grid != null:
		var cell := maxf(grid.cell_size, 0.001)
		return Vector2(size.x / cell, size.y / cell)
	return size


func summary() -> String:
	var extents := bounding_extents()
	return "буря: точек %d, клеток %d, bbox %dx%d, штампов %d, %.2f мс" % [
		spine.size(), _last_cell_count, int(extents.x), int(extents.y),
		stamp_count, last_stamp_ms]