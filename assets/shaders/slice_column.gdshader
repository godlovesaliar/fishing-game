shader_type spatial;
// The open water at the very back of the underwater view: light from above fading down
// into the dark, with slow shafts and murk in it.
render_mode unshaded, cull_disabled, shadows_disabled;
#include "res://assets/shaders/slice_deep.gdshaderinc"

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float d = deepness(wp.y);
	vec3 c = water_at(wp.y);
	float s = wp.x + wp.y * 0.42;
	float shaft = vnoise(vec2(s * 0.9 + TIME * 0.03, 2.0)) * vnoise(vec2(s * 2.6 - TIME * 0.05, 9.0));
	c += shallow_color * smoothstep(0.18, 0.7, shaft) * (1.0 - d) * 0.55 * sun * lum;
	c *= mix(0.9, 1.1, fbm(vec2(wp.x * 0.35 + TIME * 0.01, wp.y * 0.9)));
	ALBEDO = c;
}
