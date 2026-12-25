shader_type spatial;
// Camp enamelware: a glossy coat with pale flecks all through it.
uniform vec4 coat : source_color = vec4(0.09, 0.19, 0.36, 1.0);
uniform vec4 fleck : source_color = vec4(0.86, 0.90, 0.93, 1.0);
uniform float cells = 190.0;      // flecks to the metre

varying vec3 at;

vec3 hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	at = VERTEX;
}

void fragment() {
	vec3 p = at * cells + 50.0;
	vec3 h = hash(floor(p));
	float d = length(fract(p) - (0.3 + h * 0.4));
	float on = step(0.45, h.x) * smoothstep(0.34, 0.24, d);
	ALBEDO = mix(coat.rgb, fleck.rgb, on);
	ROUGHNESS = 0.28;
	SPECULAR = 0.6;
}
