shader_type spatial;
// Water plants: they lean with the slow current and are pushed aside by fish going past.
// UV.y: 0 at the root .. 1 at the tip. COLOR: the plant's shade x the instance's tint.
// INSTANCE_CUSTOM: phase, how limp it is, haze, unused.
render_mode cull_disabled;
#include "res://assets/shaders/slice_deep.gdshaderinc"

uniform vec4 pushers[8];         // xyz where a fish is, w how hard it shoves the water

varying vec3 wp;
varying float haze;
varying float tip;

void vertex() {
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tip = UV.y;
	haze = INSTANCE_CUSTOM.b;
	float limp = INSTANCE_CUSTOM.g * tip * tip;
	float t = TIME * 0.8 + INSTANCE_CUSTOM.r * 6.28;
	vec3 lean = vec3(sin(t + tip * 1.8) * 0.13 + sin(TIME * 0.23 + root.x * 0.5) * 0.12, 0.0, cos(t * 0.8 + tip * 1.4) * 0.07) * limp;
	for (int i = 0; i < 8; i++) {
		vec3 away = at - pushers[i].xyz;
		away.z *= 0.6;
		float k = pushers[i].w * (1.0 - smoothstep(0.08, 0.6, length(away)));
		lean += vec3(sign(away.x + 0.001) * k * 0.24, -k * 0.05, k * 0.05) * min(tip * 1.6, 1.0) * step(0.001, INSTANCE_CUSTOM.g);
	}
	at += lean;
	wp = at;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
}

void fragment() {
	vec3 c = COLOR.rgb * mix(0.5, 1.15, tip) * mix(0.85, 1.12, vnoise(wp.xy * 9.0));
	c *= mix(1.1, 0.62, deepness(wp.y));
	c += c * caustic((wp.xz + vec2(600.0, 600.0 + wp.y)) * 1.4, TIME) * sun * (1.0 - deepness(wp.y)) * 0.9;
	ALBEDO = mix(c, vec3(0.0), haze);
	EMISSION = water_at(wp.y) * haze + c * 0.16 * sun * (1.0 - haze);   // a little light comes through the leaves
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.45, 0.0)).xyz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
