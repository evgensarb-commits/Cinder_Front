# > SUPERSEDED by README и решением R1 (огонь = пер-выстрел, без пакетов/компрессии) от 2026-12. Временная база под пер-выстрел — НЕ удалять, переписать под per-shot. Актуальная спецификация — README.md.
class_name CombatInspector
extends CanvasLayer

## INF-1.6 — ОКНО АЛГОРИТМА СТРЕЛЬБЫ (F4).
##
## Показывает для выбранного отряда ЖИВЫЕ значения модели INF-1:
## группы оружия, разложение точности, пристрелку, броню, цель, БК, лог, сводку.
## Плюс принудительные условия для тестов и тумблер файлового лога.
##
## НАКЛАДНЫЕ РАСХОДЫ: при ЗАКРЫТОМ окне не выполняется ничего (set_process(false),
## нет опроса отряда). При выключенном файловом логе не пишется ни строки.
## Это требование автора: в M2 print искажал замеры в 25 раз.

@export var squads_group: StringName = &"squads"
## Частота обновления текста, Гц.
@export var refresh_hz: float = 10.0

var _squad: Squad
var _root: PanelContainer
var _text: RichTextLabel
var _log_button: Button
var _pause_button: Button
var _elapsed: float = 0.0


func _ready() -> void:
	layer = 20
	_build()
	visible = false
	set_process(false)


## Открыть/закрыть окно по F4.
func toggle() -> void:
	visible = not visible
	set_process(visible)
	if visible:
		_elapsed = 1.0
		_refresh()


## Отряд, который инспектируется.
func set_squad(squad: Squad) -> void:
	_squad = squad
	if visible:
		_refresh()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 1.0 / maxf(refresh_hz, 1.0):
		return
	_elapsed = 0.0
	_refresh()


func _build() -> void:
	_root = PanelContainer.new()
	_root.name = "CombatInspectorPanel"
	_root.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_root.offset_left = -620.0
	_root.offset_top = 10.0
	_root.offset_right = -10.0
	_root.offset_bottom = 690.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.06, 0.93)
	style.border_color = Color(0.45, 0.62, 0.40, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(8)
	_root.add_theme_stylebox_override("panel", style)
	add_child(_root)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_root.add_child(column)

	var title := Label.new()
	title.text = "INF-1 · АЛГОРИТМ СТРЕЛЬБЫ (F4 — закрыть)"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.75, 0.95, 0.60))
	column.add_child(title)

	# Кнопки тест-условий.
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 4)
	column.add_child(buttons)
	for distance in [100, 300, 450, 580, 650]:
		buttons.add_child(_make_button("%d м" % distance, func(): _force_distance(distance)))
	buttons.add_child(_make_button("сброс", _clear_forced))
	buttons.add_child(_make_button("укрытие 0.5", func(): _force_cover(0.5)))

	var buttons2 := HBoxContainer.new()
	buttons2.add_theme_constant_override("separation", 4)
	column.add_child(buttons2)
	buttons2.add_child(_make_button("ranging=0", _reset_ranging))
	buttons2.add_child(_make_button("заморозить", _freeze_ranging))
	buttons2.add_child(_make_button("шаг 1", _step_subpacket))
	_pause_button = _make_button("пауза", _toggle_pause)
	buttons2.add_child(_pause_button)
	_log_button = _make_button("лог: ВЫКЛ", _toggle_log)
	buttons2.add_child(_log_button)

	_text = RichTextLabel.new()
	_text.bbcode_enabled = false
	_text.fit_content = false
	_text.scroll_active = true
	_text.custom_minimum_size = Vector2(600, 560)
	_text.add_theme_font_size_override("normal_font_size", 12)
	_text.add_theme_color_override("default_color", Color(0.88, 0.92, 0.84))
	column.add_child(_text)


func _make_button(label: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.add_theme_font_size_override("font_size", 11)
	button.pressed.connect(callback)
	return button


# --- Действия кнопок ---

func _force_distance(distance: int) -> void:
	if _squad != null:
		_squad.set_forced_distance(float(distance))
		_refresh()


func _force_cover(value: float) -> void:
	if _squad != null:
		_squad.set_forced_cover(value)
		_refresh()


func _clear_forced() -> void:
	if _squad != null:
		_squad.clear_forced_conditions()
		_refresh()


func _reset_ranging() -> void:
	if _squad != null:
		_squad.reset_ranging_now()
		_refresh()


func _freeze_ranging() -> void:
	if _squad != null:
		_squad.set_ranging_frozen(not bool(_squad.get("_ranging_frozen")))
		_refresh()


func _step_subpacket() -> void:
	if _squad != null:
		_squad.step_one_subpacket()
		_refresh()


func _toggle_pause() -> void:
	if _squad == null:
		return
	_squad.paused = not _squad.paused
	_pause_button.text = "пауза: ВКЛ" if _squad.paused else "пауза"
	_refresh()


func _toggle_log() -> void:
	if _squad == null or _squad.combat_log == null:
		return
	_squad.combat_log.toggle()
	_log_button.text = "лог: ВКЛ" if _squad.combat_log.enabled else "лог: ВЫКЛ"


# --- Отрисовка живых значений ---

func _refresh() -> void:
	if not visible or _text == null:
		return
	if _squad == null:
		_text.text = "Отряд не выбран.\nЛКМ по своему отделению."
		return

	var s: Dictionary = _squad.get_inspector_snapshot()
	var lines: Array[String] = []

	lines.append("=== 1. ГРУППА RIFLES ===")
	lines.append("состояние: %-10s  N = %d   (стрелков SG-71)" % [
		str(s.get("state", "—")), int(s.get("n", 0))])
	lines.append("cycle_interval   = %.2f с   (N<2 → 6.0, иначе 6.0 - N*0.25)" % float(s.get("cycle_interval", 0.0)))
	lines.append("subpacket_interval = %.3f с" % float(s.get("subpacket_interval", 0.0)))
	lines.append("subpacket_damage = %.4f" % float(s.get("subpacket_damage", 0.0)))
	lines.append("наведение: %.2f / %.2f с  (%.0f%%)" % [
		float(s.get("aim_timer", 0.0)), float(s.get("aim_time", 0.0)),
		float(s.get("aim_progress", 0.0)) * 100.0])
	lines.append("до подпакета: %.3f с   индекс %d" % [
		float(s.get("time_to_next", 0.0)), int(s.get("subpacket_index", 0))])

	# INF-3: ПУЛЕМЁТ — отдельная модель, своя секция.
	_append_mg_section(lines)

	lines.append("")
	lines.append("=== 2. РАЗЛОЖЕНИЕ ТОЧНОСТИ ===")
	lines.append("base_accuracy      = %.1f пт" % float(s.get("base_accuracy", 0.0)))
	lines.append("ranging            = x%.3f  (стаков %d / %d)" % [
		float(s.get("ranging_mult", 1.0)), int(s.get("ranging_stacks", 0)),
		int(s.get("ranging_max_stacks", 8))])
	lines.append("distance_bonus     = %+.1f пт" % float(s.get("band_bonus", 0.0)))
	lines.append("move_penalty       = %+.1f пт" % float(s.get("move_penalty", 0.0)))
	lines.append("cover-множитель    = x%.3f" % float(s.get("cover_mult", 1.0)))
	lines.append("ИТОГ ТОЧНОСТЬ      = %.1f %%" % float(s.get("chance", 0.0)))

	lines.append("")
	lines.append("=== 3. ДИСТАНЦИЯ И ПОЛОСА ===")
	lines.append("дистанция = %.1f м   band = %d   fixed_magnification = %s" % [
		float(s.get("distance", 0.0)), int(s.get("band_index", -1)),
		"ДА" if bool(s.get("fixed_magnification", false)) else "нет"])
	lines.append("макс. дальность = %.0f м" % float(s.get("max_range", 0.0)))

	lines.append("")
	lines.append("=== 4. ПРИСТРЕЛКА ===")
	var anchor_s: Vector3 = s.get("anchor_shooter", Vector3.ZERO)
	var anchor_t: Vector3 = s.get("anchor_target", Vector3.ZERO)
	lines.append("якорь стрелка = (%.1f, %.1f)" % [anchor_s.x, anchor_s.z])
	lines.append("якорь цели   = (%.1f, %.1f)" % [anchor_t.x, anchor_t.z])
	lines.append("смещение стрелка = %.2f м   цели = %.2f м" % [
		float(s.get("shooter_offset", 0.0)), float(s.get("target_offset", 0.0))])
	lines.append("без LOS = %.2f с   причина сброса: %s" % [
		float(s.get("los_lost_time", 0.0)), str(s.get("last_reset", "—"))])

	lines.append("")
	lines.append("=== 5. БРОНЯ ===")
	lines.append("AP = %.0f   armor цели = %.0f   delta = %+.0f" % [
		float(s.get("ap", 0.0)), float(s.get("target_armor", 0.0)),
		float(s.get("ap_delta", 0.0))])
	lines.append("тир: %s" % str(s.get("ap_tier", "—")))
	lines.append("урон до AP = %.4f → после AP = %.4f" % [
		float(s.get("damage_before_ap", 0.0)), float(s.get("damage_after_ap", 0.0))])

	lines.append("")
	lines.append("=== 6. ЦЕЛЬ ===")
	lines.append("HP пул %.1f / %.1f   до смерти %.1f" % [
		float(s.get("hp_pool", 0.0)), float(s.get("hp_max", 0.0)),
		float(s.get("hp_to_next_death", 0.0))])
	lines.append("живых %d / %d   следующий по loss_order: %s" % [
		int(s.get("alive", 0)), int(s.get("total", 0)), str(s.get("next_loss_role", "—"))])

	lines.append("")
	lines.append("=== 7. БК ===")
	lines.append("пул %d / %d   за подпакет %d   израсходовано %d" % [
		int(s.get("ammo_pool", 0)), int(s.get("ammo_max", 0)),
		int(s.get("ammo_per_subpacket", 0)), int(s.get("ammo_spent", 0))])

	lines.append("")
	lines.append("=== 8. ЛОГ ПОСЛЕДНИХ ПОДПАКЕТОВ ===")
	if _squad.combat_log != null:
		var entries: Array[Dictionary] = _squad.combat_log.recent(30)
		if entries.is_empty():
			lines.append("(пусто)")
		else:
			for entry in entries:
				lines.append("%6.2f %-8s %5.1f%% roll %.3f %-4s dmg %.3f hp %.1f" % [
					float(entry.get("time", 0.0)),
					str(entry.get("shooter", "")),
					float(entry.get("chance", 0.0)),
					float(entry.get("roll", 0.0)),
					"HIT" if bool(entry.get("hit", false)) else "miss",
					float(entry.get("damage", 0.0)),
					float(entry.get("target_hp", 0.0))
				])
	else:
		lines.append("(лог недоступен)")

	lines.append("")
	lines.append("=== 9. УКРЫТИЕ ===")
	_append_cover_section(lines, s)

	lines.append("")
	lines.append("=== 10. СВОДКА ===")
	var total := int(s.get("subpackets_total", 0))
	var hits := int(s.get("hits_total", 0))
	var actual := 0.0
	if total > 0:
		actual = float(hits) / float(total) * 100.0
	var damage_total := float(s.get("damage_total", 0.0))
	var time := maxf(float(s.get("combat_time", 0.0)), 0.001)
	lines.append("подпакетов %d   попаданий %d" % [total, hits])
	lines.append("факт. точность %.1f %%   ожидаемая %.1f %%" % [
		actual, float(s.get("chance", 0.0))])
	lines.append("урон всего %.2f   ДПС %.3f   время %.1f с" % [
		damage_total, damage_total / time, time])

	lines.append("")
	lines.append("=== 11. ТЕСТ-УСЛОВИЯ ===")
	lines.append("форсировано: дистанция %s, укрытие %s" % [
		_fmt_forced(_squad.get("_forced_distance")),
		_fmt_forced(_squad.get("_forced_cover"))])
	lines.append("пауза: %s   ranging заморожен: %s   лог: %s" % [
		"ДА" if _squad.paused else "нет",
		"ДА" if bool(_squad.get("_ranging_frozen")) else "нет",
		"ВКЛ" if (_squad.combat_log != null and _squad.combat_log.enabled) else "ВЫКЛ"])

	_text.text = "\n".join(lines)


## INF-3 — СЕКЦИЯ ПУЛЕМЁТА.
## Показывает режим, ленту, перезарядку, интервал пакета и подавление.
func _append_mg_section(lines: Array[String]) -> void:
	if _squad == null:
		return
	var mg: WeaponGroup = _squad.weapon_groups.get("mg")
	if mg == null:
		return
	var snapshot: Dictionary = _squad.get_inspector_snapshot(mg)

	lines.append("")
	lines.append("=== 1b. ПУЛЕМЁТ MG-71 ===")
	if not mg.enabled:
		lines.append("выключен в данных")
		return
	lines.append("состояние: %-22s  стволов = %d" % [
		str(snapshot.get("state", "—")), int(snapshot.get("n", 0))])
	lines.append("режим: %-8s (long: -20 пт / short: +10 пт)" % mg.fire_mode_label())
	lines.append("интервал пакета = %.2f с   патронов/пакет = %d" % [
		float(snapshot.get("cycle_interval", 0.0)), mg.rounds_per_packet()])
	lines.append("урон/пакет = %.3f" % float(snapshot.get("subpacket_damage", 0.0)))
	lines.append("лента: %d / %d   запасных: %d" % [
		mg.current_belt, mg.belt_capacity, mg.spare_belts])
	lines.append("перезарядка: %.1f с   осталось %.1f" % [
		mg.reload_time, maxf(mg.reload_timer, 0.0)])
	lines.append("наведение: %.2f / %.2f с" % [
		float(snapshot.get("aim_timer", 0.0)), float(snapshot.get("aim_time", 0.0))])
	lines.append("точность: base %.0f + полоса %+.0f + режим %+.0f = %.1f %%" % [
		float(snapshot.get("base_accuracy", 0.0)), float(snapshot.get("band_bonus", 0.0)),
		mg.accuracy_modifier(), float(snapshot.get("chance", 0.0))])
	lines.append("подавление за пакет = %.1f   всего нанесено %.1f" % [
		mg.suppression_per_packet(), mg.suppression_total])
	lines.append("лента пустеет за %.1f с   пакетов в ленте %.1f" % [
		mg.belt_fire_duration(), mg.packets_per_belt()])


func _fmt_forced(value: Variant) -> String:
	var number := float(value)
	if number < 0.0:
		return "нет"
	return "%.2f" % number


## POLY-1.7 — СЕКЦИЯ УКРЫТИЕ.
## Показывает: тип объекта, класс, множители по трём каналам, применённый
## cover_ignore, направленность (угол на стрелка, в дуге или нет),
## радиацию HP/с, ёмкость и занятые слоты, для траншеи — сегментов занято.
func _append_cover_section(lines: Array[String], s: Dictionary) -> void:
	var place: CoverPlace = _squad.current_cover_place()
	if place == null or place.def == null:
		lines.append("укрытие: НЕТ (открытая местность)")
	else:
		var def := place.def
		lines.append("тип: %s" % def.display_name)
		lines.append("класс: %s" % def.kind_label())
		lines.append("множители: баллистика x%.2f, фугас x%.2f, подавление x%.2f" % [
			def.mult_ballistic, def.mult_he, def.mult_suppression])

		# Направленность: угол на стрелка и попадание в дугу.
		var shooter: Squad = _squad.get_active_target()
		if def.kind == CoverDef.Kind.DIRECTIONAL and shooter != null:
			var angle := place.angle_to_world_degrees(
				shooter.get_footprint_center())
			lines.append("направленность: угол на стрелка %.0f°, дуга %s" % [
				angle, "ЗАЩИЩЕНО" if place.last_in_arc else "ПРОСТРЕЛ"])
			lines.append("  защищённые дуги: %s (допуск ±%.0f°)" % [
				str(def.protected_arcs), def.arc_tolerance_deg])
		elif def.kind == CoverDef.Kind.DIRECTIONAL:
			lines.append("направленность: цель не выбрана")
		else:
			lines.append("направленность: всенаправленное")

		# Применённый cover_ignore (по оружию стрелка).
		var ignore := 0.0
		if _squad.rifles != null:
			ignore = _squad.rifles.cover_ignore
		lines.append("cover_ignore оружия = %.2f → баллистика x%.2f" % [
			ignore, CombatMath.cover_damage_multiplier(def.mult_ballistic, ignore)])

		# Радиация.
		var rad := def.rad_per_sec
		if _squad.storm_field != null and _squad.storm_field.is_inside(
				_squad.get_footprint_center()):
			rad += _squad.storm_field.rad_per_sec
		lines.append("радиация: %.2f HP/с%s" % [
			rad, " (РХБЗ — иммунитет)" if _squad.has_rhbz else ""])
		lines.append("получено радиации всего: %.1f" % _squad.radiation_damage_total)

		# Ёмкость и слоты.
		lines.append("ёмкость: %d слотов, занято %d, свободно %d" % [
			place.capacity_slots, place.occupied_slots, place.free_slots()])
		if def.id == "trench":
			lines.append("траншея: сегментов занято %d / шаг рассадки %.1f м" % [
				place.occupied_slots, def.segment_length])

	# Окопка.
	if _squad.is_digging():
		lines.append("окопка: %.0f%%" % (_squad.dig_progress * 100.0))
	elif place != null and place.def != null and place.def.id == "foxhole":
		lines.append("окопка: окоп готов")
