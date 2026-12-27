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

// Frozen over (Onota in winter): snow blown into drifts on grey-blue ice, dark where it's
// swept clear, with pressure cracks running through it.
uniform float ice = 0.0;

float ice_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float ice_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(ice_hash(i), ice_hash(i + vec2(1.0, 0.0)), f.x), mix(ice_hash(i + vec2(0.0, 1.0)), ice_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 ice_color(vec2 p) {
	float drift = ice_noise(p * vec2(0.22, 0.34)) * 0.6 + ice_noise(p * vec2(0.9, 1.5) + 17.0) * 0.28 + ice_noise(p * 4.0) * 0.12;
	vec3 bare = mix(vec3(0.33, 0.45, 0.53), vec3(0.47, 0.58, 0.64), ice_noise(p * 0.6 + 40.0));
	float bend = ice_noise(p * 0.5 + 9.0);
	float crack = min(abs(fract(p.x * 0.11 + p.y * 0.03 + bend * 0.35) - 0.5), abs(fract(p.y * 0.09 - p.x * 0.025 + bend * 0.3) - 0.5));
	bare = mix(vec3(0.74, 0.82, 0.86), bare, smoothstep(0.002, 0.008, crack));
	return mix(bare, vec3(0.60, 0.66, 0.76), smoothstep(0.30, 0.50, drift));
}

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
	if (ice > 0.5) {
		ALBEDO = ice_color(p);
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);   // (the sheet faces up, whichever way it was wound)
		ALPHA = 1.0;
		EMISSION = vec3(0.0);
	}
}
