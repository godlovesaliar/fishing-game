shader_type spatial;
// The angler's face (scripts/iso/angler_model.gd, materials ending "_lin"): like
// angler_cloth, but read smoothly so the painted eyes, brows and lips stay soft. The
// texture's alpha says where the skin tone applies (1) and where the paint keeps its own
// colour (0.5: the whites and irises of the eyes), blending smoothly between.
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.8;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb, t.rgb * tint.rgb, clamp((t.a - 0.5) * 2.0, 0.0, 1.0));
	ROUGHNESS = roughness;
}
