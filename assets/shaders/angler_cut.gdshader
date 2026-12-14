shader_type spatial;
// Beards and stubble (scripts/iso/angler_model.gd): one sheet over the lower face,
// cut to shape by the texture's alpha, in the hair colour.
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_nearest_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.95;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness;
}
