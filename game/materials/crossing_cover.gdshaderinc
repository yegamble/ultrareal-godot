// Distant tree cover is a colour estimate. The individual silhouettes
// and clearings come from CanopyMap within the streamed vegetation range.
// The two terrain meshes use the same ground-space sampling beyond that.
uniform float crossing_tree_density = 0.0;

vec3 ur_valley_cover(vec3 land, vec3 p, vec4 pattern, float lod, float amount, float autumn) {
	float cover = crossing_tree_density * amount;
	if (cover > 0.001) {
		// A broad mixed stand broken up by gaps the size of crowns.
		vec4 grove = textureLod(detail_tex, p.xz * 0.00068 + 0.009 * (pattern.rg - 0.5), lod - 1.52);
		float west = 1.0 - smoothstep(-2770.0, -1750.0, p.x);
		float stand = 0.67 * grove.r + 0.22 * pattern.r + 0.11 * pattern.a + 0.15 * west;
		float threshold = 0.74 - 0.36 * crossing_tree_density;
		float crowns = smoothstep(threshold - 0.1, threshold + 0.12, stand);
		vec3 leaves = mix(vec3(0.012, 0.029, 0.009), vec3(0.042, 0.082, 0.02), pattern.a);
		leaves *= mix(vec3(1.0), vec3(1.65, 1.1, 0.55), 0.68 * autumn);
		land = mix(land, leaves, min(cover * 1.3, 1.0) * crowns);
	}
	return land;
}
