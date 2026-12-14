shader_type canvas_item;
// PERF-2: опциональная виньетка — ОТДЕЛЬНЫЙ узел PostProcessVignette.
// Включён только когда Settings.vignette = true; иначе узел скрыт и
// шейдер не исполняет ни одного пикселя.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float vignette : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float edge = smoothstep(0.35, 0.85, distance(SCREEN_UV, vec2(0.5)));
	c *= 1.0 - vignette * edge * 0.75;
	COLOR = vec4(c, 1.0);
}
