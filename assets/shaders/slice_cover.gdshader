shader_type spatial;
// Sunken wood and rocks: bark in long ridges, pale splintered ends, algae and silt settled
// on whatever faces up. UV: around, along (world units). COLOR.r: 1 where the wood is broken open.
render_mode cull_disabled;
#include "res://assets/shaders/slice_deep.gdshaderinc"

uniform float rock = 0.0;
uniform float haze = 0.0;

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(NORMAL);
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	vec3 c;
	float grain;
	if (rock > 0.5) {
		grain = fbm(wp.xy * 7.0 + wp.z * 3.0);
		c = mix(vec3(0.13, 0.125, 0.11), vec3(0.3, 0.285, 0.25), grain);
		c *= mix(1.0, 0.6, smoothstep(0.62, 0.7, vnoise(wp.xy * 16.0 + wp.z * 5.0)));
	} else {
		vec2 b = vec2(UV.x * 9.0 + (vnoise(vec2(UV.x * 7.0, UV.y * 3.0)) - 0.5) * 1.8, UV.y * 2.2);
		float ridge = abs(fract(b.x) - 0.5) * 2.0;
		grain = ridge * mix(0.55, 1.0, vnoise(vec2(floor(b.x) * 3.1, UV.y * 7.0)));
		c = mix(vec3(0.075, 0.05, 0.03), vec3(0.31, 0.215, 0.13), grain);
		c *= mix(0.75, 1.2, fbm(vec2(UV.x * 3.0, UV.y * 1.4)));
		// bare patches where the bark has come away
		float bare = smoothstep(0.6, 0.68, vnoise(vec2(UV.x * 3.0 + 9.0, UV.y * 1.1)));
		c = mix(c, vec3(0.4, 0.29, 0.18) * mix(0.75, 1.1, vnoise(vec2(UV.x * 40.0, UV.y * 3.0))), bare * 0.7);
		c = mix(c, vec3(0.36, 0.25, 0.14) * mix(0.6, 1.1, vnoise(vec2(UV.x * 30.0, UV.y * 12.0))), COLOR.r);
	}
	float top = smoothstep(0.15, 0.8, wn.y + (fbm(wp.xy * 5.0 + wp.z) - 0.5) * 0.9);
	c = mix(c, mix(vec3(0.1, 0.15, 0.04), vec3(0.22, 0.27, 0.09), vnoise(wp.xy * 14.0)), top * 0.75);
	c += c * caustic((wp.xz + vec2(600.0, 600.0 + wp.y)) * 1.4, TIME) * sun * max(wn.y, 0.0) * (1.0 - deepness(wp.y)) * 1.8;
	c *= mix(1.1, 0.65, deepness(wp.y));
	ALBEDO = mix(c, vec3(0.0), haze);
	EMISSION = water_at(wp.y) * haze;
	NORMAL = n;
	ROUGHNESS = 0.95;
	SPECULAR = 0.08;
}
