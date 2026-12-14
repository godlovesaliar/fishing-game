shader_type spatial;
// The angler's skin and clothes (scripts/iso/angler_model.gd). The texture is painted
// in light neutral tones; its alpha says where the colour picked on the Create an
// Angler screen applies (1) and where the paint keeps its own colour (0.5: buttons,
// buckles, eyes, the cap logo; not 0, which the texture importer would repaint). Both faces draw, so open sleeves and hems never show
// a hole.
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_nearest_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.9;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb, t.rgb * tint.rgb, smoothstep(0.6, 0.9, t.a));
	ROUGHNESS = roughness;
}
