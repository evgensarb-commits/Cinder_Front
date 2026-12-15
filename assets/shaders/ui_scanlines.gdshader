shader_type canvas_item;
render_mode blend_add;

// v10: зелёные светящиеся CRT-линии (additive). Случайные по y (noise 4x256,
// REPEAT), живут ~1/7 с, дрейф 130 px/s + катящаяся полоса (v10b: всё вдвое
// медленнее — 260→130 px/s, 14→7 Гц, полоса 0.7→0.35).
// strength=0 полностью выключает линии (для замеров/слабого железа).
uniform sampler2D noise_tex : repeat_enable;
uniform float strength : hint_range(0.0, 1.0) = 0.30;
uniform float speed = 130.0;

varying float off;

void vertex() {
	off = fract(sin(floor(TIME * 7.0) * 12.9898) * 43758.5453);
}

void fragment() {
	float y = (FRAGCOORD.y + TIME * speed) / 256.0 + off;
	// Колонка 1 из 4 (UV 0.375): в сгенерированном noise 4x256 именно она даёт
	// ~6% строк > 0.78 (как в ТЗ); UV 0.5 попадает на границу колонок и гасит
	// яркость lines из-за линейной фильтрации.
	float n = texture(noise_tex, vec2(0.375, y)).r;
	float line = smoothstep(0.78, 0.96, n);
	float roll = fract(FRAGCOORD.y / 900.0 + TIME * 0.35);
	float band = smoothstep(0.0, 0.015, roll) * (1.0 - smoothstep(0.03, 0.05, roll));
	COLOR = vec4(vec3(0.21, 1.0, 0.44) * strength * (line + 0.35 * band), 1.0);
}