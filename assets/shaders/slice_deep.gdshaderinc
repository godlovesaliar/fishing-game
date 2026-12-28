// Shared by the detailed underwater view (scripts/iso/slice_deep.gd).
uniform vec3 shallow_color : source_color = vec3(0.4, 0.35, 0.24);
uniform vec3 deep_color : source_color = vec3(0.1, 0.08, 0.05);
uniform float floor_y = -4.0;    // the bed's lowest point
uniform float lum = 1.0;         // how bright the hour is
uniform float sun = 1.0;         // direct sunlight, 0 at night or under cloud

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.55 + vnoise(p * 2.07 + 11.3) * 0.3 + vnoise(p * 4.13 + 5.7) * 0.15;
}

// 0 at the surface .. 1 at the bottom
float deepness(float y) {
	return clamp(y / floor_y, 0.0, 1.0);
}

// what the water itself looks like at a height: what things fade into with distance
vec3 water_at(float y) {
	float d = deepness(y);
	return mix(shallow_color * 1.12, deep_color, smoothstep(0.0, 1.15, d)) * lum;
}

// the moving net of light the ripples throw on whatever is under them
float caustic(vec2 p, float t) {
	vec2 w = vec2(vnoise(p * 0.9 + t * 0.21), vnoise(p * 0.9 + 7.0 - t * 0.17));
	float a = abs(vnoise(p * 1.7 + w * 1.6 + t * 0.13) - 0.5);
	float b = abs(vnoise(p * 2.3 - w * 1.3 - t * 0.11 + 31.0) - 0.5);
	return pow(1.0 - clamp(min(a, b) * 5.0, 0.0, 1.0), 3.0);
}
