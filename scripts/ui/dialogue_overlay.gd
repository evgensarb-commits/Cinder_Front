class_name DialogueOverlay
extends CanvasLayer
## Интерфейс диалога в стиле визуальной новеллы (RTS, Godot 4.x).
##
## Одна система: показ реплик диалога поверх боя. Живёт как ОДИН узел, который
## создаёт BattleHUD; open()/close() переиспользуют его, узлы не плодятся.
##
## Слой 20 (выше HUD 10) и PROCESS_MODE_ALWAYS — оверлей работает при паузе.
## Спрайт персонажа — у левого края, низ привязан к низу экрана; окно текста —
## четверть высоты экрана и 72% ширины, прижато к ПРАВОМУ краю. Спрайт добавлен
## ПЕРВЫМ ребёнком _root и потому рисуется ПОД окном: Ника не перекрывает текст.
## Планы: "full" (дефолт: вся картинка, высота 85% экрана), "uncut" (эмоции из
## UNCUT_EMOTIONS — вся картинка целиком, видимая высота WAIST_H_RATIO экрана)
## и "closeup" (масштаб x2, голова/грудь в кадре). Обрезки картинки сверху нет
## ни в одном плане: картинка всегда показывается целиком.
##
## Порядок отрисовки (снизу вверх): dim-слой (затемняет бой и HUD 10),
## спрайт персонажа, окно текста.
##
## Показ реплик: обычная реплика стирает окно и печатается по буквам; реплика с
## "append": true НАКАПЛИВАЕТСЯ (текст окна = накопленное + перевод строки + новая
## четверть, печатается только новая часть); реплика без append сбрасывает накопление.
## Окно между четвертями НЕ очищается: каждая новая четверть ложится строкой НИЖЕ
## уже показанных, старые строки остаются на месте (это сдвиг на строку вниз, а не
## новый слайд). Строка шире окна переносится автопереносом окна (autowrap_mode).
##
## Затемнение: ColorRect на весь экран с шейдером dialogue_dim.gdshader; amount
## плавно идёт к 0/1 за DIM_FADE_SECONDS (~0.25 с) и доезжает до 0 уже после
## close() — окно и спрайт при этом скрываются сразу.
##
## Голограмма: на спрайте свой ShaderMaterial (hologram_sprite.gdshader) —
## скан-линии по UV текстуры, редкие срывы (только сдвиг строк, без волнового
## искажения), зелёный holo-оттенок и мерцание. Материал создаётся один раз в
## _build(); смена эмоции/плана меняет только texture спрайта.
##
## Ввод: ЛКМ по экрану / Space / Enter — недопечатанную реплику дописать
## мгновенно, допечатанную — сменить на следующую; после последней реплики
## нажатие ЗАКРЫВАЕТ диалог. Esc не перехватываем: пауза/меню вне этой системы.
## Клавиша J здесь не обрабатывается (HUD при открытом диалоге её игнорирует).
##
## ЛКМ приходит в _gui_input корневого Control (MOUSE_FILTER_STOP съедает клик
## в GUI-фазе раньше, чем он дойдёт до _unhandled_input); клавиши — в _input
## (и тем же разбором в _unhandled_input). Esc в обоих случаях пропускается.
##
## Пауза: при открытии запоминаем get_tree().paused и ставим true, при закрытии
## возвращаем прежнее состояние.
##
## Ошибки данных (нет файла, нет текста/speaker/эмоции, битый JSON) —
## push_warning и тихий отказ от открытия, без краша.
##
## Числа геометрии — в базовых единицах 720p: при canvas_items-растяжении
## единица = высота_экрана/720, поэтому 20 pt на 720p остаются 20 px на экране.

const LAYER := 20
const BASE_HEIGHT := 720.0

## Печать по буквам: структурная константа (не баланс).
const CHARS_PER_SECOND := 40.0
## Пульс указателя «дальше» (рад/с по времени _process).
const PULSE_SPEED := 5.0

## Спрайт 832x1248 (2:3), план full — высота 85% экрана.
const IMG_ASPECT := 832.0 / 1248.0
const FULL_HEIGHT_RATIO := 0.85
const CLOSEUP_SCALE := 2.0
## Верх головы в кадре крупного плана — ~13% высоты экрана.
const CLOSEUP_HEAD_TOP_RATIO := 0.13
## Верх головы в самой картинке (alpha-бокс 832x1248: первая строка контента).
const HEAD_TOP_IMG_RATIO := 22.0 / 1248.0

## План uncut (эмоции из UNCUT_EMOTIONS): вся картинка целиком без обрезки,
## видимая высота — WAIST_H_RATIO экрана, низ видимой части стоит на нижнем
## краю экрана. Масштаб задан видимой высотой (картинки 832x1248, 2:3).
const WAIST_H_RATIO := 0.92
## Эмоции, чья картинка нарисована «по бёдра» (по пояс): показывается целиком,
## без обрезки, видимой высотой WAIST_H_RATIO экрана. Все они стоят ровно на
## одном месте — их геометрия считается одной веткой _layout().
## legcut_excited здесь обязателен: без него эмоция падала в план full (0.85) и
## выглядела мельче остальных legcut-картинок при том же холсте 832x1248.
## Структурная константа интерфейса (не контент: пути — в data/).
const UNCUT_EMOTIONS := {
	"singing": true,
	"legcut_happy": true,
	"legcut_neutral": true,
	"legcut_excited": true,
}

## Окно текста — четверть высоты экрана, 72% ширины, прижато к правому краю,
## поля ~16 px (база 720p). Внутренние отступы пересчитаны под новый размер.
const BOX_H_RATIO := 0.25
const BOX_W_RATIO := 0.72
const MARGIN_BASE := 16.0
const BOX_PAD_BASE := 14.0
const NAME_H_BASE := 26.0
const NAME_GAP_BASE := 4.0
## Кегль имени на 2 pt больше кегля реплики.
const TEXT_SIZE_BASE := 20
const NAME_SIZE_BASE := 22
## Строка песни — курсив с отступом слева.
const SONG_INDENT_BASE := 24.0
const INDICATOR_SIZE_BASE := 12.0

const PLAN_FULL := "full"
const PLAN_UNCUT := "uncut"
const PLAN_CLOSEUP := "closeup"

const FONT_PATH := "res://assets/fonts/terminus.ttf"
const FONT_ITALIC_PATH := "res://assets/fonts/terminus_italic.ttf"
const CHARACTER_DIR := "res://data/dialogues/characters"
## Шейдер затемнения боя и HUD (правка 2): лежит ниже окна и спрайта.
const DIM_SHADER_PATH := "res://assets/shaders/dialogue_dim.gdshader"
## Полный переход затемнения amount 0 -> 1 (0.25 с).
const DIM_FADE_SECONDS := 0.25
## Шейдер голограммы (правка 3): локально на спрайте персонажа, поверх окна.
const HOLO_SHADER_PATH := "res://assets/shaders/hologram_sprite.gdshader"

## Палитра HUD (scripts/ui/battle_hud.gd): новых цветов нет.
const PAL_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)   # #35ff6f
const PAL_TEXT := Color(0.8, 1.0, 0.866667, 1.0)        # #ccffdd

var _root: Control = null
## Dim-слой: ColorRect на весь экран, отдельный ребёнок CanvasLayer (не _root),
## добавлен ПЕРВЫМ — ниже окна и спрайта и живёт дольше _root при закрытии.
var _dim_rect: ColorRect = null
var _dim_material: ShaderMaterial = null
var _sprite: TextureRect = null
## Материал голограммы спрайта: один на узел, texture меняется без пересоздания.
var _holo_material: ShaderMaterial = null
var _box: BoxFrame = null
var _name_label: Label = null
var _text: RichTextLabel = null
var _indicator: NextIndicator = null

var _font: Font = null
var _font_italic: Font = null

var _open := false
var _typing := false
var _index := 0
var _lines: Array[Dictionary] = []
## Карточки персонажей: id -> словарь (кэш на время жизни узла, файлы не меняются).
var _cards: Dictionary = {}

var _paused_before := false
var _reveal := 0.0
var _total_chars := 0
var _pulse := 0.0
## Текущая реплика — строка песни (курсив + отступ слева).
var _song := false
## Накопленный текст окна: реплики с append дописываются к нему С НОВОЙ СТРОКИ
## ("\n") — окно не очищается, старая часть остаётся выше, печать идёт только по
## новой строке. Реплика без append сбрасывает его в "" (обычный показ).
var _accumulated := ""
## Текущая реплика — append: только её завершение обновляет _accumulated
## (обычная реплика после допечатки накопление не создаёт).
var _appending := false
var _text_indent := 0.0
var _plan := PLAN_FULL
## Единица масштаба: высота экрана / 720 (базовые единицы 720p).
var _unit := 1.0
## Затемнение: текущая амплитуда, цель (0/1) и время анимации для шейдера.
var _dim_amount := 0.0
var _dim_target := 0.0
var _dim_time := 0.0
## Время голограммы: копится, пока диалог открыт (при закрытии не сбрасывается).
var _holo_time := 0.0
## Оверлей уже закрыт, а dim-слой ещё дотухает (окно/спрайт уже скрыты).
var _dim_fading := false


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = load(FONT_PATH) as Font
	if ResourceLoader.exists(FONT_ITALIC_PATH):
		_font_italic = load(FONT_ITALIC_PATH) as Font
	_build()
	_layout()
	get_viewport().size_changed.connect(_layout)


# ============================================================================
# ВНЕШНИЙ API
# ============================================================================

## Открыть диалог по пути к JSON-массиву реплик. Повторный вызов при уже
## открытом диалоге — no-op. Ошибки данных: push_warning и тихий отказ.
func open(dialogue_path: String) -> void:
	if _open:
		return
	var lines := _parse_dialogue(dialogue_path)
	if lines.is_empty():
		return
	_lines = lines
	_index = 0
	_paused_before = get_tree().paused
	get_tree().paused = true
	_open = true
	_dim_target = 1.0
	# Повторное open() во время затухания: dim снова набирает силу.
	_dim_fading = false
	_root.visible = true
	_show_line(0)


func is_open() -> bool:
	return _open


## Закрыть диалог и вернуть прежнее состояние паузы. Окно/спрайт/ввод гасятся
## сразу, dim-слой дотухает свои ~0.25 с в _process (узлы остаются, пока
## amount не дойдёт до 0). Повторный open() во время затухания снова открывает
## оверлей: _dim_target = 1, _dim_fading сбрасывается.
func close() -> void:
	if not _open:
		return
	_open = false
	_typing = false
	_indicator.visible = false
	_root.visible = false
	_dim_target = 0.0
	_dim_fading = true
	if is_inside_tree():
		get_tree().paused = _paused_before


# ============================================================================
# ПОСТРОЕНИЕ (кодом; PNG только для спрайта персонажа)
# ============================================================================

func _build() -> void:
	# Dim-слой: добавлен ПЕРВЫМ ребёнком CanvasLayer — ниже окна и спрайта, но
	# НЕ внутри _root: close() прячет _root сразу, а dim должен дотухать сам.
	_dim_rect = ColorRect.new()
	_dim_rect.name = "Dim"
	_dim_rect.color = Color(1.0, 1.0, 1.0, 1.0)
	_dim_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dim_shader := load(DIM_SHADER_PATH) as Shader
	if dim_shader != null:
		_dim_material = ShaderMaterial.new()
		_dim_material.shader = dim_shader
		_dim_material.set_shader_parameter("amount", _dim_amount)
		_dim_material.set_shader_parameter("time", _dim_time)
		_dim_rect.material = _dim_material
	else:
		push_warning("[VN] нет шейдера затемнения: %s" % DIM_SHADER_PATH)
	_dim_rect.visible = false
	add_child(_dim_rect)
	_dim_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_root = Control.new()
	_root.name = "DialogueRoot"
	# STOP: клики по оверлею не проваливаются в бой (и не снимают выделение).
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	_root.gui_input.connect(_on_root_gui_input)
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Спрайт персонажа: добавлен ПЕРВЫМ ребёнком _root — Ника рисуется ПОД окном
	# текста (порядок отрисовки: dim -> спрайт -> окно), чтобы имя, реплика и
	# указатель «дальше» всегда читались поверх неё.
	_sprite = TextureRect.new()
	_sprite.name = "Character"
	_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# Голограмма: один материал на спрайт; смена эмоции/плана меняет только
	# _sprite.texture, материал при этом остаётся на месте.
	var holo_shader := load(HOLO_SHADER_PATH) as Shader
	if holo_shader != null:
		_holo_material = ShaderMaterial.new()
		_holo_material.shader = holo_shader
		_holo_material.set_shader_parameter("time", _holo_time)
		_sprite.material = _holo_material
	else:
		push_warning("[VN] нет шейдера голограммы: %s" % HOLO_SHADER_PATH)
	_root.add_child(_sprite)

	# Окно текста: выше dim-слоя и выше спрайта (добавлено после _sprite).
	_box = BoxFrame.new()
	_box.name = "TextBox"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_box)
	# Скан-линии ПОД текстом: add_scanlines() добавляет ColorRect последним
	# ребёнком, поэтому вызываем его до создания подписей и текста.
	UISkin.add_scanlines(_box)

	_name_label = Label.new()
	_name_label.name = "SpeakerName"
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_label.clip_text = true
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.add_theme_color_override("font_color", PAL_MAIN)
	if _font != null:
		_name_label.add_theme_font_override("font", _font)
	_box.add_child(_name_label)

	_text = RichTextLabel.new()
	_text.name = "Line"
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# BBCode выключен: текст реплики — данные автора, теги в нём не разбираем.
	_text.bbcode_enabled = false
	_text.scroll_active = false
	_text.fit_content = false
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.clip_contents = true
	_text.add_theme_color_override("default_color", PAL_TEXT)
	if _font != null:
		_text.add_theme_font_override("normal_font", _font)
	_box.add_child(_text)

	_indicator = NextIndicator.new()
	_indicator.name = "NextIndicator"
	_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_indicator.visible = false
	_box.add_child(_indicator)


func _layout() -> void:
	if _root == null:
		return
	var vp := get_viewport().get_visible_rect().size
	if vp.x < 16.0 or vp.y < 16.0:
		vp = Vector2(1280.0, 720.0)
	_unit = vp.y / BASE_HEIGHT
	var margin := MARGIN_BASE * _unit
	var pad := BOX_PAD_BASE * _unit

	# Окно текста: четверть высоты экрана, 72% ширины, прижато к ПРАВОМУ краю
	# (отступ margin). Ника слева окном не перекрыта — спрайт стоит сам по себе.
	var box_w := maxf(vp.x * BOX_W_RATIO, 32.0)
	var box_h := vp.y * BOX_H_RATIO
	_box.position = Vector2(vp.x - box_w - margin, vp.y - box_h - margin)
	_box.size = Vector2(box_w, box_h)
	_box.decor_scale = _unit
	_box.queue_redraw()

	# Спрайт: у левого края, низ привязан к низу экрана.
	var full_h := vp.y * FULL_HEIGHT_RATIO
	var full_w := full_h * IMG_ASPECT
	if _plan == PLAN_CLOSEUP:
		# Крупный план: x2 от full, верх головы на ~13% высоты экрана.
		var h := full_h * CLOSEUP_SCALE
		var w := full_w * CLOSEUP_SCALE
		_sprite.size = Vector2(w, h)
		_sprite.position = Vector2(0.0, vp.y * CLOSEUP_HEAD_TOP_RATIO - h * HEAD_TOP_IMG_RATIO)
	elif _plan == PLAN_UNCUT:
		# Картинка «по бёдра» показывается ЦЕЛИКОМ: обрезки нет, поэтому узел
		# ровно в видимую высоту (H_node = H_vis = vp.y * WAIST_H_RATIO), низ —
		# на нижнем краю экрана (y = vp.y - H_vis). Пропорции текстуры 2:3:
		# W_node = H_node * IMG_ASPECT. Одна ветка на все эмоции UNCUT_EMOTIONS
		# (singing, legcut_happy, legcut_neutral, legcut_excited) — они стоят
		# ровно на одном месте и потому совпадают по масштабу на экране.
		var h_vis := vp.y * WAIST_H_RATIO
		_sprite.size = Vector2(h_vis * IMG_ASPECT, h_vis)
		_sprite.position = Vector2(0.0, vp.y - h_vis)
	else:
		_sprite.size = Vector2(full_w, full_h)
		_sprite.position = Vector2(0.0, vp.y - full_h)

	var name_h := NAME_H_BASE * _unit
	var gap := NAME_GAP_BASE * _unit
	var ind := INDICATOR_SIZE_BASE * _unit
	# Отступ строки песни пересчитывается от текущей единицы масштаба.
	_text_indent = SONG_INDENT_BASE * _unit if _song else 0.0
	_name_label.add_theme_font_size_override("font_size", maxi(1, int(round(NAME_SIZE_BASE * _unit))))
	_name_label.position = Vector2(pad, pad)
	_name_label.size = Vector2(maxf(_box.size.x - pad * 2.0, 8.0), name_h)
	_text.add_theme_font_size_override("normal_font_size", maxi(1, int(round(TEXT_SIZE_BASE * _unit))))
	var text_x := pad + _text_indent
	var text_y := pad + name_h + gap
	_text.position = Vector2(text_x, text_y)
	_text.size = Vector2(
		maxf(_box.size.x - text_x - pad, 8.0),
		maxf(_box.size.y - text_y - pad - ind, 8.0)
	)
	_indicator.size = Vector2(ind, ind)
	_indicator.position = Vector2(_box.size.x - pad - ind, _box.size.y - pad - ind)


# ============================================================================
# ДАННЫЕ
# ============================================================================

## JSON диалога -> массив разобранных реплик. speaker/emotion/shot наследуются
## от предыдущей реплики; план по умолчанию — full (первая реплика без shot),
## emotion по умолчанию — default_emotion карточки.
## Любая ошибка данных (нет файла/поля, битый JSON): push_warning и ПУСТОЙ
## массив — диалог не открывается целиком (усечённый не показываем).
func _parse_dialogue(path: String) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		push_warning("[VN] нет файла диалога: %s" % path)
		return lines
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_ARRAY:
		push_warning("[VN] ожидался массив реплик: %s" % path)
		return lines
	var prev_speaker := ""
	var prev_emotion := ""
	var prev_plan := PLAN_FULL
	for entry in (parsed as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			push_warning("[VN] реплика не словарь: %s" % path)
			lines.clear()
			return lines
		var line: Dictionary = entry
		var text := str(line.get("text", ""))
		if text.is_empty():
			push_warning("[VN] реплика без текста: %s" % path)
			lines.clear()
			return lines
		var speaker := str(line.get("speaker", prev_speaker))
		if speaker.is_empty():
			push_warning("[VN] реплика без speaker: %s" % path)
			lines.clear()
			return lines
		var card := _load_card(speaker)
		if card.is_empty():
			lines.clear()
			return lines
		var emotion := str(line.get("emotion", prev_emotion))
		if emotion.is_empty():
			emotion = str(card.get("default_emotion", ""))
		var emotions: Variant = card.get("emotions", {})
		if typeof(emotions) != TYPE_DICTIONARY:
			push_warning("[VN] в карточке '%s' нет emotions" % speaker)
			lines.clear()
			return lines
		var texture_path := str((emotions as Dictionary).get(emotion, ""))
		if texture_path.is_empty() or not ResourceLoader.exists(texture_path):
			push_warning("[VN] нет картинки эмоции '%s' у '%s': %s" % [emotion, speaker, texture_path])
			lines.clear()
			return lines
		var plan := prev_plan
		if line.has("shot"):
			plan = str(line.get("shot", ""))
			if plan != PLAN_FULL and plan != PLAN_CLOSEUP:
				push_warning("[VN] неизвестный план '%s' в %s" % [plan, path])
				lines.clear()
				return lines
		lines.append({
			"speaker": speaker,
			"name": str(card.get("name", speaker)),
			"text": text,
			"song": str(line.get("type", "")) == "song",
			"append": bool(line.get("append", false)),
			"plan": plan,
			"emotion": emotion,
			"texture": texture_path,
		})
		prev_speaker = speaker
		prev_emotion = emotion
		prev_plan = plan
	return lines


## Карточка персонажа res://data/dialogues/characters/<id>.json (кэш на диалог).
func _load_card(speaker: String) -> Dictionary:
	if _cards.has(speaker):
		return _cards[speaker]
	var path := "%s/%s.json" % [CHARACTER_DIR, speaker]
	var card: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) == TYPE_DICTIONARY:
			card = parsed
	if card.is_empty() or not card.has("name"):
		push_warning("[VN] нет карточки персонажа '%s': %s" % [speaker, path])
		return {}
	_cards[speaker] = card
	return card


# ============================================================================
# ПОКАЗ РЕПЛИК
# ============================================================================

## Показать реплику index: мгновенная смена текстуры/плана, сброс печати.
## Реплика с append дописывается к накопленному тексту С НОВОЙ СТРОКИ: полный
## текст окна = _accumulated + "\n" + текст реплики, накопленная часть остаётся
## видимой выше (visible_characters = длина накопленного + перевод строки), печать
## идёт только по новой четверти. Окно не очищается — новая четверть просто
## сдвигает текст на строку вниз; слишком широкая строка переносится автопереносом.
## Реплика без append стирает окно: накопление сбрасывается, текст = реплика.
func _show_line(index: int) -> void:
	var line: Dictionary = _lines[index]
	_name_label.text = str(line.get("name", ""))
	var text := str(line.get("text", ""))
	_appending = bool(line.get("append", false))
	if _appending and not _accumulated.is_empty():
		# Новая четверть — с новой строки; уже показанные строки не трогаются.
		_text.text = _accumulated + "\n" + text
		# Длина накопленного + перевод строки = индекс первого символа новой
		# четверти: накопленное видно, печать начинается ровно с новой строки.
		_reveal = float(_accumulated.length() + 1)
	else:
		_accumulated = ""
		_text.text = text
		_reveal = 0.0
	var song := bool(line.get("song", false))
	# Строка песни: курсив + отступ слева + чуть светлее обычного текста.
	var font: Font = _font
	if song and _font_italic != null:
		font = _font_italic
	if font != null:
		_text.add_theme_font_override("normal_font", font)
	_text.add_theme_color_override(
		"default_color", PAL_TEXT.lightened(0.15) if song else PAL_TEXT
	)
	_song = song
	_plan = str(line.get("plan", PLAN_FULL))
	# UNCUT-эмоция (картинка «по бёдра»): план uncut — целиком, без обрезки.
	var emotion := str(line.get("emotion", ""))
	if bool(UNCUT_EMOTIONS.get(emotion, false)):
		_plan = PLAN_UNCUT
	var texture_path := str(line.get("texture", ""))
	if texture_path != "" and ResourceLoader.exists(texture_path):
		_sprite.texture = load(texture_path) as Texture2D
	_total_chars = _text.text.length()
	_typing = true
	# При append показано уже _reveal символов (накопленное + перевод строки);
	# при обычной реплике _reveal == 0 — печать с нуля, как раньше.
	_text.visible_characters = int(_reveal)
	_indicator.visible = false
	_layout()


## Нажатие «дальше»: недопечатанную реплику дописать, допечатанную — сменить,
## после последней — закрыть диалог.
func _advance() -> void:
	if not _open:
		return
	if _typing:
		_finish_typing()
		return
	if _index + 1 < _lines.size():
		_index += 1
		_show_line(_index)
	else:
		close()


func _finish_typing() -> void:
	_typing = false
	_text.visible_characters = -1
	# Накопление обновляет только append-реплика: её полный текст становится
	# основой для следующей строки группы. Обычная реплика накопления не создаёт
	# (иначе следующая append-строка приклеилась бы к её тексту).
	if _appending:
		_accumulated = _text.text
	_pulse = 0.0
	_indicator.visible = true


# ============================================================================
# КАДР И ВВОД
# ============================================================================

func _process(delta: float) -> void:
	_process_dim(delta)
	if not _open:
		return
	# Голограмма спрайта: time копится только пока диалог открыт (при закрытии
	# не сбрасывается — шов между сеансами не виден).
	_holo_time += delta
	if _holo_material != null:
		_holo_material.set_shader_parameter("time", _holo_time)
	if _typing:
		if _total_chars <= 0:
			_finish_typing()
			return
		_reveal += delta * CHARS_PER_SECOND
		var shown := int(_reveal)
		if shown >= _total_chars:
			_finish_typing()
		else:
			_text.visible_characters = shown
	else:
		# Указатель «дальше»: пульс по времени (виден только на допечатанной строке).
		_pulse += delta
		var pulse_alpha := 0.25 + 0.75 * (0.5 + 0.5 * sin(_pulse * PULSE_SPEED))
		_indicator.modulate = Color(1.0, 1.0, 1.0, pulse_alpha)


## Затемнение боя и HUD: _dim_amount линейно идёт к цели (полный переход за
## DIM_FADE_SECONDS). При закрытии _root уже скрыт, а dim-слой (отдельный узел
## CanvasLayer, не ребёнок _root) дотухает и прячется, когда amount дошёл до 0
## (шейдер при amount == 0 — passthrough).
func _process_dim(delta: float) -> void:
	if _dim_rect == null:
		return
	if not _open and _dim_amount <= 0.0 and not _dim_fading:
		return
	_dim_time += delta
	if _dim_material != null:
		_dim_material.set_shader_parameter("time", _dim_time)
	var step := delta / maxf(DIM_FADE_SECONDS, 0.0001)
	if _dim_amount < _dim_target:
		_dim_amount = minf(_dim_amount + step, _dim_target)
	elif _dim_amount > _dim_target:
		_dim_amount = maxf(_dim_amount - step, _dim_target)
	if _dim_material != null:
		_dim_material.set_shader_parameter("amount", _dim_amount)
	# Без материала (шейдер не загрузился) слой не показываем: белый ColorRect
	# залил бы весь экран.
	_dim_rect.visible = _dim_amount > 0.0 and _dim_material != null
	if _dim_fading and _dim_amount <= 0.0:
		# Затухание догорело: узлы можно спрятать до следующего open().
		_dim_fading = false


## Клавиатура: Space / Enter — «дальше». Esc пропускаем (пауза/меню), J не наш.
## Клавиши читаем в _input: BattleHUD при открытом диалоге помечает ВСЕ события,
## кроме ui_cancel, как handled (ТЗ §3), и в фазе _unhandled_input порядок обхода
## узлов решает движок — HUD мог бы съесть Space/Enter до оверлея. _input
## гарантированно идёт раньше GUI и _unhandled_input, поэтому «дальше» работает
## всегда ровно один раз (set_input_as_handled отсекает остальные фазы).
func _input(event: InputEvent) -> void:
	_handle_key(event)


## Тот же разбор клавиш в _unhandled_input — путь из ТЗ (срабатывает, если
## событие доходит сюда: _input уже пометил обработанные, так что дубля нет).
func _unhandled_input(event: InputEvent) -> void:
	_handle_key(event)


func _handle_key(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action("ui_cancel"):
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and (
				key.keycode == KEY_SPACE
				or key.keycode == KEY_ENTER
				or key.keycode == KEY_KP_ENTER
		):
			_advance()
			get_viewport().set_input_as_handled()


## ЛКМ по экрану. Корневой Control — STOP, поэтому клик съедается GUI-фазой и
## до _unhandled_input не доходит: обрабатываем его здесь.
func _on_root_gui_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_advance()
			_root.accept_event()


# ============================================================================
# ВНУТРЕННИЕ КЛАССЫ ОТРИСОВКИ (рамка окна и указатель; PNG не используются)
# ============================================================================

## Окно текста: полупрозрачная тёмная подложка + двойная зелёная рамка
## (внешняя #35ff6f 2px, внутренняя тоньше с отступом). Всё кодом.
class BoxFrame extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)  # #35ff6f
	const C_FRAME := Color(0.4, 1.0, 0.6, 1.0)           # #66ff99
	const C_BG := Color(0.012, 0.06, 0.03, 0.82)
	const OUTER_W := 2.0
	const INNER_W := 1.0
	const INNER_INSET := 6.0
	## Масштаб декора в базовых единицах 720p (высота экрана / 720).
	var decor_scale := 1.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 8.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), C_BG, true)
		var outer := maxf(OUTER_W * decor_scale, 1.0)
		draw_rect(
			Rect2(Vector2(outer * 0.5, outer * 0.5), size - Vector2(outer, outer)),
			C_MAIN, false, outer
		)
		var inset := INNER_INSET * decor_scale
		var inner := Rect2(Vector2(inset, inset), size - Vector2(inset * 2.0, inset * 2.0))
		if inner.size.x > 4.0 and inner.size.y > 4.0:
			draw_rect(
				inner, Color(C_FRAME.r, C_FRAME.g, C_FRAME.b, 0.45), false,
				maxf(INNER_W * decor_scale, 0.6)
			)


## Указатель «дальше» в правом нижнем углу окна: маленький треугольник
## (кодом — без зависимости от глифов Terminus), пульсирует модуляцией.
class NextIndicator extends Control:
	const C_MAIN := Color(0.207843, 1.0, 0.435294, 1.0)  # #35ff6f

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 4.0 or h < 4.0:
			return
		draw_colored_polygon(
			PackedVector2Array([Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w * 0.5, h)]),
			C_MAIN
		)
