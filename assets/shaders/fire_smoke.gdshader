shader_type spatial;
// Campfire smoke (scripts/iso/campfire.gd): soft puffs that leave the flame tips, swell,
// thin out and drift off downwind. Moved here, not by script.
// Each quad: UV = corner, UV2 = (seed, how far through its rise it starts).
render_mode unshaded, world_vertex_coords, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform vec3 tint = vec3(0.5, 0.5, 0.5);   // set from the daylight
uniform float amount = 0.3;
uniform vec2 wind = vec2(0.45, -0.2);      // drift at the top, metres
uniform float rise = 1.7;
varying flat float v_age;
varying flat float v_seed;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	float s = length(MODEL_MATRIX[1].xyz);
	float age = fract(TIME * 0.2 + UV2.y);
	float sway = sin(TIME * 0.9 + UV2.x * 6.0 + age * 4.0) * 0.07 * age;
	vec3 at = vec3(wind.x * age * age + sway, 0.3 + age * rise, wind.y * age * age);
	vec2 c = (UV - 0.5) * mix(0.16, 0.62, sqrt(age));
	VERTEX += (at + normalize(INV_VIEW_MATRIX[0].xyz) * c.x + normalize(INV_VIEW_MATRIX[1].xyz) * c.y) * s;
	v_age = age;
	v_seed = UV2.x;
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float n = noise(p * 1.7 + vec2(v_seed * 9.0, v_seed * 5.0 - TIME * 0.35)) * 0.65
		+ noise(p * 4.0 + vec2(v_seed * 3.0, -TIME * 0.6)) * 0.35;
	float puff = smoothstep(1.0, 0.1, length(p) + (n - 0.5) * 0.9);
	ALBEDO = tint;
	ALPHA = puff * n * amount * smoothstep(0.0, 0.14, v_age) * pow(1.0 - v_age, 1.4);
}
