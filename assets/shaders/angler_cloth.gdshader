shader_type spatial;
// The angler's clothes (scripts/iso/angler_model.gd). The texture is painted in light
// neutral tones; its alpha says where the colour picked on the Create an Angler screen
// applies (0.6), where the paint keeps its own colour (1: buttons, buckles, the cap
// logo) and where the cloth is cut away (0: necklines, armholes). Both faces draw, so
// open sleeves and hems never show a hole.
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.9;
// A top worn under something (its UV2 says where each bit is: x 1 at the neck, y one minus half its height):
uniform float tuck_below = 0.0;      // under a bib: nothing lower than this (metres)
uniform float neck_only = 0.0;       // under a closed jacket: only the collar
// Woodland camo instead of the tint (the "Camo" colour): blotches of four colours.
uniform float camo = 0.0;


const float CAMO_SCALE = 40.0;   // blotches across the texture sheet

// Painterly finish: matte, light in three soft steps, a little brush blotch in the colour.
float _blot(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453);
	float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7))) * 43758.5453);
	float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	float band = 0.55 * smoothstep(-0.10, 0.10, nl) + 0.45 * smoothstep(0.42, 0.58, nl);
	DIFFUSE_LIGHT += band * ATTENUATION * LIGHT_COLOR / PI;
}

void fragment() {
	if ((1.0 - UV2.y) * 2.0 < tuck_below || (neck_only > 0.5 && UV2.x < 0.5)) {
		discard;
	}
	vec4 t = texture(tex, UV);
	vec3 dye = tint.rgb;
	if (camo > 0.5) {
		float n = _blot(UV * CAMO_SCALE) * 0.65 + _blot(UV * CAMO_SCALE * 2.7 + 5.1) * 0.35;
		dye = n < 0.38 ? vec3(0.42, 0.33, 0.22) : n < 0.52 ? vec3(0.45, 0.52, 0.30) : n < 0.66 ? vec3(0.72, 0.64, 0.46) : vec3(0.18, 0.20, 0.14);
	}
	ALBEDO = mix(t.rgb * dye, t.rgb, smoothstep(0.7, 0.9, t.a));
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.3;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALBEDO *= 0.95 + 0.10 * _blot(UV * 46.0) * _blot(UV * 13.0 + 3.7) * 2.0;
}
