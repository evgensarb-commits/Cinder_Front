shader_type canvas_item;
// PERF-2: опциональные сканлайны — ОТДЕЛЬНЫЙ узел PostProcessScanlines.
// Включён только когда Settings.scanlines = true; иначе узел скрыт и
// шейдер не исполняет ни одного пикселя.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float scanlines : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float sy = 1.0 / SCREEN_PIXEL_SIZE.y;
	float scan = 0.5 + 0.5 * sin(SCREEN_UV.y * sy * 3.14159265);
	c *= 1.0 - scan * 0.12 * scanlines;
	COLOR = vec4(c, 1.0);
}
