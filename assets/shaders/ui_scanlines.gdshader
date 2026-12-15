shader_type canvas_item;
render_mode blend_mul;

// v9: CRT-реализм — случайные быстрые линии, а не регулярная сетка.
// Линии 2px, случайны по y и яркости (~6% строк), живут ~1/14 с, дрейф 260 px/s;
// плюс одна быстрая катящаяся полоса. Один общий ShaderMaterial на весь UI.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float y = FRAGCOORD.y + TIME * 260.0;          // быстрый дрейф вверх
	float cell = floor(y / 2.0);
	float tick = floor(TIME * 14.0);                // перерандом ~14 Гц
	float r = hash(vec2(cell, tick));
	float line = step(0.94, r) * (0.4 + 0.6 * hash(vec2(cell + 13.7, tick)));
	float roll = fract(FRAGCOORD.y / 900.0 + TIME * 0.7);
	float band = smoothstep(0.0, 0.015, roll) * (1.0 - smoothstep(0.03, 0.05, roll));
	COLOR = vec4(vec3(1.0 - 0.25 * line - 0.12 * band), 1.0);
}