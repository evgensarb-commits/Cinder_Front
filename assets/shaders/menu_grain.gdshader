shader_type canvas_item;
uniform float strength : hint_range(0.0, 1.0) = 0.06;
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
void fragment() {
    vec2 viewport_size = 1.0 / SCREEN_PIXEL_SIZE;
    float t = fract(TIME);
    vec2 seed = FRAGCOORD.xy + vec2(t * 97.0, t * 57.0);
    float n = hash12(seed);
    COLOR = vec4(vec3(n), strength);
}
