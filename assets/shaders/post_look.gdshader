shader_type canvas_item;
// Full-screen look over the 3D view.
// mode 0: raw 3D, 1: painterly (Kuwahara filter), 2: soft pixel,
// 3: hybrid (main.gd): plain 3D with a softer grade, the brush only on the soft stuff.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int mode = 1;
uniform float pixel_size = 3.0;
uniform float saturation = 1.08;
uniform float contrast = 1.05;
uniform vec3 grade = vec3(1.02, 1.0, 0.96);
uniform float vignette = 0.25;

// Hybrid (mode 3), all set each frame by main.gd:
// crisp_mask: alpha is set where something that should stay sharp is drawn (LookMask).
uniform sampler2D crisp_mask : filter_linear;
uniform float brush = 1.5;        // brush step in screen pixels; shrinks as the camera zooms out
uniform float paint = 1.0;        // how much of the brush shows (also eased off zoomed out)
uniform float keep_detail = 0.7;  // small, high-contrast specks (bobbers, window frames) survive the brush
uniform float haze = 0.08;        // soft haze toward the top of the screen (the far side)
uniform float glow = 0.18;        // soft bloom off bright things
uniform float lift = 0.035;       // raised blacks, so shadows aren't pitch
uniform vec3 warm = vec3(1.04, 1.0, 0.93);

// A spot the brush leaves alone (StageView.keep_clear): center and radii, in screen UV.
uniform vec4 clear_spot = vec4(0.0);

const int R = 3;

float brushed(vec2 uv) {
	return clear_spot.z > 0.0 ? smoothstep(0.6, 1.0, length((uv - clear_spot.xy) / clear_spot.zw)) : 1.0;
}

vec3 kuwahara(vec2 uv, vec2 px) {
	// (px can be scaled: a bigger step is a bigger brush)
	vec3 mean[4];
	vec3 sq[4];
	for (int k = 0; k < 4; k++) { mean[k] = vec3(0.0); sq[k] = vec3(0.0); }
	for (int j = -R; j <= 0; j++) {
		for (int i = -R; i <= 0; i++) {
			vec3 a = texture(screen_tex, uv + vec2(float(i), float(j)) * px).rgb;
			mean[0] += a; sq[0] += a * a;
			vec3 b = texture(screen_tex, uv + vec2(float(i + R), float(j)) * px).rgb;
			mean[1] += b; sq[1] += b * b;
			vec3 c = texture(screen_tex, uv + vec2(float(i), float(j + R)) * px).rgb;
			mean[2] += c; sq[2] += c * c;
			vec3 d = texture(screen_tex, uv + vec2(float(i + R), float(j + R)) * px).rgb;
			mean[3] += d; sq[3] += d * d;
		}
	}
	float n = float((R + 1) * (R + 1));
	float best = 1e9;
	vec3 col = vec3(0.0);
	for (int k = 0; k < 4; k++) {
		vec3 m = mean[k] / n;
		vec3 v = abs(sq[k] / n - m * m);
		float s = v.r + v.g + v.b;
		if (s < best) { best = s; col = m; }
	}
	return col;
}

vec3 hybrid(vec2 uv, vec2 px) {
	vec3 orig = texture(screen_tex, uv).rgb;
	vec3 col = orig;
	float crisp = texture(crisp_mask, uv).a;
	float w = paint * (1.0 - smoothstep(0.2, 0.6, crisp)) * brushed(uv);
	if (w > 0.01 && brush > 0.25) {
		vec3 k = kuwahara(uv, px * brush);
		// a speck that stands well apart from its brushed surroundings stays put
		vec3 dv = orig - k;
		float stand = smoothstep(0.12, 0.3, max(max(abs(dv.r), abs(dv.g)), abs(dv.b)));
		col = mix(orig, k, w * (1.0 - stand * keep_detail));
	}
	// soft light: bright areas bleed a little into their surroundings
	vec3 blur = textureLod(screen_tex, uv, 3.0).rgb;
	col += max(blur - vec3(0.55), vec3(0.0)) * glow;
	col = mix(col, max(col, blur), glow * 0.5);
	// haze toward the far side, in the scene's own average color so it works at night too
	vec3 avg = textureLod(screen_tex, vec2(0.5, 0.3), 8.0).rgb;
	vec3 haze_col = mix(avg, vec3(0.85, 0.88, 0.92) * max(dot(avg, vec3(0.333)) * 1.6, 0.15), 0.5);
	float far = 1.0 - smoothstep(0.0, 0.7, uv.y);
	col = mix(col, haze_col, haze * far);
	// warm, gentle grade: lifted blacks, a touch less contrast than the plain look
	col = col * (1.0 - lift) + lift * vec3(0.32, 0.3, 0.34);
	return col * warm;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 col;
	float sat = saturation;
	float con = contrast;
	if (mode == 1) {
		col = mix(texture(screen_tex, uv).rgb, kuwahara(uv, px * 1.5), brushed(uv));
	} else if (mode == 2) {
		vec2 cell = px * pixel_size;
		vec2 suv = (floor(uv / cell) + 0.5) * cell;
		col = texture(screen_tex, suv).rgb;
		col = floor(col * 20.0 + 0.5) / 20.0;
	} else if (mode == 3) {
		col = hybrid(uv, px);
		sat = saturation * 0.97;
		con = 0.98;
	} else {
		col = texture(screen_tex, uv).rgb;
	}
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, sat) * grade;
	col = max(vec3(0.0), (col - 0.45) * con + 0.45);
	vec2 d = uv - 0.5;
	col *= 1.0 - dot(d, d) * vignette;
	COLOR = vec4(col, 1.0);
}
