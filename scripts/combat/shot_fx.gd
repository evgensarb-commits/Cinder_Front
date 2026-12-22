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
## альфа-канал, поэтому блендинг — ОБЫЧНАЯ АЛЬФА (не additive). Пыль — плоское
## ОБЛАКО ПУСТОШИ (процедурная рыхлая текстура из нескольких сливающихся пятен с
## шумом) в точке падения ПРОМАХНУВШЕЙСЯ пули, в момент снятия трассера: живёт
## 3–4 с (у каждого облака своё: DUST_LIFETIME ± DUST_LIFETIME_JITTER), вспухает,
## растёт, сносится ветром карты, вытягивается по ветру и развеивается. Попадание
## гаснет на бойце — пыли не даёт. Никаких систем частиц и 3D-геометрии: квады.
##
## ТРАССЕР — КАЖДЫЙ ТРЕТИЙ патрон очереди (решает симуляция, см. infantry_fire):
## show_shot(tracer = false) рисует ТОЛЬКО вспышку, но полёт всё равно считается —
## на промахе в конце полёта рождается пыль. Так вспышка и пыль есть на каждом
## выстреле, а видимый отрезок — только у каждого третьего патрона.
##
## Билборд: квады вспышки и пыли поворачиваются К КАМЕРЕ. Вспышка живёт 0.05 с и
## ориентируется один раз — при создании инстанса (за это время камера не успевает
## уйти). Пыль живёт 3–4 с, поэтому её ориентация на камеру берётся ЗАНОВО КАЖДЫЙ
## КАДР в _push_dust_transforms: иначе облако встало бы боком к повернувшейся
## камере. Вытягивание по ветру делает базис инстанса (тоже каждый кадр), а сдвиг
## текстуры ВНУТРИ квада — шейдер пыли (один общий материал на пул): per-instance
## вектор сноса в UV приходит через INSTANCE_CUSTOM, альфа — через цвет инстанса.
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
##     ВЕЕР выбирается по ТИПУ оружия ("type": "mg" в карточке), поэтому он
##     работает и для другого пулемёта (propatria_mg).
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
## Цвет трассера: попадание — тёплый жёлто-оранжевый, естественный для очереди.
const COLOR_HIT := Color(1.0, 0.82, 0.42, 1.0)
## Промах — оранжевый, прозрачнее попадания (визуальная разница без вспышек).
const COLOR_MISS := Color(1.0, 0.62, 0.28, 0.62)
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
## Тип оружия-пулемёта (идентификатор типа, НЕ число баланса): по нему визуал
## выбирает веер вместо прямого трассера. Сам id пулемёта — из карточки оружия.
const MG_WEAPON_TYPE := "mg"

# ==========================================================================
# ГРАНАТА (AG-71) И ОСКОЛКИ ВЗРЫВА
# ==========================================================================

## Размер пула гранат (одновременных гранат в полёте на экране). Своё число —
## гранат в воздухе на порядок меньше пуль, пул снарядов трассеров был бы велик.
const GRENADE_POOL_SIZE := 16
## Коробка гранаты: 0.5 × 0.5 м в сечении и 4 м длиной — жирный короткий отрезок
## (длина меша задана по оси Z, масштаб инстанса её не трогает).
const GRENADE_SIZE := Vector3(0.5, 0.5, 4.0)
## Доля полёта, на которой видимый трассер гранаты втягивается в точку падения:
## длина линейно убывает до нуля к t = 1.
const LEN_TAIL := 0.08
## Цвет гранаты — тёплый жёлтый, как у попадания трассера.
const COLOR_GRENADE := COLOR_HIT
# ==========================================================================
# ВЗРЫВ В ПУСТЫНЕ (AG-71): огненный шар, столб пыли, куски земли
# ==========================================================================

## Размер пула огненных шаров взрыва: один взрыв — один шар, пул с запасом.
const FIRE_POOL_SIZE := 16
## Время жизни огненного шара взрыва, с.
const EXPLOSION_FIRE_LIFETIME := 0.3
## Размер огненного шара в начале жизни, м.
const EXPLOSION_FIRE_SIZE_START := 1.5
## Размер огненного шара в конце жизни, м.
const EXPLOSION_FIRE_SIZE_END := 7.0
## Подъём огненного шара над точкой взрыва в начале (0.6 м) и добавка к концу
## жизни (1.4 м): pos.y + 0.6 + 1.4 * t.
const EXPLOSION_FIRE_LIFT_START := 0.6
const EXPLOSION_FIRE_LIFT_END := 1.4
## Цвет огненного шара: в начале яркий жёлто-белый, к концу — оранжево-красный.
const EXPLOSION_FIRE_COLOR_START := Color(1.0, 0.92, 0.6)
const EXPLOSION_FIRE_COLOR_END := Color(0.85, 0.35, 0.08)
## Сторона процедурной текстуры огненного шара, пикселей.
const FIRE_TEX_SIZE := 128
## Мягкость пятна огненного шара: больше — резче край, меньше — размытее.
const FIRE_TEX_SOFTNESS := 1.6
## Число облаков пыли в столбе взрыва.
const EXPLOSION_DUST_PUFFS := 6
## Радиус разброса облаков пыли вокруг точки взрыва, м.
const EXPLOSION_DUST_RADIUS := 1.0
## Масштаб облака пыли взрыва и его личный разброс (±).
const EXPLOSION_DUST_SCALE := 1.3
const EXPLOSION_DUST_SCALE_JITTER := 0.3
## Во сколько раз подъём пыли взрыва выше обычной пыли (DUST_RISE × 2.5).
const EXPLOSION_DUST_RISE_FACTOR := 2.5
## Горизонтальный разлёт пыли взрыва от центра: скорость, м/с.
const EXPLOSION_DUST_SPEED_MIN := 0.6
const EXPLOSION_DUST_SPEED_MAX := 1.8
## Размер пула кусков земли взрыва и их число в одном взрыве.
const DEBRIS_POOL_SIZE := 64
const EXPLOSION_DEBRIS_COUNT := 14
## Коробка куска земли: 12 × 12 см в сечении, 35 см длиной (длина — по оси Z).
const DEBRIS_SIZE := Vector3(0.12, 0.12, 0.35)
## Время жизни куска земли, с.
const DEBRIS_LIFETIME := 1.0
## Горизонтальная скорость разлёта кусков (3–7 м/с) и вертикальная (6–12 м/с).
const DEBRIS_SPEED_XZ_MIN := 3.0
const DEBRIS_SPEED_XZ_MAX := 7.0
const DEBRIS_SPEED_UP_MIN := 6.0
const DEBRIS_SPEED_UP_MAX := 12.0
## Гравитация визуала кусков (без физики), м/с².
const DEBRIS_GRAVITY := 20.0
## Высота, на которой кусок земли ложится на землю, м.
const DEBRIS_GROUND_Y := 0.05
## Жизнь лежащего куска (не больше остатка), с.
const DEBRIS_REST_LIFETIME := 0.25
## Цвет куска земли — тёмно-коричневый.
const COLOR_DEBRIS := Color(0.28, 0.22, 0.16, 1.0)
## Размер пула осколков: один взрыв — до 20 искр, пул с запасом на несколько.
const SHRAPNEL_POOL_SIZE := 200
## Коробка осколка: 0.1 × 0.1 м в сечении, 3 м длиной (ориентация — по vel).
const SHRAPNEL_SIZE := Vector3(0.1, 0.1, 3.0)
## Время жизни осколка на экране, с: короткая искра, а не трассер.
const SHRAPNEL_LIFETIME := 0.1
## Цвет осколка — белый: искры не спорят цветом с трассером.
const COLOR_SHRAPNEL := Color(1.0, 1.0, 1.0, 1.0)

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
# ПЫЛЬ ОТ ПРОМАХА (облако пустоши в точке падения)
# ==========================================================================

## Размер пула облаков пыли. Облака живут 3–4 с (а не 0.8 с), поэтому пул вдвое
## больше прежнего — иначе одновременные промахи вытесняли бы друг друга.
const DUST_POOL_SIZE := 128
## Базовое время жизни облака пыли, с.
const DUST_LIFETIME := 3.5
## Личный разброс времени жизни, с: у каждого облака своё в диапазоне
## DUST_LIFETIME ± DUST_LIFETIME_JITTER (3.0…4.0 с) — облака не гаснут строем.
const DUST_LIFETIME_JITTER := 0.5
## Размер квада пыли в начале жизни, м.
const DUST_SIZE_START := 2.0
## Размер квада пыли в конце жизни, м (облако пустоши растёт в разы).
const DUST_SIZE_END := 10.0
## Личный разброс размера облака (±20 %): облака разного калибра, не близнецы.
const DUST_SIZE_JITTER := 0.2
## Пиковая плотность (альфа) облака: поднимается на вспухании, держится, затем
## падает до нуля на развеивании.
const DUST_ALPHA_START := 0.7
## Подъём облака пыли за жизнь, м (пыль «вспухает», а не висит на месте).
const DUST_RISE := 1.5
## Доля пути горизонтального разлёта облака за жизнь: vel * t * max_life * 0.6 —
## облако тормозит, разлёт затухает. У обычной пыли vel нулевой.
const DUST_SPREAD_FACTOR := 0.6
## Светлый песок пустоши; альфа задаётся отдельно (COLOR_DUST.a не используется).
const COLOR_DUST := Color(0.72, 0.64, 0.50, 1.0)
## Сторона процедурной текстуры пыли (рыхлое пятно), пикселей.
const DUST_TEX_SIZE := 128
## Мягкость пятна пыли: больше — резче край, меньше — размытее.
const DUST_SOFTNESS := 1.6
## Сила шума текстуры: рвёт ровный контур, чтобы облако было рыхлым (0…1).
const DUST_GRAIN := 0.35
## Сид шума текстуры пыли: процедура детерминирована (не RNG отряда).
const DUST_NOISE_SEED := 17

## Доля жизни, до которой идёт ВСПУХАНИЕ: быстрый рост размера, альфа до пика.
const DUST_PUFF_END := 0.15
## Доля жизни, до которой идёт ДЕРЖАНИЕ: размер растёт медленно, альфа стоит.
## После неё — РАЗВЕИВАНИЕ: рост до конечного, альфа к нулю, вытягивание.
const DUST_HOLD_END := 0.55
## Доля роста размера к концу вспухания (t = DUST_PUFF_END): быстрый рывок.
const DUST_GROWTH_PUFF := 0.09
## Доля роста размера к концу держания (t = DUST_HOLD_END): медленный набор.
const DUST_GROWTH_HOLD := 0.35
## Вытягивание квада по ветру к концу жизни, × (1.0 — не вытянут).
const DUST_STRETCH_MAX := 1.5
## Скорость ветра для ВИЗУАЛА, м/с: в данных карты есть только направление
## (wind_dir_deg), силы ветра там нет — это косметическое число, не баланс.
const DUST_WIND_SPEED := 2.0
## Предел сдвига UV внутри облака (доля квада): дальше текстура «залипает» на краю.
const DUST_SCROLL_MAX := 0.5
# Поле wind_dir_deg и каталог карт здесь больше не дублируются: чтение ветра
# вынесено в общее место MapMeta.wind_dir_xz_for_map (см. _wind_direction_xz).

## Шейдер пыли: сдвиг UV внутри облака по ветру (INSTANCE_CUSTOM.x) + альфа
## текстуры и цвет инстанса. Растяжение по ветру делает базис инстанса, поэтому в
## вершинной части работы нет. Compatibility-совместим: unshaded, без глубины,
## никаких ранних return во fragment() (движок отвергает такой шейдер).
const DUST_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D dust_tex : filter_linear, repeat_disable;
varying float dust_scroll;

void vertex() {
	dust_scroll = INSTANCE_CUSTOM.x;
}

void fragment() {
	float alpha = texture(dust_tex, UV).a;
	alpha = max(alpha, texture(dust_tex, UV - vec2(dust_scroll, 0.0)).a);
	ALBEDO = COLOR.rgb;
	ALPHA = alpha * COLOR.a;
}
"""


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
## Пул гранат (AG-71): MultiMesh + активные {"start", "end", "time", "flight_time"}.
var _grenade_multimesh: MultiMesh
var _grenades: Array[Dictionary] = []
## Пул осколков взрыва: MultiMesh + активные {"pos", "vel", "life"}.
var _shrapnel_multimesh: MultiMesh
var _shrapnel_fx: Array[Dictionary] = []
## Пул вспышек: MultiMesh + активные {"pos", "life", "max_life", "size", "roll"}.
var _flash_multimesh: MultiMesh
var _flashes: Array[Dictionary] = []
## Пул пыли: MultiMesh + активные {"pos", "life", "max_life", "scale", "rise", "vel"}.
var _dust_multimesh: MultiMesh
var _dust: Array[Dictionary] = []
## Пул огненных шаров взрыва: MultiMesh + активные {"pos", "life", "max_life", "roll"}.
var _fire_multimesh: MultiMesh
var _fire: Array[Dictionary] = []
## Пул кусков земли взрыва: MultiMesh + активные
## {"pos", "vel", "life", "max_life", "roll"}.
var _debris_multimesh: MultiMesh
var _debris: Array[Dictionary] = []
## Направление ветра карты в плоскости XZ (единичный вектор), кэш на бой:
## читается ОДИН раз из map_meta.json, а не каждый кадр.
var _wind_dir_xz: Vector2 = Vector2.RIGHT
## Ветер уже прочитан (в т.ч. если карты/поля нет — тогда направление 0°).
var _wind_loaded: bool = false
## Скорость пули по id оружия (muzzle_velocity из карточки), кэш на бой.
var _velocity_cache: Dictionary = {}
## «Это пулемёт» по id оружия (type == "mg" в карточке), кэш на бой.
var _mg_cache: Dictionary = {}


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
	# --- ОГНЕННЫЙ ШАР ВЗРЫВА: плоский квад с процедурным мягким пятном; цвет
	# (жёлто-белый → оранжево-красный) задаёт инстанс-цвет.
	_fire_multimesh = _build_billboard_pool(
		"ExplosionFire", FIRE_POOL_SIZE, _make_fire_texture(), false)
	# --- ПЫЛЬ: квад с рыхлой текстурой облака; материал — ОБЩИЙ ShaderMaterial
	# (сдвиг UV по ветру через INSTANCE_CUSTOM), а не StandardMaterial3D: см.
	# DUST_SHADER_CODE. Обычная альфа, сквозь геометрию.
	var dust_texture := _make_dust_texture()
	_dust_multimesh = _build_billboard_pool(
		"Dust", DUST_POOL_SIZE, dust_texture, false, _make_dust_material(dust_texture))
	# --- ГРАНАТА и ОСКОЛКИ: два пула кубов (unshaded, цвета инстансов, без теней).
	_grenade_multimesh = _build_box_pool("Grenades", GRENADE_SIZE, GRENADE_POOL_SIZE)
	_shrapnel_multimesh = _build_box_pool(
		"Shrapnel", SHRAPNEL_SIZE, SHRAPNEL_POOL_SIZE)
	# --- КУСКИ ЗЕМЛИ ВЗРЫВА: пул кубов, unshaded, цвет инстанса.
	_debris_multimesh = _build_box_pool(
		"ExplosionDebris", DEBRIS_SIZE, DEBRIS_POOL_SIZE)


## Пул плоских квадов: QuadMesh 1×1 м (реальный размер задаёт масштаб инстанса),
## текстура (вспышка — файл автора, пыль — процедурное облако), unshaded-материал
## без теней, сквозь геометрию (как у трассера). Материал по умолчанию —
## StandardMaterial3D; material_override (пыль) задаёт свой ShaderMaterial, и тогда
## пулу включается INSTANCE_CUSTOM. Возвращает MultiMesh: узел-инстанс создаётся и
## вешается на ShotFx.
func _build_billboard_pool(node_name: String, pool_size: int, texture: Texture2D,
		additive: bool, material_override: Material = null) -> MultiMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	if material_override != null:
		mesh.material = material_override
	else:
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
	# Per-instance данные нужны только шейдеру пыли (сдвиг UV по ветру).
	multimesh.use_custom_data = material_override != null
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


## Пул отрезков (BoxMesh) — по образцу пула трассеров: unshaded-материал с
## vertex_color_use_as_albedo, топ-левел (мировые координаты), без теней и без
## теста глубины. Размер задан МЕШЕМ (длина — по оси Z), масштаб инстанса длину
## не меняет: базис ортогональный, единичный.
func _build_box_pool(node_name: String, mesh_size: Vector3, pool_size: int) -> MultiMesh:
	var mesh := BoxMesh.new()
	mesh.size = mesh_size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	material.disable_receive_shadows = true
	material.no_depth_test = true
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
	instance.top_level = true
	add_child(instance)
	multimesh.visible_instance_count = 0
	return multimesh


## Кадр: трассеры (полёт), вспышки (затухание), пыль (рост и затухание),
## огненный шар и куски земли взрыва. Пустые пулы не трогаем — в простое
## _process не делает ничего.
func _process(delta: float) -> void:
	if not _shots.is_empty():
		_tick_shots(delta)
	if not _flashes.is_empty():
		_tick_flashes(delta)
	if not _dust.is_empty():
		_tick_dust(delta)
	if not _fire.is_empty():
		_tick_fire(delta)
	if not _debris.is_empty():
		_tick_debris(delta)
	if not _grenades.is_empty():
		_tick_grenades(delta)
	if not _shrapnel_fx.is_empty():
		_tick_shrapnel(delta)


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


## Кадр огненного шара взрыва: жизнь убывает, истёкшие сняты.
func _tick_fire(delta: float) -> void:
	for index in range(_fire.size() - 1, -1, -1):
		var blob: Dictionary = _fire[index]
		blob["life"] = float(blob.get("life", 0.0)) - delta
		if float(blob["life"]) <= 0.0:
			_fire.remove_at(index)
	_push_fire_transforms()


## Кадр кусков земли: простая формула без физики — pos += vel * delta,
## vel.y -= 20 * delta; у земли (pos.y <= 0.05, vel.y < 0) кусок ложится:
## pos.y = 0.05, vel = 0, жизнь не больше DEBRIS_REST_LIFETIME; далее life -= delta,
## life <= 0 — кусок снят.
func _tick_debris(delta: float) -> void:
	for index in range(_debris.size() - 1, -1, -1):
		var piece: Dictionary = _debris[index]
		var position: Vector3 = piece.get("pos", Vector3.ZERO)
		var velocity: Vector3 = piece.get("vel", Vector3.ZERO)
		position += velocity * delta
		velocity.y -= DEBRIS_GRAVITY * delta
		if position.y <= DEBRIS_GROUND_Y and velocity.y < 0.0:
			# Кусок лёг: останавливается, доживает короткий остаток и тает.
			position.y = DEBRIS_GROUND_Y
			velocity = Vector3.ZERO
			piece["life"] = minf(float(piece.get("life", 0.0)), DEBRIS_REST_LIFETIME)
		piece["pos"] = position
		piece["vel"] = velocity
		piece["life"] = float(piece.get("life", 0.0)) - delta
		if float(piece["life"]) <= 0.0:
			_debris.remove_at(index)
	_push_debris_transforms()


## Кадр гранат: время растёт, t = time / flight_time. t >= 1 — граната дошла:
## снята, в точке end — взрыв в пустыне (огненный шар, столб пыли, куски земли).
## Иначе точка гранаты — интерполяция рассчитанной траектории path (внешняя
## баллистика, расчёт в GrenadeFire). Визуал летит сам — детонацию посчитала
## симуляция в момент выстрела, здесь только картинка.
func _tick_grenades(delta: float) -> void:
	for index in range(_grenades.size() - 1, -1, -1):
		var grenade: Dictionary = _grenades[index]
		grenade["time"] = float(grenade.get("time", 0.0)) + delta
		var flight_time := maxf(float(grenade.get("flight_time", 0.001)), 0.001)
		if float(grenade["time"]) / flight_time >= 1.0:
			_grenades.remove_at(index)
			var end: Vector3 = grenade.get("end", Vector3.ZERO)
			_spawn_explosion(end)
	_push_grenade_transforms()


## Кадр осколков: короткие белые искры гаснут по времени жизни
## (SHRAPNEL_LIFETIME), положение фиксировано, ориентация — по vel.
func _tick_shrapnel(delta: float) -> void:
	for index in range(_shrapnel_fx.size() - 1, -1, -1):
		var spark: Dictionary = _shrapnel_fx[index]
		spark["life"] = float(spark.get("life", 0.0)) - delta
		if float(spark["life"]) <= 0.0:
			_shrapnel_fx.remove_at(index)
	_push_shrapnel_transforms()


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


## Запустить гранату «стрелок → точка»: визуал летит сам, время полёта задано
## расчётом (flight_time). Пул фиксированный: при переполнении вытесняется САМАЯ
## СТАРАЯ граната. Детонацию здесь не считаем — её уже посчитала симуляция.
## path пуст — запасная прямая start → end из 48 точек, чтобы _grenade_point
## работал одинаково и без рассчитанной траектории.
## Конец полёта (end) — ПОСЛЕДНЯЯ точка path: взрыв и конец трассера — одна
## точка, трассер втягивается в точку падения, а не уезжает по path дальше неё.
func show_grenade(from_point: Vector3, to_point: Vector3, flight_time: float,
		path: PackedVector3Array) -> void:
	_ensure_built()
	if _grenade_multimesh == null:
		return
	var end := to_point
	if path.is_empty():
		path = PackedVector3Array()
		for index in range(1, 49):
			path.append(from_point.lerp(to_point, float(index) / 48.0))
	else:
		end = path[path.size() - 1]
	while _grenades.size() >= GRENADE_POOL_SIZE:
		_grenades.remove_at(0)
	_grenades.append({
		"start": from_point,
		"end": end,
		"time": 0.0,
		"flight_time": maxf(flight_time, 0.001),
		"path": path,
	})
	_push_grenade_transforms()


## Показать осколки взрыва: у каждого своя точка и скорость (расчёт дал список
## {pos, vel, ...}). Короткая белая искра живёт SHRAPNEL_LIFETIME и не двигается.
func show_shrapnel(list: Array) -> void:
	_ensure_built()
	if _shrapnel_multimesh == null:
		return
	for element in list:
		while _shrapnel_fx.size() >= SHRAPNEL_POOL_SIZE:
			_shrapnel_fx.remove_at(0)
		_shrapnel_fx.append({
			"pos": element.get("pos", Vector3.ZERO),
			"vel": element.get("vel", Vector3.ZERO),
			"life": SHRAPNEL_LIFETIME,
		})
	_push_shrapnel_transforms()


func active_count() -> int:
	return _shots.size()


## Активных вспышек (самопроверка).
func flash_count() -> int:
	return _flashes.size()


## Активных облачков пыли (самопроверка).
func dust_count() -> int:
	return _dust.size()


## Убрать трассеры, вспышки, пыль, огненный шар, куски земли, гранаты и осколки
## (тесты/смена сцены).
func clear_all() -> void:
	_shots.clear()
	_flashes.clear()
	_dust.clear()
	_fire.clear()
	_debris.clear()
	_grenades.clear()
	_shrapnel_fx.clear()
	_push_transforms()
	_push_flash_transforms()
	_push_dust_transforms()
	_push_fire_transforms()
	_push_debris_transforms()
	_push_grenade_transforms()
	_push_shrapnel_transforms()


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
## size/life — личные размер и время жизни; у выстрела умолчания (FLASH_SIZE,
## FLASH_LIFETIME).
func _spawn_flash(point: Vector3, size: float = FLASH_SIZE,
		life: float = FLASH_LIFETIME) -> void:
	if _flash_multimesh == null:
		return
	while _flashes.size() >= FLASH_POOL_SIZE:
		_flashes.remove_at(0)
	_flashes.append({
		"pos": point,
		"life": life,
		"max_life": maxf(life, 0.001),
		"size": size,
		"roll": randf() * TAU,
	})
	_push_flash_transforms()


## ВЗРЫВ В ПУСТЫНЕ: огненный шар, столб пыли, куски земли.
## Огненный шар — один квад-билборд (EXPLOSION_FIRE_LIFETIME), столб пыли —
## EXPLOSION_DUST_PUFFS облаков (DUST_LIFETIME ± разброс), куски земли —
## EXPLOSION_DEBRIS_COUNT коробок (DEBRIS_LIFETIME). Расчёт боя не трогаем:
## это чистая картинка в точке детонации.
func _spawn_explosion(point: Vector3) -> void:
	if _fire_multimesh != null:
		while _fire.size() >= FIRE_POOL_SIZE:
			_fire.remove_at(0)
		_fire.append({
			"pos": point,
			"life": EXPLOSION_FIRE_LIFETIME,
			"max_life": EXPLOSION_FIRE_LIFETIME,
			"roll": randf() * TAU,
		})
		_push_fire_transforms()
	_spawn_explosion_dust(point)
	if _debris_multimesh == null:
		return
	for _i in range(EXPLOSION_DEBRIS_COUNT):
		while _debris.size() >= DEBRIS_POOL_SIZE:
			_debris.remove_at(0)
		var azimuth := randf() * TAU
		var horizontal := randf_range(DEBRIS_SPEED_XZ_MIN, DEBRIS_SPEED_XZ_MAX)
		var upward := randf_range(DEBRIS_SPEED_UP_MIN, DEBRIS_SPEED_UP_MAX)
		_debris.append({
			"pos": point,
			"vel": Vector3(cos(azimuth) * horizontal, upward, sin(azimuth) * horizontal),
			"life": DEBRIS_LIFETIME,
			"max_life": DEBRIS_LIFETIME,
			"roll": randf() * TAU,
		})
	_push_debris_transforms()


## Столб пыли взрыва: EXPLOSION_DUST_PUFFS облаков вокруг точки. У каждого свой
## сдвиг в круге радиуса EXPLOSION_DUST_RADIUS, своя жизнь (DUST_LIFETIME ±
## разброс), свой масштаб (1.3 ± 0.3), подъём выше обычной пыли в 2.5 раза и свой
## горизонтальный разлёт от центра (0.6–1.8 м/с).
func _spawn_explosion_dust(point: Vector3) -> void:
	for _i in range(EXPLOSION_DUST_PUFFS):
		var offset_angle := randf() * TAU
		var offset_radius := EXPLOSION_DUST_RADIUS * sqrt(randf())
		var offset := Vector3(
			cos(offset_angle) * offset_radius, 0.0, sin(offset_angle) * offset_radius)
		var life := DUST_LIFETIME + randf_range(-DUST_LIFETIME_JITTER, DUST_LIFETIME_JITTER)
		var scale := EXPLOSION_DUST_SCALE + randf_range(
			-EXPLOSION_DUST_SCALE_JITTER, EXPLOSION_DUST_SCALE_JITTER)
		var spread_angle := randf() * TAU
		var spread_speed := randf_range(EXPLOSION_DUST_SPEED_MIN, EXPLOSION_DUST_SPEED_MAX)
		var velocity := Vector3(
			cos(spread_angle) * spread_speed, 0.0, sin(spread_angle) * spread_speed)
		_append_dust(point + offset, life, scale,
			DUST_RISE * EXPLOSION_DUST_RISE_FACTOR, velocity)
	_push_dust_transforms()


## Добавить облако пыли в пул: при переполнении вытесняется САМОЕ СТАРОЕ
## (аллокаций нет). rise — подъём облака за жизнь, vel — горизонтальный разлёт:
## у обычной пыли умолчания (DUST_RISE, Vector3.ZERO), у столба взрыва — свои.
func _append_dust(point: Vector3, life: float, scale: float,
		rise: float, velocity: Vector3) -> void:
	if _dust_multimesh == null:
		return
	while _dust.size() >= DUST_POOL_SIZE:
		_dust.remove_at(0)
	_dust.append({
		"pos": point,
		"life": life,
		"max_life": life,
		"scale": scale,
		"rise": rise,
		"vel": velocity,
	})


## Родить облако пыли в точке падения промаха. Пул фиксированный: при
## переполнении вытесняется САМОЕ СТАРОЕ облако. Время жизни и размер — личные
## (randf() визуала, НЕ RNG отряда): симуляция и расчёт боя не затрагиваются.
## Подъём и разлёт — умолчания обычной пыли (rise = DUST_RISE, vel = 0): облако
## стоит на месте и вспухает вверх, как раньше.
func _spawn_dust(point: Vector3) -> void:
	if _dust_multimesh == null:
		return
	var life := DUST_LIFETIME + randf_range(-DUST_LIFETIME_JITTER, DUST_LIFETIME_JITTER)
	var scale := 1.0 + randf_range(-DUST_SIZE_JITTER, DUST_SIZE_JITTER)
	_append_dust(point, life, scale, DUST_RISE, Vector3.ZERO)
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
	if _is_mg_weapon(weapon_id) and target_radius > 0.0 \
			and not target_center.is_zero_approx():
		return _mg_flight_end(start, to_point, hit, target_center, target_radius)
	return _rifle_flight_end(start, to_point, hit)


## Пулемёт ли оружие (тип из карточки, кэш на бой). Нет карточки — не пулемёт.
func _is_mg_weapon(weapon_id: String) -> bool:
	if weapon_id.is_empty():
		return false
	if _mg_cache.has(weapon_id):
		return bool(_mg_cache[weapon_id])
	var card: Dictionary = DataLoader.load_weapons().get(weapon_id, {})
	var is_mg := String(card.get("type", "")).to_lower() == MG_WEAPON_TYPE
	_mg_cache[weapon_id] = is_mg
	return is_mg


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


## Процедурная текстура огненного шара: мягкое круглое пятно — ярко в центре,
## плавный спад к краю, край прозрачный (альфа-канал). RGB — белый, цвет задаёт
## инстанс-цвет (жёлто-белый → оранжево-красный). Детерминирована: от запуска к
## запуску одинакова.
func _make_fire_texture() -> ImageTexture:
	var size := FIRE_TEX_SIZE
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var px := (float(x) + 0.5 - half) / half
			var py := (float(y) + 0.5 - half) / half
			var radius := sqrt(px * px + py * py)
			var alpha := pow(clampf(1.0 - radius, 0.0, 1.0), FIRE_TEX_SOFTNESS)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)


## Процедурная текстура пыли: НЕ ровный круг, а рыхлое неровное пятно из нескольких
## сливающихся пятен (шум рвёт контур) в альфе. Цвет даёт инстанс-цвет (COLOR_DUST),
## поэтому квадрата и ровного края не видно — облако пустоши выглядит рыхлым.
## Шум детерминирован (DUST_NOISE_SEED): процедура одинакова от запуска к запуску.
func _make_dust_texture() -> ImageTexture:
	var size := DUST_TEX_SIZE
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	var noise := FastNoiseLite.new()
	noise.seed = DUST_NOISE_SEED
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.frequency = 0.045
	# Три разнесённых центра: их пятна сливаются в одно неровное облако.
	var blobs: Array[Vector3] = [
		Vector3(-0.22, -0.12, 0.62),
		Vector3(0.20, 0.10, 0.52),
		Vector3(-0.02, 0.24, 0.42),
	]
	for y in range(size):
		for x in range(size):
			var px := (float(x) + 0.5 - half) / half
			var py := (float(y) + 0.5 - half) / half
			var alpha := 0.0
			for blob in blobs:
				var dx := px - blob.x
				var dy := py - blob.y
				var radius := sqrt(dx * dx + dy * dy) / blob.z
				alpha = maxf(alpha, pow(clampf(1.0 - radius, 0.0, 1.0), DUST_SOFTNESS))
			# Шум: местами выгрызает полупрозрачные дыры, местами уплотняет.
			var grain := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			alpha *= lerpf(1.0, grain, DUST_GRAIN)
			# Общий спад к краю квадра: текстура не упирается в границы.
			var edge := clampf(1.0 - sqrt(px * px + py * py), 0.0, 1.0)
			alpha *= smoothstep(0.0, 0.35, edge)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)


## Общий материал пыли на весь пул: ShaderMaterial (вариант «а») — сдвиг UV внутри
## облака по ветру. Per-instance данные (вектор сноса в UV) приходят через
## INSTANCE_CUSTOM (use_custom_data), альфа — через цвет инстанса (COLOR).
## Текстура кладётся в шейдер один раз, повтор UV выключен: край не «заворачивается».
func _make_dust_material(texture: Texture2D) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = DUST_SHADER_CODE
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("dust_tex", texture)
	return material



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


## Квад-билборд, ПОВЁРНУТЫЙ в своей плоскости на roll радиан вокруг оси «на
## камеру» (basis.z). Так вспышка каждый раз рождается под случайным углом.
func _quad_transform_rolled(point: Vector3, size: float, roll: float) -> Transform3D:
	var basis := _billboard_basis(point)
	var planar := basis.rotated(basis.z, roll)
	return Transform3D(
		Basis(planar.x * size, planar.y * size, planar.z * size), point)


## Трансформы вспышек: ЛИЧНЫЙ размер (size), случайный доворот
## в плоскости билборда, альфа гаснет к концу ЛИЧНОЙ жизни (max_life).
func _push_flash_transforms() -> void:
	if _flash_multimesh == null:
		return
	var count := _flashes.size()
	_flash_multimesh.visible_instance_count = count
	for index in range(count):
		var flash: Dictionary = _flashes[index]
		var max_life := maxf(float(flash.get("max_life", FLASH_LIFETIME)), 0.001)
		var ratio := clampf(float(flash.get("life", 0.0)) / max_life, 0.0, 1.0)
		var pos: Vector3 = flash.get("pos", Vector3.ZERO)
		var roll := float(flash.get("roll", 0.0))
		var size := float(flash.get("size", FLASH_SIZE))
		_flash_multimesh.set_instance_transform(
			index, _quad_transform_rolled(pos, size, roll))
		var colour := COLOR_FLASH
		colour.a = ratio
		_flash_multimesh.set_instance_color(index, colour)


## Трансформы огненного шара взрыва: t = доля прожитой жизни; размер растёт
## EXPLOSION_FIRE_SIZE_START → EXPLOSION_FIRE_SIZE_END, цвет — от жёлто-белого к
## оранжево-красному, альфа = (1 − t)², шар поднимается на 0.6 + 1.4 * t м.
## Ориентация — билборд с личным доворотом roll (как у вспышки).
func _push_fire_transforms() -> void:
	if _fire_multimesh == null:
		return
	var count := _fire.size()
	_fire_multimesh.visible_instance_count = count
	for index in range(count):
		var blob: Dictionary = _fire[index]
		var max_life := maxf(float(blob.get("max_life", EXPLOSION_FIRE_LIFETIME)), 0.001)
		var t := clampf(1.0 - float(blob.get("life", 0.0)) / max_life, 0.0, 1.0)
		var size := lerpf(EXPLOSION_FIRE_SIZE_START, EXPLOSION_FIRE_SIZE_END, t)
		var colour := EXPLOSION_FIRE_COLOR_START.lerp(EXPLOSION_FIRE_COLOR_END, t)
		colour.a = (1.0 - t) * (1.0 - t)
		var base: Vector3 = blob.get("pos", Vector3.ZERO)
		var pos := base + Vector3(0.0,
			EXPLOSION_FIRE_LIFT_START + EXPLOSION_FIRE_LIFT_END * t, 0.0)
		var roll := float(blob.get("roll", 0.0))
		_fire_multimesh.set_instance_transform(
			index, _quad_transform_rolled(pos, size, roll))
		_fire_multimesh.set_instance_color(index, colour)


## Точка гранаты на доле полёта t — интерполяция рассчитанной траектории path
## (внешняя баллистика, расчёт в GrenadeFire). Узлы: [start] + path: узлы[0] —
## start (точка from сигнала), узлы[j] = path[j-1]; t масштабируется на число
## узлов, индекс и дробная часть — линейная интерполяция между соседними узлами.
## path короче 2 точек — запасная прямая start → end.
func _grenade_point(grenade: Dictionary, t: float) -> Vector3:
	var start: Vector3 = grenade.get("start", Vector3.ZERO)
	var end: Vector3 = grenade.get("end", Vector3.ZERO)
	var path: PackedVector3Array = grenade.get("path", PackedVector3Array())
	if path.size() < 2:
		return start.lerp(end, t)
	var f := clampf(t, 0.0, 1.0) * float(path.size())
	var index := clampi(int(floor(f)), 0, path.size() - 1)
	var frac := f - float(index)
	var from := start if index == 0 else path[index - 1]
	return from.lerp(path[index], frac)


## Трансформы гранат: точка на траектории, базис — по НАКЛОНУ траектории у
## текущей точки (две точки через 0.02 доли полёта), длина — по оси Z (её задаёт
## меш). Трассер втягивается в точку падения: на последних LEN_TAIL доли полёта
## его длина линейно убывает до нуля, а центр сдвигается назад на половину
## текущей длины — трассер не торчит вперёд, и взрыв с его концом — одна точка.
func _push_grenade_transforms() -> void:
	if _grenade_multimesh == null:
		return
	var count := _grenades.size()
	_grenade_multimesh.visible_instance_count = count
	for index in range(count):
		var grenade: Dictionary = _grenades[index]
		var flight_time := maxf(float(grenade.get("flight_time", 0.001)), 0.001)
		var t := clampf(float(grenade.get("time", 0.0)) / flight_time, 0.0, 1.0)
		var point := _grenade_point(grenade, t)
		# Направление — по наклону траектории у текущей точки, а не по двум близким
		# точкам t и t+0.01: у земли они почти совпадают и трассер разворачивало.
		var step := 0.02
		var slope_from := point
		var slope_to := point
		if t < step:
			slope_to = _grenade_point(grenade, minf(t + step, 1.0))
		else:
			slope_from = _grenade_point(grenade, t - step)
		var direction := slope_to - slope_from
		if direction.length() < 0.001:
			var start: Vector3 = grenade.get("start", Vector3.ZERO)
			var end: Vector3 = grenade.get("end", Vector3.ZERO)
			direction = end - start
		if direction.length() < 0.001:
			direction = Vector3.FORWARD
		direction = direction.normalized()
		# Втягивание к концу полёта: на последних LEN_TAIL длины 0 — трассер в end.
		var len_factor := 1.0
		if t > 1.0 - LEN_TAIL:
			len_factor = clampf((1.0 - t) / LEN_TAIL, 0.0, 1.0)
		# Центр сдвинут назад на половину текущей длины — трассер не торчит вперёд.
		var centre := point - direction * (GRENADE_SIZE.z * len_factor * 0.5)
		var right := direction.cross(Vector3.UP)
		if right.length() < 0.001:
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(direction).normalized()
		_grenade_multimesh.set_instance_transform(
			index, Transform3D(Basis(right, up, direction * len_factor), centre))
		_grenade_multimesh.set_instance_color(index, COLOR_GRENADE)


## Трансформы осколков: положение фиксировано (pos), ориентация — по vel
## (длина — по оси Z, её задаёт меш 3 м).
func _push_shrapnel_transforms() -> void:
	if _shrapnel_multimesh == null:
		return
	var count := _shrapnel_fx.size()
	_shrapnel_multimesh.visible_instance_count = count
	for index in range(count):
		var spark: Dictionary = _shrapnel_fx[index]
		var point: Vector3 = spark.get("pos", Vector3.ZERO)
		var velocity: Vector3 = spark.get("vel", Vector3.ZERO)
		var direction := velocity.normalized()
		if direction.length() < 0.001:
			direction = Vector3.FORWARD
		var right := direction.cross(Vector3.UP)
		if right.length() < 0.001:
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(direction).normalized()
		_shrapnel_multimesh.set_instance_transform(
			index, Transform3D(Basis(right, up, direction), point))
		_shrapnel_multimesh.set_instance_color(index, COLOR_SHRAPNEL)


## Трансформы кусков земли: положение — pos (его ведёт _tick_debris), ориентация —
## по vel (длина — по оси Z, её задаёт меш DEBRIS_SIZE). Кусок лёг (vel нулевой) —
## фиксированный случайный поворот вокруг вертикали из личного roll. Цвет —
## тёмно-коричневый COLOR_DEBRIS, альфа гаснет к концу жизни (life / max_life).
func _push_debris_transforms() -> void:
	if _debris_multimesh == null:
		return
	var count := _debris.size()
	_debris_multimesh.visible_instance_count = count
	for index in range(count):
		var piece: Dictionary = _debris[index]
		var point: Vector3 = piece.get("pos", Vector3.ZERO)
		var velocity: Vector3 = piece.get("vel", Vector3.ZERO)
		var direction := velocity.normalized()
		var basis: Basis
		if direction.length() < 0.001:
			# Кусок лежит: случайный, но зафиксированный в элементе поворот.
			basis = Basis(Vector3.UP, float(piece.get("roll", 0.0)))
		else:
			var right := direction.cross(Vector3.UP)
			if right.length() < 0.001:
				right = Vector3.RIGHT
			right = right.normalized()
			var up := right.cross(direction).normalized()
			basis = Basis(right, up, direction)
		_debris_multimesh.set_instance_transform(index, Transform3D(basis, point))
		var max_life := maxf(float(piece.get("max_life", DEBRIS_LIFETIME)), 0.001)
		var colour := COLOR_DEBRIS
		colour.a = clampf(float(piece.get("life", 0.0)) / max_life, 0.0, 1.0)
		_debris_multimesh.set_instance_color(index, colour)


## Трансформы пыли — ПЕРЕСЧИТЫВАЮТСЯ КАЖДЫЙ КАДР (t = доля прожитой жизни):
##   • ВСПУХАНИЕ (0…0.15): быстрый рост размера, альфа до пика;
##   • ДЕРЖАНИЕ (0.15…0.55): размер растёт медленно, альфа держится;
##   • РАЗВЕИВАНИЕ (0.55…1.0): размер до конечного, альфа к нулю, вытягивание.
## Фазы сшиты smoothstep: на стыках ни скачков размера, ни скачков альфы.
## Ориентация — ЗАНОВО НА КАМЕРУ каждый кадр (облако живёт 3–4 с, камера успевает
## повернуться). Снос ветром и вытягивание по ветру: смещение — по мировому
## направлению ветра, вытягивание — по проекции ветра на плоскость билборда
## (правый край квада вытягивается вдоль ветра); сдвиг текстуры внутри квада —
## через INSTANCE_CUSTOM (см. DUST_SHADER_CODE).
## Смещение облака: base + vel * t * max_life * 0.6 + (0, rise * t, 0) + снос ветра.
## rise и vel — личные поля облака (у обычной пыли DUST_RISE и Vector3.ZERO, у
## столба взрыва — подъём выше и горизонтальный разлёт от центра).
func _push_dust_transforms() -> void:
	if _dust_multimesh == null:
		return
	var count := _dust.size()
	_dust_multimesh.visible_instance_count = count
	var wind := _wind_direction_xz()
	for index in range(count):
		var puff: Dictionary = _dust[index]
		var max_life := maxf(float(puff.get("max_life", DUST_LIFETIME)), 0.001)
		var t := clampf(1.0 - float(puff.get("life", 0.0)) / max_life, 0.0, 1.0)
		var scale := float(puff.get("scale", 1.0))
		var base: Vector3 = puff.get("pos", Vector3.ZERO)
		# Снос: молодая пыль почти стоит, старую несёт быстрее.
		var drift := _dust_drift_distance(t, max_life)
		var rise := float(puff.get("rise", DUST_RISE))
		var velocity: Vector3 = puff.get("vel", Vector3.ZERO)
		# Горизонтальный разлёт затухает: путь vel * t * max_life * 0.6.
		var spread := velocity * t * max_life * DUST_SPREAD_FACTOR
		var pos := base + spread + Vector3(wind.x * drift, rise * t, wind.y * drift)
		# Размер по фазам: рывок на вспухании, медленный набор, добор на развеивании.
		var size := lerpf(DUST_SIZE_START, DUST_SIZE_END, _dust_growth(t)) * scale
		# Альфа: до пика на вспухании, держится, затем плавно к нулю.
		var colour := COLOR_DUST
		colour.a = _dust_alpha(t)
		_dust_multimesh.set_instance_transform(
			index, _dust_transform(pos, size, wind, t))
		_dust_multimesh.set_instance_color(index, colour)
		# Сдвиг UV: облако «перетекает» по ветру внутри квада, к концу — на предел.
		var scroll := DUST_SCROLL_MAX * smoothstep(DUST_PUFF_END, 1.0, t)
		_dust_multimesh.set_instance_custom_data(
			index, Color(scroll, 0.0, 0.0, 0.0))


## Квад пыли, ПОВЁРНУТЫЙ К КАМЕРЕ СЕЙЧАС (не при рождении) и вытянутый по ветру:
## ось X (правый край) — проекция ветра на плоскость билборда, ось Y — вверх.
## Ветра нет (или он строго по оси взгляда) — обычный билборд без вытягивания.
func _dust_transform(point: Vector3, size: float, wind: Vector2,
		t: float) -> Transform3D:
	var basis := _billboard_basis(point)
	var stretch := lerpf(1.0, DUST_STRETCH_MAX, smoothstep(DUST_HOLD_END, 1.0, t))
	var wind_world := Vector3(wind.x, 0.0, wind.y)
	# В плоскость билборда: X — вправо в кадре, Y — вверх, Z — на камеру.
	var planar := Vector3(wind_world.dot(basis.x), wind_world.dot(basis.y), 0.0)
	if planar.length() < 0.001:
		return Transform3D(
			Basis(basis.x * size, basis.y * size, basis.z * size), point)
	# Вытягиваем квад ВДОЛЬ ветра (×stretch), поперёк растёт лишь √stretch: облако
	# вытягивается по ветру, но не превращается в узкую полосу.
	var along := planar.normalized()
	var across := Vector3(-along.y, along.x, 0.0)
	var side_scale := size * sqrt(stretch)
	var long_scale := size * stretch
	var x_axis := basis.x * (along.x * long_scale) + basis.y * (along.y * long_scale)
	var y_axis := basis.x * (across.x * side_scale) + basis.y * (across.y * side_scale)
	return Transform3D(Basis(x_axis, y_axis, basis.z * size), point)


## Доля роста размера облака к доле жизни t (0…1): ВСПУХАНИЕ — быстрый рывок,
## ДЕРЖАНИЕ — медленный набор, РАЗВЕИВАНИЕ — добор до конечного размера. Фазы
## сшиты smoothstep, на стыках значения совпадают — скачков нет.
func _dust_growth(t: float) -> float:
	if t < DUST_PUFF_END:
		return DUST_GROWTH_PUFF * smoothstep(0.0, DUST_PUFF_END, t)
	if t < DUST_HOLD_END:
		return lerpf(DUST_GROWTH_PUFF, DUST_GROWTH_HOLD,
			smoothstep(DUST_PUFF_END, DUST_HOLD_END, t))
	return lerpf(DUST_GROWTH_HOLD, 1.0, smoothstep(DUST_HOLD_END, 1.0, t))


## Плотность (альфа) облака к доле жизни t: подъём до пика на вспухании, держание,
## плавный спад до нуля на развеивании. Начало и конец — ровно 0.
func _dust_alpha(t: float) -> float:
	if t < DUST_PUFF_END:
		return DUST_ALPHA_START * smoothstep(0.0, DUST_PUFF_END, t)
	if t > DUST_HOLD_END:
		return DUST_ALPHA_START * (1.0 - smoothstep(DUST_HOLD_END, 1.0, t))
	return DUST_ALPHA_START


## Путь, который облако прошло по ветру к доле жизни t, м: интеграл от
## drift_speed = DUST_WIND_SPEED * smoothstep(DUST_PUFF_END, 1.0, t) (скорость
## растёт с возрастом — молодая пыль почти стоит). Аналитически:
## ∫smoothstep = (b − a) * (u³ − u⁴/2), u = доля внутри окна сглаживания.
func _dust_drift_distance(t: float, max_life: float) -> float:
	var a := DUST_PUFF_END
	var u := clampf((t - a) / (1.0 - a), 0.0, 1.0)
	return DUST_WIND_SPEED * max_life * (1.0 - a) * (u * u * u - 0.5 * u * u * u * u)


## Направление ветра ТЕКУЩЕЙ КАРТЫ в плоскости XZ (единичный Vector2, где x — мир
## X, y — мир Z), кэш на бой: читается ОДИН раз, не каждый кадр.
##
## Чтение вынесено в ОДНО общее место — MapMeta.wind_dir_xz_for_map(): оттуда же
## ветер берёт постоянная пыль (scripts/world/wind_dust.gd), поэтому снос облаков
## от промахов и поток пыли всегда смотрят в одну сторону. MapMeta сама находит
## карту (MapSelection.selected_map_dir, иначе первый каталог в res://maps) и
## читает поле wind_dir_deg; карты или поля нет — 55° (WIND_DIR_FALLBACK_DEG).
func _wind_direction_xz() -> Vector2:
	if _wind_loaded:
		return _wind_dir_xz
	_wind_loaded = true
	_wind_dir_xz = MapMeta.wind_dir_xz_for_map(MapSelection.selected_map_dir)
	return _wind_dir_xz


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
