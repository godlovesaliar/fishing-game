shader_type spatial;
render_mode cull_disabled;
// A grilled fillet (CookedFish.fillet): white flakes in chevrons, browned on the high
// parts and round the edge, with the grate's char lines across it.

#include "res://assets/shaders/grilled.gdshaderinc"

uniform vec3 flesh : source_color = vec3(0.95, 0.86, 0.70);
uniform vec3 gold : source_color = vec3(0.78, 0.55, 0.30);
uniform vec3 deep : source_color = vec3(0.45, 0.24, 0.10);
uniform vec3 burnt : source_color = vec3(0.11, 0.06, 0.035);

varying vec3 at;

void vertex() {
	at = VERTEX;      // (1 long along X, flat side down)
}

void fragment() {
	vec2 p = at.xz;
	float blotch = gr_fbm(p * 8.0);
	float edge = UV.y;                       // 0 the middle .. 1 the rim
	float k = (p.x - abs(p.y) * 0.9) * 17.0 + (gr_fbm(p * 12.0) - 0.5) * 1.1;
	float flake = fract(k);
	float gap = smoothstep(0.80, 0.97, flake) + smoothstep(0.08, 0.0, flake);
	float brown = smoothstep(0.38, 0.72, blotch + edge * edge * 0.35);
	vec3 c = mix(flesh, gold, 0.1 + 0.8 * brown);
	c = mix(c, deep, gap * 0.55);
	c = mix(c, deep, smoothstep(0.012, 0.0, abs(p.y)) * 0.35);      // the seam down the middle
	c = mix(c, deep, smoothstep(0.82, 1.0, edge) * 0.6);
	c = mix(c, deep, gr_bars(p, 0.2, 0.28) * 0.45);
	c = mix(c, burnt, gr_bars(p, 0.2, 0.12) * 0.8);
	ALBEDO = c;
	ROUGHNESS = 0.55 + 0.3 * blotch;
	SPECULAR = 0.4;
}
