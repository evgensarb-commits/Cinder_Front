shader_type canvas_item;

// Пост-обработка Cinder Front.
// Грейдинг (серо-жёлтый) и зерно ОБЯЗАТЕЛЬНЫ и не имеют тумблеров.
// Виньетка, сканлайны и хроматическая аберрация — опциональны (0..1).

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float vignette : hint_range(0.0, 1.0) = 0.0;
uniform float scanlines : hint_range(0.0, 1.0) = 0.0;
uniform float chromatic : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 from_center = uv - vec2(0.5);

	// Опциональная хроматическая аберрация: сдвиг R/B от центра.
	vec2 chroma_offset = from_center * (0.002 * chromatic);
	vec3 c;
	c.r = texture(screen_texture, uv + chroma_offset).r;
	c.g = texture(screen_texture, uv).g;
	c.b = texture(screen_texture, uv - chroma_offset).b;

	// ОБЯЗАТЕЛЬНО: цветокоррекция — серо-жёлтый, десатурация.
	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, luma * vec3(1.05, 1.00, 0.85), 0.40);

	// ОБЯЗАТЕЛЬНО: плёночное зерно.
	vec2 viewport_size = 1.0 / SCREEN_PIXEL_SIZE;
	c += vec3(hash(uv * viewport_size + TIME)) * 0.02;

	// Опциональная виньетка: затемнение к краям.
	float edge = smoothstep(0.35, 0.85, distance(uv, vec2(0.5)));
	c *= 1.0 - vignette * edge * 0.75;

	// Опциональные сканлайны.
	float scan = 0.5 + 0.5 * sin(uv.y * viewport_size.y * 3.14159265);
	c *= 1.0 - scan * 0.12 * scanlines;

	COLOR = vec4(c, 1.0);
}