shader_type spatial;
// Coals (scripts/iso/campfire.gd): laid over the logs as they burn (charred black, with
// embers breathing in the cracks, most where they meet) and, with `bed`, the ash and
// embers under them. Unshaded, so the fire's own light doesn't wash it orange.
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, blend_mix;

uniform vec3 center;          // the middle of the fire, in the world
uniform float unit = 1.0;     // world units per metre there
uniform float reach = 0.2;    // metres
uniform bool bed = false;
uniform float day = 1.0;
varying vec3 v_at;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	v_at = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - center) / unit;
}

void fragment() {
	float r = length(bed ? vec3(v_at.x, 0.0, v_at.z) : v_at) / reach;
	float n = noise(v_at * 38.0);
	float grain = noise(v_at * 90.0 + 7.0) * 0.6 + noise(v_at * 190.0) * 0.4;
	float near = 1.0 - smoothstep(0.35, 1.0, r + (n - 0.5) * 0.5);
	float breathe = 0.7 + 0.3 * sin(TIME * 1.3 + n * 9.0);
	float patchy = smoothstep(0.35, 0.75, noise(v_at * 21.0 + 3.0));   // some gone grey, some still hot
	float ember = near * smoothstep(0.3, 0.8, grain) * breathe * patchy;
	vec3 dark = bed ? mix(vec3(0.02), vec3(0.16, 0.155, 0.15) * mix(0.25, 1.0, day), smoothstep(0.35, 0.8, n)) : vec3(0.012, 0.01, 0.009);
	ALBEDO = mix(dark, mix(vec3(0.8, 0.07, 0.01), vec3(1.0, 0.42, 0.06), ember), smoothstep(0.03, 0.7, ember));
	ALPHA = bed ? 1.0 - smoothstep(0.7, 1.0, r + (n - 0.5) * 0.3) : max(near * 0.93, 0.0);
}
