class_name GridData
extends Resource

## Сетка боевой карты 2×2 км, клетка 1 м.
##
## Размер и шаг берутся из data/grid.json (width/height/cell_size/origin) через
## apply_config — числа живут в данных, не в коде.
##
## ХРАНЕНИЕ — ЧАНКАМИ (обязательно и для 2000×2000).
## Карта 2×2 км при клетке 1 м — это 2000 × 2000 = 4 млн клеток. Плотные
## Packed-массивы под всё это заняли бы ~56 МБ, поэтому:
##   - мир разбит на чанки CHUNK×CHUNK клеток (64×64 = 64×64 м);
##   - чанк создаётся ТОЛЬКО при первой записи в него;
##   - чтение из несуществующего чанка возвращает значение по умолчанию (пусто/свободно).
## Реально размечено ~0.01% площади, поэтому чанков единицы.
##
## A* — собственная реализация по чанкам (AStarGrid2D требует плотную область
## на всю карту). Поиск идёт в локальном окне вокруг маршрута; на открытой
## местности работает быстрый путь «по прямой».
##
## Индексация: cell = (x, z), чанк = (x >> 6, z >> 6), локально (x & 63, z & 63).

## Сторона чанка в клетках (64 клетки = 64 м при 1 м).
const CHUNK: int = 64
const CHUNK_SHIFT: int = 6
const CHUNK_MASK: int = 63

const NO_CELL := Vector2i(-1000000, -1000000)
## Размер отладочного окна маски клиренса (по каждой оси), клеток.
const DEBUG_WINDOW: int = 384


## Очередь с приоритетами по целочисленному ключу f («ведро» на каждую f).
## Для A* на сетке это быстрее двоичной кучи: вставка/извлечение — O(1), без
## просеивания. Всё на PackedInt32Array (Dictionary на десятки тысяч операций
## в GDScript стоит неприемлемо дорого).
## ВАЖНО: ключ не меньше текущего курсора (f при согласованной эвристике не
## убывает; страховка от потери узла — clamp).
class BucketQueue:
	## ключ -> первый слот цепочки (-1 — пусто).
	var head := PackedInt32Array()
	## слот -> клетка.
	var cells := PackedInt32Array()
	## слот -> следующий слот.
	var nexts := PackedInt32Array()
	var cursor: int = 0
	var total: int = 0
	var used: int = 0

	func _init(keys: int = 512, slots: int = 512) -> void:
		head.resize(maxi(keys, 8))
		head.fill(-1)
		cells.resize(maxi(slots, 16))
		nexts.resize(maxi(slots, 16))

	func push(key: int, cell: int) -> void:
		# Взвешенная эвристика не строго монотонна: ключ не должен откатывать
		# курсор назад (курсор только растёт). Узел, пришедший «с опозданием»,
		# получит завышенный приоритет — путь чуть длиннее кратчайшего, зато
		# поиск не теряет узлы и не сканирует пустые ведра.
		if key < cursor:
			key = cursor
		if key >= head.size():
			var old := head.size()
			var grown := maxi(key + 32, old * 2)
			head.resize(grown)
			for index in range(old, grown):
				head[index] = -1
		if used >= cells.size():
			var grown_slots := maxi(cells.size() * 2, 64)
			cells.resize(grown_slots)
			nexts.resize(grown_slots)
		cells[used] = cell
		nexts[used] = head[key]
		head[key] = used
		used += 1
		total += 1

	## Следующая клетка с минимальным f. -1 — очередь пуста.
	func pop_min() -> int:
		while cursor < head.size():
			var slot := head[cursor]
			if slot >= 0:
				head[cursor] = nexts[slot]
				total -= 1
				return cells[slot]
			cursor += 1
		return -1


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
	## Юнит-2: габарит блокирующих клеток чанка в мировых клетках (для быстрого
	## расчёта окна поиска). Пустой (size.x <= 0) — блокираторов нет.
	var blocked_rect: Rect2i = Rect2i(0, 0, 0, 0)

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

	## Учесть новую блокирующую клетку в габарите.
	func note_blocked(cell: Vector2i) -> void:
		if blocked_rect.size.x <= 0 or blocked_rect.size.y <= 0:
			blocked_rect = Rect2i(cell, Vector2i.ONE)
			return
		var min_x := mini(blocked_rect.position.x, cell.x)
		var min_z := mini(blocked_rect.position.y, cell.y)
		var max_x := maxi(blocked_rect.end.x, cell.x + 1)
		var max_z := maxi(blocked_rect.end.y, cell.y + 1)
		blocked_rect = Rect2i(min_x, min_z, max_x - min_x, max_z - min_z)


## Двоичная мин-куча на Packed-массивах (A*: быстрее Array/Dictionary).
class MinHeap:
	var cells := PackedInt32Array()
	var scores := PackedFloat32Array()
	var count: int = 0

	func _init(capacity: int = 256) -> void:
		cells.resize(maxi(capacity, 16))
		scores.resize(maxi(capacity, 16))

	func push(cell: int, score: float) -> void:
		if count >= cells.size():
			var grown := maxi(cells.size() * 2, 16)
			cells.resize(grown)
			scores.resize(grown)
		var index := count
		count += 1
		cells[index] = cell
		scores[index] = score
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

	func pop_min() -> int:
		var top := cells[0]
		count -= 1
		if count > 0:
			cells[0] = cells[count]
			scores[0] = scores[count]
			var index := 0
			while true:
				var left := index * 2 + 1
				if left >= count:
					break
				var right := left + 1
				var smallest := left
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
		return top


## Размер сетки в клетках.
@export var width: int = 2000
@export var height: int = 2000
## Размер клетки в метрах. [РЕШЕНО] 1.0 м, квадрат.
@export var cell_size: float = 1.0
## Мировая точка, соответствующая углу клетки (0,0); по Y — уровень земли сетки.
@export var origin: Vector3 = Vector3.ZERO

## Чанки: Vector2i (координата чанка) -> Chunk. Только непустые.
var _chunks: Dictionary = {}
## Реестр чанков, в которых есть блокиратор движения: ключ — координата чанка.
## Юнит-2: поиск пути обходит ТОЛЬКО эти чанки, а не все существующие (иначе на
## карте 2×2 км с редкими стенами окно в 1000 чанков перебиралось бы целиком).
var _move_chunks: Dictionary = {}
## Кэш линий видимости: int-ключ пары клеток -> bool (см. line_clear_cached).
## Чистится при любом изменении blockSight: геометрия обзора поменялась.
var _los_cache: Dictionary = {}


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
	_move_chunks.clear()
	_los_cache.clear()


func clear() -> void:
	_chunks.clear()
	_move_chunks.clear()
	_los_cache.clear()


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
		chunk.note_blocked(cell)
		_move_chunks[_chunk_coord(cell)] = true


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
	# Обзор изменился — прежние ответы по линиям больше не верны.
	_los_cache.clear()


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

	# Быстрый путь: линия целиком лежит в прямоугольнике чанков, где НЕТ ни
	# одного блокиратора обзора, — идти по сотням клеток незачем (на 400 м это
	# 600 проверок словаря на луч, а отрядов в бою десятки).
	# Только для клеток внутри карты: за краем карты линия обязана обрываться
	# (is_block_sight вне сетки = true), это проверяет обычный проход.
	if is_inside(from_cell) and is_inside(to_cell) \
			and _sight_bbox_clean(from_cell, to_cell):
		return true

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


## Нет ли в прямоугольнике чанков между клетками ни одного блокиратора обзора.
## Линия между клетками не выходит за этот прямоугольник, поэтому «все чанки
## чистые» = линия чистая.
func _sight_bbox_clean(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if _chunks.is_empty():
		return true
	var from_coord := _chunk_coord(from_cell)
	var to_coord := _chunk_coord(to_cell)
	var min_cx := mini(from_coord.x, to_coord.x)
	var max_cx := maxi(from_coord.x, to_coord.x)
	var min_cz := mini(from_coord.y, to_coord.y)
	var max_cz := maxi(from_coord.y, to_coord.y)
	for cz in range(min_cz, max_cz + 1):
		for cx in range(min_cx, max_cx + 1):
			var chunk: Variant = _chunks.get(Vector2i(cx, cz))
			if chunk != null and (chunk as Chunk).sight_blocked_any:
				return false
	return true


## Линия видимости по мировым точкам через кэш пар клеток.
func line_clear_world_cached(from_world: Vector3, to_world: Vector3) -> bool:
	return line_clear_cached(world_to_cell(from_world), world_to_cell(to_world))


## true, если линия от клетки к клетке чистая — с кэшем пар клеток.
## Линия симметрична, поэтому пара упорядочивается лексикографически: проверка
## A→B и B→A делит одну запись. Кэш дешёвый: int-ключ (42/28/14/0 бит), при
## 2000×2000 координаты < 16384 влезают в 14 бит, ключ < 2^57.
## Меняется геометрия обзора — set_block_sight/clear_los_cache кэш чистят.
func line_clear_cached(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if from_cell == to_cell:
		return true
	# Вне карты не кэшируем: отрицательные координаты не влезают в 14 бит.
	if not is_inside(from_cell) or not is_inside(to_cell):
		return line_clear(from_cell, to_cell)
	var a := from_cell
	var b := to_cell
	if a.x > b.x or (a.x == b.x and a.y > b.y):
		a = to_cell
		b = from_cell
	var key := (a.x << 42) | (a.y << 28) | (b.x << 14) | b.y
	var cached: Variant = _los_cache.get(key)
	if cached != null:
		return cached
	var is_clear := line_clear(a, b)
	# Ограничение размера: самые дешёвые линии уже посчитаны, кэш не должен
	# расти без предела (отряды двигаются, пары клеток новые каждый кадр).
	if _los_cache.size() > 200000:
		_los_cache.clear()
	_los_cache[key] = is_clear
	return is_clear


## Сброс кэша линий видимости (для тестов и при смене геометрии).
func clear_los_cache() -> void:
	_los_cache.clear()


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
## иначе 289 словарных запросов на одну проверку (1 м клетка, радиус 3.7 м).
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
## шагаем крупно (32 м) — иначе 2 км пути = 2000 проверок по 61 клетке.
## skip_start — не проверять окрестность первой точки (отряд может стоять
## вплотную к стене после подхода к ней, Юнит-2).
func clearance_line_clear(
		from_world: Vector3,
		to_world: Vector3,
		clearance_m: float,
		skip_start: bool = false
) -> bool:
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
		if skip_start and travelled < big_step:
			# Первый участок от «зажатого» старта: только край карты.
			travelled += step
			continue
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


# --- Поиск пути ---
#
# Юнит-2 — поиск переписан так, чтобы отряд доходил по ЛЮБОМУ лабиринту:
#   1) БЫСТРЫЙ ПУТЬ: прямая (clearance_line_clear) — самый частый случай;
#   2) ГРАФ ВИДИМОСТИ по углам препятствий уровня (_obstacle_boxes) — десятки
#      узлов вместо миллионов клеток, поэтому укладывается в единицы мс и на
#      карте 2×2 км, и в лабиринте любой формы (число стен — единицы);
#   3) СЕТОЧНЫЙ A* по окну маршрута — запасной корректный путь, если граф
#      видимости не сошёлся (например, препятствие размечено не целиком).
# Публичный API прежний: find_path / find_path_with_clearance.

## Запас окна сеточного поиска вокруг маршрута, клеток.
const SEARCH_MARGIN_CELLS: int = 12
## Сторона грубого блока сеточного A* (вспомогательный уровень), клеток.
const COARSE_BLOCK: int = 8
## Запас коридора вокруг грубого пути, блоков.
const COARSE_PAD: int = 2
## До этой площади окна сеточный A* идёт сразу по всему окну.
const DIRECT_SEARCH_CELLS: int = 500000
## Предел раскрытых узлов сеточного A* — защита от зависания.
const MAX_EXPANSIONS: int = 400000
## Бюджет времени сеточного поиска, мс (пауза приказа > 300 мс неприемлема).
const SEARCH_TIME_BUDGET_MS: float = 250.0
## Вес эвристики сеточного A* (weighted A*): быстрее, путь чуть длиннее.
const HEURISTIC_WEIGHT: float = 1.7
## Предел числа узлов графа видимости (защита от патологического уровня).
## Граф ищется за O(V²) проверок видимости, поэтому предел невысокий: при
## большем числе стен выгоднее сеточный A*.
const MAX_VISIBILITY_NODES: int = 240
## Запасной поиск требует времени на построение маски окна, запускать его без
## запаса бессмысленно: маска большого окна строится секунды.
const FALLBACK_MIN_REMAINING_MS: float = 60.0
## Окно больше этого не строится: маска строилась бы секунды.
const MAX_WINDOW_CELLS: int = 1_000_000

## Замеры последнего поиска пути (для отчёта/лога).
var last_search_ms: float = 0.0
var last_search_expanded: int = 0
var last_search_window: Vector2i = Vector2i.ZERO
var last_search_kind: String = ""
## Момент, после которого запасные попытки поиска не начинаются (мкс).
var _search_deadline_usec: int = 0
## Поиск упёрся в бюджет времени (для last_search_kind после выхода из _astar
## и _coarse_corridor: сам _search иначе затрёт его своим "сеточный A*").
var _search_time_limited: bool = false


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
	# БЫСТРЫЙ ПУТЬ: если круг проходит по прямой, поиск не нужен вовсе.
	# На карте 2×2 км это отсекает почти все приказы по открытой местности.
	if clearance_line_clear(cell_center(from_cell), cell_center(goal), clearance_m):
		last_search_ms = 0.0
		last_search_kind = "прямая"
		result.append(goal)
		return result
	return _search(from_cell, goal, clearance_m)


## Дешёвый пошаговый путь для больших дистанций (публичный вход).
## Жадный обход без очереди с приоритетом: укладывается в 60 мс и на 400 м, где
## сеточный A* не успевает за общий бюджет. Не оптимален, зато всегда идёт
## вперёд. Пустой массив — пути нет (или вышли из бюджета).
func find_path_stepped(
		from_cell: Vector2i,
		to_cell: Vector2i,
		clearance_m: float
	) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not is_inside(from_cell) or not is_inside(to_cell):
		return result
	result = _stepped_path(from_cell, to_cell, clearance_m,
		Time.get_ticks_usec() + 60000)
	if not result.is_empty():
		last_search_kind = "пошаговый обход"
	return result


## Жадный «пошаговый обход»: 8-связные шаги к цели, локальный обход углов и
## «скольжение» вдоль препятствия, если все шаги к цели перекрыты.
## Без PriorityQueue и без масок окна — стоимость линейна числу шагов.
## deadline_usec — абсолютное время (мкс) по Time.get_ticks_usec().
func _stepped_path(
		from_cell: Vector2i,
		goal: Vector2i,
		clearance_m: float,
		deadline_usec: int
	) -> Array[Vector2i]:
	var empty: Array[Vector2i] = []
	var result: Array[Vector2i] = []
	var current := from_cell
	var previous := NO_CELL
	# Посещённые клетки: без этого жадный обход в «кармане» у стены ходит по
	# кругу (A→B→C→A) и выедает бюджет, так и не сдвинувшись к цели.
	# Ключ — int (x << 16 | y), а не Vector2i: хеш int в Dictionary заметно
	# дешевле хеша Vector2i, а обход делает тысячи проверок.
	var visited: Dictionary = {}
	visited[(from_cell.x << 16) | from_cell.y] = true
	# Проходимость проверенных клеток (int-ключ -> bool). У стены одна и та же
	# клетка-кандидат проверяется из 3-4 соседних позиций, а одна проверка
	# клиренса стоит ~80 мкс: кэш экономит больше половины бюджета.
	var known: Dictionary = {}
	# Порядок соседей фиксированный; выбор — по октильной дистанции к цели.
	var neighbours: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var cands: Array[Vector2i] = []
	cands.resize(8)
	var dists := PackedFloat32Array()
	dists.resize(8)
	# int-ключи кандидатов (x << 16 | y): один и тот же ключ нужен и для known.
	var keys := PackedInt32Array()
	keys.resize(8)

	for _iteration in range(600):
		if Time.get_ticks_usec() > deadline_usec:
			# Бюджет кончился: отдаём уже пройденный префикс (отряд идёт, а не
			# стоит). Пустой префикс — пути нет.
			return result
		if current == goal:
			return result
		# Цель может быть непроходимой для круга (враг стоит в ней): подходим
		# вплотную и добавляем цель в конец.
		if absi(current.x - goal.x) <= 2 and absi(current.y - goal.y) <= 2:
			result.append(goal)
			return result
		var current_distance := _octile(current.x, current.y, goal.x, goal.y)
		var pick := _stepped_pick(current, previous, goal, clearance_m,
			current_distance + 3.0, visited, known, neighbours, cands, dists, keys)
		if pick != NO_CELL:
			previous = current
			current = pick
			visited[(pick.x << 16) | pick.y] = true
			result.append(pick)
			continue
		# Все шаги к цели перекрыты — «скользим» вдоль препятствия (до 30 клеток)
		# без ограничения «не отдаляться», чтобы выбраться из угла.
		var before_slide := current_distance
		var slide := 0
		while slide < 30:
			if Time.get_ticks_usec() > deadline_usec:
				return result
			var step_cell := _stepped_pick(current, previous, goal, clearance_m,
				INF, visited, known, neighbours, cands, dists, keys)
			if step_cell == NO_CELL:
				break
			previous = current
			current = step_cell
			visited[(step_cell.x << 16) | step_cell.y] = true
			result.append(step_cell)
			slide += 1
			if current == goal:
				return result
			if absi(current.x - goal.x) <= 2 and absi(current.y - goal.y) <= 2:
				result.append(goal)
				return result
		if slide == 0:
			return empty
		# Скольжение не вернуло продвижения к цели — это тупик. Префикс здесь
		# бесполезен (отряд топтался бы на месте), поэтому пути нет.
		if _octile(current.x, current.y, goal.x, goal.y) >= before_slide:
			return empty
	return empty


## Один шаг пошагового обхода: первый ПРОХОДИМЫЙ сосед текущей клетки (кроме
## previous и уже посещённых) в порядке возрастания октильной дистанции к цели.
## Соседи, которые отдаляют сильнее limit_distance, не берутся. NO_CELL — шага
## нет. cands/dists — рабочие буферы (передаются снаружи, чтобы не создавать
## массивы на каждую из сотен итераций).
func _stepped_pick(
		current: Vector2i,
		previous: Vector2i,
		goal: Vector2i,
		clearance_m: float,
		limit_distance: float,
		visited: Dictionary,
		known: Dictionary,
		neighbours: Array[Vector2i],
		cands: Array[Vector2i],
		dists: PackedFloat32Array,
		keys: PackedInt32Array
	) -> Vector2i:
	var count := 0
	for offset in neighbours:
		var cand: Vector2i = current + offset
		if cand == previous:
			continue
		var cand_key := (cand.x << 16) | cand.y
		if visited.has(cand_key):
			continue
		var distance := _octile(cand.x, cand.y, goal.x, goal.y)
		# Вставка по возрастанию дистанции (соседей максимум 8 — это дешевле
		# sort_custom с Callable на каждый шаг).
		var pos := count
		while pos > 0 and dists[pos - 1] > distance:
			dists[pos] = dists[pos - 1]
			cands[pos] = cands[pos - 1]
			pos -= 1
		dists[pos] = distance
		cands[pos] = cand
		keys[pos] = cand_key
		count += 1
	for pos in range(count):
		if dists[pos] > limit_distance:
			return NO_CELL
		if _stepped_free(cands[pos], keys[pos], clearance_m, known):
			return cands[pos]
	return NO_CELL


## Проходимость клетки для пошагового обхода с локальным кэшем known
## (int-ключ клетки, чтобы не хешировать Vector2i тысячи раз).
func _stepped_free(
		cell: Vector2i,
		key: int,
		clearance_m: float,
		known: Dictionary
	) -> bool:
	var cached: Variant = known.get(key)
	if cached != null:
		return cached
	var result := is_clearance_free(cell, clearance_m)
	known[key] = result
	return result



## Основной поиск: граф видимости → сеточный A* как запасной путь.
func _search(from_cell: Vector2i, goal: Vector2i, clearance_m: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var started := Time.get_ticks_usec()
	last_search_expanded = 0
	last_search_window = Vector2i.ZERO
	_search_time_limited = false
	# Общий бюджет времени на ВЕСЬ поиск (включая запасные попытки): пауза при
	# отдаче приказа больше SEARCH_TIME_BUDGET_MS неприемлема.
	_search_deadline_usec = started + int(SEARCH_TIME_BUDGET_MS * 1000.0)
	if not is_inside(from_cell) or not is_inside(goal):
		last_search_ms = 0.0
		last_search_kind = "вне карты"
		return result
	if is_block_move(goal):
		last_search_ms = 0.0
		last_search_kind = "цель в препятствии"
		return result

	# 1) Граф видимости по углам препятствий — обычный путь вокруг стен.
	result = _visibility_path(from_cell, goal, clearance_m)
	if not result.is_empty():
		last_search_ms = float(Time.get_ticks_usec() - started) / 1000.0
		last_search_kind = "граф видимости"
		return result

	# 2) Пошаговый обход: идти в сторону цели, обходя углы. Дешёвый (без масок
	# окна и PriorityQueue), поэтому работает на 200-400 м, где сеточный A* не
	# успевает за общий бюджет. Путь не оптимальный — зато отряд идёт.
	result = find_path_stepped(from_cell, goal, clearance_m)
	if not result.is_empty():
		last_search_ms = float(Time.get_ticks_usec() - started) / 1000.0
		return result

	# 3) Сеточный A*: окно маршрута, при неудаче — вся карта, но только если на
	# запасной поиск осталось не меньше FALLBACK_MIN_REMAINING_MS: маска окна
	# строится секунды, и запускать его на исчерпанном бюджете бессмысленно.
	var rect := _search_rect(from_cell, goal)
	result = _search_in_rect(rect, from_cell, goal, clearance_m)
	if result.is_empty() and _remaining_budget_ms() >= FALLBACK_MIN_REMAINING_MS:
		var full := Rect2i(0, 0, maxi(width, 1), maxi(height, 1))
		if rect != full:
			result = _search_in_rect(full, from_cell, goal, clearance_m)
	last_search_ms = float(Time.get_ticks_usec() - started) / 1000.0
	# При выходе за бюджет last_search_kind ставится в _astar/_coarse_corridor —
	# не затираем его, чтобы лимит времени было видно в логе.
	if result.is_empty() and _search_time_limited:
		last_search_kind = "лимит времени"
	else:
		last_search_kind = "сеточный A*"
	return result


## Остаток бюджета времени поиска, мс (может быть отрицательным).
func _remaining_budget_ms() -> float:
	return float(_search_deadline_usec - Time.get_ticks_usec()) / 1000.0


# ===========================================================================
# ГРАФ ВИДИМОСТИ ПО УГЛАМ ПРЕПЯТСТВИЙ
# ===========================================================================
#
# Юнит-2 (переработка по замеру): прежняя версия проверяла видимость рёбер
# пошаговой проверкой клиренса по сетке. Замер на стене 200 м дал 15.6 с на
# ОДИН поиск (≈16 тыс. пар × ≈1 мс), т.е. критерий «пауза < 300 мс» не
# выполнялся. Теперь проверка видимости идёт в МИРОВЫХ координатах: отрезок не
# должен задевать габарит препятствия, расширенный на клиренс круга. Габаритов
# единицы (стены уровня), поэтому проверка ребра — единицы микросекунд, а весь
# граф сходится за единицы миллисекунд даже на карте 2×2 км.
#
# Шаги (как и раньше): узел у каждого угла каждого габарита на двух отступах
# (клиренс + клетка, двойной отступ), плюс старт и цель; поиск — A* по
# евклидову расстоянию с октильной эвристикой до цели.

## Путь через граф видимости: узлы — старт, цель и точки вокруг габаритов
## препятствий. Пустой массив — граф не сошёлся (тогда работает сеточный A*).
func _visibility_path(
		from_cell: Vector2i,
		goal: Vector2i,
		clearance_m: float
) -> Array[Vector2i]:
	var empty: Array[Vector2i] = []
	if _obstacle_boxes.is_empty():
		return empty
	var pad := _visibility_pad(clearance_m)
	# Габариты в мире (XZ), расширенные на клиренс круга и на клетку: так
	# прямоугольная проверка консервативнее дилатации по клеткам.
	var boxes := _obstacle_rects(pad)
	if boxes.is_empty():
		return empty
	var start_point := cell_center(from_cell)
	# Старт мог остаться вплотную к стене (отряд подошёл к ней по Юнит-2) —
	# тогда для рёбер ИЗ старта берём ослабленный запас, иначе ни одно ребро
	# из него не пройдёт: круг уже стоит в зоне габарита.
	var start_boxes := boxes
	if _point_inside_rects(start_point, boxes):
		start_boxes = _obstacle_rects(_visibility_pad_start(clearance_m))

	var corridor := _corridor_world(from_cell, goal, clearance_m)
	var nodes: Array[Vector2i] = [from_cell, goal]
	var seen: Dictionary = {from_cell: true, goal: true}
	if not _collect_obstacle_nodes(nodes, seen, clearance_m, corridor):
		return empty
	var count := nodes.size()
	if count < 3:
		return empty

	var points := PackedVector3Array()
	points.resize(count)
	for index in count:
		points[index] = cell_center(nodes[index])
	var goal_point := points[1]

	# --- A* по графу видимости (узлов десятки) ---
	var dist := PackedFloat32Array()
	dist.resize(count)
	dist.fill(INF)
	var guess := PackedFloat32Array()
	guess.resize(count)
	guess.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(count)
	prev.fill(-1)
	var closed := PackedByteArray()
	closed.resize(count)
	closed.fill(0)
	dist[0] = 0.0
	guess[0] = _flat_distance(points[0], goal_point)

	# Соседство считаем ЛЕНИВО при раскрытии узла: проверок видимости ровно
	# столько, сколько нужно (а не полный квадрат на старте).
	var open: Array[int] = [0]
	while not open.is_empty():
		# Мин по оценке: узлов десятки, линейный поиск дешевле кучи.
		var best_pos := 0
		var best_guess := INF
		for pos in range(open.size()):
			var node_index: int = open[pos]
			if guess[node_index] < best_guess:
				best_guess = guess[node_index]
				best_pos = pos
		var current: int = open[best_pos]
		open.remove_at(best_pos)
		if closed[current] == 1:
			continue
		closed[current] = 1
		if current == 1:
			break
		var current_point := points[current]
		var base_g := dist[current]
		var current_boxes := start_boxes if current == 0 else boxes
		for other in range(count):
			if other == current or closed[other] == 1:
				continue
			var step_distance := _flat_distance(current_point, points[other])
			var tentative := base_g + step_distance
			if tentative >= dist[other]:
				continue
			if _segment_hits_any_rect(current_point, points[other], current_boxes):
				continue
			dist[other] = tentative
			prev[other] = current
			guess[other] = tentative + _flat_distance(points[other], goal_point)
			open.append(other)

	if prev[1] < 0:
		return empty
	var chain: Array[Vector2i] = []
	var node := 1
	while node >= 0:
		chain.append(nodes[node])
		if node == 0:
			break
		node = prev[node]
	chain.reverse()
	return chain


## Отступ узлов графа от габарита препятствия: клиренс круга + клетка.
func _visibility_pad(clearance_m: float) -> float:
	return maxf(clearance_m, 0.0) + cell_size


## Ослабленный отступ для старта, уже стоящего вплотную к стене.
func _visibility_pad_start(clearance_m: float) -> float:
	return maxf(clearance_m * 0.5, 0.0) + cell_size


## Габариты препятствий в мировых координатах (XZ), расширенные на pad, м.
func _obstacle_rects(pad: float) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for box in _obstacle_boxes:
		var min_x := float(box.position.x) * cell_size + origin.x - pad
		var min_z := float(box.position.y) * cell_size + origin.z - pad
		result.append(Rect2(
			min_x,
			min_z,
			float(box.size.x) * cell_size + pad * 2.0,
			float(box.size.y) * cell_size + pad * 2.0
		))
	return result


## Лежит ли точка (XZ) внутри хотя бы одного прямоугольника.
func _point_inside_rects(point: Vector3, rects: Array[Rect2]) -> bool:
	var flat := Vector2(point.x, point.z)
	for rect in rects:
		if rect.has_point(flat):
			return true
	return false


## Прямоугольник коридора поиска в мире: bbox старта и цели + запас на клиренс
## и на габарит препятствия (узлы за пределами коридора бесполезны).
func _corridor_world(from_cell: Vector2i, goal: Vector2i, clearance_m: float) -> Rect2:
	var margin := maxf(clearance_m, 0.0) * 3.0 + float(SEARCH_MARGIN_CELLS) * cell_size
	var a := cell_center(from_cell)
	var b := cell_center(goal)
	var min_x := minf(a.x, b.x) - margin
	var min_z := minf(a.z, b.z) - margin
	var max_x := maxf(a.x, b.x) + margin
	var max_z := maxf(a.z, b.z) + margin
	return Rect2(min_x, min_z, max_x - min_x, max_z - min_z)


## Задевает ли отрезок A→B (XZ) хотя бы один прямоугольник (slab-метод).
## Касание границы считается задеванием — проверка консервативна.
func _segment_hits_any_rect(a: Vector3, b: Vector3, rects: Array[Rect2]) -> bool:
	for rect in rects:
		if _segment_hits_rect(a, b, rect):
			return true
	return false


## Пересечение отрезка A→B (XZ) с прямоугольником: slab-метод по двум осям.
func _segment_hits_rect(a: Vector3, b: Vector3, rect: Rect2) -> bool:
	var t0 := 0.0
	var t1 := 1.0
	var dx := b.x - a.x
	var dz := b.z - a.z
	if absf(dx) < 0.000001:
		if a.x < rect.position.x or a.x > rect.end.x:
			return false
	else:
		var inv_x := 1.0 / dx
		var tx0 := (rect.position.x - a.x) * inv_x
		var tx1 := (rect.end.x - a.x) * inv_x
		if tx0 > tx1:
			var swap_x := tx0
			tx0 = tx1
			tx1 = swap_x
		t0 = maxf(t0, tx0)
		t1 = minf(t1, tx1)
		if t0 > t1:
			return false
	if absf(dz) < 0.000001:
		if a.z < rect.position.y or a.z > rect.end.y:
			return false
	else:
		var inv_z := 1.0 / dz
		var tz0 := (rect.position.y - a.z) * inv_z
		var tz1 := (rect.end.y - a.z) * inv_z
		if tz0 > tz1:
			var swap_z := tz0
			tz0 = tz1
			tz1 = swap_z
		t0 = maxf(t0, tz0)
		t1 = minf(t1, tz1)
		if t0 > t1:
			return false
	return true


## Собрать узлы графа вокруг габаритов препятствий: 4 угла и 4 середины сторон
## на двух отступах от габарита (клиренс круга + клетка и двойной отступ).
## Берутся только препятствия, габарит которых пересекает коридор поиска.
## false — узлов стало слишком много (граф не строим, пойдёт сеточный A*).
func _collect_obstacle_nodes(
		nodes: Array[Vector2i],
		seen: Dictionary,
		clearance_m: float,
		corridor: Rect2
) -> bool:
	var pad := _visibility_pad(clearance_m)
	for level in [1.0, 2.0]:
		var offset := pad * float(level)
		for box in _obstacle_boxes:
			var min_x := float(box.position.x) * cell_size + origin.x
			var min_z := float(box.position.y) * cell_size + origin.z
			var max_x := float(box.end.x) * cell_size + origin.x
			var max_z := float(box.end.y) * cell_size + origin.z
			# Габарит с запасом не пересекает коридор — узлы не нужны.
			var reach := offset + clearance_m
			var wide := Rect2(
				min_x - reach, min_z - reach,
				max_x - min_x + reach * 2.0, max_z - min_z + reach * 2.0)
			if not wide.intersects(corridor):
				continue
			var mid_x := (min_x + max_x) * 0.5
			var mid_z := (min_z + max_z) * 0.5
			# Четыре угла габарита: для выпуклого прямоугольника этого достаточно,
			# чтобы обойти его с любой стороны. Середины сторон не нужны и только
			# удваивали бы число проверок видимости (O(V²)).
			var probes: Array[Vector3] = [
				Vector3(min_x - offset, 0.0, min_z - offset),
				Vector3(max_x + offset, 0.0, min_z - offset),
				Vector3(max_x + offset, 0.0, max_z + offset),
				Vector3(min_x - offset, 0.0, max_z + offset),
			]
			for probe in probes:
				var cell := world_to_cell(probe)
				if not is_inside(cell):
					continue
				# Точка у угла может задевать собственный габарит (круг больше
				# отступа по диагонали) — прижимаем к ближайшей свободной клетке
				# в узком кольце: полный обход кольца не нужен и дорог.
				if not is_clearance_free(cell, clearance_m):
					cell = _nearest_free_cell_shallow(cell, clearance_m, 4)
					if cell == NO_CELL:
						continue
				if seen.has(cell):
					continue
				seen[cell] = true
				nodes.append(cell)
				if nodes.size() > MAX_VISIBILITY_NODES:
					return false
	return true


## Дешёвый вариант nearest_clearance_free_cell: кольца до max_rings, но без
## полного перебора — используется при сборе узлов графа (горячий путь).
func _nearest_free_cell_shallow(
		cell: Vector2i,
		clearance_m: float,
		max_rings: int
) -> Vector2i:
	for ring in range(1, max_rings + 1):
		for dz in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if absi(dx) != ring and absi(dz) != ring:
					continue
				var probe := Vector2i(cell.x + dx, cell.y + dz)
				if not is_inside(probe):
					continue
				if is_clearance_free(probe, clearance_m):
					return probe
	return NO_CELL


## Окно сеточного поиска: bbox маршрута + запас, растянутый по габаритам
## препятствий, которые это окно пересекает (стена любой длины попадает целиком).
func _search_rect(from_cell: Vector2i, to_cell: Vector2i) -> Rect2i:
	var margin := SEARCH_MARGIN_CELLS
	var min_x := mini(from_cell.x, to_cell.x) - margin
	var max_x := maxi(from_cell.x, to_cell.x) + margin
	var min_z := mini(from_cell.y, to_cell.y) - margin
	var max_z := maxi(from_cell.y, to_cell.y) + margin
	# Несколько проходов до неподвижной точки: расширение окна может задеть
	# новые препятствия (одна стена тянет за собой следующую).
	for _pass in range(3):
		var grown := false
		for coord in _move_chunks.keys():
			var chunk: Variant = _chunks.get(coord)
			if chunk == null:
				continue
			var box: Rect2i = (chunk as Chunk).blocked_rect
			if box.size.x <= 0 or box.size.y <= 0:
				continue
			if box.end.x < min_x or box.end.y < min_z \
					or box.position.x > max_x or box.position.y > max_z:
				continue
			var new_min_x := mini(min_x, box.position.x - margin)
			var new_min_z := mini(min_z, box.position.y - margin)
			var new_max_x := maxi(max_x, box.end.x + margin)
			var new_max_z := maxi(max_z, box.end.y + margin)
			if new_min_x != min_x or new_min_z != min_z \
					or new_max_x != max_x or new_max_z != max_z:
				grown = true
			min_x = new_min_x
			min_z = new_min_z
			max_x = new_max_x
			max_z = new_max_z
		if not grown:
			break
	min_x = clampi(min_x, 0, maxi(width - 1, 0))
	max_x = clampi(max_x, 0, maxi(width - 1, 0))
	min_z = clampi(min_z, 0, maxi(height - 1, 0))
	max_z = clampi(max_z, 0, maxi(height - 1, 0))
	return Rect2i(min_x, min_z, max_x - min_x + 1, max_z - min_z + 1)


## Сеточный A* внутри окна rect. Для больших окон — через грубый уровень.
func _search_in_rect(
		rect: Rect2i,
		from_cell: Vector2i,
		goal: Vector2i,
		clearance_m: float
) -> Array[Vector2i]:
	var empty: Array[Vector2i] = []
	if not rect.has_point(from_cell) or not rect.has_point(goal):
		return empty
	last_search_window = rect.size
	if rect.size.x * rect.size.y <= DIRECT_SEARCH_CELLS:
		return _astar(rect, from_cell, goal, clearance_m)
	# Двухуровневый поиск: грубая сетка → коридор → точный A*.
	var corridor := _coarse_corridor(rect, from_cell, goal, clearance_m)
	if corridor.size.x > 0 and corridor.size.y > 0:
		var precise := _astar(corridor, from_cell, goal, clearance_m)
		if not precise.is_empty():
			return precise
	return empty


## Грубый A* по блокам COARSE_BLOCK×COARSE_BLOCK (вспомогательный уровень).
func _coarse_corridor(
		rect: Rect2i,
		from_cell: Vector2i,
		goal: Vector2i,
		clearance_m: float
) -> Rect2i:
	var empty := Rect2i(0, 0, 0, 0)
	var cw := int(ceil(float(rect.size.x) / float(COARSE_BLOCK)))
	var ch := int(ceil(float(rect.size.y) / float(COARSE_BLOCK)))
	if cw <= 0 or ch <= 0:
		return empty
	var r_cells := clearance_radius_cells(clearance_m)
	var span := ceili(maxf(r_cells, 0.0))
	var r_sq := r_cells * r_cells

	# Блок занят, если его центр попадает в диск клиренса вокруг блокирующей
	# клетки. Маска приблизительная — точный A* в коридоре это проверяет.
	var coarse_solid := PackedByteArray()
	coarse_solid.resize(cw * ch)
	coarse_solid.fill(0)
	for coord in _move_chunks.keys():
		var chunk: Variant = _chunks.get(coord)
		if chunk == null:
			continue
		var chunk_data: Chunk = chunk
		var box: Rect2i = chunk_data.blocked_rect
		if box.size.x <= 0 or box.size.y <= 0:
			continue
		if box.end.x + span < rect.position.x or box.end.y + span < rect.position.y:
			continue
		if box.position.x - span >= rect.position.x + rect.size.x \
				or box.position.y - span >= rect.position.y + rect.size.y:
			continue
		var chunk_coord: Vector2i = coord
		var base_x := chunk_coord.x << CHUNK_SHIFT
		var base_z := chunk_coord.y << CHUNK_SHIFT
		for lz in range(box.position.y - base_z, box.end.y - base_z):
			for lx in range(box.position.x - base_x, box.end.x - base_x):
				if chunk_data.block_move[lz * CHUNK + lx] == 0:
					continue
				var src_x := base_x + lx
				var src_z := base_z + lz
				var bx_from := maxi((src_x - span - rect.position.x) / COARSE_BLOCK, 0)
				var bx_to := mini((src_x + span - rect.position.x) / COARSE_BLOCK, cw - 1)
				var bz_from := maxi((src_z - span - rect.position.y) / COARSE_BLOCK, 0)
				var bz_to := mini((src_z + span - rect.position.y) / COARSE_BLOCK, ch - 1)
				for bz in range(bz_from, bz_to + 1):
					var cz_center := rect.position.y + bz * COARSE_BLOCK + COARSE_BLOCK / 2
					var dz := cz_center - src_z
					for bx in range(bx_from, bx_to + 1):
						var cx_center := rect.position.x + bx * COARSE_BLOCK + COARSE_BLOCK / 2
						var dx := cx_center - src_x
						if float(dx * dx + dz * dz) <= r_sq:
							coarse_solid[bz * cw + bx] = 1

	var start_block := Vector2i(
		(from_cell.x - rect.position.x) / COARSE_BLOCK,
		(from_cell.y - rect.position.y) / COARSE_BLOCK)
	var goal_block := Vector2i(
		(goal.x - rect.position.x) / COARSE_BLOCK,
		(goal.y - rect.position.y) / COARSE_BLOCK)
	coarse_solid[start_block.y * cw + start_block.x] = 0
	coarse_solid[goal_block.y * cw + goal_block.x] = 0

	var g_score := PackedFloat32Array()
	g_score.resize(cw * ch)
	g_score.fill(INF)
	var came_from := PackedInt32Array()
	came_from.resize(cw * ch)
	came_from.fill(-1)
	var closed := PackedByteArray()
	closed.resize(cw * ch)
	closed.fill(0)
	var start_index := start_block.y * cw + start_block.x
	var goal_index := goal_block.y * cw + goal_block.x
	var queue := BucketQueue.new(256, 512)
	g_score[start_index] = 0.0
	queue.push(int(_octile(start_block.x, start_block.y, goal_block.x, goal_block.y)),
		start_index)
	var found := false
	var expanded := 0
	# Тот же общий бюджет времени, что у _astar: раньше грубый уровень его не
	# проверял вовсе и на каждом раскрытии делал 8 соседей с coarse_solid.
	var deadline := _search_deadline_usec
	if deadline <= 0:
		deadline = Time.get_ticks_usec() + int(SEARCH_TIME_BUDGET_MS * 1000.0)
	while true:
		var current := queue.pop_min()
		if current < 0:
			break
		if closed[current] == 1:
			continue
		closed[current] = 1
		expanded += 1
		if expanded > MAX_EXPANSIONS:
			break
		if current == goal_index:
			found = true
			break
		if (expanded & 127) == 0 and Time.get_ticks_usec() > deadline:
			_search_time_limited = true
			last_search_kind = "лимит времени"
			return empty
		var cx := current % cw
		var cz := current / cw
		var base_g := g_score[current]
		for dir in _BLOCK_NEIGHBOURS:
			var nx := cx + dir.x
			var nz := cz + dir.y
			if nx < 0 or nz < 0 or nx >= cw or nz >= ch:
				continue
			var nindex := nz * cw + nx
			if closed[nindex] == 1 or coarse_solid[nindex] == 1:
				continue
			if dir.x != 0 and dir.y != 0:
				if coarse_solid[cz * cw + nx] == 1 or coarse_solid[nz * cw + cx] == 1:
					continue
			var step := 1.41421356 if (dir.x != 0 and dir.y != 0) else 1.0
			var tentative := base_g + step
			if tentative < g_score[nindex]:
				g_score[nindex] = tentative
				came_from[nindex] = current
				queue.push(int(tentative
					+ _octile(nx, nz, goal_block.x, goal_block.y)), nindex)
	if not found:
		return empty

	# Коридор = bbox грубого пути + запас COARSE_PAD блоков.
	var min_block_x := cw
	var min_block_z := ch
	var max_block_x := 0
	var max_block_z := 0
	var node := goal_index
	while node >= 0:
		var bx := node % cw
		var bz := node / cw
		min_block_x = mini(min_block_x, bx)
		min_block_z = mini(min_block_z, bz)
		max_block_x = maxi(max_block_x, bx)
		max_block_z = maxi(max_block_z, bz)
		node = came_from[node]
	var pad := COARSE_PAD
	var cor_min_x := maxi(rect.position.x
		+ (min_block_x - pad) * COARSE_BLOCK, rect.position.x)
	var cor_min_z := maxi(rect.position.y
		+ (min_block_z - pad) * COARSE_BLOCK, rect.position.y)
	var cor_max_x := mini(rect.position.x
		+ (max_block_x + pad + 1) * COARSE_BLOCK - 1, rect.position.x + rect.size.x - 1)
	var cor_max_z := mini(rect.position.y
		+ (max_block_z + pad + 1) * COARSE_BLOCK - 1, rect.position.y + rect.size.y - 1)
	# Старт и цель обязаны попасть в коридор.
	cor_min_x = mini(cor_min_x, mini(from_cell.x, goal.x))
	cor_min_z = mini(cor_min_z, mini(from_cell.y, goal.y))
	cor_max_x = maxi(cor_max_x, maxi(from_cell.x, goal.x))
	cor_max_z = maxi(cor_max_z, maxi(from_cell.y, goal.y))
	return Rect2i(cor_min_x, cor_min_z,
		cor_max_x - cor_min_x + 1, cor_max_z - cor_min_z + 1)


## 8-связность грубого уровня (блоки). Точный A* развёрнут вручную.
const _BLOCK_NEIGHBOURS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)
]


## Точный сеточный A* по клеткам окна rect (запасной путь; основной — граф
## видимости). Горячий цикл развёрнут вручную: вызов функции на каждого соседа
## в GDScript дороже самой проверки.
func _astar(
		rect: Rect2i,
		from_cell: Vector2i,
		goal: Vector2i,
		clearance_m: float
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not rect.has_point(from_cell) or not rect.has_point(goal):
		return result
	var mask := _build_window_mask(rect, clearance_m)
	var w := rect.size.x
	var h := rect.size.y
	var total := w * h
	# Окно больше MAX_WINDOW_CELLS не строится: маски нет — пути нет.
	if mask.size() != total:
		return result
	var w_max := w - 1
	var h_max := h - 1

	var start_x := from_cell.x - rect.position.x
	var start_z := from_cell.y - rect.position.y
	var goal_x := goal.x - rect.position.x
	var goal_z := goal.y - rect.position.y
	var start_index := start_z * w + start_x
	# Старт мог оказаться «зажатым» (отряд стоит вплотную к стене) — освобождаем.
	if mask[start_index] != 0:
		mask[start_index] = 0
	var goal_index := goal_z * w + goal_x

	var g_score := PackedFloat32Array()
	g_score.resize(total)
	g_score.fill(INF)
	var came_from := PackedInt32Array()
	came_from.resize(total)
	came_from.fill(-1)
	var closed := PackedByteArray()
	closed.resize(total)
	closed.fill(0)

	var queue := BucketQueue.new(256, 2048)
	g_score[start_index] = 0.0
	queue.push(int(_octile(start_x, start_z, goal_x, goal_z)), start_index)
	var found := false
	var expanded := 0
	# Общий бюджет времени поиска (ставится в _search): иначе одна запасная
	# попытка могла бы съесть больше SEARCH_TIME_BUDGET_MS.
	var deadline := _search_deadline_usec
	if deadline <= 0:
		deadline = Time.get_ticks_usec() + int(SEARCH_TIME_BUDGET_MS * 1000.0)
	var weight := HEURISTIC_WEIGHT
	var sq2 := 1.41421356

	while true:
		var current := queue.pop_min()
		if current < 0:
			break
		if closed[current] == 1:
			continue
		closed[current] = 1
		expanded += 1
		if current == goal_index:
			found = true
			break
		if expanded > MAX_EXPANSIONS:
			break
		# Время проверяется каждые 128 раскрытий: раскрытие — 8 соседей, и на
		# разреженной проверке (1024) можно было проскочить бюджет в разы.
		if (expanded & 127) == 0 and Time.get_ticks_usec() > deadline:
			_search_time_limited = true
			last_search_kind = "лимит времени"
			break

		var cz := current / w
		var cx := current - cz * w
		var base_g := g_score[current]
		var right := cx < w_max
		var left := cx > 0
		var down := cz < h_max
		var up := cz > 0
		var row := current - cx
		# --- 4 ортогональных ---
		if right:
			var n := current + 1
			var tentative := base_g + 1.0
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx + 1, cz, goal_x, goal_z)), n)
		if left:
			var n := current - 1
			var tentative := base_g + 1.0
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx - 1, cz, goal_x, goal_z)), n)
		if down:
			var n := row + w + cx
			var tentative := base_g + 1.0
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx, cz + 1, goal_x, goal_z)), n)
		if up:
			var n := row - w + cx
			var tentative := base_g + 1.0
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx, cz - 1, goal_x, goal_z)), n)
		# --- 4 диагональных (угол между двумя препятствиями не срезается) ---
		if right and down and mask[current + 1] == 0 and mask[current + w] == 0:
			var n := current + w + 1
			var tentative := base_g + sq2
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx + 1, cz + 1, goal_x, goal_z)), n)
		if right and up and mask[current + 1] == 0 and mask[current - w] == 0:
			var n := current - w + 1
			var tentative := base_g + sq2
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx + 1, cz - 1, goal_x, goal_z)), n)
		if left and down and mask[current - 1] == 0 and mask[current + w] == 0:
			var n := current + w - 1
			var tentative := base_g + sq2
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx - 1, cz + 1, goal_x, goal_z)), n)
		if left and up and mask[current - 1] == 0 and mask[current - w] == 0:
			var n := current - w - 1
			var tentative := base_g + sq2
			if mask[n] == 0 and g_score[n] > tentative:
				g_score[n] = tentative
				came_from[n] = current
				queue.push(int(tentative * weight
					+ _octile(cx - 1, cz - 1, goal_x, goal_z)), n)

	last_search_expanded = last_search_expanded + expanded
	if not found:
		return result

	var chain: Array[int] = []
	var node := goal_index
	while node >= 0:
		chain.append(node)
		if node == start_index:
			break
		node = came_from[node]
	chain.reverse()
	for index in chain:
		var lx: int = index % w
		var lz: int = index / w
		result.append(Vector2i(rect.position.x + lx, rect.position.y + lz))
	return result


## Октильная эвристика: допустима при диагональной стоимости √2.
func _octile(ax: int, az: int, bx: int, bz: int) -> float:
	var dx := ax - bx if ax > bx else bx - ax
	var dz := az - bz if az > bz else bz - az
	var big := dx if dx > dz else dz
	var small := dz if dx > dz else dx
	return float(big) + 0.41421356 * float(small)


## Расстояние по плоскости XZ между мировыми точками.
func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()



## Юнит-2: габариты размеченных препятствий (мировые клетки). Нужны графу
## видимости: узлы строятся по углам этих прямоугольников, а не по клеткам.
## Добавляются в mark_oriented_box; при clear()/apply_config() сбрасываются.
var _obstacle_boxes: Array[Rect2i] = []


## Маска проходимости для окна: 0 — можно, 1 — нельзя.
## Строится ДИЛАТАЦИЕЙ препятствий (диск клиренса) вокруг блокирующих клеток.
## Юнит-2: обходятся ТОЛЬКО чанки с блокираторами (_move_chunks) и только их
## габарит blocked_rect, а край карты помечается построчными отрезками.
func _build_window_mask(rect: Rect2i, clearance_m: float) -> PackedByteArray:
	var w := rect.size.x
	var h := rect.size.y
	if w <= 0 or h <= 0:
		return PackedByteArray()
	# Окно больше MAX_WINDOW_CELLS не строится: маска такого размера (resize +
	# fill + обход всех блокирующих клеток с дилатацией) заняла бы секунды.
	# Пустой ответ означает «пути нет» — отряд остановится, а не зависнет.
	if w * h > MAX_WINDOW_CELLS:
		return PackedByteArray()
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

	for coord in _move_chunks.keys():
		var chunk: Variant = _chunks.get(coord)
		if chunk == null:
			continue
		var chunk_data: Chunk = chunk
		var box: Rect2i = chunk_data.blocked_rect
		if box.size.x <= 0 or box.size.y <= 0:
			continue
		if box.end.x + span < rect.position.x or box.end.y + span < rect.position.y:
			continue
		if box.position.x - span >= rect.position.x + w \
				or box.position.y - span >= rect.position.y + h:
			continue
		var chunk_coord: Vector2i = coord
		var base_x := chunk_coord.x << CHUNK_SHIFT
		var base_z := chunk_coord.y << CHUNK_SHIFT
		for lz in range(box.position.y - base_z, box.end.y - base_z):
			for lx in range(box.position.x - base_x, box.end.x - base_x):
				if chunk_data.block_move[lz * CHUNK + lx] == 0:
					continue
				var src_x := base_x + lx
				var src_z := base_z + lz
				for dz in range(-span, span + 1):
					var half := half_widths[dz + span]
					if half < 0:
						continue
					var nz := src_z + dz
					if nz < rect.position.y or nz >= rect.position.y + h:
						continue
					var from_x := maxi(src_x - half, rect.position.x)
					var to_x := mini(src_x + half, rect.position.x + w - 1)
					if from_x > to_x:
						continue
					var row := (nz - rect.position.y) * w
					for x in range(from_x, to_x + 1):
						mask[row + (x - rect.position.x)] = 1

	# Край карты: круг не должен вылезать за границы сетки.
	if span > 0:
		var left_to := mini(span - rect.position.x, w)
		var right_from := maxi((width - span) - rect.position.x, 0)
		var top_to := mini(span - rect.position.y, h)
		var bottom_from := maxi((height - span) - rect.position.y, 0)
		for lz in range(h):
			var row := lz * w
			if lz < top_to or lz >= bottom_from:
				for lx in range(w):
					mask[row + lx] = 1
				continue
			for lx in range(maxi(left_to, 0)):
				mask[row + lx] = 1
			for lx in range(right_from, w):
				mask[row + lx] = 1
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


## Совместимость с прежним API: маска клиренса в отладочном окне.
## На карте 2×2 км полная маска невозможна (4 млн клеток), поэтому
## возвращается окно DEBUG_WINDOW вокруг первой размеченной клетки.
func debug_clearance_mask(clearance_m: float) -> PackedByteArray:
	var anchor := _first_marked_cell()
	var half := DEBUG_WINDOW / 2
	var rect := Rect2i(
		clampi(anchor.x - half, 0, maxi(width - 1, 0)),
		clampi(anchor.y - half, 0, maxi(height - 1, 0)),
		mini(DEBUG_WINDOW, width),
		mini(DEBUG_WINDOW, height)
	)
	var mask := _build_window_mask(rect, maxf(snappedf(clearance_m, 0.01), 0.0))
	if mask.size() != rect.size.x * rect.size.y:
		return PackedByteArray()
	return mask


## Маска клиренса для произвольного окна (для тестов). Пустой массив — окно
## больше MAX_WINDOW_CELLS (не строится).
func debug_clearance_mask_window(rect: Rect2i, clearance_m: float) -> PackedByteArray:
	var mask := _build_window_mask(rect, maxf(snappedf(clearance_m, 0.01), 0.0))
	if mask.size() != rect.size.x * rect.size.y:
		return PackedByteArray()
	return mask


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
## на карте 2×2 км это дёшево, потому что чанков единицы.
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

	# Юнит-2: запоминаем габарит препятствия для графа видимости (обход стен).
	if p_block_move:
		var blocked_min := Vector2i(maxi(width, 1), maxi(height, 1))
		var blocked_max := Vector2i(-1, -1)
		for cz in range(min_cell.y, max_cell.y + 1):
			for cx in range(min_cell.x, max_cell.x + 1):
				var cell := Vector2i(cx, cz)
				if not is_inside(cell):
					continue
				if not _obb_overlaps_cell(center, half_xz, c, s, cell):
					continue
				blocked_min.x = mini(blocked_min.x, cx)
				blocked_min.y = mini(blocked_min.y, cz)
				blocked_max.x = maxi(blocked_max.x, cx)
				blocked_max.y = maxi(blocked_max.y, cz)
		if blocked_max.x >= blocked_min.x and blocked_max.y >= blocked_min.y:
			_obstacle_boxes.append(Rect2i(blocked_min,
				blocked_max - blocked_min + Vector2i.ONE))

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
