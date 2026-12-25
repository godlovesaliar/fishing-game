shader_type spatial;
// Sparks off the campfire (scripts/iso/campfire.gd): specks that shoot up, waver and die.
// Each quad: UV = corner, UV2 = (seed, how far through its flight it starts).
render_mode unshaded, world_vertex_coords, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

varying flat float v_age;

void vertex() {
	float s = length(MODEL_MATRIX[1].xyz);
	float run = TIME * (0.35 + 0.3 * UV2.x) + UV2.y * 5.0;
	float age = fract(run);
	float k = floor(run) * 12.9 + UV2.x * 78.2;   // a new path every flight
	vec2 dir = vec2(sin(k * 1.7), cos(k * 2.3));
	vec3 at = vec3(dir.x * (0.05 + 0.2 * age), 0.12 + age * (0.6 + 0.5 * fract(k * 0.37)), dir.y * (0.05 + 0.2 * age));
	at.x += sin(age * 11.0 + k) * 0.03;
	vec2 c = (UV - 0.5) * 0.009 * (1.0 - age * 0.6);
	VERTEX += (at + normalize(INV_VIEW_MATRIX[0].xyz) * c.x + normalize(INV_VIEW_MATRIX[1].xyz) * c.y) * s;
	v_age = age;
}

void fragment() {
	ALBEDO = mix(vec3(1.0, 0.72, 0.25), vec3(0.9, 0.16, 0.02), v_age);
	ALPHA = (1.0 - smoothstep(0.3, 0.5, length(UV - 0.5))) * (1.0 - smoothstep(0.6, 1.0, v_age));
}
