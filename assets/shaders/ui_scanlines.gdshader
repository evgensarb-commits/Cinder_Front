shader_type canvas_item;
render_mode blend_mul;

// v8: динамические скан-линии на весь UI. Один общий ShaderMaterial; линии идут
// по общей экранной сетке (FRAGCOORD), анимация — TIME (без CPU-затрат).
// Контраст ≤14%: текст остаётся читаемым.
void fragment() {
	float line = 0.86 + 0.14 * step(0.5, fract(FRAGCOORD.y / 3.0 - TIME * 0.7));
	float band = 1.0 - 0.06 * smoothstep(0.0, 0.15,
		abs(fract(FRAGCOORD.y / 600.0 - TIME * 0.05) - 0.5));
	COLOR = vec4(vec3(line * band), 1.0);
}