class_name ShotFx
extends Node3D
## R1 — ВИЗУАЛ выстрела: ВСПЫШКА у ствола + ЛЕТЯЩИЙ ТРАССЕР + ПЫЛЬ на промахе.
##
## Косметика: расчёта боя не касается вообще. Симуляция испускает сигнал
## InfantrySquad.round_fired(from, to, hit, weapon_id, target_center, target_radius),
## CombatDirector слушает и зовёт show_shot() — визуал от симуляции не зависит.
##
## Трассер — не полоса на всю дистанцию, а ЛЕТЯЩИЙ ОТРЕЗОК длиной TRACER_LENGTH:
## голова каждый кадр уходит вперёд на speed * delta, хвост отстаёт ровно на
## длину отрезка; когда хвост прошёл конец полёта — трассер снят. Скорость пули
## (muzzle_velocity) берётся из карточки оружия data/*/weapons.json: визуал своих
## чисел не выдумывает (нет поля в карточке — трассер мгновенный, без константы).
##
## Вспышка — плоский квад с ТЕКСТУРОЙ АВТОРА assets/fx/flash.png в точке старта
## трассера, живёт FLASH_LIFETIME = 0.05 с; при каждом рождении квад поворачивается
## на случайный угол вокруг оси «на камеру» (randf() визуала). У PNG есть
## альфа-канал, поэтому блендинг — ОБЫЧНАЯ АЛЬФА (не additive). Пыль — плоский
## мягкий круг
## (процедурный radial gradient) в точке падения ПРОМАХНУВШЕЙСЯ пули, в момент
## снятия трассера: растёт и гаснет за DUST_LIFETIME = 0.8 с. Попадание гаснет на
## бойце — пыли не даёт. Никаких систем частиц и 3D-геометрии: плоские квады.
##
## ТРАССЕР — КАЖДЫЙ ТРЕТИЙ патрон очереди (решает симуляция, см. infantry_fire):
## show_shot(tracer = false) рисует ТОЛЬКО вспышку, но полёт всё равно считается —
## на промахе в конце полёта рождается пыль. Так вспышка и пыль есть на каждом
## выстреле, а видимый отрезок — только у каждого третьего патрона.
##
## Билборд: квады вспышки и пыли поворачиваются К КАМЕРЕ один раз — при создании
## инстанса (кадр появления). Для 0.05 с и 0.8 с жизни этого достаточно, зато в
## шейдере нет billboard-ветки (важнее для Compatibility на слабом GPU).
##
## Откуда камера: CombatDirector камеры НЕ держит (только SubViewport), а править
## его нельзя, поэтому ShotFx берёт ТЕКУЩУЮ камеру СВОЕГО вьюпорта
## (Viewport.get_camera_3d() — это запрос вьюпорта, а не поиск узла по дереву),
## один раз, с кэшем. Публичный set_camera() остаётся хуком для директора: если
## камеру передадут явно, она имеет приоритет. Камеры нет вовсе — квад остаётся
## в исходной ориентации (для теста/headless это не важно).
##
## Тип оружия (weapon_id):
##   • sg71 — прямой трассер: попадание гаснет в точке цели, промах уходит ЗА
##     цель с малым случайным отклонением (вбок и по возвышению);
##   • mg71 — ВЕЕР по площади отряда-цели: точка конца разбрасывается вбок на
##     ширину отряда (target_radius) и по дальности от ближнего до дальнего края;
##     попадание гаснет внутри круга цели, промах уходит шире и дальше.
##
## Случайность — randf() визуала (НЕ RNG отряда): детерминизм симуляции и расчёт
## боя не затрагиваются.
##
## Реализация: ТРИ MultiMesh на весь визуал (CONCEPT §7 — толпы инстансами, не по
## ноде на выстрел):
##   • instance_count ФИКСИРОВАН (POOL_SIZE / FLASH_POOL_SIZE / DUST_POOL_SIZE) и
##     задаётся ОДИН раз: динамическое изменение размера сбрасывало буфер трансформов;
##   • пул скрывается через visible_instance_count, а не нулевым масштабом;
##   • топ-левел (мировые координаты) — смещение узла-родителя инстансы не двигает;
##   • переполнение — вытеснение САМЫХ СТАРЫХ (remove_at(0)), аллокаций нет.

## Размер пула трассеров (число одновременных выстрелов на экране).
const POOL_SIZE := 96
## Длина летящего отрезка трассера на экране, м (хвост отстаёт от головы на это).
const TRACER_LENGTH := 6.0
## Мировой подъём трассы над землёй, м (и старт, и конец полёта — чтобы визуально
## трассер не «нырял» под землю).
const LIFT := 1.2
## Ширина отрезка, м. 16 см — прежнее значение автора (25 см оказались слишком
## широкими в кадре).
const WIDTH := 0.16
## Цвет трассера: попадание — ярко-красный (в стиле Killzone, читается как удар).
const COLOR_HIT := Color(1.0, 0.2, 0.15, 1.0)
## Промах — красный потусклее и прозрачнее (визуальная разница без вспышек).
const COLOR_MISS := Color(1.0, 0.3, 0.25, 0.55)
## Промах винтовки: случайное отклонение луча вбок и по возвышению, град (1–2°).
const MISS_ANGLE_DEG := 1.5
## Промах винтовки: на сколько метров ЗА точку цели обязан уйти конец полёта, м.
## Луч с отклонением вниз встречает землю раньше цели — «недолёт» превращал бы
## промах в полосу до цели, поэтому конец отодвигается за цель.
const MISS_PAST := 5.0
## Промах пулемёта: добавка к вбок-разбросу сверх ширины отряда, град.
const MG_MISS_ANGLE_DEG := 3.0
## Промах пулемёта: на сколько радиусов отряда конец уходит ЗА дальний край, шт.
## Нижняя граница больше нуля — промах всегда ЗА дальним краем, не на нём.
const MG_MISS_EXTRA_RADIUS := 1.0
const MG_MISS_MIN_EXTRA_RADIUS := 0.1
## Предел полёта промаха, м: если луч почти горизонтален и земли не встречает —
## конец на этой дальности.
const MAX_FLIGHT_RANGE := 400.0
## id пулемёта (идентификатор, НЕ число баланса): по нему визуал выбирает веер.
const MG_WEAPON_ID := "mg71"

# ==========================================================================
# ВСПЫШКА ВЫСТРЕЛА (огневая «ромашка» у ствола)
# ==========================================================================

## Размер пула вспышек (одновременных выстрелов на экране, как у трассеров).
const FLASH_POOL_SIZE := 96
## Время жизни вспышки, с: короткая — вспышка, а не фонарь.
const FLASH_LIFETIME := 0.05
## Размер квада вспышки, м (вспышка ~0.4 м в точке старта трассера).
const FLASH_SIZE := 0.4
## Текстура вспышки — файл автора (копия побайтно, без процедурной генерации).
const FLASH_TEXTURE_PATH := "res://assets/fx/flash.png"
## Инстанс-цвет вспышки: БЕЛЫЙ множитель — цвета живут в самой текстуре, а
## инстанс-цвет задаёт только затухание по альфе.
const COLOR_FLASH := Color(1.0, 1.0, 1.0, 1.0)

# ==========================================================================
# ПЫЛЬ ОТ ПРОМАХА (плоский мягкий круг в точке падения)
# ==========================================================================

## Размер пула облачков пыли.
const DUST_POOL_SIZE := 64
## Время жизни облачка пыли, с.
const DUST_LIFETIME := 0.8
## Размер квада пыли в начале жизни, м.
const DUST_SIZE_START := 1.2
## Размер квада пыли в конце жизни, м (облачко растёт).
const DUST_SIZE_END := 5.0
## Начальная альфа пыли (к концу жизни падает до нуля).
const DUST_ALPHA_START := 0.75
## Подъём облачка пыли за жизнь, м (пыль «вспухает», а не висит на месте).
const DUST_RISE := 0.3
## Серо-коричневый цвет пыли (сухая земля), плотнее прежнего — облачко заметнее.
const COLOR_DUST := Color(0.62, 0.52, 0.38, 1.0)
## Сторона процедурной текстуры пыли (мягкий круг), пикселей.
const DUST_TEX_SIZE := 64
## Мягкость круга пыли: больше — резче край, меньше — размытее.
const DUST_SOFTNESS := 1.6

## Через сколько вспышек повторять поиск камеры, если её не нашли (первый выстрел
## мог случиться до готовности вьюпорта).
const CAMERA_PROBE_SHOTS := 16

var _multimesh_instance: MultiMeshInstance3D
var _multimesh: MultiMesh
## Активные трассеры: {"start", "dir", "distance", "speed", "travel", "hit"}.
var _shots: Array[Dictionary] = []
## Камера для билбордов вспышки/пыли. Приоритет — явная передача через
## set_camera(); иначе берётся текущая камера вьюпорта (см. _get_camera).
var _camera: Camera3D = null
## Камеру искали и не нашли (или кэш ещё пуст): повторный поиск раз в N вспышек,
## чтобы не дёргать вьюпорт на каждый выстрел.
var _camera_probe: int = 0
## Пул вспышек: MultiMesh + активные {"pos", "life"}.
var _flash_multimesh: MultiMesh
var _flashes: Array[Dictionary] = []
## Пул пыли: MultiMesh + активные {"pos", "life"}.
var _dust_multimesh: MultiMesh
var _dust: Array[Dictionary] = []
## Скорость пули по id оружия (muzzle_velocity из карточки), кэш на бой.
var _velocity_cache: Dictionary = {}


func _ready() -> void:
	_ensure_built()


## Явная передача камеры (хук для CombatDirector). Имеет приоритет над поиском
## через вьюпорт. Директор камеру не передаёт — править его нельзя, поэтому
## рабочий путь — _get_camera().
func set_camera(camera: Camera3D) -> void:
	_camera = camera


## Камера для билбордов: явно переданная (set_camera) в приоритете, иначе —
## текущая камера СВОЕГО вьюпорта (Viewport.get_camera_3d(): запрос вьюпорта, а
## не поиск узла по дереву). Неудачный поиск повторяется раз в CAMERA_PROBE_SHOTS
## вспышек: на первом выстреле вьюпорт/камера могли быть ещё не готовы.
func _get_camera() -> Camera3D:
	if _camera != null and is_instance_valid(_camera):
		return _camera
	if _camera_probe > 0:
		_camera_probe -= 1
		return null
	_camera_probe = CAMERA_PROBE_SHOTS
	var viewport := get_viewport()
	if viewport != null:
		var found := viewport.get_camera_3d()
		if found != null and is_instance_valid(found):
			_camera = found
	return _camera


## Построить три пула (идемпотентно). Вызывается из _ready И лениво из show_shot():
## узел мог быть добавлен не в готовое дерево (или в неготовый SubViewport), и
## тогда _ready ещё не выполнялся — без ленивой сборки выстрелы молча терялись.
func _ensure_built() -> void:
	if _multimesh != null:
		return
	# --- ТРАССЕРЫ: узкий box-отрезок, ширина WIDTH, мировой базис из _push_transforms.
	var mesh := BoxMesh.new()
	mesh.size = Vector3(WIDTH, WIDTH, 1.0)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	material.disable_receive_shadows = true
	material.no_depth_test = true
	mesh.material = material

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	# ФИКСИРОВАННЫЙ размер пула — задаётся один раз и больше не меняется.
	_multimesh.instance_count = POOL_SIZE

	_multimesh_instance = MultiMeshInstance3D.new()
	_multimesh_instance.name = "Shots"
	_multimesh_instance.multimesh = _multimesh
	_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Мировые координаты: не наследуем трансформ родителя.
	_multimesh_instance.top_level = true
	add_child(_multimesh_instance)
	_multimesh.visible_instance_count = 0

	# --- ВСПЫШКА: квад с текстурой автора (assets/fx/flash.png), ОБЫЧНАЯ АЛЬФА —
	# у PNG есть альфа-канал, фон прозрачный, additive не нужен.
	_flash_multimesh = _build_billboard_pool(
		"Flashes", FLASH_POOL_SIZE, _load_flash_texture(), false)
	# --- ПЫЛЬ: квад с мягким кругом, обычная альфа.
	_dust_multimesh = _build_billboard_pool(
		"Dust", DUST_POOL_SIZE, _make_dust_texture(), false)


## Пул плоских квадов: QuadMesh 1×1 м (реальный размер задаёт масштаб инстанса),
## текстура (вспышка — файл автора, пыль — процедурный круг), unshaded-материал
## без теней, сквозь геометрию (как у трассера). Возвращает MultiMesh:
## узел-инстанс создаётся и вешается на ShotFx.
func _build_billboard_pool(node_name: String, pool_size: int, texture: Texture2D,
		additive: bool) -> MultiMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Отсечение задних граней выключено: у QuadMesh нормаль (+Z) и обход вершин
	# дают разные знаки, и при CULL_BACK квад мог бы исчезнуть, если базис
	# развернётся не той стороной. Плоскому билборду это ничего не стоит.
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive:
		# Вспышка — сложение: тёмные пиксели текстуры ничего не добавляют,
		# поэтому квадрат квада не виден (в отличие от обычной альфы).
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	material.albedo_texture = texture
	material.no_depth_test = true
	material.disable_receive_shadows = true
	mesh.material = material

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	# ФИКСИРОВАННЫЙ размер пула — задаётся один раз и больше не меняется.
	multimesh.instance_count = pool_size

	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Мировые координаты: не наследуем трансформ родителя.
	instance.top_level = true
	add_child(instance)
	# Пул скрывается счётчиком инстансов, а не нулевым масштабом.
	multimesh.visible_instance_count = 0
	return multimesh


## Кадр: трассеры (полёт), вспышки (затухание), пыль (рост и затухание). Пустые
## пулы не трогаем — в простое _process не делает ничего.
func _process(delta: float) -> void:
	if not _shots.is_empty():
		_tick_shots(delta)
	if not _flashes.is_empty():
		_tick_flashes(delta)
	if not _dust.is_empty():
		_tick_dust(delta)


## Кадр трассеров: каждая голова летит вперёд на speed * delta; хвост прошёл конец
## полёта — трассер снят (travel − TRACER_LENGTH >= distance). Снятие ПРОМАХА
## рождает облачко пыли в точке падения; попадание гаснет на бойце — пыли нет.
func _tick_shots(delta: float) -> void:
	for index in range(_shots.size() - 1, -1, -1):
		var shot: Dictionary = _shots[index]
		shot["travel"] = float(shot.get("travel", 0.0)) + float(shot.get("speed", 0.0)) * delta
		if float(shot["travel"]) - TRACER_LENGTH >= float(shot.get("distance", 0.0)):
			if not bool(shot.get("hit", false)):
				_spawn_dust(_shot_end_point(shot))
			_shots.remove_at(index)
	_push_transforms()


## Кадр вспышек: жизнь убывает, истёкшие сняты.
func _tick_flashes(delta: float) -> void:
	for index in range(_flashes.size() - 1, -1, -1):
		var flash: Dictionary = _flashes[index]
		flash["life"] = float(flash.get("life", 0.0)) - delta
		if float(flash["life"]) <= 0.0:
			_flashes.remove_at(index)
	_push_flash_transforms()


## Кадр пыли: жизнь убывает, истёкшие сняты.
func _tick_dust(delta: float) -> void:
	for index in range(_dust.size() - 1, -1, -1):
		var puff: Dictionary = _dust[index]
		puff["life"] = float(puff.get("life", 0.0)) - delta
		if float(puff["life"]) <= 0.0:
			_dust.remove_at(index)
	_push_dust_transforms()


## Запустить ОДИН выстрел «стрелок → цель» + вспышку у его старта. hit — цвет и
## конец полёта; weapon_id — тип оружия (винтовка/пулемёт), target_center/
## target_radius — центр и радиус отряда-цели (нужны вееру пулемёта).
## tracer=false — ВИДИМОГО отрезка нет (каждый третий патрон очереди, см.
## infantry_fire), но полёт всё равно считается: вспышка есть на КАЖДОМ выстреле,
## и на промахе в конце полёта рождается пыль.
func show_shot(from_point: Vector3, to_point: Vector3, hit: bool,
		weapon_id: String = "", target_center: Vector3 = Vector3.ZERO,
		target_radius: float = 0.0, tracer: bool = true) -> void:
	_ensure_built()
	if _multimesh == null:
		return
	var start := from_point + Vector3(0.0, LIFT, 0.0)
	# Вспышка — в точке старта трассера (он же ствол): КАЖДЫЙ выстрел, любое
	# оружие. До проверки вырожденной дистанции: выстрел был — вспышка есть, даже
	# если геометрия отрезка выродилась.
	_spawn_flash(start)
	var end := _flight_end(start, to_point, hit, weapon_id, target_center, target_radius)
	var offset := end - start
	var distance := offset.length()
	if distance <= 0.001:
		return
	var speed := _muzzle_velocity(weapon_id)
	if speed <= 0.0:
		# Карточка без muzzle_velocity: число не выдумываем — отрезок мгновенный.
		speed = distance
	while _shots.size() >= POOL_SIZE:
		_shots.remove_at(0)
	_shots.append({
		"start": start,
		"dir": offset / distance,
		"distance": distance,
		"speed": speed,
		"travel": 0.0,
		"hit": hit,
		# Невидимый выстрел: пыль на промахе всё равно нужна, поэтому полёт живёт.
		"visible": tracer,
	})
	_push_transforms()


func active_count() -> int:
	return _shots.size()


## Активных вспышек (самопроверка).
func flash_count() -> int:
	return _flashes.size()


## Активных облачков пыли (самопроверка).
func dust_count() -> int:
	return _dust.size()


## Убрать трассеры, вспышки и пыль (тесты/смена сцены).
func clear_all() -> void:
	_shots.clear()
	_flashes.clear()
	_dust.clear()
	_push_transforms()
	_push_flash_transforms()
	_push_dust_transforms()


## Размер пула трассеров (для самопроверки: активных больше пула быть не может).
func pool_size() -> int:
	return POOL_SIZE


## Размер пула вспышек (для самопроверки).
func flash_pool_size() -> int:
	return FLASH_POOL_SIZE


## Размер пула пыли (для самопроверки).
func dust_pool_size() -> int:
	return DUST_POOL_SIZE


# ==========================================================================
# ВСПЫШКИ И ПЫЛЬ: РОЖДЕНИЕ
# ==========================================================================

## Показать вспышку в точке старта трассера. Пул фиксированный: при переполнении
## вытесняется САМАЯ СТАРАЯ вспышка (аллокаций нет). Угол поворота в плоскости
## билборда — СЛУЧАЙНЫЙ (randf() визуала, не RNG отряда): каждая вспышка
## «крутится» по-своему, одинаковых не бывает.
func _spawn_flash(point: Vector3) -> void:
	if _flash_multimesh == null:
		return
	while _flashes.size() >= FLASH_POOL_SIZE:
		_flashes.remove_at(0)
	_flashes.append({
		"pos": point,
		"life": FLASH_LIFETIME,
		"roll": randf() * TAU,
	})
	_push_flash_transforms()


## Родить облачко пыли в точке падения промаха. Пул фиксированный: при
## переполнении вытесняется САМОЕ СТАРОЕ облачко.
func _spawn_dust(point: Vector3) -> void:
	if _dust_multimesh == null:
		return
	while _dust.size() >= DUST_POOL_SIZE:
		_dust.remove_at(0)
	_dust.append({"pos": point, "life": DUST_LIFETIME})
	_push_dust_transforms()


## Точка падения промаха (конец полёта трассера) на уровне LIFT/2: облачко
## поднимается от земли, а не висит на высоте трассы.
func _shot_end_point(shot: Dictionary) -> Vector3:
	var start: Vector3 = shot.get("start", Vector3.ZERO)
	var dir: Vector3 = shot.get("dir", Vector3.FORWARD)
	var point := start + dir * float(shot.get("distance", 0.0))
	point.y = LIFT * 0.5
	return point


# ==========================================================================
# КОНЕЦ ПОЛЁТА: ВИНТОВКА ПРЯМО, ПУЛЕМЁТ ВЕЕРОМ
# ==========================================================================

## Конец полёта по типу оружия. Пулемёт с известной площадью цели — веер;
## всё остальное (винтовка, нет данных о цели) — прямой трассер.
func _flight_end(start: Vector3, to_point: Vector3, hit: bool, weapon_id: String,
		target_center: Vector3, target_radius: float) -> Vector3:
	if weapon_id == MG_WEAPON_ID and target_radius > 0.0 \
			and not target_center.is_zero_approx():
		return _mg_flight_end(start, to_point, hit, target_center, target_radius)
	return _rifle_flight_end(start, to_point, hit)


## Винтовка: попадание — ровно точка цели; промах — луч с малым случайным
## отклонением (вбок и по возвышению), уходящий ЗА цель до земли (или до
## MAX_FLIGHT_RANGE, если луч почти горизонтален).
func _rifle_flight_end(start: Vector3, to_point: Vector3, hit: bool) -> Vector3:
	var aim := to_point + Vector3(0.0, LIFT, 0.0)
	if hit:
		return aim
	var dir := _deviated_direction(start, aim, MISS_ANGLE_DEG)
	return _ground_end(start, dir, (aim - start).length() + MISS_PAST)


## Пулемёт — ВЕЕР по площади отряда-цели:
##   • попадание: точка конца — случайная точка ВНУТРИ круга цели (равномерно по
##     площади, на высоте LIFT), трассер гаснет там;
##   • промах: вбок сверх ширины отряда (target_radius / distance + MG_MISS_ANGLE_DEG),
##     по дальности — за дальний край на 0..MG_MISS_EXTRA_RADIUS радиусов, затем
##     до земли (как у винтовки).
## Очередь из N патронов даёт N таких точек — штрихи «заливают» площадь отряда.
func _mg_flight_end(start: Vector3, to_point: Vector3, hit: bool,
		target_center: Vector3, target_radius: float) -> Vector3:
	var center := target_center + Vector3(0.0, LIFT, 0.0)
	var to_center := center - start
	var distance := maxf(to_center.length(), 0.001)
	var base_dir := to_center / distance
	if hit:
		var angle := randf() * TAU
		var radius := target_radius * sqrt(randf())
		var end := center + Vector3(cos(angle), 0.0, sin(angle)) * radius
		end.y = maxf(end.y, LIFT)
		return end
	# Вбок: ширина отряда как угол (target_radius / distance) плюс добавка промаха.
	var lateral := randf_range(-1.0, 1.0) * (target_radius / distance)
	lateral += randf_range(-1.0, 1.0) * deg_to_rad(MG_MISS_ANGLE_DEG)
	var dir := base_dir.rotated(Vector3.UP, lateral)
	var min_distance := distance + target_radius + randf_range(
		MG_MISS_MIN_EXTRA_RADIUS * target_radius, MG_MISS_EXTRA_RADIUS * target_radius)
	return _ground_end(start, dir, min_distance)


## Направление с малым случайным отклонением: вбок (вокруг UP) и по возвышению
## (вокруг боковой оси), углы ±angle_deg. Случайность — randf() визуала.
func _deviated_direction(start: Vector3, aim: Vector3, angle_deg: float) -> Vector3:
	var dir := (aim - start).normalized()
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	dir = dir.rotated(Vector3.UP, deg_to_rad(randf_range(-angle_deg, angle_deg)))
	dir = dir.rotated(side, deg_to_rad(randf_range(-angle_deg, angle_deg)))
	return dir.normalized()


## Конец полёта промаха: точка на луче, где он встречает землю (y = 0), но не
## ближе min_distance (полёт «за цель») и не дальше MAX_FLIGHT_RANGE. Высота
## конца не ниже LIFT — визуально трассер не «ныряет» под землю.
func _ground_end(start: Vector3, dir: Vector3, min_distance: float) -> Vector3:
	var distance := MAX_FLIGHT_RANGE
	if dir.y < -0.0001:
		distance = minf(-LIFT / dir.y, MAX_FLIGHT_RANGE)
	distance = maxf(distance, min_distance)
	var end := start + dir * distance
	end.y = maxf(end.y, LIFT)
	return end


# ==========================================================================
# ТЕКСТУРЫ
# ==========================================================================

## Текстура вспышки — ФАЙЛ автора assets/fx/flash.png (копия побайтно; процедурной
## генерации больше нет). Файла нет — вспышка без текстуры (белый квад), чтобы
## визуал не падал: симуляция от визуала не зависит.
func _load_flash_texture() -> Texture2D:
	var texture: Texture2D = load(FLASH_TEXTURE_PATH)
	if texture == null:
		push_warning("ShotFx: не найдена текстура вспышки %s" % FLASH_TEXTURE_PATH)
	return texture


## Процедурная текстура пыли: мягкий круг (radial gradient) в альфе, цвет даёт
## инстанс-цвет (COLOR_DUST) — край размыт, квадрата не видно.
func _make_dust_texture() -> ImageTexture:
	var size := DUST_TEX_SIZE
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var px := (float(x) + 0.5 - half) / half
			var py := (float(y) + 0.5 - half) / half
			var radius := sqrt(px * px + py * py)
			var alpha := pow(clampf(1.0 - radius, 0.0, 1.0), DUST_SOFTNESS)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(image)


# ==========================================================================
# ДАННЫЕ И ОТРИСОВКА
# ==========================================================================

## Скорость пули оружия из карточки (muzzle_velocity), кэш по id. Нет карточки
## или поля — 0.0: вызывающий делает трассер мгновенным, число в коде не живёт.
func _muzzle_velocity(weapon_id: String) -> float:
	if weapon_id.is_empty():
		return 0.0
	if _velocity_cache.has(weapon_id):
		return float(_velocity_cache[weapon_id])
	var card: Dictionary = DataLoader.load_weapons().get(weapon_id, {})
	var speed := float(card.get("muzzle_velocity", 0.0))
	if speed <= 0.0:
		push_warning("ShotFx: у оружия '%s' нет muzzle_velocity — трассер мгновенный" % weapon_id)
	_velocity_cache[weapon_id] = speed
	return speed


## Базис плоского квада, повёрнутого К КАМЕРЕ: QuadMesh смотрит по +Z, поэтому
## ось Z — на камеру, X — вбок, Y — вверх (поворот делается один раз, при
## создании инстанса). Камеры нет (headless) — исходный базис.
func _billboard_basis(point: Vector3) -> Basis:
	var camera := _get_camera()
	if camera == null:
		return Basis.IDENTITY
	var to_camera := camera.global_position - point
	if to_camera.length() < 0.001:
		return Basis.IDENTITY
	var forward := to_camera.normalized()
	var up := Vector3.UP
	if absf(forward.dot(up)) > 0.999:
		# Камера строго над точкой: UP вырожден, берём другую опорную ось.
		up = Vector3.FORWARD
	var right := up.cross(forward).normalized()
	return Basis(right, forward.cross(right).normalized(), forward)


## Квад с равномерным масштабом size (порядок умножения осей не важен).
func _quad_transform(point: Vector3, size: float) -> Transform3D:
	var basis := _billboard_basis(point)
	return Transform3D(
		Basis(basis.x * size, basis.y * size, basis.z * size), point)


## Квад-билборд, ПОВЁРНУТЫЙ в своей плоскости на roll радиан вокруг оси «на
## камеру» (basis.z). Так вспышка каждый раз рождается под случайным углом.
func _quad_transform_rolled(point: Vector3, size: float, roll: float) -> Transform3D:
	var basis := _billboard_basis(point)
	var planar := basis.rotated(basis.z, roll)
	return Transform3D(
		Basis(planar.x * size, planar.y * size, planar.z * size), point)


## Трансформы вспышек: размер FLASH_SIZE, случайный доворот в плоскости билборда,
## альфа гаснет к концу жизни.
func _push_flash_transforms() -> void:
	if _flash_multimesh == null:
		return
	var count := _flashes.size()
	_flash_multimesh.visible_instance_count = count
	for index in range(count):
		var flash: Dictionary = _flashes[index]
		var ratio := clampf(float(flash.get("life", 0.0)) / FLASH_LIFETIME, 0.0, 1.0)
		var pos: Vector3 = flash.get("pos", Vector3.ZERO)
		var roll := float(flash.get("roll", 0.0))
		_flash_multimesh.set_instance_transform(
			index, _quad_transform_rolled(pos, FLASH_SIZE, roll))
		var colour := COLOR_FLASH
		colour.a = ratio
		_flash_multimesh.set_instance_color(index, colour)


## Трансформы пыли: квад растёт DUST_SIZE_START → DUST_SIZE_END, поднимается на
## DUST_RISE и гаснет (DUST_ALPHA_START → 0) за DUST_LIFETIME.
func _push_dust_transforms() -> void:
	if _dust_multimesh == null:
		return
	var count := _dust.size()
	_dust_multimesh.visible_instance_count = count
	for index in range(count):
		var puff: Dictionary = _dust[index]
		var ratio := clampf(float(puff.get("life", 0.0)) / DUST_LIFETIME, 0.0, 1.0)
		var grown := 1.0 - ratio
		var base: Vector3 = puff.get("pos", Vector3.ZERO)
		var pos := base + Vector3(0.0, DUST_RISE * grown, 0.0)
		var size := lerpf(DUST_SIZE_START, DUST_SIZE_END, grown)
		_dust_multimesh.set_instance_transform(index, _quad_transform(pos, size))
		var colour := COLOR_DUST
		colour.a = DUST_ALPHA_START * ratio
		_dust_multimesh.set_instance_color(index, colour)


func _push_transforms() -> void:
	if _multimesh == null:
		return
	var count := _shots.size()
	_multimesh.visible_instance_count = count
	for index in range(count):
		var shot: Dictionary = _shots[index]
		var start: Vector3 = shot.get("start", Vector3.ZERO)
		var dir: Vector3 = shot.get("dir", Vector3.FORWARD)
		var distance := float(shot.get("distance", 0.0))
		var travel := float(shot.get("travel", 0.0))
		# Голова = start + dir * min(travel, distance); хвост отстаёт на TRACER_LENGTH.
		var head := start + dir * minf(travel, distance)
		var tail := start + dir * maxf(travel - TRACER_LENGTH, 0.0)
		var segment := head - tail
		var length := segment.length()
		if length <= 0.001:
			# Первый кадр (travel == 0): отрезок нулевой — рисуем точку-заглушку,
			# чтобы индекс инстанса не остался со старым трансформом.
			segment = dir * 0.001
			length = 0.001
		var direction := segment / length
		# Базис строим явными осями (в Godot 4 Basis.x/.y/.z — СТРОКИ матрицы,
		# поэтому scaled()/from_scale() растягивали куб вбок).
		var right := direction.cross(Vector3.UP)
		if right.length() < 0.001:
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(direction).normalized()
		var midpoint := tail + segment * 0.5
		if not bool(shot.get("visible", true)):
			# Невидимый выстрел (не трассерный патрон): индекс не должен
			# показывать старый трансформ — оставляем вырожденный в точку отрезок
			# (0,1 мм, а не нулевой масштаб: вырожденная матрица — риск NaN в
			# шейдере на драйверах Intel).
			_multimesh.set_instance_transform(
				index, Transform3D(Basis(right, up, direction * 0.0001), midpoint))
			_multimesh.set_instance_color(index, COLOR_HIT)
			continue
		_multimesh.set_instance_transform(
			index, Transform3D(Basis(right, up, direction * length), midpoint))
		var colour: Color = COLOR_HIT if bool(shot.get("hit", false)) else COLOR_MISS
		_multimesh.set_instance_color(index, colour)
