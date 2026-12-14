shader_type canvas_item;

// Пост-обработка Cinder Front — ОБЯЗАТЕЛЬНЫЙ проход (PERF-2).
// Грейдинг (серо-жёлтый, десатурация) и плёночное зерно обязательны и
// не имеют тумблеров. Один сэмпл экрана, дешёвый хеш без sin/pow.
//
// PERF-2: зерно считается в половинном разрешении — хеш берётся по
// floor(SCREEN_UV * viewport / 2), поэтому шум ложится блоками 2x2 пикселя
// (nearest-апскейл, PS2-стиль). Грейдинг остаётся на полном разрешении.
// Опциональные эффекты (виньетка/сканлайны/аберрация) — отдельные узлы
// PostProcessVignette/Scanlines/Chromatic: выключенный не исполняет пиксели.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float grain_strength : hint_range(0.0, 0.1) = 0.02;

// Дешёвый хеш (Dave Hoskins, hash12): без sin/pow, только fract и dot.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	// 1:1 чтение экрана — nearest, без билинейных выборок.
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;

	// ОБЯЗАТЕЛЬНО: цветокоррекция — серо-жёлтый, десатурация (полное разрешение).
	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, luma * vec3(1.05, 1.00, 0.85), 0.40);

	// ОБЯЗАТЕЛЬНО: плёночное зерно. Время — дробной частью, чтобы не терять
	// точность на длинных сессиях. Блоки 2x2 px: хеш по половинному разрешению.
	vec2 viewport_size = 1.0 / SCREEN_PIXEL_SIZE;
	float t = fract(TIME);
	vec2 block_uv = floor(SCREEN_UV * viewport_size * 0.5);
	vec2 seed = block_uv + vec2(t * 97.0, t * 57.0);
	c += vec3(hash12(seed)) * grain_strength;

	COLOR = vec4(c, 1.0);
}
