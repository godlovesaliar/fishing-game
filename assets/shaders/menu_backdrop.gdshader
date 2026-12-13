shader_type canvas_item;
// Behind a menu: the game, softened and dimmed, as if you looked down at what's in
// your hands and the pond went out of focus.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float dim = 0.5;
uniform float radius = 0.006;

void fragment() {
	vec3 c = vec3(0.0);
	float n = 0.0;
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			c += texture(screen_tex, SCREEN_UV + vec2(float(x), float(y)) * radius * vec2(0.5625, 1.0)).rgb;
			n += 1.0;
		}
	}
	COLOR = vec4(c / n * dim, 1.0);
}
