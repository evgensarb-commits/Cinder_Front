# > SUPERSEDED by README и решением R2 (масштаб: карта 2×2 км, отряд = индивидуальные бойцы; сетка 10 км / «отделение-агент» отменены) от 2026-12. Временная база под 2-км-сетку — НЕ удалять, переписать под R2. Актуальная спецификация — README.md.
class_name GridData
extends Resource

## MECHANICS.md §2a — клетка карты и сетка карты.
##
## Размер клетки: 0.5 м [РЕШЕНО], форма КВАДРАТ.
##
## ХРАНЕНИЕ — ЧАНКАМИ (обязательно для карты 10×10 км).
## Карта 10×10 км при клетке 0.5 м — это 20 000 × 20 000 = 400 млн клеток.
## Плотные Packed-массивы под всё это заняли бы ~5.3 ГБ, поэтому:
##   - мир разбит на чанки CHUNK×CHUNK клеток (64×64 = 32×32 м);
##   - чанк создаётся ТОЛЬКО при первой записи в него;
##   - чтение из несуществующего чанка возвращает значение по умолчанию (пусто/свободно).
## Реально размечено ~0.002% площади, поэтому чанков единицы.
##
## A* — собственная реализация по чанкам (AStarGrid2D требует плотную область
## на всю карту, что для 400 млн клеток невозможно). Поиск идёт в локальном окне
## вокруг маршрута; на открытой пустыне работает быстрый путь «по прямой».
##
## Индексация: cell = (x, z), чанк = (x >> 6, z >> 6), локально (x & 63, z & 63).

## Сторона чанка в клетках (64 клетки = 32 м при 0.5 м).
const CHUNK: int = 64
const CHUNK_SHIFT: int = 6
const CHUNK_MASK: int = 63

const NO_CELL := Vector2i(-1000000, -1000000)
## Максимальный размер окна A* в клетках (по каждой оси).
const MAX_WINDOW: int = 384
## Предел раскрытых узлов A* — защита от зависания.
const MAX_NODES: int = 30000


## Один чанк карты: плотные массивы только на 64×64 клеток.
class Chunk:
	var block_move: PackedByteArray
	var block_sight: PackedByteArray
	var cover_bonus: PackedFloat32Array
	var smoke_density: PackedFloat32Array
	var object_id: PackedInt32Array
	## Есть ли в чанке хоть один блокиратор обзора (для быстрого пропуска лучей).
	var sight_blocked_any: bool = false
	## Есть ли хоть один блокиратор движения.
	var move_blocked_any: bool = false

	func _init() -> void:
		var size := GridData.CHUNK * GridData.CHUNK
		block_move.resize(size)
		block_move.fill(0)
		block_sight.resize(size)
		block_sight.fill(0)
		cover_bonus.resize(size)
		cover_bonus.fill(0.0)
		smoke_density.resize(size)
		smoke_density.fill(0.0)
		object_id.resize(size)
		object_id.fill(0)


## Размер сетки в клетках.
@export var width: int = 20000
@export var height: int = 20000
## Размер клетки в метрах. [РЕШЕНО] 0.5 м, квадрат.
@export var cell_size: float = 0.5
## Мировая точка, соответствующая углу клетки (0,0); по Y — уровень земли сетки.
@export var origin: Vector3 = Vector3(-5000.0, 0.0, -5000.0)

## Чанки: Vector2i (координата чанка) -> Chunk. Только непустые.
var _chunks: Dictionary = {}


func _init() -> void:
	pass


## Совместимость: память выделяется лениво, отдельная инициализация не нужна.
func ensure_allocated() -> void:
	pass


## Применить размеры из data/grid.json (числа — в данных, не в коде).
func apply_config(config: Dictionary) -> void:
	width = maxi(int(config.get("width", width)), 1)
	height = maxi(int(config.get("height", height)), 1)
	cell_size = maxf(float(config.get("cell_size", cell_size)), 0.05)
	var raw_origin: Variant = config.get("origin", [])
	if typeof(raw_origin) == TYPE_ARRAY and (raw_origin as Array).size() >= 3:
		var list: Array = raw_origin
		origin = Vector3(float(list[0]), float(list[1]), float(list[2]))
	_chunks.clear()


func clear() -> void:
	_chunks.clear()


# --- координаты ---

func cell_count() -> int:
	return width * height


## Сколько чанков реально выделено (для статистики памяти).
func chunk_count() -> int:
	return _chunks.size()


## Приблизительный объём памяти сетки, МБ.
func memory_mb() -> float:
	# 64*64 клеток × (1+1+4+4+4 байт) ≈ 57 КБ на чанк.
	return float(_chunks.size()) * float(CHUNK * CHUNK) * 14.0 / 1048576.0


func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func index_of(cell: Vector2i) -> int:
	return cell.y * width + cell.x


func cell_of_index(index: int) -> Vector2i:
	if width <= 0:
		return Vector2i.ZERO
	return Vector2i(index % width, index / width)


## Мировая позиция -> клетка (может быть вне сетки, проверяй is_inside).
func world_to_cell(world: Vector3) -> Vector2i:
	var size := maxf(cell_size, 0.001)
	return Vector2i(
		floori((world.x - origin.x) / size),
		floori((world.z - origin.z) / size)
	)


## Центр клетки в мире (Y = уровень земли сетки).
func cell_center(cell: Vector2i) -> Vector3:
	return origin + Vector3(
		(float(cell.x) + 0.5) * cell_size,
		0.0,
		(float(cell.y) + 0.5) * cell_size
	)


# --- чанки ---

func _chunk_coord(cell: Vector2i) -> Vector2i:
	return Vector2i(cell.x >> CHUNK_SHIFT, cell.y >> CHUNK_SHIFT)


func _local_index(cell: Vector2i) -> int:
	return (cell.y & CHUNK_MASK) * CHUNK + (cell.x & CHUNK_MASK)


## Чанк для чтения: null, если его нет (значит все значения по умолчанию).
func _chunk_at(cell: Vector2i) -> Chunk:
	var chunk: Variant = _chunks.get(_chunk_coord(cell))
	if chunk == null:
		return null
	return chunk as Chunk


## Чанк для записи: создаётся при первой записи.
func _chunk_for_write(cell: Vector2i) -> Chunk:
	var coord := _chunk_coord(cell)
	var chunk: Variant = _chunks.get(coord)
	if chunk == null:
		var created := Chunk.new()
		_chunks[coord] = created
		return created
	return chunk as Chunk


# --- blockMove ---

func is_block_move(cell: Vector2i) -> bool:
	if not is_inside(cell):
		return true # вне карты считаем непроходимым
	var chunk := _chunk_at(cell)
	if chunk == null:
		return false
	return chunk.block_move[_local_index(cell)] != 0


func set_block_move(cell: Vector2i, value: bool) -> void:
	if not is_inside(cell):
		return
	var chunk := _chunk_for_write(cell)
	var index := _local_index(cell)
	chunk.block_move[index] = 1 if value else 0
	if value:
		chunk.move_blocked_any = true


# --- blockSight ---

func is_block_sight(cell: Vector2i) -> bool:
	if not is_inside(cell):
		return true
	var chunk := _chunk_at(cell)
	if chunk == null:
		return false
	return chunk.block_sight[_local_index(cell)] != 0


func set_block_sight(cell: Vector2i, value: bool) -> void:
	if not is_inside(cell):
		return
	var chunk := _chunk_for_write(cell)
	chunk.block_sight[_local_index(cell)] = 1 if value else 0
	if value:
		chunk.sight_blocked_any = true


# --- coverBonus ---

func get_cover_bonus(cell: Vector2i) -> float:
	if not is_inside(cell):
		return 0.0
	var chunk := _chunk_at(cell)
	if chunk == null:
		return 0.0
	return chunk.cover_bonus[_local_index(cell)]


func set_cover_bonus(cell: Vector2i, value: float) -> void:
	if not is_inside(cell):
		return
	var chunk := _chunk_for_write(cell)
	chunk.cover_bonus[_local_index(cell)] = value


# --- smokeDensity ---

func get_smoke_density(cell: Vector2i) -> float:
	if not is_inside(cell):
		return 0.0
	var chunk := _chunk_at(cell)
	if chunk == null:
		return 0.0
	return chunk.smoke_density[_local_index(cell)]


func set_smoke_density(cell: Vector2i, value: float) -> void:
	if not is_inside(cell):
		return
	var chunk := _chunk_for_write(cell)
	chunk.smoke_density[_local_index(cell)] = value


# --- objectId ---

func get_object_id(cell: Vector2i) -> int:
	if not is_inside(cell):
		return 0
	var chunk := _chunk_at(cell)
	if chunk == null:
		return 0
	return chunk.object_id[_local_index(cell)]


func set_object_id(cell: Vector2i, value: int) -> void:
	if not is_inside(cell):
		return
	var chunk := _chunk_for_write(cell)
	chunk.object_id[_local_index(cell)] = value


# --- LOS: supercover-проход по blockSight (MECHANICS §2a) ---

## true, если линия от клетки к клетке чистая.
## Клетка стрелка не проверяется, клетка цели и все промежуточные — проверяются.
func line_clear(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	var x0 := from_cell.x
	var y0 := from_cell.y
	var x1 := to_cell.x
	var y1 := to_cell.y
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx - dy
	var x := x0
	var y := y0

	while true:
		if not (x == x0 and y == y0):
			# is_block_sight вне сетки = true → линия обрывается о край карты.
			if is_block_sight(Vector2i(x, y)):
				return false
		if x == x1 and y == y1:
			return true
		var e2 := err * 2
		var step_x := false
		var step_y := false
		if e2 > -dy:
			err -= dy
			x += sx
			step_x = true
		if e2 < dx:
			err += dx
			y += sy
			step_y = true
		# Supercover: диагональ проходит через общий угол четырёх клеток,
		# поэтому боковые клетки тоже должны быть прозрачными.
		if step_x and step_y:
			if is_block_sight(Vector2i(x - sx, y)) or is_block_sight(Vector2i(x, y - sy)):
				return false
	return true


## То же, но по мировым точкам.
func line_clear_world(from_world: Vector3, to_world: Vector3) -> bool:
	return line_clear(world_to_cell(from_world), world_to_cell(to_world))


## Дистанция до первого блокиратора обзора вдоль луча (для Alt-круга).
## С ПРОПУСКОМ ЧИСТЫХ ЧАНКОВ: пустая пустыня проходится за 1 шаг на чанк,
## иначе 2 км луча = 4000 проверок на луч (при 256 лучах это неподъёмно).
func ray_clear_distance(from_world: Vector3, direction: Vector3, max_distance: float) -> float:
	var dir := Vector3(direction.x, 0.0, direction.z)
	if dir.length_squared() < 0.000001:
		return 0.0
	dir = dir.normalized()
	var start := (from_world - origin) / cell_size
	var px := start.x
	var pz := start.z
	var travelled := 0.0
	var max_cells := max_distance / maxf(cell_size, 0.001)

	while travelled < max_cells:
		var cell := Vector2i(floori(px), floori(pz))
		if not is_inside(cell):
			return travelled * cell_size
		var chunk := _chunk_at(cell)
		if chunk == null or not chunk.sight_blocked_any:
			# Чанк чист — прыгаем до его выхода (а не идём клетка за клеткой).
			var cx := cell.x >> CHUNK_SHIFT
			var cz := cell.y >> CHUNK_SHIFT
			var exit_x := float((cx + 1) * CHUNK) if dir.x > 0.0 else float(cx * CHUNK)
			var exit_z := float((cz + 1) * CHUNK) if dir.z > 0.0 else float(cz * CHUNK)
			var t_x := INF
			var t_z := INF
			if absf(dir.x) > 0.00001:
				t_x = (exit_x - px) / dir.x
			if absf(dir.z) > 0.00001:
				t_z = (exit_z - pz) / dir.z
			var t := minf(t_x, t_z)
			if t == INF or t <= 0.0001:
				t = float(CHUNK)
			t = minf(t, max_cells - travelled)
			px += dir.x * t
			pz += dir.z * t
			travelled += t
			continue
		if is_block_sight(cell):
			return travelled * cell_size
		px += dir.x
		pz += dir.z
		travelled += 1.0
	return max_distance


# --- Проходимость по blockMove ---

## true, если по прямой между точками нет непроходимых клеток.
func walk_line_clear(from_world: Vector3, to_world: Vector3) -> bool:
	var to_cell := world_to_cell(to_world)
	if not is_inside(to_cell) or is_block_move(to_cell):
		return false
	var from_cell := world_to_cell(from_world)
	var x0 := from_cell.x
	var y0 := from_cell.y
	var x1 := to_cell.x
	var y1 := to_cell.y
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx - dy
	var x := x0
	var y := y0
	while true:
		if x == x1 and y == y1:
			return true
		var e2 := err * 2
		var step_x := false
		var step_y := false
		if e2 > -dy:
			err -= dy
			x += sx
			step_x = true
		if e2 < dx:
			err += dx
			y += sy
			step_y = true
		if step_x and step_y:
			if is_block_move(Vector2i(x - sx, y)) or is_block_move(Vector2i(x, y - sy)):
				return false
		if not is_inside(Vector2i(x, y)) or is_block_move(Vector2i(x, y)):
			return false
	return true


# --- Клиренс круга отделения ---

## Радиус проверки клиренса в клетках (радиус круга + полклетки на квадратность).
func clearance_radius_cells(clearance_m: float) -> float:
	return (clearance_m + cell_size * 0.5) / maxf(cell_size, 0.001)


## Влезает ли круг радиуса clearance_m с центром в клетке, не задевая blockMove.
## Край карты считается препятствием.
## Горячий путь: идём по строкам и берём чанк ОДИН раз на отрезок строки —
## иначе 289 словарных запросов на одну проверку (0.5 м клетка, радиус 3.4 м).
func is_clearance_free(cell: Vector2i, clearance_m: float) -> bool:
	if not is_inside(cell):
		return false
	var r_cells := clearance_radius_cells(clearance_m)
	if r_cells <= 0.0:
		return true
	var span := ceili(r_cells)
	var r_sq := r_cells * r_cells
	var min_x := cell.x - span
	var max_x := cell.x + span
	var min_z := cell.y - span
	var max_z := cell.y + span
	if min_x < 0 or min_z < 0 or max_x >= width or max_z >= height:
		return false

	for z in range(min_z, max_z + 1):
		var dz := z - cell.y
		var room := r_sq - float(dz * dz)
		if room < 0.0:
			continue
		var half := int(sqrt(room))
		var x_start := maxi(cell.x - half, min_x)
		var x_end := mini(cell.x + half, max_x)
		var x := x_start
		var local_row := (z & CHUNK_MASK) * CHUNK
		while x <= x_end:
			var chunk := _chunk_at(Vector2i(x, z))
			var chunk_last := mini(((x >> CHUNK_SHIFT) + 1) * CHUNK - 1, x_end)
			if chunk != null and chunk.move_blocked_any:
				var local := local_row + (x & CHUNK_MASK)
				var count := chunk_last - x + 1
				for k in range(count):
					if chunk.block_move[local + k] != 0:
						return false
			x = chunk_last + 1
	return true


## Ближайшая клетка, где круг влезает. NO_CELL, если рядом такой нет.
func nearest_clearance_free_cell(cell: Vector2i, clearance_m: float, max_rings: int = 12) -> Vector2i:
	if is_clearance_free(cell, clearance_m):
		return cell
	for ring in range(1, max_rings + 1):
		var best := NO_CELL
		var best_distance := INF
		for cz in range(cell.y - ring, cell.y + ring + 1):
			for cx in range(cell.x - ring, cell.x + ring + 1):
				var probe := Vector2i(cx, cz)
				if absi(cx - cell.x) != ring and absi(cz - cell.y) != ring:
					continue
				if not is_inside(probe):
					continue
				if not is_clearance_free(probe, clearance_m):
					continue
				var distance := cell_center(probe).distance_squared_to(cell_center(cell))
				if distance < best_distance:
					best_distance = distance
					best = probe
		if best != NO_CELL:
			return best
	return NO_CELL


## Чистый проход центра круга по прямой (для сглаживания пути и быстрого пути).
## С ПРОПУСКОМ ЧИСТЫХ ОБЛАСТЕЙ: если клетка и её 8 соседних чанков пусты,
## шагаем крупно (16 м) — иначе 8.5 км пути = 5000 проверок по 289 клеток.
func clearance_line_clear(from_world: Vector3, to_world: Vector3, clearance_m: float) -> bool:
	if not is_inside(world_to_cell(to_world)) or not is_inside(world_to_cell(from_world)):
		return false
	var delta := to_world - from_world
	delta.y = 0.0
	var length := delta.length()
	if length < 0.001:
		return true
	var dir := delta / length
	var step := maxf(maxf(cell_size * 2.0, clearance_m * 0.5), 1.5)
	# Крупный шаг по пустой пустыне: 3×3 чанка (192 м) гарантированно чисты,
	# поэтому 16 м внутри них безопасно пропустить.
	var big_step := float(CHUNK) * cell_size * 0.5
	var travelled := 0.0
	while travelled <= length:
		var point := from_world + dir * travelled
		var cell := world_to_cell(point)
		if not is_inside(cell):
			return false
		if _chunk_neighbourhood_clean(cell):
			travelled += big_step
			continue
		if not is_clearance_free(cell, clearance_m):
			return false
		travelled += step
	return true


## Пусты ли чанк клетки и все 8 соседних (нет блокираторов движения).
func _chunk_neighbourhood_clean(cell: Vector2i) -> bool:
	var coord := _chunk_coord(cell)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var chunk: Variant = _chunks.get(Vector2i(coord.x + dx, coord.y + dz))
			if chunk == null:
				continue
			if (chunk as Chunk).move_blocked_any:
				return false
	return true


# --- Поиск пути (собственный A* по чанкам) ---

## Путь без клиренса (тонкий).
func find_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	return _search(from_cell, to_cell, 0.0)


## Путь центра круга радиуса clearance_m. Цель подтягивается к ближайшей клетке,
## где круг влезает. Пустой массив — пути нет.
func find_path_with_clearance(
		from_cell: Vector2i,
		to_cell: Vector2i,
		clearance_m: float
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not is_inside(from_cell) or not is_inside(to_cell):
		return result
	var goal := nearest_clearance_free_cell(to_cell, clearance_m)
	if goal == NO_CELL:
		return result
	# БЫСТРЫЙ ПУТЬ: если круг проходит по прямой, A* не нужен вовсе.
	# На 10 км карте это отсекает почти все приказы по открытой пустыне.
	if clearance_line_clear(cell_center(from_cell), cell_center(goal), clearance_m):
		result.append(goal)
		return result
	return _search(from_cell, goal, clearance_m)


## Окно поиска: bounding box маршрута + запас, но не больше MAX_WINDOW.
func _search_rect(from_cell: Vector2i, to_cell: Vector2i) -> Rect2i:
	var margin := 12
	var min_x := mini(from_cell.x, to_cell.x) - margin
	var max_x := maxi(from_cell.x, to_cell.x) + margin
	var min_z := mini(from_cell.y, to_cell.y) - margin
	var max_z := maxi(from_cell.y, to_cell.y) + margin
	# Слишком длинный маршрут — окно урезаем вокруг старта (дальше пойдёт по прямой).
	if max_x - min_x > MAX_WINDOW:
		var half := MAX_WINDOW / 2
		min_x = from_cell.x - half
		max_x = from_cell.x + half
	if max_z - min_z > MAX_WINDOW:
		var half := MAX_WINDOW / 2
		min_z = from_cell.y - half
		max_z = from_cell.y + half
	min_x = clampi(min_x, 0, maxi(width - 1, 0))
	max_x = clampi(max_x, 0, maxi(width - 1, 0))
	min_z = clampi(min_z, 0, maxi(height - 1, 0))
	max_z = clampi(max_z, 0, maxi(height - 1, 0))
	return Rect2i(min_x, min_z, max_x - min_x + 1, max_z - min_z + 1)


## A* в локальном окне. clearance_m = 0 — обычная проходимость.
func _search(from_cell: Vector2i, goal: Vector2i, clearance_m: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not is_inside(from_cell) or not is_inside(goal):
		return result
	if is_block_move(goal):
		return result
	var rect := _search_rect(from_cell, goal)
	# Цель вне окна (длинный маршрут) — идём по прямой, обход будет на следующем шаге.
	if not rect.has_point(goal):
		result.append(goal)
		return result

	var mask := _build_window_mask(rect, clearance_m)
	var w := rect.size.x
	var h := rect.size.y

	var start_local := Vector2i(from_cell.x - rect.position.x, from_cell.y - rect.position.y)
	var goal_local := Vector2i(goal.x - rect.position.x, goal.y - rect.position.y)
	# Старт мог оказаться «зажатым» — освобождаем, иначе A* не выйдет из точки.
	if _mask_solid(mask, w, h, start_local):
		mask[start_local.y * w + start_local.x] = 0

	var start_index := start_local.y * w + start_local.x
	var goal_index := goal_local.y * w + goal_local.x

	var g_score := {start_index: 0.0}
	var came_from := {}
	var closed := {}
	var heap_cells: Array[int] = [start_index]
	var heap_f: Array[float] = [_heuristic(start_local, goal_local)]
	var found := false
	var expanded := 0

	while not heap_cells.is_empty():
		# Извлекаем минимум.
		var current := heap_cells[0]
		var last := heap_cells.size() - 1
		heap_cells[0] = heap_cells[last]
		heap_f[0] = heap_f[last]
		heap_cells.resize(last)
		heap_f.resize(last)
		_sift_down(heap_cells, heap_f, 0)

		if closed.has(current):
			continue
		closed[current] = true
		expanded += 1
		if expanded > MAX_NODES:
			break
		if current == goal_index:
			found = true
			break

		var cx := current % w
		var cz := current / w
		var base_g: float = g_score.get(current, INF)

		for dir in _NEIGHBOURS:
			var nx := cx + dir.x
			var nz := cz + dir.y
			if nx < 0 or nz < 0 or nx >= w or nz >= h:
				continue
			var nindex := nz * w + nx
			if closed.has(nindex):
				continue
			if _mask_solid(mask, w, h, Vector2i(nx, nz)):
				continue
			# Диагональ не срезает угол между двумя препятствиями.
			if dir.x != 0 and dir.y != 0:
				if _mask_solid(mask, w, h, Vector2i(cx + dir.x, cz)) \
						or _mask_solid(mask, w, h, Vector2i(cx, cz + dir.y)):
					continue
			var step := 1.41421356 if (dir.x != 0 and dir.y != 0) else 1.0
			var tentative := base_g + step
			if tentative < float(g_score.get(nindex, INF)):
				g_score[nindex] = tentative
				came_from[nindex] = current
				var f := tentative + _heuristic(Vector2i(nx, nz), goal_local)
				_heap_push(heap_cells, heap_f, nindex, f)

	if not found:
		# Пути в окне нет — отдаём прямую цель, пусть локальное руление обходит.
		result.append(goal)
		return result

	# Восстанавливаем путь.
	var chain: Array[int] = []
	var node := goal_index
	while true:
		chain.append(node)
		if node == start_index:
			break
		var parent: Variant = came_from.get(node)
		if parent == null:
			break
		node = int(parent)
	chain.reverse()

	for index in chain:
		var lx: int = index % w
		var lz: int = index / w
		result.append(Vector2i(rect.position.x + lx, rect.position.y + lz))
	return result


const _NEIGHBOURS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)
]


func _heuristic(a: Vector2i, b: Vector2i) -> float:
	# Манхэттен: допустим для диагональной сетки.
	return float(absi(a.x - b.x) + absi(a.y - b.y))


func _mask_solid(mask: PackedByteArray, w: int, h: int, local: Vector2i) -> bool:
	if local.x < 0 or local.y < 0 or local.x >= w or local.y >= h:
		return true
	return mask[local.y * w + local.x] != 0


func _heap_push(cells: Array[int], scores: Array[float], cell: int, score: float) -> void:
	cells.append(cell)
	scores.append(score)
	var index := cells.size() - 1
	while index > 0:
		var parent := (index - 1) >> 1
		if scores[parent] <= scores[index]:
			break
		var tmp_cell := cells[parent]
		var tmp_score := scores[parent]
		cells[parent] = cells[index]
		scores[parent] = scores[index]
		cells[index] = tmp_cell
		scores[index] = tmp_score
		index = parent


func _sift_down(cells: Array[int], scores: Array[float], start: int) -> void:
	var count := cells.size()
	var index := start
	while true:
		var left := index * 2 + 1
		if left >= count:
			break
		var smallest := left
		var right := left + 1
		if right < count and scores[right] < scores[left]:
			smallest = right
		if scores[index] <= scores[smallest]:
			break
		var tmp_cell := cells[index]
		var tmp_score := scores[index]
		cells[index] = cells[smallest]
		scores[index] = scores[smallest]
		cells[smallest] = tmp_cell
		scores[smallest] = tmp_score
		index = smallest


## Маска проходимости для окна: 0 — можно, 1 — нельзя.
## Строится ДИЛАТАЦИЕЙ препятствий внутри окна (а не проверкой каждой клетки):
## в окне обычно единицы занятых клеток, поэтому это дёшево.
func _build_window_mask(rect: Rect2i, clearance_m: float) -> PackedByteArray:
	var w := rect.size.x
	var h := rect.size.y
	var mask := PackedByteArray()
	mask.resize(w * h)
	mask.fill(0)

	var r_cells := clearance_radius_cells(clearance_m)
	var span := ceili(maxf(r_cells, 0.0))
	var r_sq := r_cells * r_cells

	# Полуширины строк диска — считаем один раз.
	var half_widths := PackedInt32Array()
	half_widths.resize(span * 2 + 1)
	for dz in range(-span, span + 1):
		var room := r_sq - float(dz * dz)
		half_widths[dz + span] = int(sqrt(maxf(room, 0.0))) if room >= 0.0 else -1

	# Обходим только СУЩЕСТВУЮЩИЕ чанки, пересекающие окно.
	var cmin := Vector2i(rect.position.x >> CHUNK_SHIFT, rect.position.y >> CHUNK_SHIFT)
	var cmax := Vector2i(
		(rect.position.x + w) >> CHUNK_SHIFT,
		(rect.position.y + h) >> CHUNK_SHIFT
	)
	for cz in range(cmin.y, cmax.y + 1):
		for cx in range(cmin.x, cmax.x + 1):
			var chunk: Variant = _chunks.get(Vector2i(cx, cz))
			if chunk == null:
				continue
			var ch: Chunk = chunk
			if not ch.move_blocked_any:
				continue
			var base_x := cx << CHUNK_SHIFT
			var base_z := cz << CHUNK_SHIFT
			for lz in range(CHUNK):
				for lx in range(CHUNK):
					if ch.block_move[lz * CHUNK + lx] == 0:
						continue
					var src := Vector2i(base_x + lx, base_z + lz)
					if _is_interior_blocked(src):
						continue
					# Дилатация: всё, что накрывает диск круга, помечаем непроходимым.
					for dz in range(-span, span + 1):
						var half := half_widths[dz + span]
						if half < 0:
							continue
						var nz := src.y + dz
						if nz < rect.position.y or nz >= rect.position.y + h:
							continue
						var from_x := maxi(src.x - half, rect.position.x)
						var to_x := mini(src.x + half, rect.position.x + w - 1)
						if from_x > to_x:
							continue
						var row := (nz - rect.position.y) * w
						for x in range(from_x, to_x + 1):
							mask[row + (x - rect.position.x)] = 1

	# Край карты: круг не должен вылезать за границы.
	if span > 0:
		for lz in range(h):
			var wz := rect.position.y + lz
			var out_z := wz < span or wz >= height - span
			for lx in range(w):
				if out_z:
					mask[lz * w + lx] = 1
					continue
				var wx := rect.position.x + lx
				if wx < span or wx >= width - span:
					mask[lz * w + lx] = 1
	return mask


## Клетка препятствия окружена такими же занятыми клетками (по 8 соседям).
func _is_interior_blocked(cell: Vector2i) -> bool:
	if cell.x <= 0 or cell.y <= 0 or cell.x >= width - 1 or cell.y >= height - 1:
		return false
	if not is_block_move(Vector2i(cell.x - 1, cell.y - 1)) \
			or not is_block_move(Vector2i(cell.x, cell.y - 1)) \
			or not is_block_move(Vector2i(cell.x + 1, cell.y - 1)):
		return false
	if not is_block_move(Vector2i(cell.x - 1, cell.y)) \
			or not is_block_move(Vector2i(cell.x + 1, cell.y)):
		return false
	if not is_block_move(Vector2i(cell.x - 1, cell.y + 1)) \
			or not is_block_move(Vector2i(cell.x, cell.y + 1)) \
			or not is_block_move(Vector2i(cell.x + 1, cell.y + 1)):
		return false
	return true


## Совместимость с прежним API: маска клиренса в ограниченном окне.
## На карте 10×10 км полная маска невозможна (400 млн клеток), поэтому
## возвращается окно MAX_WINDOW вокруг первой размеченной клетки.
func debug_clearance_mask(clearance_m: float) -> PackedByteArray:
	var anchor := _first_marked_cell()
	var half := MAX_WINDOW / 2
	var rect := Rect2i(
		clampi(anchor.x - half, 0, maxi(width - 1, 0)),
		clampi(anchor.y - half, 0, maxi(height - 1, 0)),
		mini(MAX_WINDOW, width),
		mini(MAX_WINDOW, height)
	)
	return _build_window_mask(rect, maxf(snappedf(clearance_m, 0.01), 0.0))


## Маска клиренса для произвольного окна (для тестов).
func debug_clearance_mask_window(rect: Rect2i, clearance_m: float) -> PackedByteArray:
	return _build_window_mask(rect, maxf(snappedf(clearance_m, 0.01), 0.0))


## Первая размеченная клетка (для отладочных окон).
func _first_marked_cell() -> Vector2i:
	for coord in _chunks.keys():
		var chunk_coord: Vector2i = coord
		return Vector2i(chunk_coord.x << CHUNK_SHIFT, chunk_coord.y << CHUNK_SHIFT)
	return Vector2i.ZERO


## Совместимость: раньше строила клиренс-сетку целиком. Теперь не нужна —
## маска строится лениво в окне маршрута. Возвращает 0 мс.
func prewarm_clearance(_clearance_m: float) -> float:
	return 0.0


# --- Прочее ---

## Клетки в радиусе (м) от точки, в пределах сетки. Порядок: построчно.
## ВНИМАНИЕ: для больших радиусов возвращает очень много клеток — для 2 км
## используй ray_clear_distance (Alt-круг), а не это.
func cells_in_radius(center: Vector3, radius_m: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if radius_m <= 0.0:
		return result
	var radius_sq := radius_m * radius_m
	var center_cell := world_to_cell(center)
	var cell_radius := ceili(radius_m / maxf(cell_size, 0.001))
	for cz in range(center_cell.y - cell_radius, center_cell.y + cell_radius + 1):
		for cx in range(center_cell.x - cell_radius, center_cell.x + cell_radius + 1):
			var cell := Vector2i(cx, cz)
			if not is_inside(cell):
				continue
			if cell_center(cell).distance_squared_to(center) > radius_sq:
				continue
			result.append(cell)
	return result


## POLY-1.6 — ПАКЕТНАЯ запись дыма в прямоугольной области.
## Буря штампует десятки тысяч клеток; поштучный set_smoke_density с проверкой
## границ на каждую клетку стоил больше секунды. Здесь проход по чанкам:
## координаты уже гарантированно внутри (область обрезана заранее).
## density_fn вызывается с мировым центром клетки и возвращает 0…1.
func stamp_smoke_area(
		rect: Rect2i,
		density_fn: Callable
) -> int:
	var count := 0
	var min_chunk := _chunk_coord(rect.position)
	var max_chunk := _chunk_coord(rect.position + rect.size - Vector2i.ONE)
	for cz in range(min_chunk.y, max_chunk.y + 1):
		for cx in range(min_chunk.x, max_chunk.x + 1):
			var chunk_coord := Vector2i(cx, cz)
			var base_x := chunk_coord.x << CHUNK_SHIFT
			var base_z := chunk_coord.y << CHUNK_SHIFT
			# Пересечение области с чанком в локальных координатах.
			var local_min_x := maxi(rect.position.x - base_x, 0)
			var local_max_x := mini(rect.position.x + rect.size.x - base_x, CHUNK) - 1
			var local_min_z := maxi(rect.position.y - base_z, 0)
			var local_max_z := mini(rect.position.y + rect.size.y - base_z, CHUNK) - 1
			if local_min_x > local_max_x or local_min_z > local_max_z:
				continue
			# Чанк выделяем ТОЛЬКО если есть что писать.
			var chunk: Chunk = null
			for local_z in range(local_min_z, local_max_z + 1):
				for local_x in range(local_min_x, local_max_x + 1):
					var world_x := origin.x + (float(base_x + local_x) + 0.5) * cell_size
					var world_z := origin.z + (float(base_z + local_z) + 0.5) * cell_size
					var density: float = density_fn.call(Vector3(world_x, 0.0, world_z))
					if density <= 0.0:
						continue
					if chunk == null:
						chunk = _chunk_for_write(Vector2i(base_x + local_x, base_z + local_z))
					chunk.smoke_density[local_z * CHUNK + local_x] = density
					count += 1
	return count


## POLY-1.6 — ПАКЕТНАЯ запись дыма БЛОКАМИ (построчно).
## blocks — центры блоков в мире; block_size_m — сторона блока в метрах.
## Возвращает число записанных клеток.
##
## Оптимизация: вместо поштучной проверки границ на каждую клетку заполняем
## НЕПРЕРЫВНЫЕ ОТРЕЗКИ строки через PackedFloat32Array.fill(). На блоке 8×8
## это в 8 раз меньше вызовов, а на больших блоках — ещё выгоднее.
func stamp_smoke_blocks(
		rect: Rect2i,
		blocks: Array[Vector3],
		block_size_m: float
) -> int:
	if blocks.is_empty():
		return 0
	# ВНИМАНИЕ: локальная переменная не должна называться cell_size —
	# это поле класса, и «var cell_size := maxf(cell_size, …)» берёт саму себя.
	var cell_span := maxf(cell_size, 0.001)
	var block_cells := maxi(int(round(block_size_m / cell_span)), 1)
	var half := block_cells / 2
	var written := 0

	for block_center in blocks:
		var center_cell := world_to_cell(block_center)
		var start := center_cell - Vector2i(half, half)
		var end_x := start.x + block_cells - 1
		var end_z := start.y + block_cells - 1
		# Обрезаем по сетке.
		if start.x < 0:
			start.x = 0
		if start.y < 0:
			start.y = 0
		if end_x >= width:
			end_x = width - 1
		if end_z >= height:
			end_z = height - 1
		if end_x < start.x or end_z < start.y:
			continue

		# Идём по чанкам, которые накрывает блок.
		var min_chunk := _chunk_coord(start)
		var max_chunk := _chunk_coord(Vector2i(end_x, end_z))
		for cz in range(min_chunk.y, max_chunk.y + 1):
			var base_z := cz << CHUNK_SHIFT
			var row_from := maxi(start.y, base_z)
			var row_to := mini(end_z, base_z + CHUNK - 1)
			if row_to < row_from:
				continue
			for cx in range(min_chunk.x, max_chunk.x + 1):
				var base_x := cx << CHUNK_SHIFT
				var col_from := maxi(start.x, base_x)
				var col_to := mini(end_x, base_x + CHUNK - 1)
				if col_to < col_from:
					continue
				var chunk: Chunk = _chunks.get(Vector2i(cx, cz))
				if chunk == null:
					chunk = _chunk_for_write(Vector2i(base_x, base_z))
				var local_from := col_from - base_x
				var run := col_to - col_from + 1
				var smoke: PackedFloat32Array = chunk.smoke_density
				for world_z in range(row_from, row_to + 1):
					var row := (world_z - base_z) * CHUNK + local_from
					# Плотный цикл без проверок границ: отрезок уже валиден.
					for offset in range(run):
						smoke[row + offset] = 1.0
					written += run
	return written


## Стереть дым в блоке клеток (для перештампа бури) — построчно.
func clear_smoke_block(start: Vector2i, block_cells: int) -> void:
	var end_x := start.x + block_cells - 1
	var end_z := start.y + block_cells - 1
	if start.x < 0:
		start.x = 0
	if start.y < 0:
		start.y = 0
	if end_x >= width:
		end_x = width - 1
	if end_z >= height:
		end_z = height - 1
	if end_x < start.x or end_z < start.y:
		return
	var min_chunk := _chunk_coord(start)
	var max_chunk := _chunk_coord(Vector2i(end_x, end_z))
	for cz in range(min_chunk.y, max_chunk.y + 1):
		var base_z := cz << CHUNK_SHIFT
		var row_from := maxi(start.y, base_z)
		var row_to := mini(end_z, base_z + CHUNK - 1)
		if row_to < row_from:
			continue
		for cx in range(min_chunk.x, max_chunk.x + 1):
			var base_x := cx << CHUNK_SHIFT
			var col_from := maxi(start.x, base_x)
			var col_to := mini(end_x, base_x + CHUNK - 1)
			if col_to < col_from:
				continue
			var chunk: Chunk = _chunks.get(Vector2i(cx, cz))
			if chunk == null:
				continue
			var local_from := col_from - base_x
			var run := col_to - col_from + 1
			var smoke: PackedFloat32Array = chunk.smoke_density
			for world_z in range(row_from, row_to + 1):
				var row := (world_z - base_z) * CHUNK + local_from
				for offset in range(run):
					smoke[row + offset] = 0.0


## Все клетки с любой разметкой (для debug-оверлея). Обход только чанков —
## на карте 10×10 км это дёшево, потому что чанков единицы.
func iter_marked_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for coord in _chunks.keys():
		var chunk_coord: Vector2i = coord
		var chunk: Chunk = _chunks[coord]
		var base_x := chunk_coord.x << CHUNK_SHIFT
		var base_z := chunk_coord.y << CHUNK_SHIFT
		for lz in range(CHUNK):
			for lx in range(CHUNK):
				var index := lz * CHUNK + lx
				var marked := chunk.block_move[index] != 0 \
					or chunk.block_sight[index] != 0 \
					or chunk.cover_bonus[index] > 0.0 \
					or chunk.smoke_density[index] > 0.0
				if marked:
					result.append(Vector2i(base_x + lx, base_z + lz))
	return result


## Есть ли в клетке хоть какая-то разметка.
func cell_has_mark(cell: Vector2i) -> bool:
	if not is_inside(cell):
		return false
	if is_block_move(cell):
		return true
	if is_block_sight(cell):
		return true
	if get_cover_bonus(cell) > 0.0:
		return true
	return get_smoke_density(cell) > 0.0


## Пересекается ли повёрнутый прямоугольник с клеткой (SAT, 4 оси).
func _obb_overlaps_cell(
		box_center: Vector3,
		half_extents: Vector2,
		cos_r: float,
		sin_r: float,
		cell: Vector2i
) -> bool:
	var cell_center_3d := cell_center(cell)
	var cell_half := cell_size * 0.5
	var delta_x := cell_center_3d.x - box_center.x
	var delta_z := cell_center_3d.z - box_center.z

	var axis_x := Vector2(cos_r, -sin_r)
	var axis_z := Vector2(sin_r, cos_r)
	var cell_axis := Vector2(1.0, 0.0)
	var cell_axis_z := Vector2(0.0, 1.0)
	var delta := Vector2(delta_x, delta_z)

	for axis in [axis_x, axis_z, cell_axis, cell_axis_z]:
		var a: Vector2 = axis
		var radius_box := absf(a.dot(axis_x)) * half_extents.x + absf(a.dot(axis_z)) * half_extents.y
		var radius_cell := absf(a.dot(cell_axis)) * cell_half + absf(a.dot(cell_axis_z)) * cell_half
		if absf(a.dot(delta)) > radius_box + radius_cell:
			return false
	return true


## Размечает клетки под авторским объектом (MECHANICS §2a, §6, §7).
## Разметка по ПЕРЕСЕЧЕНИЮ: тонкая стена читается даже тоньше клетки.
func mark_oriented_box(
		center: Vector3,
		half_xz: Vector2,
		rotation_y: float,
		p_block_move: bool,
		p_block_sight: bool,
		p_cover: float,
		p_cover_margin: float,
		p_object_id: int
) -> void:
	if half_xz.x <= 0.0 or half_xz.y <= 0.0:
		return

	var c := cos(rotation_y)
	var s := sin(rotation_y)
	var margin := maxf(p_cover_margin, 0.0)
	var reach := Vector2(half_xz.x + margin, half_xz.y + margin)
	var extent_x := absf(reach.x * c) + absf(reach.y * s)
	var extent_z := absf(reach.x * s) + absf(reach.y * c)
	var min_cell := world_to_cell(center - Vector3(extent_x, 0.0, extent_z)) - Vector2i.ONE
	var max_cell := world_to_cell(center + Vector3(extent_x, 0.0, extent_z)) + Vector2i.ONE

	for cz in range(min_cell.y, max_cell.y + 1):
		for cx in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(cx, cz)
			if not is_inside(cell):
				continue
			var inside := _obb_overlaps_cell(center, half_xz, c, s, cell)
			var in_cover := inside or _obb_overlaps_cell(center, reach, c, s, cell)
			if inside:
				if p_block_move:
					set_block_move(cell, true)
				if p_block_sight:
					set_block_sight(cell, true)
			if in_cover:
				if p_cover > 0.0:
					set_cover_bonus(cell, maxf(get_cover_bonus(cell), p_cover))
				if p_object_id != 0:
					set_object_id(cell, p_object_id)


## Краткая сводка для лога/HUD.
func summary() -> String:
	var blocked := 0
	var cover := 0
	var sight := 0
	for coord in _chunks.keys():
		var chunk: Chunk = _chunks[coord]
		for index in range(CHUNK * CHUNK):
			if chunk.block_move[index] != 0:
				blocked += 1
			if chunk.block_sight[index] != 0:
				sight += 1
			if chunk.cover_bonus[index] > 0.0:
				cover += 1
	return "grid %dx%d клеток по %.2f м (%.0f×%.0f м), чанков %d (%.1f МБ), blockMove %d, blockSight %d, cover %d" % [
		width, height, cell_size,
		float(width) * cell_size, float(height) * cell_size,
		_chunks.size(), memory_mb(), blocked, sight, cover
	]
