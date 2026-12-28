// The bank's soil, shared by its cut face (slice_cut) and the lake bottom's where the two
// meet (slice_bed), so the seam between them can't be seen. Needs hash() and vnoise().
// uv = (distance along, depth below the grass), in world units.
vec3 bank_soil(vec3 base, vec2 uv) {
	vec2 p = uv + vec2(20.0, 3.0);
	float d = uv.y;
	float wob = (vnoise(p * vec2(1.6, 0.8)) - 0.5) * 0.35;
	// bands of soil, each a little different
	float band = (d + wob) * 2.4;
	float shade = mix(hash(vec2(floor(band), 3.0)), hash(vec2(floor(band) + 1.0, 3.0)), smoothstep(0.75, 1.0, fract(band)));
	vec3 c = base * mix(0.8, 1.15, shade);
	c *= mix(0.86, 1.12, vnoise(p * vec2(5.0, 9.0)));
	c *= mix(1.0, 0.62, smoothstep(0.6, 3.2, d));
	// stones
	vec2 q = p * 3.4;
	vec2 i = floor(q);
	vec2 o = vec2(hash(i), hash(i + 17.3)) * 0.5 + 0.25;
	vec2 e = (fract(q) - o) * vec2(1.0, 1.5);
	float id = hash(i + 5.1);
	float stone = (1.0 - smoothstep(0.14, 0.2, length(e) + (vnoise(q * 3.0) - 0.5) * 0.08)) * step(0.68, id) * step(0.35, d);
	c = mix(c, mix(vec3(0.36, 0.34, 0.31), vec3(0.56, 0.53, 0.47), id * 2.4 - 1.5) * mix(1.1, 0.75, smoothstep(-0.12, 0.12, e.y)), stone);
	// topsoil, ragged along its lower edge, with roots trailing out of it
	float top = 1.0 - smoothstep(0.16, 0.24, d + wob * 0.45);
	c = mix(c, vec3(0.17, 0.12, 0.08) * mix(0.8, 1.25, vnoise(p * 11.0)), top);
	float rx = p.x * 7.0 + (vnoise(vec2(p.x * 2.0, d * 5.0)) - 0.5) * 1.6;
	float rid = hash(vec2(floor(rx), 9.0));
	float root = (1.0 - smoothstep(0.05, 0.13, abs(fract(rx) - 0.5))) * step(0.45, rid) * (1.0 - smoothstep(rid * 0.35, rid * 0.6, d));
	c = mix(c, vec3(0.42, 0.31, 0.2), root * 0.7);
	return c;
}
