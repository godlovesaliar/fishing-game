shader_type spatial;
// Plastic wrap pulled tight round something: clear, with bright creases running to where
// it's gathered. Lit, so it doesn't glow by the campfire at night.
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

varying vec3 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	at = VERTEX;
}

void fragment() {
	// long thin creases, two ways across
	vec2 p = vec2(at.x + at.y * 0.8, at.z - at.y * 0.6);
	float a = noise(vec2(p.x * 5.0 + p.y * 3.0, p.y * 26.0 - p.x * 9.0));
	float b = noise(vec2(p.x * 24.0 + p.y * 12.0, p.y * 4.0 + 7.0));
	float crease = smoothstep(0.055, 0.0, abs(a - 0.5)) + 0.8 * smoothstep(0.05, 0.0, abs(b - 0.52));
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	ALBEDO = vec3(0.95, 0.97, 0.98);
	ALPHA = clamp(0.10 + rim * 0.40 + crease * 0.34, 0.0, 0.75);
	ROUGHNESS = 0.15;
	SPECULAR = 0.8;
}
