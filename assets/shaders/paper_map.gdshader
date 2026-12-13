shader_type canvas_item;
// The paper map. A printed sheet (cream paper, pale water, ink shoreline, roads, little
// tree marks for woods and tufts for marsh) that the real ground paints into, in soft
// watercolor, wherever the `explored` mask says you've been. The ink linework stays on
// top everywhere, so the whole map always reads.
//
// The control draws one rect over the view; `view_tl` and `view_span` say which tiles
// that rect shows, so zooming and panning are just uniforms.

uniform sampler2D data_a : filter_linear, repeat_disable;    // R water, G depth, B road, A woods
uniform sampler2D data_b : filter_linear, repeat_disable;    // R trail, G building, B marsh
uniform sampler2D terrain : filter_linear, repeat_disable;   // painted colors
uniform sampler2D explored : filter_linear, repeat_disable;  // 0 printed .. 1 painted (1 px per tile)
uniform vec2 map_tiles = vec2(100.0, 100.0);
uniform vec2 view_tl = vec2(0.0);
uniform vec2 view_span = vec2(100.0, 100.0);
uniform float px_per_tile = 4.0;   // screen pixels per tile, for line weights
uniform vec4 paper_col : source_color = vec4(0.937, 0.894, 0.784, 1.0);
uniform vec4 ink : source_color = vec4(0.227, 0.172, 0.133, 1.0);
uniform vec4 print_water : source_color = vec4(0.72, 0.8, 0.82, 1.0);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * vnoise(p); p *= 2.03; a *= 0.5; }
	return v;
}
// A line along the 0.5 level of a smooth field, about `w` screen pixels wide.
float isoline(float f, float w) {
	float g = max(fwidth(f), 1e-4);
	float d = abs(f - 0.5) / g;
	return 1.0 - smoothstep(w * 0.5, w * 0.5 + 1.0, d);
}

void fragment() {
	vec2 tile = view_tl + UV * view_span;
	vec2 uv = tile / map_tiles;
	float inside = step(0.0, uv.x) * step(0.0, uv.y) * step(uv.x, 1.0) * step(uv.y, 1.0);
	vec4 a = texture(data_a, uv) * inside;
	vec4 b = texture(data_b, uv) * inside;
	float lw = clamp(px_per_tile * 0.15, 0.8, 2.0);   // ink weight grows a little as you zoom in

	// the paper itself: soft mottling and a fine tooth
	float tooth = hash(floor(FRAGCOORD.xy)) * 0.025;
	vec3 paper = paper_col.rgb * (0.97 + 0.06 * fbm(tile * 0.35)) - tooth;

	// --- the printed sheet
	float water = smoothstep(0.42, 0.58, a.r);
	vec3 printed = paper;
	// water: a pale wash with fine ruled hatching, like an old survey sheet
	float hatch = smoothstep(0.82, 0.9, fract(tile.y * 1.6)) * clamp(px_per_tile / 3.0, 0.0, 1.0);
	printed = mix(printed, paper * print_water.rgb * 1.06, water);
	printed = mix(printed, printed * 0.9, water * hatch * 0.6);
	// woods: little tree marks scattered through them
	vec2 cs = tile * 0.9;
	vec2 cell = floor(cs);
	vec2 jitter = vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5;
	vec2 f = fract(cs) - 0.5 - jitter * 0.4;
	float woods = smoothstep(0.45, 0.6, a.a);
	float tree = step(0.55, hash(cell)) * smoothstep(1.5, 4.0, px_per_tile) * (1.0 - smoothstep(0.13, 0.13 + 1.2 / max(px_per_tile * 0.9, 0.5), length(f * vec2(1.0, 0.85))));
	// marsh: short tufts in rows
	vec2 ms = tile * vec2(1.2, 1.6);
	vec2 mc = floor(ms);
	vec2 mf = fract(ms) - 0.5;
	float marsh = smoothstep(0.45, 0.6, b.b);
	float tuft = step(0.5, hash(mc + 1.3)) * (1.0 - smoothstep(0.03, 0.03 + 1.0 / max(px_per_tile * 1.6, 0.5), abs(mf.y))) * step(abs(mf.x), 0.28);
	printed = mix(printed, printed * vec3(0.94, 0.96, 0.9), woods * 0.6);   // a faint green-grey tint for woods
	tuft *= smoothstep(1.5, 4.0, px_per_tile);
	vec3 printed_marks = mix(printed, ink.rgb, woods * tree * 0.35 + marsh * tuft * 0.35);

	// --- the painted ground
	vec3 terr = texture(terrain, uv).rgb;
	terr *= 0.9 + 0.2 * fbm(tile * 0.6 + 11.0);              // watercolor blotches
	vec3 painted = terr * (paper / paper_col.rgb) * 1.04;     // laid on the paper, not over it
	painted = mix(painted, painted * 0.86, smoothstep(0.55, 0.8, fbm(tile * 0.25 + 3.0)) * 0.5);
	painted = mix(painted, printed_marks, 0.12);              // a ghost of the print shows through

	// --- where you've been: a ragged, bleeding edge
	float e = texture(explored, uv).r * inside;
	float bleed = (fbm(tile * 0.8 + 5.0) - 0.5) * 0.55;
	float m = smoothstep(0.32, 0.62, e + bleed);
	vec3 col = mix(printed_marks, painted, m);
	// pigment pools darker right at the edge of a wash
	col *= 1.0 - 0.12 * smoothstep(0.0, 0.25, m) * (1.0 - smoothstep(0.25, 0.6, m));

	// --- ink linework, on top everywhere
	float shore = isoline(a.r, lw);
	float road = isoline(a.b, lw * 0.8);
	float road_fill = smoothstep(0.5, 0.7, a.b);
	col = mix(col, mix(paper, vec3(0.66, 0.62, 0.56) * (paper / paper_col.rgb), m), road_fill * 0.85);
	float trail = smoothstep(0.45, 0.65, b.r) * step(0.45, fract((tile.x + tile.y) * 0.9));
	float bldg = smoothstep(0.45, 0.6, b.g);
	vec3 bldg_col = mix(ink.rgb, vec3(0.55, 0.3, 0.24), m * 0.7);
	col = mix(col, ink.rgb, clamp(shore * 0.9 + road * 0.85 + trail * 0.55, 0.0, 1.0));
	col = mix(col, bldg_col, bldg * 0.85);

	// off the edge of the survey: plain paper
	col = mix(paper, col, inside);
	COLOR = vec4(col, 1.0);
}
