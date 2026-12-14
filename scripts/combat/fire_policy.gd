class_name FirePolicy
extends RefCounted

## Режим огня отделения (переключатель на панели юнита, M2.5).
##
## Автор: «добавь на панель юнита кнопку-переключатель (выпадать вверх списком):
## огонь без приказа, ответный огонь, не стрелять».
## При «без приказа» и «ответный» ЦЕЛЬ выбирает ИИ отряда (будет в M3) —
## здесь режим только хранится и применяется как фильтр. При РУЧНОМ приказе
## цель задаёт игрок, режим не отменяет приказ.

enum Mode {
	## Открывать огонь по обнаруженному врагу без приказа (цель выбирает ИИ).
	FIRE_AT_WILL,
	## Отвечать, только если по отряду стреляли / его обнаружили.
	RETURN_FIRE,
	## Не стрелять вообще (приказ атаки тоже блокируется).
	HOLD_FIRE
}

const LABELS := {
	Mode.FIRE_AT_WILL: "Огонь без приказа",
	Mode.RETURN_FIRE: "Ответный огонь",
	Mode.HOLD_FIRE: "Не стрелять"
}

const ORDER: Array[Mode] = [Mode.FIRE_AT_WILL, Mode.RETURN_FIRE, Mode.HOLD_FIRE]


static func label(mode: Mode) -> String:
	return str(LABELS.get(mode, "—"))


## Можно ли открыть огонь в этом режиме.
## manual_order: true — стреляет по цели, назначенной игроком ПКМ.
static func allows_fire(mode: Mode, manual_order: bool) -> bool:
	if mode == Mode.HOLD_FIRE:
		return false
	if manual_order:
		# Ручной приказ действует и в «ответном» режиме: игрок прямо указал цель.
		return true
	# Автоматический огонь: только «без приказа». «Ответный» ждёт ответного события
	# (ИИ-реакция появится в M3, здесь режим — только разрешение).
	return mode == Mode.FIRE_AT_WILL


## Следующий режим по кругу (для кнопки).
static func next_mode(mode: Mode) -> Mode:
	var index := ORDER.find(mode)
	if index < 0:
		return ORDER[0]
	return ORDER[(index + 1) % ORDER.size()]
