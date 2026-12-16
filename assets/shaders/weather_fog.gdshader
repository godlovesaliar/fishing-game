shader_type canvas_item;
// Drifting mist and low cloud over the 3D view. Each screen pixel is traced back to
// the ground (orthographic camera, so it's a fixed 2D mapping) and noise is sampled
// there, so the wisps are pinned to the world and drift with the wind.

uniform sampler2D water_mask : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(100.0);
uniform vec2 anchor;   // ground point (x, z) that sits at screen uv `o`
uniform vec2 o;
uniform vec2 ex;       // screen uv step for +1 world x
uniform vec2 ez;       // ... for +1 world z
uniform vec2 ey;       // ... for +1 world y (height)
uniform float mist = 0.0;    // hugs the water
uniform float cloud = 0.0;   // everywhere
uniform vec3 fog_color = vec3(0.9, 0.92, 0.95);   // lit tops of the wisps
uniform vec3 fog_shade = vec3(0.6, 0.65, 0.72);   // their undersides
uniform vec2 wind = vec2(0.35, 0.12);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * amp;
		p = p * 2.03 + vec2(17.1, 9.2);
		amp *= 0.5;
	}
	return s;
}

vec2 to_ground(vec2 uv, float h) {
	vec2 p = uv - o - ey * h;
	float det = ex.x * ez.y - ez.x * ex.y;
	return anchor + vec2(p.x * ez.y - ez.x * p.y, ex.x * p.y - p.x * ex.y) / det;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;
	float a = 0.0;
	float lit = 0.0;
	// three sheets: low ground mist, a middle drift, and high thin cloud
	for (int k = 0; k < 3; k++) {
		float fk = float(k);
		float h = 0.15 + fk * 1.1;
		float scale = 0.16 - fk * 0.04;
		vec2 g = to_ground(uv, h);
		vec2 q = g * scale + wind * t * scale * (1.0 + fk * 0.6);
		// domain warp: the wisps curl and stretch as they go
		vec2 w = vec2(fbm(q * 0.7 + vec2(0.0, t * 0.03)), fbm(q * 0.7 + vec2(5.2, -t * 0.025)));
		float n = fbm(q + (w - 0.5) * 1.6);
		float water = texture(water_mask, g / map_size).r;
		float dens = mist * mix(0.35, 1.0, water) * (1.0 - fk * 0.3) + cloud * (0.6 + fk * 0.2);
		float thr = mix(0.68, 0.40, clamp(dens, 0.0, 1.0));
		float wisp = smoothstep(thr, thr + 0.2, n);
		float layer_a = wisp * clamp(0.35 + dens, 0.0, 1.0) * 0.62;
		// lit from above: the denser core is brighter than the thin edges
		lit += layer_a * (1.0 - a) * smoothstep(thr, thr + 0.45, n + 0.05);
		a += layer_a * (1.0 - a);
	}
	float l = a > 0.001 ? clamp(lit / a, 0.0, 1.0) : 0.0;
	COLOR = vec4(mix(fog_shade, fog_color, l), clamp(a, 0.0, 0.92));
}
