shader_type spatial;
render_mode cull_disabled;

// The soft part of a lure in the side view: worms, skirts, hair, legs, a crayfish's tail.
// The model is straight along X; here it is laid along `spine`, a chain of points that
// scripts/iso/side_lure.gd moves through the water every frame.

const int N = 14;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 spine[N];           // front to back, in the lure's own upright frame
uniform float front = 0.5;       // the model's X at spine[0] ...
uniform float span = 1.0;        // ... and how far back it runs from there
uniform float axis_y = 0.0;      // height of the line it bends along, in the model
uniform float size = 1.0;        // model units -> view units
uniform float flutter = 0.0;     // a ripple running down the loose end, view units
uniform float loose = 0.6;       // where along it the ripple starts
uniform float waves = 9.0;
uniform float phase = 0.0;
uniform float breathe = 1.0;     // hair and skirts: under 1 they fold in, over 1 they flare
uniform float rough = 0.35;

void vertex() {
	float t = (front - VERTEX.x) / span;
	float f = clamp(t, 0.0, 1.0) * float(N - 1);
	int i = min(int(f), N - 2);
	float k = f - float(i);
	vec2 a = spine[max(i - 1, 0)];
	vec2 b = spine[i];
	vec2 c = spine[i + 1];
	vec2 d = spine[min(i + 2, N - 1)];
	vec2 m0 = (c - a) * 0.5;
	vec2 m1 = (d - b) * 0.5;
	float k2 = k * k;
	float k3 = k2 * k;
	vec2 at = b * (2.0 * k3 - 3.0 * k2 + 1.0) + m0 * (k3 - 2.0 * k2 + k) + c * (3.0 * k2 - 2.0 * k3) + m1 * (k3 - k2);
	vec2 fwd = -normalize(b * (6.0 * k2 - 6.0 * k) + m0 * (3.0 * k2 - 4.0 * k + 1.0) + c * (6.0 * k - 6.0 * k2) + m1 * (3.0 * k2 - 2.0 * k) + vec2(-1e-6, 0.0));
	vec2 up = vec2(-fwd.y, fwd.x);
	float free = smoothstep(loose, 1.0, t);
	float open = mix(1.0, breathe, free);
	// (strands lying in different places ripple a little out of step)
	float ph = phase - t * waves + VERTEX.z * 14.0;
	at += up * ((VERTEX.y - axis_y) * size * open + sin(ph) * flutter * free);
	float z = VERTEX.z * size * open + cos(ph * 0.83) * flutter * 0.7 * free;
	vec3 n = NORMAL;
	VERTEX = vec3(at, z);
	NORMAL = normalize(vec3(fwd * n.x + up * n.y, n.z));
}

void fragment() {
	ALBEDO = texture(tex, UV).rgb;
	ROUGHNESS = rough;
	SPECULAR = 0.45;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
