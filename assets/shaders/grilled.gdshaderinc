// Shared by the cooked fish and the grilled fillet: noise, and the char a grate leaves.

float gr_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float gr_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(gr_hash(i), gr_hash(i + vec2(1.0, 0.0)), f.x),
		mix(gr_hash(i + vec2(0.0, 1.0)), gr_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float gr_fbm(vec2 p) {
	return gr_noise(p) * 0.55 + gr_noise(p * 2.1 + 7.3) * 0.3 + gr_noise(p * 4.3 + 3.1) * 0.15;
}

// Slanted grate lines across the food, 0..1. Their edges are ragged and they fade in and out.
float gr_bars(vec2 p, float gap, float wide) {
	float w = (gr_fbm(p * 26.0) - 0.5) * 0.35;
	float d = abs(fract((p.x + p.y * 0.55) / gap) - 0.5) + w * 0.22;
	float line = 1.0 - smoothstep(wide * 0.55, wide, d);
	return line * smoothstep(0.18, 0.5, gr_fbm(p * 9.0 + 4.0));
}
