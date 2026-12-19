shader_type spatial;
// The pond's surface in the fishing view, seen almost edge-on. Same colors, sky tint and
// murk as the overhead water.gdshader (IsoSlice copies its settings across), with what a
// low angle adds: long flat ripples, the far bank's dark reflection, glints of sun.
// Vertex color: r = depth (0 shallow .. 1 deep), g = at the shore, b = under the far bank.
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform vec3 shallow_color : source_color = vec3(0.42, 0.54, 0.48);
uniform vec3 deep_color : source_color = vec3(0.20, 0.31, 0.33);
uniform vec3 foam_color : source_color = vec3(0.86, 0.88, 0.84);
uniform vec3 bank_color : source_color = vec3(0.12, 0.2, 0.1);   // the woods, mirrored
uniform float sky = 1.0;
uniform vec3 sky_tint : source_color = vec3(0.7, 0.75, 0.8);
uniform float murk = 0.0;
uniform float clear_alpha = 0.62;

varying vec3 wp;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wp.xz + vec2(600.0);   // (the slice sits far from the origin)
	vec3 c = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, COLOR.r));
	float drift = TIME * 0.12;
	float broad = vnoise(vec2(p.x * 0.7 + drift, p.y * 2.2 - drift * 2.0));
	float fine = vnoise(vec2(p.x * 2.3 - drift * 1.5, p.y * 6.5 + drift * 3.0));
	float ripple = broad * 0.6 + fine * 0.4;
	// the sky lies on the water, more of it on the faces of the ripples
	c = mix(c, sky_tint, mix(0.42, 0.22, murk) * mix(0.35, 1.5, ripple));
	// the far bank's reflection, broken up by the ripples
	float refl = COLOR.b * smoothstep(0.15, 0.75, COLOR.b + (ripple - 0.5) * 0.7);
	c = mix(c, bank_color, refl * 0.45);
	float glint = smoothstep(0.70, 0.80, fine * 0.65 + broad * 0.35);
	c = mix(c, foam_color, glint * 0.5 * sky * mix(1.0, 0.6, murk));
	float foam = smoothstep(0.5, 1.0, COLOR.g + (fine - 0.5) * 0.5);
	c = mix(c, foam_color, foam * 0.35);
	ALBEDO = c;
	ALPHA = mix(max(clear_alpha, 0.8), 0.96, smoothstep(0.0, 0.6, COLOR.r));
	EMISSION = c * 0.42 * sky;
	ROUGHNESS = 0.7;
	SPECULAR = 0.1;
}
