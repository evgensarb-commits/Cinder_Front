shader_type canvas_item;

// Фон полноэкранных экранов ростера (редактор ростера, окно выбора юнита):
// «зелёный терминал» в духе ранних Windows / Ace Combat 3 — тёмно-зелёный
// радиальный градиент, тонкая сетка, мягкое пульсирующее свечение в центре,
// медленно ползущие снизу вверх горизонтальные линии (в духе экрана Ace Combat 3)
// и лёгкие CRT-полосы. Всё процедурно: текстур нет, движение — по TIME.
// Альфа = 1: фон непрозрачный, под ним ничего не просвечивает.
//
// Координаты для градиента — UV прямоугольника: ColorRect растянут на весь
// экран (PRESET_FULL_RECT), поэтому UV совпадает с экранными 0..1. SCREEN_UV не
// используем: слой не читает экран, backbuffer-копия каждый кадр не нужна.

uniform vec3 base_a : source_color = vec3(0.012, 0.075, 0.030);
uniform vec3 base_b : source_color = vec3(0.030, 0.220, 0.090);
uniform vec3 line_col : source_color = vec3(0.40, 1.0, 0.60);

void fragment() {
	// Радиальный градиент: к краям темнее (base_a), к центру светлее (base_b).
	vec2 uv = UV * 2.0 - 1.0;
	float g = 1.0 - clamp(length(uv * vec2(0.85, 1.0)), 0.0, 1.0);
	vec3 col = mix(base_a, base_b, g * g);
	// Сетка: шаг 48 px, тонкие линии (1 px).
	vec2 grid = step(vec2(47.0, 47.0), mod(FRAGCOORD.xy, 48.0));
	col += line_col * (grid.x + grid.y) * 0.06;
	// Катящиеся горизонтальные линии (снизу вверх, разные скорости).
	float y1 = fract((FRAGCOORD.y + TIME * 22.0) / 720.0);
	float y2 = fract((FRAGCOORD.y + TIME * 47.0) / 720.0 + 0.5);
	col += line_col * (0.10 * (1.0 - smoothstep(0.0, 0.004, abs(y1 - 0.5))) + 0.07 * (1.0 - smoothstep(0.0, 0.003, abs(y2 - 0.5))));
	// Пульс свечения по центру.
	col += line_col * 0.035 * (0.5 + 0.5 * sin(TIME * 0.9)) * g;
	// CRT-полосы.
	col *= 0.92 + 0.08 * step(1.0, mod(FRAGCOORD.y, 3.0));
	COLOR = vec4(col, 1.0);
}
