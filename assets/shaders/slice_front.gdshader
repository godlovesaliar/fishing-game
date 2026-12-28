shader_type spatial;
// The water between you and the slice, all in one see-through layer: the murk, shafts of
// sun coming down through it, and specks drifting in the light.
// UV.y: 0 at the surface .. 1 at the bed under it.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
#include "res://assets/shaders/slice_deep.gdshaderinc"

uniform float murk = 0.3;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float specks(vec2 p, float size, float t) {
	p += vec2(t * 0.05, sin(t * 0.13 + p.x * 0.4) * 0.12 + t * 0.012);
	vec2 i = floor(p);
	vec2 o = vec2(hash(i), hash(i + 9.7)) * 0.7 + 0.15;
	float on = step(0.55, hash(i + 3.3));
	return on * (1.0 - smoothstep(size * 0.35, size, length(fract(p) - o))) * (0.6 + 0.4 * sin(t * 0.7 + hash(i) * 6.28));
}

void fragment() {
	float d = deepness(wp.y);
	float s = wp.x + wp.y * 0.36;
	float ray = vnoise(vec2(s * 1.5 + TIME * 0.05, TIME * 0.06)) * vnoise(vec2(s * 4.2 - TIME * 0.08, 5.0 + TIME * 0.05));
	ray = smoothstep(0.24, 0.62, ray) * pow(1.0 - d, 1.4) * sun;
	float dust = specks(wp.xy * 2.6, 0.045, TIME) + specks(wp.xy * 4.7 + 40.0, 0.06, TIME * 1.3) * 0.6;
	// the ripples' underside, bright just below the waterline
	float skin = (1.0 - smoothstep(0.0, 0.10 + 0.05 * sin(wp.x * 5.0 + TIME * 1.1) + 0.03 * sin(wp.x * 13.0 - TIME * 1.7), -wp.y)) * 0.3;
	vec3 light = mix(shallow_color, vec3(1.0, 0.95, 0.8), 0.45) * lum;
	float glow = clamp(ray * 0.3 + dust * (0.18 + 0.4 * ray) + skin * (0.3 + 0.7 * sun), 0.0, 0.8);
	float tint = mix(0.05, murk, smoothstep(0.0, 1.0, d));
	float a = 1.0 - (1.0 - tint) * (1.0 - glow);
	ALBEDO = mix(water_at(wp.y), light, glow / max(a, 0.001));
	ALPHA = a;
}
