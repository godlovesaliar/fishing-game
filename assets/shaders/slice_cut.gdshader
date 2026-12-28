shader_type spatial;
// The cut face of the bank in the fishing view: dark topsoil with roots hanging in it,
// then packed subsoil in uneven bands with stones. Vertex color = the soil's base color
// (sRGB), UV = (distance along, depth below the grass), both in world units.
render_mode cull_disabled;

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

#include "res://assets/shaders/slice_soil.gdshaderinc"

void fragment() {
	ALBEDO = bank_soil(COLOR.rgb, UV);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
