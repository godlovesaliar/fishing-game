shader_type spatial;
// Hair and beards (scripts/iso/angler_model.gd, materials ending "_cut"): a sheet
// cut to shape by its texture's alpha, in the hair colour.
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.95;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness;
}
