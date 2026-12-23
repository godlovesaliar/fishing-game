shader_type spatial;
// What's printed on the bread bag: red, yellow and blue dots, on white at the two ends.
// The rest is left out, so the clear film and the loaf show. UV is in model units: along
// the loaf, and round it.
render_mode cull_disabled;

uniform vec3 red : source_color = vec3(0.84, 0.13, 0.15);
uniform vec3 yellow : source_color = vec3(0.97, 0.76, 0.06);
uniform vec3 blue : source_color = vec3(0.10, 0.33, 0.72);
uniform float cell = 0.125;
uniform float around = 1.625;      // how far round the bag it is (a whole number of cells)
uniform vec2 clear_from = vec2(-0.25, 0.27);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 ink = vec4(0.95, 0.95, 0.93, 0.0);
	float wave = 0.018 * sin(UV.y / around * 6.2832 * 3.0);
	if (UV.x < clear_from.x + wave || UV.x > clear_from.y + wave) {
		ink.a = 1.0;
	}
	vec2 at = floor(UV / cell);
	float rows = floor(around / cell + 0.5);
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			vec2 c = at + vec2(float(i), float(j));
			vec2 k = vec2(c.x, mod(c.y, rows));
			if (hash(k + 3.7) > 0.80) {
				continue;
			}
			vec2 mid = (c + 0.5 + 0.34 * (vec2(hash(k + 11.0), hash(k + 23.0)) - 0.5)) * cell;
			if (mid.x > -0.41 && distance(UV, mid) < mix(0.026, 0.056, hash(k + 41.0))) {
				float w = mod(c.x + 2.0 * mod(c.y, rows) + floor(hash(k + 5.0) * 1.5) + 30.0, 3.0);
				ink = vec4(w < 0.5 ? red : (w < 1.5 ? yellow : blue), 1.0);
			}
		}
	}
	if (ink.a < 0.5) {
		discard;
	}
	ALBEDO = ink.rgb;
	ROUGHNESS = 0.35;
}
