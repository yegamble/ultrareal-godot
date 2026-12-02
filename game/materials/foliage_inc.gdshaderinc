// Wind-reactive vegetation, shared by three shaders (one variant each, so a
// tree pixel does not pay for the registers of the grass / impostor code):
//   foliage.gdshader          FOLIAGE_TREE: trees and bushes; bark and foliage
//                             in ONE surface (one draw per pass), UV2.x selects
//                             the part per vertex (0 bark, 1 foliage card),
//                             UV2.y is a per-card random. Bark samples scanned
//                             tileable bark with UVs in metres (divided by
//                             bark_tile); foliage samples a scanned atlas
//                             (albedo + alpha with coverage-preserving mips,
//                             normal map).
//   foliage_impostor.gdshader FOLIAGE_IMPOSTOR: baked crossed-quad impostors.
//   foliage_grass.gdshader    FOLIAGE_GRASS: ground cover (grass clumps,
//                             flowers, herbs, ferns): side-view cards from
//                             a scanned atlas of 8 cells (GroundAssets /
//                             GroundCover), green and dry albedo, normal.
// Colours passed as Color are sRGB and converted to linear by the engine
// (source_color); a Vector3 would be taken as linear.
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

global uniform vec3 ur_wind;
#include "res://materials/weather_inc.gdshaderinc"
#include "res://materials/canopy_inc.gdshaderinc"
global uniform float ur_wetness;
global uniform float ur_snow_cover;
// Seasons (EnvSystem.seasons): deciduous leaf cover, autumn colour, grass browning.
global uniform float ur_leaf;
global uniform float ur_autumn;
global uniform float ur_grass_dry;

uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform float stiffness = 1.0;      // larger = stiffer (bushes, conifers)
uniform float tree_height = 10.0;   // meters, normalises the bend profile
uniform float alpha_cut = 0.45;
uniform float translucency = 0.5;
// 1 for broadleaf trees and bushes (seasonal), 0 for conifers / evergreens.
uniform float deciduous = 0.0;
#if defined(FOLIAGE_TREE)
uniform sampler2D leaf_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 bark_tile = vec2(1.0, 2.0);     // metres per bark texture tile (around, along)
uniform vec3 leaf_tint : source_color = vec3(1.0);
uniform vec3 leaf_tint_alt : source_color = vec3(1.0);
uniform vec3 bark_tint : source_color = vec3(1.0);
uniform int bark_style = 0;                  // 0 scanned bark, 1 birch (white, lenticels, dark foot)
uniform vec3 backlight_color : source_color = vec3(0.75, 0.85, 0.35);
uniform float leaf_normal_depth = 0.7;
#else
uniform vec3 base_color : source_color = vec3(0.2, 0.3, 0.1);
uniform vec3 alt_color : source_color = vec3(0.3, 0.32, 0.12);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float fade_start = 1.0e6;   // grass distance fade
uniform float fade_end = 1.0e6;
#endif
#if defined(FOLIAGE_GRASS)
// Ground-cover atlas: 2 x 4 cells; INSTANCE_CUSTOM.w = cell + 1 + rank
// (GrassField: rank 0..1 orders the thinning with distance), 0 = pick a
// grass / flower cell from the instance random (the core's ground plants
// drawn by VegetationSystem; rank 0, never thinned).
uniform sampler2D cover_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D cover_albedo_dry : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Density: the tile's clump density relative to the nearest band
// (GrassField); instances whose rank exceeds the wanted density at their
// distance collapse (continuous thinning, no band edges), survivors grow.
instance uniform float tile_density = 1.0;
uniform vec4 density_range = vec4(1.0e6, 2.0e6, 0.19, 1.6);  // full until x m, falls to z (relative) at y m; max growth w
varying float v_canopy;
#endif

// Autumn tint of a leaf colour: per-instance yellow / orange / red.
vec3 autumn_tint(vec3 c, float tint, float amount) {
	vec3 a = tint < 0.4 ? vec3(0.55, 0.42, 0.06) : (tint < 0.75 ? vec3(0.6, 0.25, 0.04) : vec3(0.45, 0.09, 0.04));
	float l = dot(c, vec3(0.3, 0.6, 0.1));
	return mix(c, a * (0.6 + l * 1.4), amount);
}

varying vec3 v_wpos;
varying float v_tint;
varying float v_ao;
varying vec3 v_wnormal;
#if defined(FOLIAGE_TREE)
varying float v_part;
varying float v_rnd;
varying float v_obj_y;
varying float v_canopy;   // canopy cover at the trunk (ambient under trees)
#endif

void vertex() {
	vec3 wp_inst = MODEL_MATRIX[3].xyz + ur_origin;
	float phase = INSTANCE_CUSTOM.x * 6.2831;
	v_tint = INSTANCE_CUSTOM.y;
	v_ao = COLOR.a;
#if defined(FOLIAGE_TREE)
	v_part = UV2.x;
	v_rnd = UV2.y;
	v_obj_y = VERTEX.y;
	v_canopy = ur_canopy_at(wp_inst).r;
#endif
#if defined(FOLIAGE_GRASS)
	// Atlas cell of this instance; UV (0..1 in the cell) -> atlas UV.
	float cell = INSTANCE_CUSTOM.w > 0.5 ? floor(INSTANCE_CUSTOM.w) - 1.0 : (INSTANCE_CUSTOM.y < 0.9 ? floor(INSTANCE_CUSTOM.y / 0.9 * 4.0) : (INSTANCE_CUSTOM.y < 0.95 ? 4.0 : 5.0));
	UV = (vec2(mod(cell, 2.0), floor(cell * 0.5)) + UV) * vec2(0.5, 0.25);
	v_canopy = ur_canopy_at(wp_inst).r;
	float g_far = smoothstep(density_range.x, density_range.y, length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD));
	bool g_thinned = fract(INSTANCE_CUSTOM.w) * tile_density > mix(1.0, density_range.z, g_far);
	VERTEX *= mix(1.0, density_range.w, g_far);
#endif
	float speed = length(ur_wind);
	// Travelling gusts: low-frequency noise advected with the wind.
	float gust = texture(detail_tex, (wp_inst.xz - ur_wind_offset) * 0.004).r;
	gust = 0.55 + gust * 0.9;
	// Instance transforms are a yaw rotation times a uniform scale, so the
	// inverse is the transpose over the squared scale (no inverse() per vertex).
	mat3 m3 = mat3(MODEL_MATRIX);
	vec3 wind_obj = (transpose(m3) * ur_wind) / max(dot(m3[0], m3[0]), 1e-6);
	float drag = speed * speed * 0.0025 / stiffness;
	float t = TIME;
#if defined(FOLIAGE_IMPOSTOR)
	// Impostor: whole-card lean only.
	float h01 = clamp(VERTEX.y / tree_height, 0.0, 1.0);
	VERTEX.xz += wind_obj.xz * drag * h01 * h01 * gust * tree_height * 0.04 * (0.8 + 0.2 * sin(t * 0.9 + phase));
#else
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
#endif
#if defined(FOLIAGE_GRASS)
	if (g_thinned) {
		VERTEX = vec3(0.0);   // thinned out with distance: degenerate, never rasterised
	}
#endif
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wnormal = normalize(m3 * NORMAL);
}

void fragment() {
	vec3 col;
	float rough;
	float alpha = 1.0;
	float wet = clamp(ur_wetness, 0.0, 1.0);
	bool bark = false;
#if defined(FOLIAGE_TREE)
	if (v_part < 0.5) {
		bark = true;
		// Bark: scanned tileable bark, UVs in metres.
		vec2 buv = UV / bark_tile;
		vec3 b = texture(bark_albedo, buv).rgb;
		col = b * bark_tint;
		float depth = 1.0;
		if (bark_style == 1) {
			// Birch: chalky white with dark horizontal lenticels and patches,
			// rough dark bark at the foot.
			float len = texture(detail_tex, vec2(buv.x * 2.0, buv.y * 16.0)).r;
			float spots = smoothstep(0.66, 0.8, len);
			float patches = smoothstep(0.6, 0.78, texture(detail_tex, buv * vec2(1.3, 0.5) + 0.37).g);
			vec3 white = vec3(0.47, 0.46, 0.43) * mix(0.82, 1.0, texture(detail_tex, buv * 3.0).b);
			vec3 birch = mix(white, vec3(0.06, 0.055, 0.05), clamp(spots * 0.95 + patches * 0.55, 0.0, 1.0));
			float foot = smoothstep(2.4, 0.5, v_obj_y);
			col = mix(birch, b * vec3(0.6, 0.56, 0.52), foot);
			depth = mix(0.25, 1.0, foot);
		}
		// Moss / lichen on the upward-facing side.
		col = mix(col, vec3(0.16, 0.2, 0.08), smoothstep(0.7, 0.92, texture(detail_tex, UV * 0.35).r) * 0.35 * clamp(v_wnormal.y + 0.3, 0.0, 1.0));
		rough = 0.9;
		NORMAL_MAP = texture(bark_normal, buv).rgb;
		NORMAL_MAP_DEPTH = depth;
		// Under the stand's canopy the lower trunk sees little open sky.
		AO = v_ao * mix(1.0, ur_canopy_ao(v_canopy), 1.0 - smoothstep(0.25, 0.75, v_obj_y / tree_height));
	} else {
		// Foliage card: scanned atlas. The alpha mips already preserve
		// coverage at the scissor threshold (tools/veg_textures/build.py).
		vec4 tex = texture(leaf_albedo, UV);
		alpha = tex.a;
		vec3 tint = mix(leaf_tint, leaf_tint_alt, clamp(v_tint * 0.6 + v_rnd * 0.6 - 0.1, 0.0, 1.0));
		col = tex.rgb * tint;
		if (deciduous > 0.5) {
			// Autumn colour (varying per tree and per spray), then leaf fall:
			// whole sprays drop out as ur_leaf goes to 0 (bare in winter).
			col = autumn_tint(col, fract(v_tint + v_rnd * 0.7), clamp(ur_autumn * (0.75 + fract(v_rnd * 7.0) * 0.5), 0.0, 1.0));
			alpha *= step(v_rnd * 0.98 + 0.01, ur_leaf);
		}
		rough = 0.55;
		BACKLIGHT = col * backlight_color * translucency;
		// Lower crowns inside a stand see less open sky (neighbouring crowns).
		AO = v_ao * mix(1.0, ur_canopy_ao(v_canopy), 0.7 * (1.0 - smoothstep(0.35, 0.9, v_obj_y / tree_height)));
		NORMAL_MAP = texture(leaf_normal, UV).rgb;
		NORMAL_MAP_DEPTH = leaf_normal_depth;
		if (!FRONT_FACING) {
			NORMAL = -NORMAL; // keep the crown normals on both sides
		}
	}
#elif defined(FOLIAGE_GRASS)
	// Ground cover: scanned atlas (coverage-preserving alpha mips), a
	// per-instance tint, the dry atlas blended in by season (patchy), darker
	// at the base. Flowers (cells 4-5) keep their colour.
	float dist = length(VERTEX);
	vec4 gt = texture(cover_albedo, UV);
	col = gt.rgb;
	vec2 uv_dx = dFdx(UV);
	vec2 uv_dy = dFdy(UV);
	float dry = clamp(ur_grass_dry * (0.7 + 0.6 * texture(detail_tex, v_wpos.xz * 0.02).g), 0.0, 1.0);
	if (dry > 0.01) {
		col = mix(col, textureGrad(cover_albedo_dry, UV, uv_dx, uv_dy).rgb, dry);
	}
	col *= mix(base_color, alt_color, v_tint) * mix(0.88, 1.08, texture(detail_tex, v_wpos.xz * 0.05).r);
	col *= mix(0.6, 1.0, clamp(COLOR.r * 1.8, 0.0, 1.0));
	rough = 0.85;
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	// Dithered distance fade (stable per pixel) times blade coverage.
	float dither = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
	alpha = step(dither, fade) * gt.a;
	BACKLIGHT = col * translucency;
	// Normals: the card's, leaning up (GroundCover), on both faces, so blade
	// tops shade like the ground they grow from instead of catching the sky.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	AO = mix(0.4, 1.0, clamp(COLOR.r * 1.6, 0.0, 1.0)) * ur_canopy_ao(v_canopy);
#else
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
#endif
	// Snow sits on upward facing foliage; wet surfaces darken and gloss.
	float up = dot(normalize(v_wnormal), vec3(0.0, 1.0, 0.0));
	float snow = clamp((ur_snow_cover * 1.5 - (1.0 - up) * 1.2) * 2.0, 0.0, 1.0) * step(0.001, ur_snow_cover);
	col = mix(col, vec3(0.85, 0.87, 0.9), snow * (bark ? 0.6 : 0.85));
	col *= mix(1.0, 0.65, wet * (bark ? 0.9 : 0.4));
	rough = mix(rough, 0.25, wet * 0.8);
	ALBEDO = col * ur_cloud_shadow(v_wpos, CAMERA_POSITION_WORLD);
	ROUGHNESS = rough;
#if defined(FOLIAGE_GRASS)
	SPECULAR = 0.25;
#else
	SPECULAR = 0.4;
#endif
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
}
