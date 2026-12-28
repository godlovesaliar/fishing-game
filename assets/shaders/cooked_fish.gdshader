shader_type spatial;
render_mode cull_disabled;
// A fish off the grate. The fish's own texture turned to crisp skin: its markings stay as
// darker and lighter browns, with golden patches, blisters, and the grate's char lines in
// the skin itself. `cook` goes from raw (0) to done (1).

#include "res://assets/shaders/grilled.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic;
uniform float cook : hint_range(0.0, 1.0) = 1.0;
uniform float fins = 0.0;          // 1 for the fin surface (cut out, thin, crisps first)
uniform float seed = 0.0;
uniform vec3 deep : source_color = vec3(0.24, 0.13, 0.065);
uniform vec3 gold : source_color = vec3(0.60, 0.385, 0.19);
uniform vec3 pale : source_color = vec3(0.76, 0.58, 0.36);
uniform vec3 burnt : source_color = vec3(0.10, 0.058, 0.035);

varying vec3 at;
varying vec3 up;

void vertex() {
	at = VERTEX;      // (the fish is about 1 long, nose at +X, back at +Y)
	up = NORMAL;
}

void fragment() {
	vec4 t = texture(tex, UV);
	if (fins > 0.5) {
		ALPHA = t.a;
		ALPHA_SCISSOR_THRESHOLD = 0.5;
	}
	vec2 p = at.xy + vec2(seed * 3.7, seed * 1.9);
	float lum = sqrt(dot(t.rgb, vec3(0.3, 0.59, 0.11)));
	float blotch = gr_fbm(p * 7.0);
	float fine = gr_fbm(p * 38.0);
	// the fish's own light and dark, in browns
	vec3 skin = mix(deep, gold, smoothstep(0.22, 0.78, lum + (blotch - 0.5) * 0.45));
	skin = mix(skin, pale, smoothstep(0.62, 1.0, lum + (blotch - 0.5) * 0.3) * 0.7);
	skin = mix(skin, t.rgb * vec3(1.0, 0.8, 0.55), 0.3);
	// blisters: small crisp dark flecks, thickest where it's browned most
	skin = mix(skin, deep * 0.6, smoothstep(0.60, 0.74, fine) * smoothstep(0.65, 0.35, blotch) * 0.7);
	// char from the grate, only where the side lay flat on it
	float flat_on = smoothstep(0.35, 0.75, abs(up.z));
	flat_on *= smoothstep(-0.36, -0.24, at.x) * smoothstep(0.42, 0.30, at.x);      // (not the head or the tail)
	float bars = gr_bars(p, 0.165, 0.11) * flat_on;
	float scorch = gr_bars(p, 0.165, 0.30) * flat_on;
	if (fins > 0.5) {
		bars = 0.0;
		scorch = smoothstep(0.35, 0.7, blotch + smoothstep(0.08, 0.2, abs(at.y)) * 0.25) * 0.8;
	}
	skin = mix(skin, deep * 0.8, scorch * 0.55);
	skin = mix(skin, burnt, bars * 0.75);
	ALBEDO = mix(t.rgb, skin, smoothstep(0.0, 1.0, cook + (blotch - 0.5) * 0.5 * (1.0 - cook) * cook * 4.0));
	NORMAL_MAP = texture(nrm, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0 + 0.6 * cook;
	ROUGHNESS = mix(0.45, mix(0.42, 0.9, max(bars, fine * 0.6)), cook);
	SPECULAR = 0.45;
}
