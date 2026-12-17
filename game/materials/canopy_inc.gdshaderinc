// Canopy-density lookup (vegetation/canopy_map.gd): tree-crown cover and the
// conifer share of it, from the client's raster of the core's plant list.
// `wpos` is the shaders' usual world position (Godot local + ur_origin, i.e.
// world mod 4096 m); the raster wraps every 4096 m the same way.
// Returns vec4(cover 0..1, conifer share 0..1, stand cover 0..1: the cover
// averaged over ~12 m, low under a lone tree; settled 0..1: share of roads,
// sidewalks and lawns within ~10 m); zero when no map is live.

global uniform sampler2D ur_canopy : filter_linear, repeat_enable;
global uniform float ur_canopy_on;

vec4 ur_canopy_at(vec3 wpos) {
	if (ur_canopy_on < 0.5) {
		return vec4(0.0);
	}
	// fract: global samplers do not take the repeat hint; the map has no
	// mips, so the seam costs nothing.
	return textureLod(ur_canopy, fract(wpos.xz * (1.0 / 4096.0)), 0.0);
}

// Forest weight (0..1) for forest-floor ground: a stand of trees, not in a
// settlement's yards (shared by the terrain and the grass field's rule).
float ur_forest_floor(vec4 can) {
	return smoothstep(0.38, 0.8, min(can.r, can.b * 1.15)) * (1.0 - smoothstep(0.04, 0.2, can.a));
}

// Ambient occlusion of the open sky under a canopy of [param cover]: the
// forest interior is lit by what comes through and between the crowns, not
// by the whole sky dome (multiplies AO; direct sun is the shadow map's job).
float ur_canopy_ao(float cover) {
	return 1.0 - 0.72 * cover;
}
