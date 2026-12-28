shader_type spatial;
// Water plants: they lean with the slow current and are pushed aside by fish going past.
// UV.y: 0 at the root .. 1 at the tip. COLOR: the plant's shade x the instance's tint.
// INSTANCE_CUSTOM: phase, how limp it is, haze, unused.
// Each plant is squeezed into a thin sheet of its own depth and every part of it at one
// height moves as one, so leaves can't cut through each other when a fish shoves them.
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
	vec3 lean = vec3(sin(t + tip * 1.8) * 0.13 + sin(TIME * 0.23 + root.x * 0.5) * 0.12, 0.0, 0.0) * limp;
	if (INSTANCE_CUSTOM.g > 0.001) {
		vec3 stem = vec3(root.x, at.y, root.z);
		vec2 shove = vec2(0.0);
		for (int i = 0; i < 8; i++) {
			vec3 away = stem - pushers[i].xyz;
			away.z *= 0.6;
			float k = pushers[i].w * (1.0 - smoothstep(0.08, 0.62, length(away)));
			shove += vec2(away.x / (abs(away.x) + 0.25) * 0.42, -0.05) * k;   // (eases through the middle: no side to flip to)
		}
		lean.xy += shove / max(1.0, length(shove) / 0.34) * min(tip * 1.6, 1.0);
		at.z = mix(root.z, at.z, 0.3);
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
