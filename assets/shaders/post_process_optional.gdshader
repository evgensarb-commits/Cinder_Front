shader_type canvas_item;

// Пост-обработка Cinder Front — ОПЦИОНАЛЬНЫЙ проход (PERF-1).
// Виньетка, сканлайны, хроматическая аберрация. Узел с этим материалом
// скрыт (visible=false), пока все три опции выключены, — тогда шейдер
// не исполняет ни одного пикселя. Включённые опции идут отдельными
// uniform-ветками только внутри уже включённого прохода.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float vignette : hint_range(0.0, 1.0) = 0.0;
uniform float scanlines : hint_range(0.0, 1.0) = 0.0;
uniform float chromatic : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 c;
	if (chromatic > 0.0) {
		// Хроматическая аберрация: сдвиг R/B от центра.
		vec2 off = (uv - vec2(0.5)) * (0.002 * chromatic);
		c.r = texture(screen_texture, uv + off).r;
		c.g = texture(screen_texture, uv).g;
		c.b = texture(screen_texture, uv - off).b;
	} else {
		c = texture(screen_texture, uv).rgb;
	}

	if (vignette > 0.0) {
		// Виньетка: затемнение к краям.
		float edge = smoothstep(0.35, 0.85, distance(uv, vec2(0.5)));
		c *= 1.0 - vignette * edge * 0.75;
	}

	if (scanlines > 0.0) {
		// Сканлайны.
		float sy = 1.0 / SCREEN_PIXEL_SIZE.y;
		float scan = 0.5 + 0.5 * sin(uv.y * sy * 3.14159265);
		c *= 1.0 - scan * 0.12 * scanlines;
	}

	COLOR = vec4(c, 1.0);
}
