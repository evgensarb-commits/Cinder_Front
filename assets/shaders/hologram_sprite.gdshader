shader_type canvas_item;
render_mode blend_mix;

// Ника-голограмма: локальный эффект ТОЛЬКО на спрайте персонажа (TextureRect
// выше dim-слоя и окна). Текстура — собственный TEXTURE этого CanvasItem,
// hint_screen_texture не используется (никакого readback экрана).
//
// Скан-линии считаются по UV ТЕКСТУРЫ, а не экрана: при плане closeup (x2)
// линии остаются той же плотности на спрайте (на экране — чуть крупнее).
//
// Срыв — это ТОЛЬКО сдвиг строк (пиксельная разбивка): случайные горизонтальные
// рывки полос. Волнового искажения строк (спираль/волна вправо-влево) нет: без
// срыва UV не меняется вовсе — Ника стоит неподвижно.
//
// time накапливает DialogueOverlay._process, пока диалог открыт; при закрытии
// таймер не сбрасывается (шов между сеансами не виден).
uniform float time = 0.0;

// Палитра HUD: #35ff6f.
const vec3 HOLO_GREEN = vec3(0.207843, 1.0, 0.435294);
// Скан-линии: та же частота и вклад, что в dialogue_dim.gdshader (единый стиль).
const float SCAN_FREQUENCY = 250.0;
const float SCAN_STRENGTH = 0.12;
// Бегущая скан-полоса: яркая зелёная полоса идёт по UV.y СНИЗУ ВВЕРХ и
// повторяется (fract) — полный проход за BAND_PERIOD секунд. Ширина полосы
// BAND_WIDTH — доля высоты спрайта (в UV), края мягкие (smoothstep).
const float BAND_PERIOD = 3.0;
const float BAND_WIDTH = 0.08;
// Вклад полосы: заметно, но лицо не засвечивает (аддитивно только по цвету).
const float BAND_STRENGTH = 0.30;
// Срывы: интервал ~1.5 с, вероятность срыва 0.45 на интервал — в среднем
// примерно раз в 3.3 с (в диапазоне ТЗ «раз в 2–4 с»), длительность ~0.12 с.
const float GLITCH_INTERVAL = 1.5;
const float GLITCH_CHANCE = 0.45;
const float GLITCH_LENGTH = 0.12;
// Во время срыва строки рвутся: случайный горизонтальный сдвиг полос.
const float GLITCH_ROW_SHIFT = 0.02;
// Зелёная подсветка и мерцание яркости ±5%.
const float HOLO_TINT = 0.12;
const float FLICKER = 0.05;

// Дешёвый хеш (Dave Hoskins, hash12) — как в post_process_blit.gdshader.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	// Момент срыва: интервал нумеруется целым числом (hash от номера — свой
	// срыв на каждый интервал), срыв активен в первые GLITCH_LENGTH секунд
	// интервала и только если hash этого интервала ниже порога.
	float slot = floor(time / GLITCH_INTERVAL);
	float t_in = time - slot * GLITCH_INTERVAL;
	float roll = hash12(vec2(slot, 11.7));
	float glitch = step(roll, GLITCH_CHANCE) * (1.0 - step(GLITCH_LENGTH, t_in));

	vec2 uv = UV;
	if (glitch > 0.0) {
		// Пиксельная разбивка: случайные горизонтальные сдвиги строк (полос).
		float row = floor(uv.y * 120.0);
		uv.x += (hash12(vec2(row, floor(time * 24.0))) - 0.5) * GLITCH_ROW_SHIFT;
	}
	// Сдвиг зажимаем в [0,1]: за краями картинки выборка не «уезжает», фон вокруг
	// Ники не заливается (по краям спрайта — прозрачные поля).
	uv = clamp(uv, vec2(0.0), vec2(1.0));

	// Альфа спрайта сохраняется как есть (COLOR.a — модуляция TextureRect).
	vec4 base = texture(TEXTURE, uv) * COLOR;
	vec3 col = base.rgb;
	// Скан-линии по UV текстуры: тонкие тёмные горизонтальные полосы.
	float scan = 0.5 + 0.5 * sin(uv.y * SCAN_FREQUENCY);
	col *= 1.0 - SCAN_STRENGTH * scan;
	// Бегущая скан-полоса поверх статичных линий: центр полосы едет по UV.y
	// СНИЗУ ВВЕРХ за BAND_PERIOD секунд и повторяется (fract). Ось UV.y у текстуры
	// направлена ВНИЗ (0 — верх спрайта, 1 — низ). fract(time / BAND_PERIOD) росло
	// бы от 0 к 1, то есть сверху вниз; берём 1.0 - time / BAND_PERIOD: значение
	// падает от 1 к 0 — от нижней кромки к верхней (снизу вверх). Период тот же,
	// скачок на стыке витков тот же по величине (полоса уходит за верх и появляется
	// снизу). Аддитивно, только по цвету и только на непрозрачных пикселях
	// (base.a) — фон вокруг Ники не заливается, полоса не заменяет тёмные линии.
	float band_y = fract(1.0 - time / BAND_PERIOD);
	float band = 1.0 - smoothstep(0.0, BAND_WIDTH, abs(uv.y - band_y));
	col += HOLO_GREEN * (BAND_STRENGTH * band * base.a);
	// Holo-оттенок только на непрозрачных пикселях (альфу не трогаем).
	col = mix(col, HOLO_GREEN, HOLO_TINT * base.a);
	// Мягкое мерцание яркости ±5%.
	float flicker = 1.0 + FLICKER * (
		0.5 * sin(time * 13.0) + 0.3 * sin(time * 7.3) + 0.2 * sin(time * 29.0)
	);
	col *= flicker;
	COLOR = vec4(col, base.a);
}
