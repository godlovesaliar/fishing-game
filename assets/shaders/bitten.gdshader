shader_type spatial;
// Food in your hand, eaten from the top down (HeldFood): everything above `edge` is gone,
// along a line of round bites, and what shows inside the bite is `inside`.
render_mode cull_disabled;

uniform sampler2D tex : source_color, hint_default_white, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 inside : source_color = vec4(0.93, 0.87, 0.74, 1.0);
uniform float rough = 0.8;
uniform bool vertex_colors = false;
uniform bool vertex_srgb = false;
uniform mat4 to_food;         // this mesh's place in the whole thing
uniform float edge = 10.0;    // height left (metres)
uniform float bite = 0.03;    // how wide a bite is

varying vec3 at;

void vertex() {
	at = (to_food * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float k = fract(at.x / bite + 0.25) - 0.5;
	float line = edge + bite * (0.5 - sqrt(max(0.0, 0.25 - k * k))) * 0.9 + sin(at.x * 310.0 + at.z * 190.0) * 0.0009;
	if (at.y > line) {
		discard;
	}
	vec4 c = texture(tex, UV) * tint;
	if (vertex_colors) {
		c.rgb *= vertex_srgb ? pow(COLOR.rgb, vec3(2.2)) : COLOR.rgb;
	}
	ALBEDO = FRONT_FACING ? c.rgb : inside.rgb;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = rough;
}
