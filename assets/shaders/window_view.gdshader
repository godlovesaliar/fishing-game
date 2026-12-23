shader_type spatial;
render_mode unshaded, shadows_disabled;
// What you see out of a home's window: sky, a line of trees and the ground, by the hour.

uniform vec3 sky : source_color = vec3(0.6, 0.75, 0.9);
uniform vec3 ground : source_color = vec3(0.4, 0.55, 0.28);
uniform vec3 trees : source_color = vec3(0.25, 0.4, 0.2);
uniform float day = 1.0;

float bumps(float x) {
	return sin(x * 9.0) * 0.035 + sin(x * 23.0 + 1.3) * 0.025 + sin(x * 51.0) * 0.012;
}

void fragment() {
	vec2 uv = UV;
	vec3 col = mix(sky, sky * 1.12, uv.y);
	float far = 0.47 + bumps(uv.x + 0.7);
	float near = 0.55 + bumps(uv.x * 0.8 + 3.0) * 1.3;
	vec3 lit = vec3(mix(0.1, 1.0, day));
	lit.b = mix(0.16, 1.0, day);
	col = mix(col, mix(trees, sky, 0.35) * lit, smoothstep(far - 0.01, far + 0.01, uv.y));
	col = mix(col, trees * lit, smoothstep(near - 0.008, near + 0.008, uv.y));
	col = mix(col, ground * lit, smoothstep(0.7, 0.72, uv.y));
	ALBEDO = col;
}
