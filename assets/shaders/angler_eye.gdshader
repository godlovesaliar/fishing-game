shader_type spatial;
// The angler's eyes (scripts/iso/angler_model.gd): the iris is painted grey and takes the
// eye colour where the texture's alpha is 0.6, and a small catchlight sits on both eyes,
// always up and to the left of the camera, so the eyes look alive in any light.
render_mode cull_back;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(0.45, 0.28, 0.16, 1.0);
uniform float catchlight = 0.85;

void light() {
	float nl = dot(NORMAL, LIGHT);
	float band = 0.55 * smoothstep(-0.25, 0.25, nl) + 0.45 * smoothstep(0.30, 0.70, nl);     // (softer steps on skin)
	DIFFUSE_LIGHT += band * ATTENUATION * LIGHT_COLOR / PI;
}

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb * tint.rgb * 1.5, t.rgb, smoothstep(0.7, 0.9, t.a));
	float to_glint = dot(normalize(NORMAL), normalize(vec3(-0.24, 0.24, 1.0)));
	float glint = smoothstep(0.988, 0.994, to_glint) + 0.35 * smoothstep(0.990, 0.997, dot(normalize(NORMAL), normalize(vec3(0.22, -0.20, 1.0))));
	ALBEDO = mix(ALBEDO, vec3(0.97, 0.96, 0.93), clamp(glint * catchlight, 0.0, 1.0));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
