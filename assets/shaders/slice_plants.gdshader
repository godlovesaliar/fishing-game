shader_type spatial;
// Grass, reeds and flowers along the bank in the fishing view. Vertex color: rgb shade
// (dark at the root), alpha how far it bends in the wind. Instance color = the plant's.
render_mode cull_disabled;

varying vec3 tint;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = TIME * 1.3 + at.x * 1.1 + at.z * 0.7;
	float gust = sin(t) * 0.7 + sin(t * 2.3 + at.x * 3.0) * 0.3;
	VERTEX.x += gust * INSTANCE_CUSTOM.r * 0.35 * VERTEX.y * VERTEX.y;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.25), 0.85));   // lit like the ground it grows from
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
