shader_type spatial;
// Ground detail over the per-tile vertex colors: grass strokes and clumps, sand grain
// and pebbles, dirt ruts, leaf litter under the trees, snow drifts in winter.
// Vertex color = the season's base color (sRGB). UV.x = grass, UV.y = sand,
// UV2.x = forest floor; whatever is left over is bare dirt. All procedural, no textures.
// Pattern sizes are kept above a few screen pixels at full zoom so the painterly filter
// brushes them instead of smearing them away.
render_mode cull_disabled;

uniform float snow = 0.0;           // 1 in winter
uniform vec3 litter_a : source_color = vec3(0.45, 0.33, 0.2);   // leaf litter colors (season)
uniform vec3 litter_b : source_color = vec3(0.6, 0.45, 0.26);
uniform vec3 litter_c : source_color = vec3(0.35, 0.27, 0.18);
uniform vec3 bloom : source_color = vec3(0.98, 0.92, 0.5);      // little wildflowers in the grass
uniform float bloom_amount = 0.0;
uniform vec2 stretch = vec2(1.0);   // pattern scale across / into the view (the fishing view sees the ground nearly edge-on)

// Hybrid look (main.gd sets it; 0 in the other looks): broad brush dabs over the ground.
global uniform float paint_amount;

varying vec3 wp;
varying vec3 kind;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash2(vec2 p) {
	return vec2(hash(p), hash(p + 17.31));
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm3(vec2 p) {
	return vnoise(p) * 0.55 + vnoise(p * 2.07 + 11.3) * 0.3 + vnoise(p * 4.13 + 5.7) * 0.15;
}

// distance to the nearest scattered point, and that point's id
vec2 cells(vec2 p, float jitter) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float best = 9.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = hash2(i + g) * jitter;
			float d = length(g + o - f);
			if (d < best) { best = d; id = hash(i + g + 3.1); }
		}
	}
	return vec2(best, id);
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	kind = vec3(UV.x, UV.y, UV2.x);
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec2 p = wp.xz * stretch;
	float grass = kind.x;
	float sand = kind.y;
	float litter = kind.z;
	float dirt = clamp(1.0 - grass - sand - litter, 0.0, 1.0);
	// fine detail fades out once it gets smaller than a few pixels, so it never shimmers
	float px = length(fwidth(p));
	float fine = 1.0 - smoothstep(0.015, 0.05, px);

	// big soft patches everywhere, so even zoomed out the ground isn't one flat color
	float macro = fbm3(p * 0.18);
	vec3 col = base * mix(0.86, 1.12, macro);

	// grass: clumps, then short slanted strokes like brushed blades, a few dry tufts
	if (grass > 0.01) {
		float clump = fbm3(p * 1.6);
		vec2 q = vec2(p.x * 0.8 + p.y * 0.6, -p.x * 0.6 + p.y * 0.8);   // blade direction
		float blades = vnoise(vec2(q.x * 14.0, q.y * 4.0)) * 0.65 + mix(0.5, vnoise(vec2(q.x * 26.0, q.y * 7.0)), fine) * 0.35;
		vec3 g = base * mix(0.78, 1.14, clump);
		g *= mix(0.8, 1.14, blades);
		float dry = smoothstep(0.68, 0.8, fbm3(p * 0.9 + 40.0));
		g = mix(g, g * vec3(1.18, 1.06, 0.78), dry * 0.6 * (1.0 - snow));
		// wildflowers: sparse dots, only where the clump is lush
		vec2 fl = cells(p * 5.0, 0.8);
		float flower = (1.0 - smoothstep(0.08, 0.16, fl.x)) * step(1.0 - bloom_amount, fl.y) * step(0.45, clump);
		g = mix(g, bloom, flower);
		col = mix(col, g, grass);
	}

	// sand: fine grain, pebbles, faint wind ripples
	if (sand > 0.01) {
		float grain = mix(0.5, vnoise(p * 9.0) * 0.6 + vnoise(p * 17.0) * 0.4, fine);
		float ripple = sin(p.x * 7.0 + p.y * 3.0 + vnoise(p * 1.5) * 4.0) * 0.5 + 0.5;
		vec3 s = base * mix(0.93, 1.06, grain) * mix(0.96, 1.04, ripple);
		vec2 pb = cells(p * 3.2, 0.9);
		float peb = 1.0 - smoothstep(0.08, 0.19, pb.x);
		s = mix(s, base * mix(0.55, 1.25, pb.y), peb * step(0.55, pb.y));
		col = mix(col, s, sand);
	}

	// bare dirt and paths: worn ruts, small stones, darker damp spots
	if (dirt > 0.01) {
		float rut = fbm3(vec2(p.x * 3.0, p.y * 0.8));
		vec3 d = base * mix(0.82, 1.1, rut);
		vec2 st = cells(p * 4.5, 0.9);
		float stone = 1.0 - smoothstep(0.09, 0.2, st.x);
		d = mix(d, mix(vec3(0.5, 0.48, 0.44), vec3(0.72, 0.7, 0.64), st.y), stone * step(0.82, st.y));
		col = mix(col, d, dirt);
	}

	// forest floor: overlapping fallen leaves and needles over dark soil
	if (litter > 0.01) {
		vec3 l = base * 0.7;
		for (int k = 0; k < 2; k++) {
			vec2 lc = cells(p * (6.0 + float(k) * 3.0) + float(k) * 7.7, 1.0);
			float leaf = 1.0 - smoothstep(0.32, 0.42, lc.x);
			vec3 lcol = lc.y < 0.33 ? litter_a : (lc.y < 0.66 ? litter_b : litter_c);
			l = mix(l, lcol * mix(0.85, 1.1, hash(vec2(lc.y, float(k)))), leaf * 0.85);
		}
		col = mix(col, l, litter);
	}

	// snow: soft drifts with blue shadows in the hollows, a little sparkle
	if (snow > 0.0) {
		float drift = fbm3(p * 0.7);
		float cover = smoothstep(0.3, 0.45, drift + (grass + sand + litter) * 0.5) * snow;
		// wind-packed drifts: broad swells with long soft ridges, blue-grey in the lee
		float swell = fbm3(p * 0.9) * 0.6 + fbm3(vec2(p.x * 2.4 + p.y * 0.8, p.y * 0.9) * 1.2) * 0.4;
		vec3 sn = mix(vec3(0.66, 0.74, 0.88), vec3(0.93, 0.95, 0.98), smoothstep(0.3, 0.72, swell));
		sn *= mix(0.95, 1.02, vnoise(p * 5.0));
		col = mix(col, sn, cover * 0.9);
	}

	if (paint_amount > 0.0) {
		vec2 dab = cells(p * 1.7 + vec2(vnoise(p * 0.9), vnoise(p * 0.9 + 5.0)) * 0.8, 0.9);
		vec3 dabbed = col * mix(0.9, 1.1, dab.y);
		dabbed = mix(dabbed, dabbed * vec3(1.06, 1.02, 0.9), step(0.7, dab.y) * 0.6);
		col = mix(col, dabbed, paint_amount * 0.8);
	}
	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.2;
}
