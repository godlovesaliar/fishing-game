shader_type spatial;
// The angler's skin (scripts/iso/angler_model.gd, materials ending "_lin"): painted in
// a light tone and multiplied by the skin tone picked on the Create an Angler screen
// where the texture's alpha is 0.6 (1 keeps the paint's own colour).
render_mode cull_back;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.75;
// Under a tank top (which is laid out like the skin) the skin it covers is not drawn,
// so none can show through it: `cover` is the tank's texture.
uniform sampler2D cover : filter_linear, repeat_enable;
uniform float covered = 0.0;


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
	float band = 0.55 * smoothstep(-0.25, 0.25, nl) + 0.45 * smoothstep(0.30, 0.70, nl);     // (softer steps on skin)
	DIFFUSE_LIGHT += band * ATTENUATION * LIGHT_COLOR / PI;
}

void fragment() {
	if (covered > 0.5 && texture(cover, UV).a > 0.5) {
		discard;
	}
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb * tint.rgb, t.rgb, smoothstep(0.7, 0.9, t.a));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALBEDO *= 0.95 + 0.10 * _blot(UV * 46.0) * _blot(UV * 13.0 + 3.7) * 2.0;
}
