extends Control
## Хелпер рамок: 4 угла по 2 ColorRect (8x2 и 2x8), цвет #66ff99.
## Уголки top_level, поэтому Container их не перекладывает; позиция обновляется
## по NOTIFICATION_RESIZED / NOTIFICATION_TRANSFORM_CHANGED.

const CORNER_COLOR := Color(0.4, 1.0, 0.6, 1.0) # #66ff99
const BAR_THICK := 2.0
const BAR_LENGTH := 8.0
const CORNER_NAMES := ["_br_tl", "_br_tr", "_br_bl", "_br_br"]

var _bars: Dictionary = {}


func _ready() -> void:
	setup_corners()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_TRANSFORM_CHANGED:
		_layout_corners()


func setup_corners() -> void:
	set_notify_transform(true)
	if _bars.is_empty():
		for corner_name in CORNER_NAMES:
			_bars[corner_name] = _create_bar(corner_name, Vector2(BAR_LENGTH, BAR_THICK))
			_bars[corner_name + "_v"] = _create_bar(corner_name + "_v", Vector2(BAR_THICK, BAR_LENGTH))
	_layout_corners()


func _create_bar(bar_name: String, bar_size: Vector2) -> ColorRect:
	var existing := get_node_or_null(bar_name) as ColorRect
	if existing != null:
		existing.size = bar_size
		return existing
	var rect := ColorRect.new()
	rect.name = bar_name
	rect.color = CORNER_COLOR
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.size = bar_size
	rect.top_level = true
	add_child(rect)
	return rect


## Скрыть/показать уголки целиком. Нужно экранам с полноэкранным оверлеем:
## полоски — ColorRect с top_level, поэтому рисуются поверх непрозрачного фона
## оверлея, и на время показа оверлея их приходится прятать.
func set_corners_visible(show_corners: bool) -> void:
	for bar_name in _bars:
		var rect: ColorRect = _bars[bar_name]
		if rect != null and is_instance_valid(rect):
			rect.visible = show_corners


func _layout_corners() -> void:
	if _bars.is_empty():
		return
	var rect := get_global_rect()
	var left := rect.position.x
	var top := rect.position.y
	var right := rect.position.x + rect.size.x
	var bottom := rect.position.y + rect.size.y
	_place("_br_tl", Vector2(left, top))
	_place("_br_tl_v", Vector2(left, top))
	_place("_br_tr", Vector2(right - BAR_LENGTH, top))
	_place("_br_tr_v", Vector2(right - BAR_THICK, top))
	_place("_br_bl", Vector2(left, bottom - BAR_THICK))
	_place("_br_bl_v", Vector2(left, bottom - BAR_LENGTH))
	_place("_br_br", Vector2(right - BAR_LENGTH, bottom - BAR_THICK))
	_place("_br_br_v", Vector2(right - BAR_THICK, bottom - BAR_LENGTH))


func _place(bar_name: String, bar_pos: Vector2) -> void:
	var rect: ColorRect = _bars.get(bar_name)
	if rect != null:
		rect.position = bar_pos
