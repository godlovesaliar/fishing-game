shader_type spatial;
// The sky behind the fishing view: the world's sky color, paler toward the horizon, with
// soft brushed clouds. Hangs on the camera; `pan` slides the clouds as the view moves.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 sky : source_color = vec3(0.42, 0.64, 0.92);
uniform vec3 glow : source_color = vec3(1.0, 0.97, 0.9);   // sunlight on the clouds and the horizon
uniform float light = 1.0;          // how bright the day is
uniform float cover = 0.35;         // 0 clear .. 1 overcast
uniform float pan = 0.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.5 + vnoise(p * 2.1 + 7.3) * 0.28 + vnoise(p * 4.3 + 1.7) * 0.15 + vnoise(p * 8.7) * 0.07;
}

void fragment() {
	// only the top third of the screen is ever sky
	float up = clamp((0.36 - UV.y) / 0.36, 0.0, 1.0);
	vec3 c = mix(mix(sky, glow, 0.45 * light), sky * mix(0.8, 0.9, light), smoothstep(0.0, 0.95, up));
	vec2 p = vec2(UV.x * 5.0 + pan + TIME * 0.006, up * 2.6);
	float n = fbm(p);
	float edge = mix(0.66, 0.3, cover);
	float cloud = smoothstep(edge, edge + 0.14, n);
	float lit = smoothstep(-0.05, 0.12, n - fbm(p + vec2(0.1, 0.28)));   // brighter on top
	vec3 cc = mix(mix(sky, glow, 0.35) * 0.88, mix(sky, glow, 0.85), lit) * mix(0.7, 1.0, light);
	ALBEDO = mix(c, cc, cloud * 0.85);
}
