shader_type spatial;

// One material for every tree and shrub (models from tools/blender/build_trees.py).
// Vertex color: rgb is bark on wood and a grey shade on foliage, alpha says which
// (0 wood; 0.5 under a clump of leaves to 1 on top of it). Each tree's leaf color for the season rides in its
// instance custom data (rgb; a is a random phase for the sway).

uniform float snow = 0.0;                 // 0 none, 1 winter: settles on whatever faces up
uniform vec3 snow_color = vec3(0.92, 0.94, 0.98);
uniform float sway = 1.0;                 // how far the crowns move in the wind
// Cross-fade between levels of detail: a pixel is drawn only where the screen's
// dither pattern falls in [dither_from, dither_to). The level fading out and the one
// fading in take complementary halves, so together they always cover every pixel.
uniform float dither_from = 0.0;
uniform float dither_to = 2.0;

// See-through around the angler (set each frame by IsoTrees): tree pixels that sit
// between the camera and the angler, inside a soft circle around him on screen,
// thin out through the same dither so nothing hides him.
// Off (see_amount 0) for every other user of this shader.
uniform vec3 see_center = vec3(0.0);      // world position the circle centers on
uniform float see_radius = 2.0;           // world units across the view (ortho: same as screen)
uniform float see_amount = 0.0;           // 0 off .. 1 fully cleared at the middle

// Distance: fades the far treeline of the fishing view into the sky (0 for everything else).
uniform float haze = 0.0;
uniform vec3 haze_color = vec3(0.6, 0.7, 0.8);

// Hybrid look (main.gd sets it; 0 in the other looks): the leaves get broken into
// brush dabs of slightly different shade and warmth, so the crowns read painted even
// though the screen filter leaves them mostly alone when zoomed out.
global uniform float paint_amount;

varying vec3 wp;
varying float leaf_v;

float h3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vn3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(h3(i), h3(i + vec3(1, 0, 0)), f.x), mix(h3(i + vec3(0, 1, 0)), h3(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(h3(i + vec3(0, 0, 1)), h3(i + vec3(1, 0, 1)), f.x), mix(h3(i + vec3(0, 1, 1)), h3(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void vertex() {
	// Colors are used as picked (sRGB numbers), like the rest of the 3D world.
	vec3 leaf = INSTANCE_CUSTOM.rgb;
	float leafy = step(0.25, COLOR.a);
	vec3 c = COLOR.rgb * mix(vec3(1.0), leaf * 1.04, leafy);
	// snow lies on the tops of the clumps, and along the upper side of a limb
	float up = mix(NORMAL.y, COLOR.a * 2.0 - 1.0, leafy);
	float settle = snow * smoothstep(0.62, 0.9, up) * mix(0.65, 0.7, leafy);
	COLOR.rgb = mix(c, snow_color, settle);
	// crowns lean a little with the breeze; trunks stay planted
	float t = TIME * 0.9 + INSTANCE_CUSTOM.a * 6.283;
	float reach = sway * 0.012 * VERTEX.y * (0.4 + 0.6 * leafy);
	VERTEX.x += sin(t) * reach;
	VERTEX.z += cos(t * 0.8 + 1.7) * reach;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	leaf_v = leafy;
}

void fragment() {
	float d = (BAYER[(int(FRAGCOORD.x) & 3) + (int(FRAGCOORD.y) & 3) * 4] + 0.5) / 16.0;
	if (d < dither_from || d >= dither_to) {
		discard;
	}
	if (see_amount > 0.0) {
		vec3 c = (VIEW_MATRIX * vec4(see_center, 1.0)).xyz;
		float across = length(VERTEX.xy - c.xy);
		// only what stands between the camera and the angler (nearer the camera than he is)
		float front = smoothstep(-0.1, 0.5, VERTEX.z - c.z);
		float cut = see_amount * front * (1.0 - smoothstep(see_radius * 0.5, see_radius, across));
		if (d < cut) {
			discard;
		}
	}
	vec3 col = COLOR.rgb;
	if (paint_amount > 0.0) {
		// dabs: blotches a hand's width across, stepped so each reads as one stroke
		float dab = vn3(wp * 3.2);
		float tone = floor(dab * 4.0 + 0.5) / 4.0;
		float warmth = vn3(wp * 1.3 + 7.1);
		vec3 dabbed = col * mix(0.84, 1.16, tone);
		dabbed = mix(dabbed, dabbed * vec3(1.1, 1.04, 0.84), smoothstep(0.55, 0.8, warmth) * 0.6);
		dabbed = mix(dabbed, dabbed * vec3(0.9, 0.98, 1.08), smoothstep(0.45, 0.2, warmth) * 0.5);
		col = mix(col, dabbed, paint_amount * mix(0.35, 1.0, leaf_v));
	}
	ALBEDO = col * (1.0 - haze);
	EMISSION = haze_color * haze;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
