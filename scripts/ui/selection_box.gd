class_name SelectionBox
extends Control

## Рамка выделения (drag-ЛКМ). Живёт в собственном CanvasLayer контроллера выделения.

@export var fill_color: Color = Color(0.55, 0.86, 0.45, 0.14)
@export var border_color: Color = Color(0.75, 0.96, 0.55, 0.9)
@export var border_width: float = 1.5

var _rect: Rect2 = Rect2()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func show_box(from: Vector2, to: Vector2) -> void:
	_rect = Rect2(from, Vector2.ZERO).expand(to).abs()
	visible = true
	queue_redraw()


func hide_box() -> void:
	_rect = Rect2()
	visible = false
	queue_redraw()


func _draw() -> void:
	if _rect.size.x < 1.0 or _rect.size.y < 1.0:
		return
	draw_rect(_rect, fill_color, true)
	draw_rect(_rect, border_color, false, border_width)
