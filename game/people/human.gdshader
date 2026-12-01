// Near-tier procedural human (skinned by the Skeleton3D; appearance per
// MeshInstance3D through instance uniforms set by HumanRig).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://people/human_common.gdshaderinc"

instance uniform vec4 skin_col : source_color = vec4(0.7, 0.52, 0.42, 1.0);
instance uniform vec4 hair_col : source_color = vec4(0.1, 0.06, 0.04, 1.0);
instance uniform vec4 top_col : source_color = vec4(0.3, 0.35, 0.5, 1.0);
instance uniform vec4 bottom_col : source_color = vec4(0.15, 0.17, 0.22, 1.0);
instance uniform vec4 shoe_col : source_color = vec4(0.08, 0.07, 0.07, 1.0);
instance uniform vec4 lip_col : source_color = vec4(0.62, 0.32, 0.3, 1.0);
instance uniform vec4 iris_col : source_color = vec4(0.25, 0.15, 0.08, 1.0);
instance uniform vec4 frame_col : source_color = vec4(0.05, 0.05, 0.05, 1.0);
// sleeve, hem, collar (y/H), waist (y/H)
instance uniform vec4 cloth = vec4(1.0, 1.0, 0.82, 0.58);
// stubble, outdoors, fade (0 = visible), unused
instance uniform vec4 misc = vec4(0.0, 1.0, 0.0, 0.0);

uniform float sss_scale = 1.0;

varying vec4 v_c0;
varying flat float v_part;

void vertex() {
	v_c0 = CUSTOM0;
	v_part = CUSTOM0.x;
}

void fragment() {
	HumanLook L;
	L.skin = skin_col.rgb;
	L.hair = hair_col.rgb;
	L.top = top_col.rgb;
	L.bottom = bottom_col.rgb;
	L.shoe = shoe_col.rgb;
	L.lip = lip_col.rgb;
	L.iris = iris_col.rgb;
	L.frame = frame_col.rgb;
	L.sleeve = cloth.x;
	L.hem = cloth.y;
	L.collar = cloth.z;
	L.waist = cloth.w;
	L.stubble = misc.x;
	L.outdoors = misc.y;
	L.detail = 1.0;
	vec3 alb;
	float rough;
	float spec;
	float sss;
	float occl;
	float a;
	hh_shade(v_part, v_c0.y, v_c0.z, v_c0.w, UV, L, alb, rough, spec, sss, occl, a);
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	SSS_STRENGTH = sss * sss_scale;
	AO = occl;
	AO_LIGHT_AFFECT = 0.3;
	BACKLIGHT = vec3(sss * 0.25) * alb;
}
