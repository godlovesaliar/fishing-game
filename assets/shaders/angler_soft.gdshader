shader_type spatial;
// Stubble and eyebrows (scripts/iso/angler_model.gd, materials ending "_soft"): a fine, see-through
// shadow of hair over the lower face, in the hair colour.
render_mode blend_mix, cull_back, depth_draw_opaque, shadows_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.95;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb;
	ALPHA = t.a;
	ROUGHNESS = roughness;
}
