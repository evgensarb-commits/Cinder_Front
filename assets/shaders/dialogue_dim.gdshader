shader_type canvas_item;
render_mode blend_mix;

// Фокус на говорящих: при открытом диалоге бой и HUD уходят в тень, яркими
// остаются только окно текста и спрайт — они нарисованы выше этого слоя.
//
// Слой больше НЕ читает экран: ни hint_screen_texture, ни SCREEN_UV, ни
// SCREEN_PIXEL_SIZE. Это полупрозрачная заливка поверх боя и HUD: непрозрачность
// растёт с amount (TINT_ALPHA при amount == 1.0), бой и HUD под ней остаются
// видны приглушённо. Backbuffer-копия экрана каждый кадр не нужна.
//
// COLOR задаётся шейдером ПОЛНОСТЬЮ (не умножается на входной COLOR), поэтому
// цвет узла-ColorRect остаётся белым и на результат не влияет.
//
// amount == 0.0 — полностью прозрачно (пиксель не меняется). time — только для
// анимации шума (движение зерна).
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float time = 0.0;

// Единственный новый цвет ТЗ (серо-зелёная заливка); остальное — палитра HUD.
const vec3 TINT = vec3(0.13, 0.18, 0.14);
// Итоговая альфа заливки при amount == 1.0 и амплитуды эффектов по альфе.
const float TINT_ALPHA = 0.55;
const float NOISE_STRENGTH = 0.10;
const float SCAN_STRENGTH = 0.12;
// ~250.0 — тонкие тёмные горизонтальные полосы, похожие на CRT.
const float SCAN_FREQUENCY = 250.0;

// Дешёвый хеш (Dave Hoskins, hash12) — как в post_process_blit.gdshader.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	// Ранний выход (if + return) в fragment() недопустим: компилятор Godot
	// отвечает "Using 'return' in the 'fragment' processor function is
	// incorrect", шейдер не собирается и узел рисуется материалом по умолчанию
	// (белый ColorRect на весь экран). Поэтому COLOR присваивается ровно один
	// раз в конце: при amount == 0.0 все слагаемые альфы дают ровно 0.0
	// (amount * ... = 0), то есть слой полностью прозрачен и пиксель не меняется.
	//
	// (а) заливка серо-зелёным: плотность слоя растёт с amount.
	float alpha = amount * TINT_ALPHA;
	// (б) шум: мелкое зерно варьирует АЛЬФУ слоя (hash от экранных пикселей и time).
	float n = hash12(FRAGCOORD.xy + vec2(time * 37.0, time * 53.0));
	alpha *= 1.0 + (n - 0.5) * amount * NOISE_STRENGTH;
	// (в) скан-линии: горизонтальные тёмные полосы — там, где полоса, слой плотнее.
	// UV.y прямоугольника растянут на весь экран, то есть идёт 0..1 по высоте.
	float scan = 0.5 + 0.5 * sin(UV.y * SCAN_FREQUENCY);
	alpha += amount * SCAN_STRENGTH * scan;
	COLOR = vec4(TINT, clamp(alpha, 0.0, 0.9));
}
