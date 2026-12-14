class_name DebugHUD
extends CanvasLayer

## Счётчик FPS / frame-time и подсказка по управлению.
## TESTS.md: «Счётчик FPS/frame-time всегда в тест-режиме».
## GPU-ms через GDScript недоступен — GPU смотреть в Debugger → Profiler редактора.

@export var update_interval: float = 0.25
@export var text_color: Color = Color(0.93, 0.96, 0.86)
@export var accent_color: Color = Color(0.72, 0.95, 0.55)
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.85)
@export_multiline var help_text: String = """Управление (M1)
WASD — панорама (Shift ×3)   СКМ + мышь — вращение   колесо — zoom
ЛКМ — рамка / клик по кругу или стрелке отряда   ПКМ — приказ (обход препятствий)
F — СТОП (сброс приказов)   F4 — алгоритм стрельбы
F3 — debug-сетка   F2 — LOS отряда   F1 — скрыть подсказку"""

var _fps_label: Label
var _status_label: Label
var _help_label: Label
var _elapsed: float = 0.0


func _ready() -> void:
	_fps_label = _create_label(18, text_color)
	_fps_label.position = Vector2(14.0, 10.0)

	_status_label = _create_label(15, accent_color)
	_status_label.position = Vector2(14.0, 38.0)

	# Подсказка — справа внизу, чтобы не наезжать на панель отряда (SquadPanel, слева внизу).
	_help_label = _create_label(14, text_color)
	_help_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_help_label.offset_left = -720.0
	_help_label.offset_right = -14.0
	# INF-1: подсказка поднята над нижней панелью отряда (206 px).
	_help_label.offset_top = -110.0 - 206.0
	_help_label.offset_bottom = -14.0 - 206.0
	_help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_help_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.text = help_text

	_update_fps()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < update_interval:
		return
	_elapsed = 0.0
	_update_fps()


## Строка состояния (например, вкл/выкл debug-сетки). Свободный текст.
func set_status(text: String) -> void:
	if _status_label == null:
		return
	_status_label.text = text


func toggle_help() -> void:
	if _help_label == null:
		return
	_help_label.visible = not _help_label.visible


func _update_fps() -> void:
	if _fps_label == null:
		return
	var fps := Engine.get_frames_per_second()
	var frame_ms := 1000.0 / maxf(float(fps), 1.0)
	var process_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_fps_label.text = "FPS %d | frame %.2f ms | proc %.2f ms | phys %.2f ms | draw calls %d" % [
		fps, frame_ms, process_ms, physics_ms, draw_calls
	]


func _create_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", outline_color)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
	return label
