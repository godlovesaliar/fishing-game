shader_type canvas_item;
// Full-screen look over the 3D view.
// mode 0: raw 3D, 1: painterly (Kuwahara filter), 2: soft pixel.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int mode = 1;
uniform float pixel_size = 3.0;
uniform float saturation = 1.08;
uniform float contrast = 1.05;
uniform vec3 grade = vec3(1.02, 1.0, 0.96);
uniform float vignette = 0.25;

const int R = 3;

vec3 kuwahara(vec2 uv, vec2 px) {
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

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 col;
	if (mode == 1) {
		col = kuwahara(uv, px * 1.5);
	} else if (mode == 2) {
		vec2 cell = px * pixel_size;
		vec2 suv = (floor(uv / cell) + 0.5) * cell;
		col = texture(screen_tex, suv).rgb;
		col = floor(col * 20.0 + 0.5) / 20.0;
	} else {
		col = texture(screen_tex, uv).rgb;
	}
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, saturation) * grade;
	col = max(vec3(0.0), (col - 0.45) * contrast + 0.45);
	vec2 d = uv - 0.5;
	col *= 1.0 - dot(d, d) * vignette;
	COLOR = vec4(col, 1.0);
}
