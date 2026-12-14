shader_type spatial;
// Soft stylized lake water. Vertex color: r = depth (0 shallow .. 1 deep),
// g = shoreline (1 at the shore) for a band of foam.
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform vec3 shallow_color : source_color = vec3(0.42, 0.54, 0.48);
uniform vec3 deep_color : source_color = vec3(0.20, 0.31, 0.33);
uniform vec3 foam_color : source_color = vec3(0.86, 0.88, 0.84);
uniform float light_mix = 1.0;
uniform float sky = 1.0;   // set from the time of day
uniform vec3 sky_tint : source_color = vec3(0.7, 0.75, 0.8);   // sky and fog color, reflected on the surface
uniform float clear_alpha = 0.62;   // how much of the bottom shows in the shallows (clear water = lower)
// Polluted water (Turner Pond before the cleanup, HomeBase.health): 1 is a stained, flat
// red-brown that hardly takes the sky; 0 is clean water with the sky on it.
uniform float murk = 0.0;

varying float v_depth;
varying float v_shore;
varying vec3 v_world;

void vertex() {
	v_depth = COLOR.r;
	v_shore = COLOR.g;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(v_world.x * 1.1 + TIME * 0.9) * 0.015 + cos(v_world.z * 1.4 + TIME * 0.7) * 0.015;
}

void fragment() {
	vec3 c = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, v_depth));
	// gentle painterly ripples
	float r = sin(v_world.x * 3.1 + TIME * 0.6) * cos(v_world.z * 2.7 - TIME * 0.5);
	c += vec3(0.025) * r;
	float foam = smoothstep(0.55, 1.0, v_shore + sin(v_world.x * 5.0 + v_world.z * 4.0 + TIME * 1.5) * 0.08);
	c = mix(c, sky_tint, mix(0.3, 0.1, murk));   // a little of the sky on the surface, so dark water still reads as water
	c = mix(c, foam_color, foam * 0.55);
	ALBEDO = c;
	ALPHA = mix(clear_alpha, max(clear_alpha, 0.94), smoothstep(0.0, 0.6, v_depth)) * (1.0 - foam * 0.2);
	EMISSION = c * 0.22 * sky;   // the lake holds a little sky light
	ROUGHNESS = mix(0.25, 0.6, murk);
	SPECULAR = mix(0.35, 0.08, murk);
}
