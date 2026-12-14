shader_type sky;
// PERF-1: дешёвое градиентное небо пустоши для gl_compatibility.
// Замена ProceduralSkyMaterial (9.4 мс/кадр на Intel HD 4400): тот же
// серо-жёлтый градиент и пыльный горизонт, но без расчёта солнца/Ми/Рэлея
// на каждый пиксель. Небо остаётся небом — просто без дорогой модели атмосферы.

uniform vec3 top_color : source_color = vec3(0.35, 0.36, 0.37);
uniform vec3 horizon_color : source_color = vec3(0.74, 0.70, 0.61);
// Ниже горизонта — та же пыльная дымка, без тёмной «земли»: за краем карты
// не должно быть тёмного пространства.
uniform vec3 ground_bottom_color : source_color = vec3(0.68, 0.65, 0.57);
uniform vec3 ground_horizon_color : source_color = vec3(0.74, 0.70, 0.61);
uniform float horizon_curve : hint_range(0.1, 4.0) = 0.55;
uniform float ground_curve : hint_range(0.1, 4.0) = 0.35;

void sky() {
	float y = EYEDIR.y;
	vec3 col;
	if (y >= 0.0) {
		float t = pow(clamp(y, 0.0, 1.0), horizon_curve);
		col = mix(horizon_color, top_color, t);
	} else {
		float t = pow(clamp(-y, 0.0, 1.0), ground_curve);
		col = mix(ground_horizon_color, ground_bottom_color, t);
	}
	COLOR = col;
}
