shader_type spatial;
// Lily pads riding the lake's swell. The wave below must match the one in water.gdshader,
// so each pad rises, falls and tilts with the surface under it. Otherwise it is the plain
// vertex-color material the rest of the props use (iso_world._vc_material).
render_mode cull_disabled;

void vertex() {
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));
	}
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(w.x * 1.1 + TIME * 0.9) * 0.015 + cos(w.z * 1.4 + TIME * 0.7) * 0.015;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.5;
}