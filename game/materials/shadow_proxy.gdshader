// Shadow-only caster for mid-distance trees (VegetationSpecies.shadow_proxy):
// an opaque low-poly crown hull, drawn only into the shadow maps
// (SHADOW_CASTING_SETTING_SHADOWS_ONLY), so no alpha test and no wind. The
// mesh holds one hull per shape variant (UV.x); an instance keeps its own
// (INSTANCE_CUSTOM.w = variant + 1).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

void vertex() {
	if (INSTANCE_CUSTOM.w > 0.5 && abs(UV.x - (INSTANCE_CUSTOM.w - 1.0)) > 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	ALBEDO = vec3(0.0);
}
