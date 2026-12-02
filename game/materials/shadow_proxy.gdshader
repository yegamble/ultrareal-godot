// Shadow-only caster for mid-distance trees (VegetationSpecies.shadow_proxy):
// an opaque low-poly crown hull, drawn only into the shadow maps
// (SHADOW_CASTING_SETTING_SHADOWS_ONLY), so no alpha test and no wind.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

void fragment() {
	ALBEDO = vec3(0.0);
}
