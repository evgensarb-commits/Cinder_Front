shader_type canvas_item;
// PERF-2: опциональная хроматическая аберрация — ОТДЕЛЬНЫЙ узел
// PostProcessChromatic. Включён только когда Settings.chromatic = true;
// иначе узел скрыт и шейдер не исполняет ни одного пикселя.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float chromatic : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 off = (uv - vec2(0.5)) * (0.002 * chromatic);
	vec3 c;
	c.r = texture(screen_texture, uv + off).r;
	c.g = texture(screen_texture, uv).g;
	c.b = texture(screen_texture, uv - off).b;
	COLOR = vec4(c, 1.0);
}
