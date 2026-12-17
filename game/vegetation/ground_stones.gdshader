shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://materials/weather_inc.gdshaderinc"

global uniform float ur_wetness;
global uniform float ur_snow_cover;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
instance uniform float stone_range = 34.0;

varying vec3 world_pos;
varying vec3 local;
varying vec3 world_normal;
varying vec4 stone; // sandstone fraction, tint, radius, height ratio

void vertex() {
	stone = INSTANCE_CUSTOM;
	local = VERTEX;
	// Small pieces disappear first. Shrink into the contact point in
	// the opaque pass, keeping depth writes and avoiding alpha sorting.
	float far_m = stone_range * mix(0.5, 1.0, smoothstep(0.02, 0.14, stone.z));
	float dist = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	VERTEX *= 1.0 - smoothstep(far_m * 0.72, far_m, dist);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	// Instance axes are orthogonal but the stones have unequal radii.
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 sq = vec3(dot(axes[0], axes[0]), dot(axes[1], axes[1]), dot(axes[2], axes[2]));
	world_normal = normalize(axes * (NORMAL / max(sq, vec3(0.00001))));
}

void fragment() {
	vec3 n = normalize(world_normal);
	NORMAL = mat3(VIEW_MATRIX) * n;
	vec2 face = local.xz + local.y * vec2(0.51, -0.36);
	vec4 grain = texture(detail_tex, face * (stone.z * 2.2) + stone.yy);
	vec4 bed = texture(detail_tex, vec2(local.x - local.z, local.y * stone.w) * vec2(0.05, 0.32) + stone.yy);
	vec3 granite = mix(vec3(0.09, 0.084, 0.078), vec3(0.31, 0.29, 0.26), grain.a);
	granite *= 1.0 - 0.35 * smoothstep(0.64, 0.87, grain.b);
	vec3 sandstone = mix(vec3(0.23, 0.126, 0.073), vec3(0.51, 0.37, 0.23), bed.r);
	vec3 rock = mix(granite, sandstone, stone.x);
	rock *= mix(0.65, 1.23, stone.y) * mix(0.76, 1.18, grain.r);
	float sky = 1.0 - ur_sheltered(world_pos);
	float wet = ur_wetness * sky;
	float snow = smoothstep(0.0, 0.25, ur_snow_cover * 1.4 - (1.0 - n.y) * 2.2) * sky;
	rock = mix(rock * (1.0 - 0.36 * wet), vec3(0.82, 0.84, 0.88), snow);
	float contact = smoothstep(-0.06, 0.54, local.y);
	ALBEDO = rock * mix(0.49, 1.0, contact) * ur_cloud_shadow(world_pos, CAMERA_POSITION_WORLD);
	ROUGHNESS = mix(mix(0.89, 0.32, wet), 0.55, snow);
	AO = mix(0.46, 1.0, contact);
}
