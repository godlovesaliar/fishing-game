shader_type spatial;
// Strings of bubbles let go by the bottom. Everything moves in here, so they cost nothing
// to run. INSTANCE_CUSTOM: phase, height of the climb, size, which string.
render_mode unshaded, cull_disabled, shadows_disabled;
#include "res://assets/shaders/slice_deep.gdshaderinc"

varying float show;

void vertex() {
	float t = TIME * 0.16 / max(INSTANCE_CUSTOM.g, 0.3) * 2.0 + INSTANCE_CUSTOM.r;
	float up = fract(t);
	// each string only runs now and then
	show = step(0.35, sin((floor(t) + INSTANCE_CUSTOM.a * 7.0) * 2.4)) * step(0.01, up);
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	at.y += up * INSTANCE_CUSTOM.g;
	at.x += sin(up * 26.0 + INSTANCE_CUSTOM.r * 40.0) * 0.022;
	float s = INSTANCE_CUSTOM.b * mix(0.7, 1.25, up) * show;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 over = INV_VIEW_MATRIX[1].xyz;
	at += (right * VERTEX.x + over * VERTEX.y) * s;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float shine = 1.0 - smoothstep(0.14, 0.26, length(p - vec2(-0.32, -0.36)));
	if (r > 1.0 || (r < 0.74 && shine < 0.3)) {
		discard;
	}
	ALBEDO = mix(shallow_color * 1.5, vec3(0.95, 0.97, 0.95), max(shine, 0.35 + 0.4 * step(p.y, -0.1))) * lum;
}
