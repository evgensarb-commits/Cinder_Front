class_name ScreenAnim
extends RefCounted
## Открытие экрана из точки в центре (масштаб 0.02 → 1, прозрачность 0 → 1).
static func open(ctrl: Control) -> void:
	if ctrl == null:
		return
	ctrl.pivot_offset = ctrl.size * 0.5
	ctrl.scale = Vector2(0.02, 0.02)
	ctrl.modulate.a = 0.0
	var t: Tween = ctrl.create_tween()
	t.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(ctrl, "scale", Vector2.ONE, 0.35)
	t.parallel().tween_property(ctrl, "modulate:a", 1.0, 0.25)


## Закрытие экрана в точку в центре; в конце вызывается on_done.
static func close(ctrl: Control, on_done: Callable) -> void:
	if ctrl == null:
		return
	ctrl.pivot_offset = ctrl.size * 0.5
	var t: Tween = ctrl.create_tween()
	t.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t.tween_property(ctrl, "scale", Vector2(0.02, 0.02), 0.2)
	t.parallel().tween_property(ctrl, "modulate:a", 0.0, 0.2)
	t.tween_callback(on_done)
