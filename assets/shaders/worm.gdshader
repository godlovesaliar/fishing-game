shader_type spatial;
render_mode cull_disabled;

// A worm on the hook in the side view: one smooth, ringed tube whose spine is bent
// here every frame (mesh and settings from scripts/iso/side_tackle.gd). UV.x runs
// round the body, UV.y from head (0) to tail (1). IsoSlice moves `phase` and `lively`.

uniform bool hanging = true;      // draped over a bobber hook, else trailing from its nose
uniform float len = 0.3;
uniform float radius = 0.014;
uniform float hook_at = 0.3;      // hanging: how far down the body the hook goes through
uniform float curl = 0.0;         // trailing: how hard the tail curls
uniform float saddle = 0.0;       // 1: the smooth pale band of a nightcrawler
uniform float rings = 26.0;
uniform float phase = 0.0;
uniform float lively = 1.0;       // size of the wiggle
uniform vec3 col : source_color = vec3(0.7, 0.4, 0.42);
uniform vec3 col_b : source_color = vec3(0.6, 0.3, 0.35);

vec3 spine(float t) {
	if (hanging) {
		float side = t < hook_at ? -1.0 : 1.0;
		float a = abs(t - hook_at);   // body length from the hook
		float fall = a * a / (a + 0.07);
		vec3 p = vec3(side * 0.16 * (1.0 - exp(-7.0 * a)), -fall, 0.0);
		p.x += sin(phase - a * 8.0 + side) * 0.17 * a * lively;
		p.x += sin(phase * 0.43 - a * 5.0) * 0.12 * a * lively;
		p.z += cos(phase * 0.8 - a * 7.0) * 0.12 * a * lively;
		p.y += (0.5 + 0.5 * sin(phase * 0.6 + side)) * 0.5 * a * a * lively;   // the ends lift and drop
		return p * len;
	}
	vec3 p = vec3(-t, 0.0, 0.0);
	p.y = sin(phase - t * 7.0) * 0.1 * t * (0.35 + lively);
	p.z = cos(phase * 0.9 - t * 6.0) * 0.08 * t * lively;
	float k = max(0.0, t - 0.68) / 0.32;
	p.y += curl * 0.16 * k * k;
	p.x += curl * 0.22 * k * k * k;
	return p * len;
}

float thickness(float t) {
	float head = clamp(t / 0.1, 0.0, 1.0);
	float tail = clamp((1.0 - t) / 0.3, 0.0, 1.0);
	float r = sqrt(1.0 - (1.0 - head) * (1.0 - head)) * sqrt(tail * (2.0 - tail));
	r *= 1.0 + 0.07 * sin(t * rings * TAU);
	return radius * (r * (1.0 + saddle * 0.16 * smoothstep(0.14, 0.17, t) * smoothstep(0.31, 0.28, t)));
}

void vertex() {
	float t = UV.y;
	vec3 along = normalize(spine(min(t + 0.01, 1.0)) - spine(max(t - 0.01, 0.0)));
	vec3 n = normalize(cross(vec3(0.0, 0.0, 1.0), along));
	vec3 b = cross(along, n);
	vec3 out_dir = n * cos(UV.x * TAU) + b * sin(UV.x * TAU);
	VERTEX = spine(t) + out_dir * thickness(t);
	NORMAL = out_dir;
}

void fragment() {
	float ring = 0.5 + 0.5 * sin(UV.y * rings * TAU);
	vec3 c = mix(col_b, col, 0.35 + 0.65 * ring);
	float band = saddle * smoothstep(0.14, 0.17, UV.y) * smoothstep(0.31, 0.28, UV.y);
	ALBEDO = mix(c, mix(col, vec3(0.95, 0.72, 0.6), 0.5), band);
	ROUGHNESS = 0.4;
	SPECULAR = 0.4;
}
