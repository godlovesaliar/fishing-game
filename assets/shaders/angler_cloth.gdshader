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

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb * tint.rgb, t.rgb, smoothstep(0.7, 0.9, t.a));
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.3;
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
}
