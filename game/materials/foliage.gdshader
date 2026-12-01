// Wind-reactive vegetation (trees, bushes, grass, impostors).
//
// Vertex colour channels written by VegetationMeshGen:
//   r = sway weight (0 at the trunk base, grows with height / branch distance)
//   g = leaf flutter weight (1 on leaf cards and grass tips)
//   b = per-branch phase (0..1)
//   a = baked crown occlusion (1 = open)
// INSTANCE_CUSTOM (MultiMesh): x = instance phase, y = tint variation, z = scale.
// Wind comes from the `ur_wind` global (m/s, world space). Bending force grows
// with the square of wind speed (drag), with travelling gusts sampled from a
// noise texture scrolled by the integrated wind (`ur_wind_offset`).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

global uniform vec3 ur_wind;
#include "res://materials/weather_inc.gdshaderinc"
global uniform float ur_wetness;
global uniform float ur_snow_cover;
// Seasons (EnvSystem.seasons): deciduous leaf cover, autumn colour, grass browning.
global uniform float ur_leaf;
global uniform float ur_autumn;
global uniform float ur_grass_dry;

uniform int part = 0; // 0 bark, 1 leaves, 2 impostor, 3 grass
uniform vec3 base_color : source_color = vec3(0.2, 0.3, 0.1);
uniform vec3 alt_color : source_color = vec3(0.3, 0.32, 0.12);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float stiffness = 1.0;      // larger = stiffer (bushes, conifers)
uniform float tree_height = 10.0;   // meters, normalises the bend profile
uniform float fade_start = 1.0e6;   // grass distance fade
uniform float fade_end = 1.0e6;
uniform float alpha_cut = 0.45;
uniform float translucency = 0.5;
// 1 for broadleaf trees and bushes (seasonal), 0 for conifers / evergreens.
uniform float deciduous = 0.0;

// Autumn tint of a leaf colour: per-instance yellow / orange / red.
vec3 autumn_tint(vec3 c, float tint, float amount) {
	vec3 a = tint < 0.4 ? vec3(0.55, 0.42, 0.06) : (tint < 0.75 ? vec3(0.6, 0.25, 0.04) : vec3(0.45, 0.09, 0.04));
	float l = dot(c, vec3(0.3, 0.6, 0.1));
	return mix(c, a * (0.6 + l * 1.4), amount);
}

varying vec3 v_wpos;
varying float v_tint;
varying float v_ao;
varying float v_flutter;
varying vec3 v_wnormal;

void vertex() {
	vec3 wp_inst = MODEL_MATRIX[3].xyz + ur_origin;
	float phase = INSTANCE_CUSTOM.x * 6.2831;
	v_tint = INSTANCE_CUSTOM.y;
	v_ao = COLOR.a;
	v_flutter = COLOR.g;
	float speed = length(ur_wind);
	// Travelling gusts: low-frequency noise advected with the wind.
	float gust = texture(detail_tex, (wp_inst.xz - ur_wind_offset) * 0.004).r;
	gust = 0.55 + gust * 0.9;
	mat3 inv_model = inverse(mat3(MODEL_MATRIX));
	vec3 wind_obj = inv_model * ur_wind;
	float drag = speed * speed * 0.0025 / stiffness;
	float t = TIME;
	if (part == 2) {
		// Impostor: whole-card lean only.
		float h01 = clamp(VERTEX.y / tree_height, 0.0, 1.0);
		VERTEX.xz += wind_obj.xz * drag * h01 * h01 * gust * tree_height * 0.04 * (0.8 + 0.2 * sin(t * 0.9 + phase));
	} else {
		float h01 = clamp(VERTEX.y / tree_height, 0.0, 1.5);
		// Trunk / main stem bend: quadratic profile, slow oscillation around the mean lean.
		float osc = 0.75 + 0.25 * sin(t * (1.2 / sqrt(max(tree_height, 0.5)) * 3.0) + phase);
		vec3 bend = wind_obj * drag * h01 * h01 * gust * osc * tree_height * 0.05;
		// Branch sway: perpendicular wobble, per-branch phase.
		float bw = COLOR.r;
		vec3 side = normalize(cross(wind_obj + vec3(0.0001), vec3(0.0, 1.0, 0.0)) + vec3(0.0001));
		vec3 sway = (side * sin(t * 2.1 + phase + COLOR.b * 6.28) + vec3(0.0, 0.4, 0.0) * sin(t * 1.7 + COLOR.b * 9.0)) * bw * (0.02 + speed * 0.012) / stiffness;
		// Leaf flutter: fast, small, along the normal.
		float fl = sin(t * (9.0 + COLOR.b * 7.0) + VERTEX.x * 5.0 + VERTEX.z * 3.0 + phase) * COLOR.g * (0.004 + speed * 0.0035) * gust;
		VERTEX += bend + sway + NORMAL * fl;
		VERTEX.y -= length(bend.xz) * length(bend.xz) * 0.5 / max(VERTEX.y + 0.5, 0.5); // keep length
	}
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wnormal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	float dist = length(VERTEX);
	vec3 col;
	float rough;
	float alpha = 1.0;
	float wet = clamp(ur_wetness, 0.0, 1.0);
	if (part == 0) {
		// Bark: vertical fissures from stretched noise.
		vec4 d = texture(detail_tex, vec2(UV.x * 2.0, UV.y * 0.35));
		vec4 d2 = texture(detail_tex, UV * vec2(5.0, 1.2) + 0.3);
		float fiss = smoothstep(0.55, 0.85, d.b);
		col = base_color * mix(0.6, 1.15, d2.a) * (1.0 - fiss * 0.55);
		col = mix(col, vec3(0.22, 0.26, 0.12), smoothstep(0.65, 0.9, d.r) * 0.35 * (1.0 - v_wnormal.y * 0.5)); // lichen
		rough = 0.92;
		vec3 nt = texture(detail_nrm, vec2(UV.x * 2.0, UV.y * 0.35)).xyz * 2.0 - 1.0;
		NORMAL_MAP = nt * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 1.4;
		AO = v_ao;
	} else if (part == 3) {
		// Grass: darker base, lighter dry tips, per-instance tint.
		col = mix(base_color * 0.55, mix(base_color, alt_color, v_tint), clamp(COLOR.r * 1.3, 0.0, 1.0));
		col *= mix(0.85, 1.1, texture(detail_tex, v_wpos.xz * 0.05).r);
		// Dormant / parched grass turns straw coloured (patchy).
		float dry = clamp(ur_grass_dry * (0.7 + 0.6 * texture(detail_tex, v_wpos.xz * 0.02).g), 0.0, 1.0);
		col = mix(col, vec3(0.3, 0.25, 0.13) * (0.7 + 0.5 * COLOR.r), dry);
		vec4 gt = texture(albedo_tex, UV);
		vec2 gpx = UV * 256.0;
		float gmip = max(0.0, 0.5 * log2(max(dot(dFdx(gpx), dFdx(gpx)), dot(dFdy(gpx), dFdy(gpx)))));
		col *= mix(0.75, 1.15, gt.g) * mix(0.9, 1.1, gt.r);
		rough = 0.8;
		float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
		// Dithered distance fade (stable per pixel) times blade coverage.
		float dither = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
		alpha = step(dither, fade) * gt.a * (1.0 + gmip * 0.4);
		BACKLIGHT = col * translucency;
		AO = mix(0.45, 1.0, clamp(COLOR.r * 1.6, 0.0, 1.0));
	} else if (part == 2) {
		// Impostor: baked albedo (already contains species colours).
		vec4 tex = texture(albedo_tex, UV);
		alpha = tex.a;
		col = tex.rgb * mix(0.9, 1.1, v_tint);
		if (deciduous > 0.5) {
			// Seasons on the baked card: autumn tint, bare crowns read as a thin grey-brown twig haze.
			col = autumn_tint(col, v_tint, ur_autumn);
			float bare = 1.0 - ur_leaf;
			col = mix(col, vec3(0.2, 0.17, 0.14), bare);
			float dith = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
			alpha *= step(dith, mix(1.0, 0.3, bare));
		}
		rough = 0.7;
		BACKLIGHT = col * translucency * 0.6;
		AO = 0.85;
		if (!FRONT_FACING) {
			NORMAL = -NORMAL;
		}
	} else {
		vec4 tex = texture(albedo_tex, UV);
		// Preserve coverage in distant mips (alpha-tested foliage otherwise thins out).
		vec2 px = UV * 256.0;
		float mip = max(0.0, 0.5 * log2(max(dot(dFdx(px), dFdx(px)), dot(dFdy(px), dFdy(px)))));
		alpha = tex.a * (1.0 + mip * 0.35);
		vec3 leaf = mix(base_color, alt_color, clamp(v_tint + (tex.r - 0.5) * 0.6, 0.0, 1.0));
		col = leaf * mix(0.7, 1.15, tex.g);
		if (deciduous > 0.5) {
			// Autumn colour (varying per tree and within the crown), then leaf
			// fall: cards drop out in patches as ur_leaf goes to 0 (bare in winter).
			float n = texture(detail_tex, v_wpos.xz * 0.35 + v_wpos.y * 0.21).r;
			col = autumn_tint(col, fract(v_tint + n * 0.4), clamp(ur_autumn * (0.75 + n * 0.5), 0.0, 1.0));
			alpha *= step(n * 0.98 + 0.01, ur_leaf);
		}
		rough = 0.62;
		BACKLIGHT = col * translucency;
		AO = v_ao;
		if (!FRONT_FACING) {
			NORMAL = -NORMAL; // keep the baked crown normals on both sides
		}
	}
	// Snow sits on upward facing foliage; wet surfaces darken and gloss.
	float up = dot(normalize(v_wnormal), vec3(0.0, 1.0, 0.0));
	float snow = clamp((ur_snow_cover * 1.5 - (1.0 - up) * 1.2) * 2.0, 0.0, 1.0) * step(0.001, ur_snow_cover);
	col = mix(col, vec3(0.85, 0.87, 0.9), snow * (part == 0 ? 0.6 : 0.85));
	col *= mix(1.0, 0.65, wet * (part == 0 ? 0.9 : 0.4));
	rough = mix(rough, 0.25, wet * 0.8);
	ALBEDO = col * ur_cloud_shadow(v_wpos, CAMERA_POSITION_WORLD);
	ROUGHNESS = rough;
	SPECULAR = 0.4;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
}
