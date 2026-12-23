shader_type spatial;
// The bread bag's clear plastic: hardly there face on, paler along its edges and pleats.
// Lit, unlike shop_clear, so it doesn't glow by the campfire at night.
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

void vertex() {
	VERTEX += NORMAL * 0.004;
}

void fragment() {
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.2);
	ALBEDO = vec3(0.95, 0.97, 0.97);
	ALPHA = clamp(0.07 + rim * 0.5, 0.0, 0.7);
	ROUGHNESS = 0.18;
	SPECULAR = 0.7;
}
