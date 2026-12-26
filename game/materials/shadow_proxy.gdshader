// Shadow-only caster for mid-distance trees (VegetationSpecies.shadow_proxy):
// an opaque low-poly crown hull, drawn only into the shadow maps
// (SHADOW_CASTING_SETTING_SHADOWS_ONLY), so no alpha test and no wind.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

global uniform vec3 ur_forest_light;

void vertex() {
	// The shadow pass renders from the light. Use the main camera to
	// thin each crown independently before its whole cell stops casting.
	if (ur_forest_light.y > ur_forest_light.x) {
		float d = distance(MODEL_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
		VERTEX.xz *= 1.0 - smoothstep(ur_forest_light.x, ur_forest_light.y, d);
	}
}

void fragment() {
	ALBEDO = vec3(0.0);
}
