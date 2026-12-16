shader_type spatial;
render_mode cull_disabled;

// Fish in the side view (models from tools/blender/build_fish.py: one unit long,
// nose at +X, centred). The body bends behind the shoulders to swim, so the models
// need no bones. IsoSlice sets `bend` every frame.

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float bend = 0.0;        // sideways swing of the tail, radians
uniform float bend_tip = 0.0;    // the same a moment later: the tail tip trails the body
uniform float cut = 0.0;         // 1 on the fin sheet, which the texture's alpha cuts to shape
uniform vec3 haze_color : source_color = vec3(0.1, 0.2, 0.2);
uniform float haze = 0.0;        // fish further back fade into the water

const float PIVOT = 0.08;

void vertex() {
	float t = clamp((PIVOT - VERTEX.x) / (PIVOT + 0.5), 0.0, 1.0);
	float a = mix(bend, bend_tip, t) * t * t * 0.8;
	float s = sin(a);
	float c = cos(a);
	vec2 p = vec2(VERTEX.x - PIVOT, VERTEX.z);
	VERTEX.x = PIVOT + p.x * c + p.y * s;
	VERTEX.z = -p.x * s + p.y * c;
	NORMAL = vec3(NORMAL.x * c + NORMAL.z * s, NORMAL.y, -NORMAL.x * s + NORMAL.z * c);
}

void fragment() {
	vec4 px = texture(tex, UV);
	if (cut > 0.5 && px.a < 0.5) {
		discard;
	}
	ALBEDO = mix(px.rgb, haze_color, haze);
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
