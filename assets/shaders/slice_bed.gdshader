shader_type spatial;
// The lake bottom: silt and dead leaves with pebbles showing through, light moving over it,
// and below the cut its layers of muck, clay and gravel.
// COLOR.r: 1 on the cut face. COLOR.g: how far into the haze. UV.y on the cut: depth below the bed,
// UV.x the height of the nearest bank's grass, COLOR.b how near that bank is.
render_mode cull_disabled;
#include "res://assets/shaders/slice_deep.gdshaderinc"
#include "res://assets/shaders/slice_soil.gdshaderinc"

uniform vec3 silt : source_color = vec3(0.42, 0.36, 0.25);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float stones(vec2 q, float keep, out float id, out float up) {
	vec2 i = floor(q);
	id = hash(i + 5.1);
	vec2 o = vec2(hash(i), hash(i + 17.3)) * 0.4 + 0.3;
	vec2 e = (fract(q) - o) * vec2(1.0, 1.35 + id * 0.5);
	up = e.y;
	float r = mix(0.1, 0.27, hash(i + 2.2));
	return (1.0 - smoothstep(r - 0.05, r, length(e) + (vnoise(q * 3.0) - 0.5) * 0.1)) * step(keep, id);
}

void fragment() {
	vec2 p = wp.xz + 600.0;
	vec3 c;
	float id;
	float up;
	if (COLOR.r < 0.5) {
		c = silt * mix(0.72, 1.2, fbm(p * vec2(1.6, 2.6)));
		c = mix(c, silt * vec3(0.5, 0.62, 0.4), smoothstep(0.5, 0.75, vnoise(p * vec2(0.9, 1.7) + 20.0)) * 0.65);   // algae film
		float leaf = stones(p * vec2(5.0, 6.5), 0.62, id, up);
		c = mix(c, mix(vec3(0.16, 0.09, 0.045), vec3(0.3, 0.17, 0.07), fract(id * 7.0)), leaf * 0.8 * (1.0 - COLOR.g));
		float peb = stones(p * vec2(8.0, 9.0) + 3.0, 0.8, id, up);
		c = mix(c, vec3(0.3, 0.29, 0.26) * mix(0.7, 1.3, fract(id * 13.0)), peb * 0.75 * (1.0 - COLOR.g));
		float net = caustic(p * vec2(1.3, 2.0), TIME) * sun * pow(1.0 - deepness(wp.y), 1.2);
		c += silt * net * 1.1 * pow(1.0 - COLOR.g, 5.0);
	} else {
		float d = UV.y;
		vec2 q = vec2(wp.x + 600.0, wp.y);
		float wob = (vnoise(vec2(q.x * 1.3, 3.0)) - 0.5) * 0.22 + (vnoise(vec2(q.x * 4.0, 8.0)) - 0.5) * 0.06;
		float at = d + wob * smoothstep(0.03, 0.3, d);
		vec3 muck = vec3(0.085, 0.06, 0.036);
		vec3 clay = vec3(0.185, 0.125, 0.07);
		vec3 sand = vec3(0.27, 0.195, 0.115);
		c = mix(silt * 0.55, muck, smoothstep(0.03, 0.2, at));
		c = mix(c, clay, smoothstep(0.32, 0.42, at));
		c = mix(c, sand, smoothstep(0.8, 0.86, at) * (1.0 - smoothstep(1.12, 1.2, at)));
		c *= mix(0.72, 1.25, fbm(q * vec2(2.2, 7.0)));
		float st = stones(q * 3.3, mix(0.93, 0.5, smoothstep(0.7, 0.95, at) * (1.0 - smoothstep(1.3, 1.6, at))), id, up);
		c = mix(c, mix(vec3(0.13, 0.12, 0.1), vec3(0.27, 0.25, 0.21), fract(id * 9.0)) * (1.0 + up * 1.8), st * smoothstep(0.2, 0.35, d));
		// threads of old root and buried stems in the muck
		float rx = q.x * 5.0 + (vnoise(q * vec2(2.0, 6.0)) - 0.5) * 2.0;
		c = mix(c, vec3(0.2, 0.13, 0.07), (1.0 - smoothstep(0.03, 0.09, abs(fract(rx) - 0.5))) * step(0.6, hash(vec2(floor(rx), 4.0))) * smoothstep(0.03, 0.08, d) * (1.0 - smoothstep(0.25, 0.5, d)) * 0.7);
		c *= mix(1.0, 0.55, smoothstep(0.6, 3.0, d));
		// into the bank's own soil, in ragged tongues, and all of it by the time they meet
		float near = smoothstep(0.15, 0.85, COLOR.b + (fbm(q * vec2(1.6, 3.2)) - 0.5) * 0.9 * (1.0 - COLOR.b));
		if (near > 0.0) {
			c = mix(c, bank_soil(vec3(0.42, 0.31, 0.21), vec2(q.x, UV.x - wp.y)), near);
		}
	}
	float h = COLOR.g;
	vec3 w = water_at(wp.y);
	ALBEDO = mix(c, vec3(0.0), h);
	EMISSION = w * h;                       // (the haze gives its own light, like the water behind it)
	// (the cut faces straight out, to take the light the way the bank's does)
	NORMAL = COLOR.r > 0.5 ? (VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz
		: normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.25, 0.0)).xyz, 0.6));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
