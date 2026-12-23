extends Control
## A14 — экран «Покраска армии» v1: 3D-вьювер бойца в терминальном каркасе.
## Покраски пока нет: только просмотр (вращение/масштаб/сброс) и выход.
## Полноэкранный оверлей поверх меню — embedded = false (по умолчанию).
## embedded = true — вставлен как панель в экран «Армии» (roster_setup.gd):
## без полноэкранного затемнения и сканов, без НАЗАД и Esc, с обрезкой по
## собственному прямоугольнику (anchors рамки уже относительно родителя).
##
## Юнит-1: вместо рига солдата — ЗАГЛУШКА-БОКС 0.6×1.75×0.45 (тот же размер,
## что у бойцов в бою), пивот как у прежнего рига — ступни на y=0. Цвет бокса
## задаётся схемой покраски: set_paint_color() меняет albedo материала (раньше
## так же менялся цвет рига). Пока схем покраски в UI нет — цвет по умолчанию
## берётся из данных отряда (accent_color в карточке отряда, один отряд = один файл).
##
## Управление:
##   ЛМБ-драг по вьюверу — yaw (без ограничений) + pitch (кламп [-10°, +40°]);
##   колесо — дистанция [1.2, 4.0] м; R — сброс (yaw 0, pitch 10°, dist 2.2);
##   Esc / НАЗАД — закрыть экран (нода освобождается, инстанс вьюпорта тоже).
## Курсор захватывается только на время драга; инерции нет.
##
## embedded = true — вьювер встроен в экран «Армии» (roster_setup.gd) как
## дочерний узел панели: НАЗАД скрыта, нет полноэкранного затемнения и
## скан-линий (перекрыли бы соседние панели), Esc не закрывает экран, а
## освобождается вьювер вместе с родителем.
##
## Вьювер: SubViewport = 50% размера экрана, update_mode = WHEN_VISIBLE,
## собственный мир; бокс-заглушка в origin, пивот y=0.95;
## свет нейтральный белый: DirectionalLight3D 1.0 + OmniLight3D 0.3,
## фон плоский #0a0f0a, без пост-обработки/грейдинга.

const YAW_SENSITIVITY := 0.005      # rad на пиксель
const PITCH_SENSITIVITY := 0.004    # rad на пиксель
const PITCH_MIN := deg_to_rad(-10.0)
const PITCH_MAX := deg_to_rad(40.0)
const DIST_MIN := 1.2
const DIST_MAX := 4.0
const DIST_STEP := 0.2
const DIST_DEFAULT := 2.2
const PITCH_DEFAULT := deg_to_rad(10.0)
## Схема покраски по умолчанию: цвет отряда из данных (не выдумываем палитру).
const SQUAD_DEF_ID := "squad_nsr_rifle"
const FALLBACK_PAINT_COLOR := Color(0.36, 0.42, 0.28, 1.0)

## Встроенный режим (экран «Армии»): ставится вызывающим ДО add_child.
var embedded: bool = false

@onready var viewport_container: SubViewportContainer = %ViewportContainer
@onready var viewer: SubViewport = %Viewport
@onready var pivot: Node3D = %Pivot
@onready var soldier_box: MeshInstance3D = %SoldierBox
@onready var camera: Camera3D = %Camera
@onready var back_button: Button = %BackButton

var _yaw := 0.0
var _pitch := PITCH_DEFAULT
var _distance := DIST_DEFAULT
var _dragging := false
var _focus_before: Control = null
## Текущий цвет заглушки (схема покраски).
var _paint_color: Color = FALLBACK_PAINT_COLOR


func _ready() -> void:
	UISkin.decorate(self)
	if embedded:
		# Как панель: без полноэкранных якорей, не перехватывает мышь мимо детей.
		set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_FILL
		mouse_filter = Control.MOUSE_FILTER_PASS
		var dim := get_node_or_null("Dim")
		if dim != null:
			dim.visible = false
		back_button.visible = false
		clip_contents = true
		# Дочерние узлы с полноэкранными якорями оставляем растянутыми,
		# но клики сквозь них не ловим: мышь нужна только вьюпорту.
		for child in get_children():
			var control := child as Control
			if control == null or control == viewport_container:
				continue
			if control.anchor_right == 1.0 and control.anchor_bottom == 1.0:
				control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				control.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# У вьюпорта мышь нужна для вращения.
		viewport_container.mouse_filter = Control.MOUSE_FILTER_STOP
	else:
		UISkin.add_scanlines(self)
		# Сканлайны — над фоном, но ПОД вьювером/текстом: additive-зелёные линии
		# не должны подкрашивать 3D-картинку (честный цвет атласа во вьюере).
		var scanlines := get_node_or_null("Scanlines")
		if scanlines != null:
			move_child(scanlines, 1)
		back_button.pressed.connect(_close)
		_focus_before = get_viewport().gui_get_focus_owner()
		if _focus_before != null and not _focus_before.is_inside_tree():
			_focus_before = null
		back_button.grab_focus()
	# Юнит-1: цвет заглушки = схема покраски (пока одна — accent_color отряда).
	_paint_color = _default_paint_color()
	set_paint_color(_paint_color)
	# Контейнер 50% экрана по центру; вьюпорт = размер контейнера, поэтому
	# аспект вьювера = аспекту экрана. stretch=false: при stretch=true
	# SubViewportContainer принудительно ставит UPDATE_ALWAYS, а нужен WHEN_VISIBLE.
	_reset_view()
	# SubViewportContainer (stretch=true) на первом кадре сам ставит вьюпорту
	# UPDATE_ALWAYS — возвращаем WHEN_VISIBLE после его инициализации.
	_enforce_when_visible.call_deferred()


## Юнит-1: СХЕМА ПОКРАСКИ. Перекрашивает заглушку-бокс (раньше так же менялся
## цвет рига). Вызывается при входе и доступна извне для будущих схем.
func set_paint_color(color: Color) -> void:
	_paint_color = Color(color.r, color.g, color.b, 1.0)
	if soldier_box == null or soldier_box.material_override == null:
		return
	var material := soldier_box.material_override as StandardMaterial3D
	if material != null:
		material.albedo_color = _paint_color


## Цвет схемы по умолчанию — accent_color отряда из карточки отряда
## (DataLoader.load_squads читает папку: один отряд = один файл).
## Данных нет — нейтральный цвет заглушки (палитру не выдумываем).
func _default_paint_color() -> Color:
	var definition: Dictionary = DataLoader.load_squads().get(SQUAD_DEF_ID, {})
	var raw: Variant = definition.get("accent_color", [])
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() < 3:
		return FALLBACK_PAINT_COLOR
	var list: Array = raw
	return Color(float(list[0]), float(list[1]), float(list[2]), 1.0)


func _exit_tree() -> void:
	if _dragging or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_dragging = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if _dragging:
			_dragging = false
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Вьюпорт рендерится только когда видим (WHEN_VISIBLE); при закрытии экрана
## вьюпорт освобождается вместе с нодой. Контейнер 50% экрана по центру,
## stretch=true масштабирует вьюпорт под контейнер с сохранением аспекта.
func _enforce_when_visible() -> void:
	await get_tree().process_frame
	if is_inside_tree() and viewer != null:
		viewer.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.pressed and not event.echo:
			# Встроенный режим: не перехватывать клавиши, пока фокус в поле ввода
			# (иначе R/сброс съедает буквы имени ростера в экране «Армии»).
			if embedded and get_viewport().gui_get_focus_owner() is LineEdit:
				return
			if event.keycode == KEY_R or event.physical_keycode == KEY_R:
				get_viewport().set_input_as_handled()
				_reset_view()
			elif event.is_action_pressed("ui_cancel") and not embedded:
				get_viewport().set_input_as_handled()
				_close()
		return
	if event is InputEventMouseButton:
		_on_mouse_button(event)
		return
	if event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		_yaw -= motion.relative.x * YAW_SENSITIVITY
		_pitch = clampf(_pitch - motion.relative.y * PITCH_SENSITIVITY, PITCH_MIN, PITCH_MAX)
		_apply_view()
		get_viewport().set_input_as_handled()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _dragging \
						and viewport_container.get_global_rect().has_point(event.position):
					_dragging = true
					Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
					get_viewport().set_input_as_handled()
			elif _dragging:
				_dragging = false
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed and _wheel_owns(event):
				_distance = clampf(_distance - DIST_STEP, DIST_MIN, DIST_MAX)
				_apply_view()
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed and _wheel_owns(event):
				_distance = clampf(_distance + DIST_STEP, DIST_MIN, DIST_MAX)
				_apply_view()
				get_viewport().set_input_as_handled()


## Встроенный вьювер не должен перехватывать колесо над соседними панелями
## (список ростеров); полноэкранный режим — как раньше.
func _wheel_owns(event: InputEventMouseButton) -> bool:
	if not embedded:
		return true
	return viewport_container.get_global_rect().has_point(event.position)


## yaw — поворот солдата (pivot.rotation.y), pitch — возвышение камеры на рычаге
## от пивота; камера всегда смотрит на пивот.
func _apply_view() -> void:
	pivot.rotation.y = _yaw
	camera.position = pivot.position \
		+ Vector3(0.0, sin(_pitch), -cos(_pitch)) * _distance
	camera.look_at(pivot.position, Vector3.UP)


func _reset_view() -> void:
	_yaw = 0.0
	_pitch = PITCH_DEFAULT
	_distance = DIST_DEFAULT
	_apply_view()


func _close() -> void:
	if _dragging:
		_dragging = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if _focus_before != null and is_instance_valid(_focus_before) \
			and _focus_before.is_inside_tree():
		_focus_before.grab_focus()
	queue_free()
