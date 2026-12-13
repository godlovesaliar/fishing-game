shader_type spatial;

// One material for every tree and shrub (models from tools/blender/build_trees.py).
// Vertex color: rgb is bark on wood and a grey shade on foliage, alpha says which
// (0 wood; 0.5 under a clump of leaves to 1 on top of it). Each tree's leaf color for the season rides in its
// instance custom data (rgb; a is a random phase for the sway).

uniform float snow = 0.0;                 // 0 none, 1 winter: settles on whatever faces up
uniform vec3 snow_color = vec3(0.92, 0.94, 0.98);
uniform float sway = 1.0;                 // how far the crowns move in the wind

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
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
