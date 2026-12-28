shader_type spatial;
// Small fish far back in the haze, only shapes. Moved in here. INSTANCE_CUSTOM: phase,
// speed (its sign is the way it faces), how far it roams, haze.
render_mode unshaded, cull_disabled, shadows_disabled;
#include "res://assets/shaders/slice_deep.gdshaderinc"

varying float wy;
varying float hz;
varying float belly;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	float go = INSTANCE_CUSTOM.g;
	float ph = INSTANCE_CUSTOM.r * 6.28;
	at.x += (fract(TIME * abs(go) / INSTANCE_CUSTOM.b) - 0.5) * sign(go) * INSTANCE_CUSTOM.b + sin(TIME * 0.5 + ph) * 0.12;
	at.y += sin(TIME * 0.37 + ph) * 0.06;
	vec3 v = VERTEX * size;
	belly = VERTEX.y;
	v.x *= sign(go) * (1.0 - 0.12 * abs(sin(TIME * 7.0 + ph)) * step(VERTEX.x, -0.2));
	at += v;
	wy = at.y;
	hz = INSTANCE_CUSTOM.a;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
}

void fragment() {
	vec3 c = mix(vec3(0.24, 0.2, 0.11), vec3(0.06, 0.06, 0.035), smoothstep(-0.12, 0.08, belly)) * lum;
	ALBEDO = mix(c, water_at(wy), hz);
}
