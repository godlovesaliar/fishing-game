shader_type spatial;
// The angler's skin (scripts/iso/angler_model.gd, materials ending "_lin"): painted in
// a light tone and multiplied by the skin tone picked on the Create an Angler screen
// where the texture's alpha is 0.6 (1 keeps the paint's own colour).
render_mode cull_back;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.75;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb * tint.rgb, t.rgb, smoothstep(0.7, 0.9, t.a));
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
}
