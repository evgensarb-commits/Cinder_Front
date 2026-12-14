shader_type sky;
// PERF-60-AUDIT: flag-gated прототип "запечённого" неба (CINDER_SKY_BAKE / --sky-bake).
// Однотонный градиент из двух цветов серо-жёлтой семьи, без pow/ветвлений/fbm —
// потолок экономии на небе для сравнения с sky_dunes.gdshader (который НЕ удалён).
// Дефолт OFF: материал подменяется только при флаге (см. battle.gd).

uniform vec3 top_color : source_color = vec3(0.35, 0.36, 0.37);
uniform vec3 horizon_color : source_color = vec3(0.74, 0.70, 0.61);

void sky() {
	float y = clamp(EYEDIR.y, 0.0, 1.0);
	COLOR = mix(horizon_color, top_color, y * y);
}
