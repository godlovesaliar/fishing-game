shader_type spatial;
// Clear packaging plastic: nearly nothing face on, brighter along its edges, with a
// couple of soft diagonal glints that slide as the pack turns.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.93, 0.96, 0.96, 1.0);
uniform float base = 0.06;
uniform float glint = 0.30;

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(1.0 - facing, 2.5);
	float d = UV.x * 0.8 + UV.y * 0.55 + NORMAL.x * 0.5;
	float band = smoothstep(0.10, 0.0, abs(d - 0.52)) + 0.6 * smoothstep(0.035, 0.0, abs(d - 0.70));
	ALBEDO = tint.rgb;
	ALPHA = clamp(base + rim * 0.45 + band * glint, 0.0, 0.8);
}
