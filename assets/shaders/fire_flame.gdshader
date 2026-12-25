shader_type spatial;
// The campfire's flames (scripts/iso/campfire.gd): several upright sheets that turn to
// face the camera. Fire is glowing gas, so a sheet mostly adds light and hides little of
// what's behind it: thin and clear at the foot, where the logs show through, brightest a
// little above, then torn into licks that thin out to nothing. No hard edges anywhere;
// the shape comes from the sheets piling up.
// Each quad: VERTEX = where its foot stands, UV = corner (y 0 at the foot), UV2 = (seed, size).
render_mode unshaded, world_vertex_coords, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, blend_premul_alpha;

uniform float strength = 1.0;   // 0.5 burning low, 1 a good blaze
uniform float day = 1.0;        // in daylight it hides a bit more, or it would wash out
uniform vec2 sheet = vec2(0.36, 0.5);
varying flat vec2 v_seed;

const uint CRISP = 2048u;       // LookMask.BIT: the camera that draws only the crisp mask

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.52 + noise(p * 2.03 + 11.3) * 0.29 + noise(p * 4.1 + 5.7) * 0.19;
}

void vertex() {
	float s = length(MODEL_MATRIX[1].xyz);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	// upright, but leaning back to the camera when it looks down from high up
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[1].xyz, 0.4));
	vec2 c = vec2(UV.x - 0.5, UV.y) * sheet * UV2.y * s;
	VERTEX += right * c.x + up * c.y * mix(0.6, 1.0, strength);
	v_seed = UV2;
}

void fragment() {
	float h = UV.y;
	float x = (UV.x - 0.5) * 2.0;
	float t = TIME * (0.9 + 0.25 * fract(v_seed.x * 3.7)) + v_seed.x * 17.3;
	// hot air drags the flame about, more the higher it gets
	x += (noise(vec2(t * 0.9, v_seed.x)) - 0.5) * 0.8 * h * h;
	x += (fbm(vec2(x * 1.3 + v_seed.x, h * 2.2 - t * 1.9)) - 0.5) * 1.1 * smoothstep(0.05, 0.8, h);
	// long upward streaks, with finer ones racing through them
	float streak = fbm(vec2(x * 3.2 + v_seed.x * 5.0, h * 1.9 - t * 2.3));
	float fine = fbm(vec2(x * 8.0 - v_seed.x * 3.0, h * 3.6 - t * 3.7));
	float wide = mix(0.8, 0.2, smoothstep(0.0, 0.95, h));
	float body = 1.0 - smoothstep(0.0, 1.0, abs(x) / wide);
	float gas = body * (1.25 - h * 1.05) + (streak - 0.5) * 1.5 * (0.35 + h) + (fine - 0.5) * 0.7 - 0.12 - h * 0.25;
	gas = smoothstep(0.0, 0.95, gas) * smoothstep(0.0, 0.22, body);
	gas *= smoothstep(0.0, 0.2, h) * (1.0 - smoothstep(0.5, 0.97, h));
	if (CAMERA_VISIBLE_LAYERS == CRISP) {   // the Hybrid look keeps its brush off the flames
		ALBEDO = vec3(1.0);
		ALPHA = smoothstep(0.0, 0.05, gas);
	} else {
		float heat = gas * (1.1 - h * 0.55);
		vec3 col = mix(vec3(0.75, 0.13, 0.015), vec3(1.0, 0.36, 0.045), smoothstep(0.05, 0.45, heat));
		col = mix(col, vec3(1.0, 0.68, 0.22), smoothstep(0.4, 0.95, heat));
		// a breath of blue where the gas leaves the wood
		col = mix(col, vec3(0.12, 0.16, 0.5), (1.0 - smoothstep(0.04, 0.2, h)) * 0.5);
		ALBEDO = col * gas * 0.72;
		ALPHA = gas * mix(0.16, 0.8 * smoothstep(0.0, 0.4, gas), day);
	}
}
