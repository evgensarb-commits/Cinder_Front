extends SceneTree
## UI-5 — headless-самопроверка страховки рамки выделения (drag-ЛКМ).
##
## БАГ: зелёная рамка «висела», если событие «отпущена ЛКМ» не доходило до
## ReinforcementController.handle_input(): его съедала панель HUD или оверлей
## журнала/паузы (MOUSE_FILTER_STOP), а при потере фокуса окна (Alt+Tab) оно не
## приходило вовсе. Страховка в _process() сверяется с ФАКТИЧЕСКИМ состоянием
## кнопки (Input.is_mouse_button_pressed) и закрывает тягу сама.
##
## В отличие от _tmp_check_fire.gd этот тест ГРУЗИТ сцену боя battle.tscn: нужен
## живой узел "Reinforcements" (ReinforcementController, создаётся в battle.gd
## в _setup_reinforcements). События подаются напрямую в ctrl.handle_input() —
## GUI-слой обходится, как и требует проверка «событие потеряно».
##
## Критерии:
##   A. InputEventMouseButton (ЛКМ, pressed) → _pressing == true; дальше 3 кадра
##      БЕЗ отпускания → _pressing == false и _dragging == false.
##   B. Нажатие + InputEventMouseMotion дальше порога DRAG_THRESHOLD → _dragging
##      == true и рамка маркеров активна (_markers._selection_active); дальше
##      3 кадра без отпускания → тяга и рамка сняты.
##
## В headless физическая мышь не зажата, поэтому страховка обязана сработать за
## 1–3 кадра. Итог — одна строка CHECK_DRAG=PASS или CHECK_DRAG=FAIL: <причина>.
##
## ВАЖНО про типы: ссылки на класс ReinforcementController (типизированные
## параметры) в -s режиме тянут за собой battle_hud.gd на ЭТАПЕ КОМПИЛЯЦИИ —
## до регистрации автолоада Settings, и скрипт не собирается. Поэтому сцена
## грузится в рантайме, а узел контроллера берётся нетипизированным Node.

const BATTLE_SCENE := "res://scenes/battle/battle.tscn"
## Кадров ожидания страховки: штатно хватает одного, 3 — запас.
const WAIT_FRAMES := 3
## Смещение мыши в тесте B, px. Больше DRAG_THRESHOLD (6) с запасом.
const DRAG_OFFSET := Vector2(80.0, 60.0)

var _fails: Array = []
var _notes: Array = []


func _initialize() -> void:
	var scene: PackedScene = load(BATTLE_SCENE)
	if scene == null:
		_finish("сцена %s не загружена" % BATTLE_SCENE)
		return
	var battle: Node = scene.instantiate()
	if battle == null:
		_finish("сцена %s не инстанцирована" % BATTLE_SCENE)
		return
	root.add_child(battle)
	# Кадры на _ready боя, setup контроллера и первый _process.
	for _i in range(4):
		await process_frame

	# Контроллер — ПРЯМОЙ child узла боя (в _squads_root лежит одноимённый
	# узел-контейнер отрядов внутри WorldViewport, поэтому берём путь, не поиск).
	var ctrl: Node = battle.get_node_or_null("Reinforcements")
	if ctrl == null:
		_finish("узел 'Reinforcements' не найден в %s" % BATTLE_SCENE)
		return
	if ctrl.get_script() == null \
			or String(ctrl.get_script().resource_path) != "res://scripts/battle/reinforcement_controller.gd":
		_finish("узел 'Reinforcements' — не ReinforcementController (%s)" % ctrl.get_class())
		return
	_notes.append("контроллер найден: %s (process_mode=%d)" % [ctrl.name, ctrl.process_mode])

	await _test_a(ctrl)
	await _test_b(ctrl)
	_finish()


# ==========================================================================
# A. НАЖАТИЕ БЕЗ ОТПУСКАНИЯ — СТРАХОВКА ЗАКРЫВАЕТ ТЯГУ САМА
# ==========================================================================

func _test_a(ctrl: Node) -> void:
	var center := _center()
	_press(ctrl, center)
	if not ctrl._pressing:
		_fail("A: после нажатия ЛКМ _pressing=false — нажатие не принято")
		return
	_notes.append("A: нажатие принято (_pressing=true), отпускание НЕ подаём")
	for _i in range(WAIT_FRAMES):
		await process_frame
	if ctrl._pressing:
		_fail("A: _pressing=true через %d кадра без отпускания — тяга висит" % WAIT_FRAMES)
	if ctrl._dragging:
		_fail("A: _dragging=true через %d кадра без отпускания" % WAIT_FRAMES)
	if not ctrl._pressing and not ctrl._dragging:
		_notes.append("A: страховка сработала — _pressing=false, _dragging=false")


# ==========================================================================
# B. ТЯГА БОЛЬШЕ ПОРОГА — СТРАХОВКА СНИМАЕТ И РАМКУ МАРКЕРОВ
# ==========================================================================

func _test_b(ctrl: Node) -> void:
	var center := _center()
	_press(ctrl, center)
	if not ctrl._pressing:
		_fail("B: после нажатия ЛКМ _pressing=false — нажатие не принято")
		return
	var motion := InputEventMouseMotion.new()
	motion.position = center + DRAG_OFFSET
	motion.relative = DRAG_OFFSET
	ctrl.handle_input(motion)
	if not ctrl._dragging:
		_fail("B: движение на %s px не включило рамку (_dragging=false)" % str(DRAG_OFFSET))
		return
	if ctrl._markers == null:
		_fail("B: узел маркеров не создан (_markers=null)")
		return
	if not ctrl._markers._selection_active:
		_fail("B: _dragging=true, но рамка маркеров не активна (_selection_active=false)")
		return
	_notes.append("B: тяга включена (_dragging=true, рамка маркеров активна), отпускание НЕ подаём")
	for _i in range(WAIT_FRAMES):
		await process_frame
	if ctrl._dragging:
		_fail("B: _dragging=true через %d кадра без отпускания — рамка висит" % WAIT_FRAMES)
	if ctrl._markers._selection_active:
		_fail("B: рамка маркеров активна через %d кадра без отпускания" % WAIT_FRAMES)
	if not ctrl._dragging and not ctrl._markers._selection_active:
		_notes.append("B: страховка сработала — тяга и рамка маркеров сняты")


# ==========================================================================
# ВСПОМОГАТЕЛЬНОЕ
# ==========================================================================

## Центр экрана в canvas-единицах HUD: там нет панелей HUD (нижняя полоса,
## миникарта и кнопки — по краям), поэтому событие не перехватил бы GUI.
func _center() -> Vector2:
	var vp := Vector2(root.get_visible_rect().size)
	if vp.x < 16.0 or vp.y < 16.0:
		vp = Vector2(1280.0, 720.0)
	return vp * 0.5


## Подать нажатие ЛКМ в точке pos напрямую в контроллер (как это делает
## BattleHUD._unhandled_input в игре).
func _press(ctrl: Node, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	ctrl.handle_input(mb)


func _fail(message: String) -> void:
	_fails.append(message)


func _finish(reason: String = "") -> void:
	if reason != "":
		_fails.append(reason)
	for note in _notes:
		print("DRAG_NOTE ", note)
	print("DRAG_NOTE физическая ЛКМ зажата в headless: %s" % str(
		Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)))
	if _fails.is_empty():
		print("CHECK_DRAG=PASS")
	else:
		print("CHECK_DRAG=FAIL: ", " | ".join(_fails))
	quit(1 if not _fails.is_empty() else 0)
