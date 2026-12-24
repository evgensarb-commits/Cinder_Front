shader_type canvas_item;

// Пост-обработка Cinder Front — экранный проход (меню, автолоад PostProcess).
// Бой использует post_process_blit.gdshader: чтение SubViewport.texture,
// без readback экрана, UI рисуется поверх поста отдельным слоем.
//
// Логика та же, что у blit-шейдера: обязательные грейдинг + зерно полного
// разрешения (захардкожены), опциональные эффекты — uniform-IF в одном шейдере.
// Плёночное зерно выключено в автолоаде (grain_amount = 0): зерно живёт только
// на фоне главного меню (MenuBackdropGrain в main_menu.tscn).

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float vignette_amount : hint_range(0.0, 1.0) = 0.0;
uniform float scanlines_amount : hint_range(0.0, 1.0) = 0.0;
uniform float chromatic_amount : hint_range(0.0, 1.0) = 0.0;
uniform float passthrough_amount : hint_range(0.0, 1.0) = 0.0;
uniform float grain_amount : hint_range(0.0, 1.0) = 1.0;

const float GRAIN_STRENGTH = 0.06;

// Дешёвый хеш (Dave Hoskins, hash12): без sin/pow, только fract и dot.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 base = texture(screen_texture, uv).rgb;

	if (passthrough_amount > 0.5) {
		// Dev-диагностика: без грейдинга и зерна.
		COLOR = vec4(base, 1.0);
	} else {
		vec3 c = base;

		if (chromatic_amount > 0.0) {
			vec2 off = (uv - vec2(0.5)) * (0.002 * chromatic_amount);
			c.r = texture(screen_texture, uv + off).r;
			c.g = texture(screen_texture, uv).g;
			c.b = texture(screen_texture, uv - off).b;
		}

		// ОБЯЗАТЕЛЬНО: цветокоррекция — серо-жёлтый, десатурация.
		float luma = dot(c, vec3(0.299, 0.587, 0.114));
		c = mix(c, luma * vec3(1.05, 1.00, 0.85), 0.40);

		// ОБЯЗАТЕЛЬНО: плёночное зерно полного разрешения.
		if (grain_amount > 0.0) {
			vec2 viewport_size = 1.0 / SCREEN_PIXEL_SIZE;
			float t = fract(TIME);
			vec2 seed = uv * viewport_size + vec2(t * 97.0, t * 57.0);
			c += vec3(hash12(seed)) * GRAIN_STRENGTH * grain_amount;
		}

		if (vignette_amount > 0.0) {
			float edge = smoothstep(0.35, 0.85, distance(uv, vec2(0.5)));
			c *= 1.0 - vignette_amount * edge * 0.75;
		}

		if (scanlines_amount > 0.0) {
			float sy = 1.0 / SCREEN_PIXEL_SIZE.y;
			float scan = 0.5 + 0.5 * sin(uv.y * sy * 3.14159265);
			c *= 1.0 - scan * 0.12 * scanlines_amount;
		}

		COLOR = vec4(c, 1.0);
	}
}
