// Wind-reactive vegetation, shared by three shaders (one variant each, so a
// tree pixel does not pay for the registers of the grass / impostor code):
//   foliage.gdshader          FOLIAGE_TREE: trees and bushes; bark and foliage
//                             in ONE surface (one draw per pass), UV2.x selects
//                             the part per vertex (UV2.x = part + 4 * variant;
//                             part 0 bark, 1 foliage card, 2 crown core),
//                             UV2.y is a per-card random. A mesh may hold several
//                             shape variants: a MultiMesh instance keeps only
//                             its own (INSTANCE_CUSTOM.w = variant + 1; 0 keeps all). Bark samples scanned
//                             tileable bark with UVs in metres (divided by
//                             bark_tile); foliage samples a scanned atlas
//                             (albedo + alpha with coverage-preserving mips,
//                             normal map).
//   foliage_impostor.gdshader FOLIAGE_IMPOSTOR: baked impostors: a camera-facing
//                             quad about the crown centre showing two baked
//                             elevation frames (side, 40 degrees up), blended
//                             by the view elevation; albedo plus a baked
//                             normal and crown AO, lit like the foliage cards.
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
// INSTANCE_CUSTOM (MultiMesh): x = instance phase, y = tint variation, z = scale,
// w = shape variant + 1 (trees; 0 = no selection).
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
global uniform float ur_daylight;   // 1 by day, 0 at night (environment)
// Sky fill on the shaded side of crown-shaded foliage, a property of the
// environment: the sky light its ambient does not already bring there. The
// game's sky ambient is strong (default, project.godot); a scene with a dimmer
// sky sets more (devtools/veg_specimen.gd).
global uniform float ur_foliage_fill;
global uniform float ur_grass_dry;

uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform float stiffness = 1.0;      // larger = stiffer (bushes, conifers)
uniform float tree_height = 10.0;   // meters, normalises the bend profile
uniform float alpha_cut = 0.45;
uniform float translucency = 0.5;
// 1 for broadleaf trees and bushes (seasonal), 0 for conifers / evergreens.
uniform float deciduous = 0.0;
#if defined(FOLIAGE_TREE) || defined(FOLIAGE_IMPOSTOR)
global uniform vec3 ur_forest_light;
// Keep the same transmission and minimum ambient light at the LOD switch.
uniform float crown_backlight = 0.6;
uniform float crown_ao_floor = 0.25;
uniform vec3 backlight_color : source_color = vec3(0.75, 0.85, 0.35);
varying float v_stand;

// x: ambient occlusion, y: how much of it also applies to direct light.
// Local cover at the trunk includes the tree's own crown. Use the 12 m
// average to distinguish a sheltered crown from a lone tree.
vec2 crown_ambient(float depth_ao, float height, float cover, float stand) {
	float weight = 0.9 * (1.0 - smoothstep(0.6, 1.0, height));
	float sky = mix(1.0, ur_canopy_ao(cover), weight);
	float exposure = mix(1.0, sky, smoothstep(0.38, 0.8, stand));
	// In the open, 40% of sunlight bypasses AO. Scale that share down
	// under neighbouring crowns without darkening the ambient shade.
	return vec2(max(crown_ao_floor * exposure, depth_ao * sky), 1.0 - 0.4 * exposure);
}

vec3 crown_transmission(vec3 albedo, float cover) {
	return albedo * backlight_color * translucency * crown_backlight * mix(1.0, 0.35, cover);
}
#endif
#if defined(FOLIAGE_TREE)
uniform sampler2D leaf_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 bark_tile = vec2(1.0, 2.0);     // metres per bark texture tile (around, along)
uniform vec3 leaf_tint : source_color = vec3(1.0);
uniform vec3 leaf_tint_alt : source_color = vec3(1.0);
uniform vec3 bark_tint : source_color = vec3(1.0);
uniform vec3 core_tint : source_color = vec3(0.42, 0.46, 0.36);   // crown core: x the mean leaf colour
uniform vec3 leaf_mean : source_color = vec3(0.4, 0.5, 0.22);      // the atlas's twig sprites' mean colour (VegetationSpecies)
uniform float crown_keep = 1.0;   // fraction of LOD0 crown cards drawn (Settings veg_crown)
uniform int bark_style = 0;                  // 0 scanned bark, 1 birch (white, lenticels, dark foot), 2 smooth grey (beech)
uniform float leaf_normal_depth = 0.7;
// Impostor bake (VegetationSpecies.bake_impostor, unshaded viewport): 1 writes
// the albedo, 2 the view-space normal (equal-area projection) and AO (b); no wind,
// weather, canopy or cloud shadow. 0 in the game.
uniform int bake_mode = 0;
#else
uniform vec3 base_color : source_color = vec3(0.2, 0.3, 0.1);
uniform vec3 alt_color : source_color = vec3(0.3, 0.32, 0.12);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float fade_start = 1.0e6;   // grass distance fade
uniform float fade_end = 1.0e6;
#endif
#if defined(FOLIAGE_IMPOSTOR)
// One atlas for every species: INSTANCE_CUSTOM.w - 1 (+512 deciduous, +1024 crown-shaded) =
// species slot * 4 + variant; that variant's two frames are the atlas cells
// 2 (slot * 4 + variant) and + 1. Instances: origin at the crown centre,
// basis scale = (crown width, height, crown width) incl. the cell margin.
uniform vec2 impostor_grid = vec2(1.0);
uniform sampler2D normal_tex : filter_linear_mipmap, repeat_disable;   // rg projected normal, b AO (linear data)
uniform sampler2D imp_albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform float frame_elev = 0.698132;   // elevation of frame 1 (rad)
varying float v_imp_dec;
varying float v_imp_crown;
varying vec4 v_fuv;      // frame 0 / frame 1 UV inside its cell (may leave 0..1: empty)
varying vec4 v_fcell;    // frame 0 / frame 1 cell origin (atlas UV)
varying float v_ft;      // frame blend
varying vec3 v_bx;       // billboard right / up / towards the camera (view space)
varying vec3 v_by;
varying vec3 v_bz;
varying float v_hf;      // height in the quad (0 bottom, 1 top)
varying float v_canopy;
#endif
#if defined(FOLIAGE_GRASS)
#include "res://materials/garden_inc.gdshaderinc"
varying float v_parched;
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
varying float v_cq;       // 1 on leaf-cluster quads
varying float v_cn;       // 1 on crown-shaded leaf-cluster quads (normals = the crown's)
#endif

void vertex() {
	vec3 wp_inst = MODEL_MATRIX[3].xyz + ur_origin;
	float phase = INSTANCE_CUSTOM.x * 6.2831;
	v_tint = INSTANCE_CUSTOM.y;
	v_ao = COLOR.a;
#if defined(FOLIAGE_TREE)
	float vtag = floor(UV2.x * 0.25 + 0.01);
	v_part = UV2.x - vtag * 4.0;
	// Foliage cards: UV2.y >= 4: one-sided (a leaf-cluster quad facing out of
	// the crown, VegetationMeshGen._cluster_quads); then >= 2: a LOD0 card the
	// crown-density setting may thin out; the rest is the card's random.
	bool leafpart = v_part > 0.5 && v_part < 1.5;
	// >= 8: a leaf-cluster quad (dissolves edge-on, fragment()).
	// >= 16: crown-shaded cluster quad (its tangent holds the one-sided
	// culling direction; scan axes recovered from UVs in fragment()).
	v_cn = (leafpart && UV2.y >= 16.0) ? 1.0 : 0.0;
	float uvy16 = UV2.y - v_cn * 16.0;
	v_cq = (leafpart && uvy16 >= 8.0) ? 1.0 : 0.0;
	float uvy0 = uvy16 - v_cq * 8.0;
	bool one_sided = leafpart && uvy0 >= 4.0;
	float uvy = uvy0 - (one_sided ? 4.0 : 0.0);
	bool thinnable = uvy >= 2.0;
	v_rnd = uvy - (thinnable ? 2.0 : 0.0);
	v_obj_y = VERTEX.y;
	// Another variant's geometry, or a thinned card: collapse to a point
	// (culled as degenerate, no fragment work).
	bool vkill = (INSTANCE_CUSTOM.w > 0.5 && abs(vtag - (INSTANCE_CUSTOM.w - 1.0)) > 0.5) || (thinnable && fract(v_rnd * 17.31) >= crown_keep);
	if (deciduous > 0.5 && ur_leaf < 0.99) {
		// Cluster scans contain disconnected brown flecks. Drop each
		// spray as a unit and let its real woody skeleton show through.
		vkill = vkill || (v_cq > 0.5 && ur_leaf < v_rnd * 0.98 + 0.01);
		if (v_part < 0.5 && UV2.y < 0.035) {
			// Reduce aliasing on exposed subpixel twigs. Convert half
			// a pixel to mesh units and keep the branches tapered.
			float depth = abs((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
			float w = mix(depth, 1.0, PROJECTION_MATRIX[3][3]);
			float half_pixel = w / max(VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]) * length(MODEL_MATRIX[0].xyz), 0.01);
			VERTEX += NORMAL * (1.0 - ur_leaf) * max(0.0, min(1.2 * half_pixel, 0.035) - UV2.y) * 0.78;
		}
	}
	if (one_sided) {
		// The far half of the crown's shell faces away: those quads are behind
		// the near half and are dropped whole (the quad's normal is constant;
		// the view direction is taken from the crown centre, so every vertex
		// of a quad decides alike).
		vec3 crown_ctr = (MODEL_MATRIX * vec4(0.0, tree_height * 0.6, 0.0, 1.0)).xyz;
		vec3 cull_n = v_cn > 0.5 ? TANGENT : NORMAL;
		// The orthographic bake places variants side by side. Its rays are
		// parallel even in the outer columns of the atlas.
		vec3 to_eye = bake_mode != 0 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - crown_ctr;
		vkill = vkill || dot(mat3(MODEL_MATRIX) * cull_n, to_eye) < 0.0;
	}
	vec4 canopy = ur_canopy_at(wp_inst);
	v_canopy = canopy.r;
	v_stand = canopy.b;
#endif
#if defined(FOLIAGE_GRASS)
	// Atlas cell of this instance; UV (0..1 in the cell) -> atlas UV.
	float cell = INSTANCE_CUSTOM.w > 0.5 ? floor(INSTANCE_CUSTOM.w) - 1.0 : (INSTANCE_CUSTOM.y < 0.9 ? floor(INSTANCE_CUSTOM.y / 0.9 * 4.0) : (INSTANCE_CUSTOM.y < 0.95 ? 4.0 : 5.0));
	// Negative Z carries the dry fraction on the fringe of the pass.
	// The transform itself already contains the scale for these cards.
	v_parched = max(0.0, -INSTANCE_CUSTOM.z);
	vec4 planting = ur_garden(MODEL_MATRIX[3].xz);
	float bed = smoothstep(0.24, 0.75, planting.g);
	if (bed > 0.1) {
		// A mix of larger herb rosettes and yellow or white flowers.
		cell = INSTANCE_CUSTOM.y < 0.68 ? 6.0 : (INSTANCE_CUSTOM.y < 0.87 ? 4.0 : 5.0);
		VERTEX *= mix(vec3(1.0), vec3(1.64, 3.25, 1.64), bed);
	}
	UV = (vec2(mod(cell, 2.0), floor(cell * 0.5)) + UV) * vec2(0.5, 0.25);
	v_canopy = ur_canopy_at(wp_inst).r;
	float g_far = smoothstep(density_range.x, density_range.y, length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD));
	bool g_thinned = fract(INSTANCE_CUSTOM.w) * tile_density > mix(1.0, density_range.z, g_far);
	g_thinned = g_thinned || planting.r > 0.31 || (planting.b > 0.48 && bed < 0.12);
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
	// Camera-facing quad about the crown centre (the instance origin). Its
	// height is the bounding box of the crown tilted to the view elevation,
	// so frame 0 (side) and frame 1 (frame_elev up) each fill their cell.
	vec3 ic = MODEL_MATRIX[3].xyz;
	float sxw = length(m3[0]);
	float syh = length(m3[1]);
	vec3 bz = normalize(CAMERA_POSITION_WORLD - ic);
	vec3 bx = cross(vec3(0.0, 1.0, 0.0), bz);
	bx = dot(bx, bx) > 1e-6 ? normalize(bx) : vec3(1.0, 0.0, 0.0);
	vec3 by = cross(bz, bx);
	float el = clamp(asin(clamp(bz.y, -1.0, 1.0)), 0.0, 1.4);
	float hq = syh * cos(el) + sxw * sin(el);
	float hq1 = syh * cos(frame_elev) + sxw * sin(frame_elev);
	vec3 wq = ic + bx * VERTEX.x * sxw + by * VERTEX.y * hq;
	float h01 = VERTEX.y + 0.5;
	wq += vec3(ur_wind.x, 0.0, ur_wind.z) * drag * h01 * h01 * gust * syh * 0.04 * (0.8 + 0.2 * sin(t * 0.9 + phase));
	float wv = INSTANCE_CUSTOM.w;
	v_imp_crown = step(1023.5, wv);
	wv -= v_imp_crown * 1024.0;
	v_imp_dec = step(511.5, wv);
	float base_cell = floor(max(wv - v_imp_dec * 512.0 - 1.0, 0.0) + 0.5) * 2.0;
	v_fcell = vec4(mod(base_cell, impostor_grid.x), floor(base_cell / impostor_grid.x), mod(base_cell + 1.0, impostor_grid.x), floor((base_cell + 1.0) / impostor_grid.x)) / impostor_grid.xyxy;
	// Mirror both the silhouette and the baked normal's horizontal
	// component, or half the stand receives light from the wrong side.
	bool mirrored = fract(INSTANCE_CUSTOM.x * 7.0) > 0.5;
	float u = mirrored ? 1.0 - UV.x : UV.x;
	v_fuv = vec4(u, 0.5 - VERTEX.y * hq / syh, u, 0.5 - VERTEX.y * hq / hq1);
	v_ft = clamp(el / frame_elev, 0.0, 1.0);
	v_hf = h01;
	vec4 canopy = ur_canopy_at(ic + ur_origin);
	v_canopy = canopy.r;
	v_stand = canopy.b;
	mat3 vm = mat3(VIEW_MATRIX);
	v_bx = vm * (mirrored ? -bx : bx);
	v_by = vm * by;
	v_bz = vm * bz;
	v_wpos = wq + ur_origin;
	v_wnormal = bz;
	VERTEX = (VIEW_MATRIX * vec4(wq, 1.0)).xyz;
	NORMAL = v_bz;
	TANGENT = v_bx;
	BINORMAL = v_by;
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
#if defined(FOLIAGE_TREE)
	if (bake_mode == 0) {
#endif
	VERTEX += bend + sway + NORMAL * fl;
	VERTEX.y -= length(bend.xz) * length(bend.xz) * 0.5 / max(VERTEX.y + 0.5, 0.5); // keep length
#if defined(FOLIAGE_TREE)
	}
#endif
#if defined(FOLIAGE_TREE)
	if (vkill) {
		VERTEX = vec3(0.0);
	}
#endif
#endif
#if defined(FOLIAGE_GRASS)
	if (g_thinned) {
		VERTEX = vec3(0.0);   // thinned out with distance: degenerate, never rasterised
	}
#endif
#if !defined(FOLIAGE_IMPOSTOR)
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wnormal = normalize(m3 * NORMAL);
#endif
}

vec3 lin_to_srgb(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

vec3 srgb_to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	vec3 col;
	float rough;
	float spec = 0.4;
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
			// Only the stem and the thick limbs are white: branches thinner than
			// ~6 cm are the birch's dark grey-brown twig bark.
			col = mix(b * vec3(0.3, 0.26, 0.23), col, smoothstep(0.03, 0.075, v_rnd));
		} else if (bark_style == 2) {
			// Smooth grey bark (beech): the scan only as faint relief and mottling.
			float mot = texture(detail_tex, buv * vec2(1.5, 0.7)).r;
			col = vec3(0.34, 0.34, 0.32) * mix(0.8, 1.12, mot) * mix(vec3(1.0), b / max(dot(b, vec3(0.333)), 0.02) * 0.35 + 0.65, 0.5);
			depth = 0.2;
		}
		// Moss / lichen on the upward-facing side.
		col = mix(col, vec3(0.16, 0.2, 0.08), smoothstep(0.7, 0.92, texture(detail_tex, UV * 0.35).r) * 0.35 * clamp(v_wnormal.y + 0.3, 0.0, 1.0));
		// Thin twigs (UV2.y = limb radius) are darker: in the crown's shade,
		// no lit side worth the name at this size.
		col *= mix(0.7, 1.0, smoothstep(0.015, 0.05, v_rnd));
		rough = 0.9;
		NORMAL_MAP = texture(bark_normal, buv).rgb;
		NORMAL_MAP_DEPTH = depth;
		// Under the stand's canopy the lower trunk sees little open sky.
		AO = v_ao * mix(1.0, ur_canopy_ao(v_canopy), 1.0 - smoothstep(0.25, 0.75, v_obj_y / tree_height));
		// Limbs inside the crown are shaded by it: the crown AO dims the sun too.
		AO_LIGHT_AFFECT = 0.6;
	} else if (v_part > 1.5) {
		// Crown core: a dense, dark inner leaf layer (fills the gaps between the
		// shell cards). Not the atlas sprites tiled over it: their cell margins
		// and leaf rows repeat with the tiles (a regular lattice of pale dots
		// and dashes). Colour: the twig cells' mean leaf colour (a high mip),
		// varied by leaf-scale value noise; holes: that noise plus rotated
		// clump-scale fbm, two unrelated periods (5 m, 4 m), irregular, ~30 %
		// open in clumps (gaps between leaf clusters, not a speckle), closed at
		// a distance (the mips average). Coordinates: world metres projected
		// along the surface's dominant axis (no smears on any side or the
		// underside). VegCoverage.core_alpha mirrors the holes
		// (test_core_holes_not_a_lattice).
		vec3 an = abs(v_wnormal);
		vec2 cm = an.y > max(an.x, an.z) ? v_wpos.xz : (an.x > an.z ? v_wpos.zy : v_wpos.xy);
		// Two fetches: leaf scale (value noise .a for the hole edges, cellular
		// .g for the leaf cells) and clump scale (fbm .r).
		vec4 h1 = texture(detail_tex, mat2(vec2(0.6, -0.8), vec2(0.8, 0.6)) * cm * 0.67 + vec2(0.41, 0.17));
		float hn = h1.a * 0.35 + texture(detail_tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * cm * 0.25 + vec2(0.57, 0.29)).r * 0.65;
		// Leaf-sized rounded cells (the noise's cellular channel, 7 cm): lit
		// centres, dark rims, so the core reads as packed leaves, not a sheet
		// (LOD0 only: UV2.y 0.5; at LOD1's distance it averages to grey-free
		// mid tone, 0.9).
		float cellv = v_rnd > 0.4 ? h1.g : 0.5;
		col = leaf_mean * core_tint * mix(0.5, 1.3, 1.0 - cellv) * mix(0.8, 1.15, h1.a);
		// Towards the core's outline (grazing view) the gaps grow: the hull's
		// facets dissolve into ragged clumps instead of a smooth edge. The small
		// cores of clustered crowns (UV2.y 0.75 / 0.35) dissolve harder: they
		// must never show as a ball's outline.
		float graze = 1.0 - abs(dot(normalize(NORMAL), VIEW));
		float clc = (v_rnd > 0.7 || (v_rnd > 0.3 && v_rnd < 0.4)) ? 1.0 : 0.0;
		alpha = smoothstep(0.425, 0.46, hn - (0.16 + 0.22 * clc) * graze * graze);
		if (deciduous > 0.5) {
			// Bare in winter: the core thins out (dithered) as the leaves fall.
			col = autumn_tint(col, v_tint, ur_autumn);
			float dc = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
			alpha *= step(dc, clamp((ur_leaf - 0.3) * 2.5, 0.0, 1.0));
		}
		rough = 0.9;
		spec = 0.15;
		// The underside is in the crown's own shadow (seen from below in a
		// stand it must not read as a lit sheet), and the lower crown in a
		// stand sees little sky (as the cards).
		AO = v_ao * mix(0.5, 1.0, smoothstep(-0.8, 0.1, v_wnormal.y)) * mix(1.0, ur_canopy_ao(v_canopy), 0.7 * (1.0 - smoothstep(0.35, 0.9, v_obj_y / tree_height)));
		AO_LIGHT_AFFECT = 0.8;
		// Seen from below: a thick dark mass (no light through it), not a lit sheet.
		float under = smoothstep(-0.8, 0.1, v_wnormal.y);
		col *= mix(0.55, 1.0, under);
		BACKLIGHT = col * backlight_color * translucency * 0.3 * smoothstep(-0.3, 0.4, v_wnormal.y);
	} else {
		// Foliage card: scanned atlas. The alpha mips already preserve
		// coverage at the scissor threshold (tools/veg_textures/build.py).
		// Keep the actual leaf shapes a little longer in the near field.
		// Fade all extra relief before the impostor switch and exclude both
		// bake passes. The dedicated shadow mesh has no crown flag.
		float detail = bake_mode == 0 ? v_cn * (1.0 - smoothstep(32.0, 105.0, length(VERTEX))) : 0.0;
		vec4 tex = texture(leaf_albedo, UV, -0.7 * detail);
		alpha = tex.a;
		if (!FRONT_FACING) {
			// Godot flips the normal for back faces. Retain the same
			// outward crown normal on either side before adding relief.
			NORMAL = -NORMAL;
		}
		if (v_cq > 0.5) {
			// A leaf-cluster quad seen edge-on is a straight line or a bright
			// plate: it dissolves from the outline of its leaves as it turns
			// away (its plane from the screen-space derivatives).
			vec3 dx = dFdx(VERTEX);
			vec3 dy = dFdy(VERTEX);
			vec3 gn = normalize(cross(dx, dy));
			float facing = abs(dot(gn, normalize(VIEW)));
			// Crown-shaded (bent) quads: the fade threshold is broken up by
			// leaf-scale noise, so the cut follows leaves, not a straight line.
			vec4 grain = v_cn > 0.5 ? texture(detail_tex, UV * 3.7 + vec2(1.0, 2.3) * v_rnd) : vec4(0.5);
			float fn_ = grain.r - 0.5;
			alpha *= smoothstep(0.12, 0.42, facing + fn_ * 0.35);
			vec2 ux = dFdx(UV);
			vec2 uy = dFdy(UV);
			if (detail > 0.0) {
				// The four cluster scans are in a 2x2 grid, stem at the
				// bottom. Open small pockets at the rim while keeping the
				// branch junction dense. UVs ride the card through wind.
				vec2 offset = fract(UV * 2.0) - vec2(0.5, 0.64);
				float rim = smoothstep(0.018, 0.114, dot(offset, offset));
				float pocket = 1.0 - smoothstep(0.27, 0.47, grain.r + 0.13 * (grain.a - 0.5));
				alpha *= 1.0 - detail * rim * pocket;
				// Small groups catch different amounts of daylight. Use
				// one factor for all channels to preserve bare twig detection.
				tex.rgb *= 1.0 + detail * clamp(1.3 * fn_ + 0.6 * (grain.a - 0.5), -0.52, 0.52);

				// TANGENT stores the far-half culling direction on outer
				// cards. Recover +U and -V of the scan on the bent surface,
				// including its mirror sign, from the screen derivatives.
				vec3 tu = dx * uy.y - dy * ux.y;
				vec3 tv = dx * uy.x - dy * ux.x;
				float scale = sign(ux.x * uy.y - ux.y * uy.x) *
					inversesqrt(max(1e-16, max(dot(tu, tu), dot(tv, tv))));
				vec2 slope = textureGrad(leaf_normal, UV, ux * 0.62, uy * 0.62).rg * 2.0 - 1.0;
				slope = clamp(slope * 1.5, vec2(-0.4), vec2(0.4)) + 0.58 * vec2(grain.a - 0.5, fn_);
				vec3 relief = scale * (slope.x * tu + slope.y * tv);
				NORMAL = normalize(NORMAL + detail * leaf_normal_depth * (relief - NORMAL * dot(relief, NORMAL)));
			}
		}
		vec3 tint = mix(leaf_tint, leaf_tint_alt, clamp(v_tint * 0.6 + v_rnd * 0.6 - 0.1, 0.0, 1.0));
		col = tex.rgb * tint;
		if (deciduous > 0.5) {
			// Autumn colour (varying per tree and per spray), then leaf fall:
			// whole sprays drop out as ur_leaf goes to 0, leaving their twigs (the
			// brown stems of the scanned sprays) as the fine winter twig work.
			float stem = step(tex.g, tex.r * 1.04 + 0.01);
			col = autumn_tint(col, fract(v_tint + v_rnd * 0.7), clamp(ur_autumn * (0.75 + fract(v_rnd * 7.0) * 0.5), 0.0, 1.0) * (1.0 - stem));
			alpha *= max(step(v_rnd * 0.98 + 0.01, ur_leaf), stem);
		}
		// Leaf cards: matte enough that the blue sky's reflection does not frost
		// sunlit crowns white (normals lean up and out of the crown).
		rough = 0.8;
		spec = 0.2;
		if (v_cn > 0.5) {
			// Crown-shaded cluster quads: fully matte (no sky sheen on grazing
			// cards) and less light through the leaves (a pale wash otherwise).
			rough = 1.0;
			spec = 0.0;
			BACKLIGHT = crown_transmission(col, v_canopy);
			vec2 shelter = crown_ambient(v_ao, v_obj_y / tree_height, v_canopy, v_stand);
			AO = shelter.x;
			AO_LIGHT_AFFECT = shelter.y;
			// Sky fill: the side of a crown in its own shadow is lit by the
			// open sky (not only the ambient probe): a small daylight-scaled
			// term, less deep in the crown, faded out under a canopy (a
			// stand's interior stays dark).
			EMISSION = col * (ur_foliage_fill * ur_daylight) * mix(0.5, 1.0, v_ao) * (1.0 - 0.8 * v_canopy);
		} else {
			BACKLIGHT = col * backlight_color * translucency;
			float can_w = 0.7 * (1.0 - smoothstep(0.35, 0.9, v_obj_y / tree_height));
			AO = v_ao * mix(1.0, ur_canopy_ao(v_canopy), can_w);
			AO_LIGHT_AFFECT = 0.6;
		}
		NORMAL_MAP = v_cn > 0.5 ? vec3(0.5, 0.5, 1.0) : texture(leaf_normal, UV).rgb;
		NORMAL_MAP_DEPTH = leaf_normal_depth;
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
	dry = max(dry, v_parched);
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
	// Impostor: the two baked frames (albedo with the species' colours; normal
	// and crown AO), blended by the view elevation; outside a frame's cell is
	// empty. Lit like the foliage cards (matte, AO dims the sun too).
	vec2 q0 = v_fuv.xy;
	vec2 q1 = v_fuv.zw;
	float in0 = step(0.0, q0.y) * step(q0.y, 1.0);
	float in1 = step(0.0, q1.y) * step(q1.y, 1.0);
	// Stay at least half an albedo texel inside each cell. A sliver
	// of the next frame's trunk would leave floating dots above the crown.
	vec2 pad = 0.5 * impostor_grid / vec2(textureSize(imp_albedo, 0));
	vec2 a0 = v_fcell.xy + clamp(q0, pad, 1.0 - pad) / impostor_grid;
	vec2 a1 = v_fcell.zw + clamp(q1, pad, 1.0 - pad) / impostor_grid;
	// One frame per pixel, chosen by a stable dither against the blend
	// weight (temporal AA smooths it): one albedo and one normal fetch.
	float fd = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
	bool f1 = fd < v_ft;
	vec2 af = f1 ? a1 : a0;
	// Explicit gradients (of one frame's UV): the per-pixel frame choice
	// jumps between atlas cells inside a pixel quad, and implicit derivatives
	// would pick the smallest mip there (holes in the crown).
	vec2 gx = dFdx(a0);
	vec2 gy = dFdy(a0);
	vec4 tex = textureGrad(imp_albedo, af, gx, gy);
	tex.a *= f1 ? in1 : in0;
	vec4 nt = textureGrad(normal_tex, af, gx, gy);
	alpha = tex.a;
	// Fine needle sprays lose highlights when downsampled. Crown-shaded
	// leaves now carry their LOD1 albedo without a per-species correction.
	col = tex.rgb * (v_imp_dec > 0.5 ? 1.0 : 1.3) * mix(0.92, 1.08, v_tint);
	if (v_imp_dec > 0.5) {
		// At the near edge of the impostor band, filtered alpha smooths
		// whole shoots into solid plates. Resolve mixed texels by a
		// repeatable choice in the crown, fading before they are subpixel.
		vec2 pixel = (abs(gx) + abs(gy)) * impostor_grid;
		float detail = smoothstep(0.13, 0.37, v_hf) * clamp(1.8 - 90.0 * max(pixel.x, pixel.y), 0.0, 1.0);
		vec2 twig = floor(q0 * 144.0);
		float grain = fract(52.982 * fract(dot(twig, vec2(0.06711056, 0.00583715)))) - 0.5;
		alpha = clamp(alpha + detail * grain * 0.7, 0.0, 1.0);
		// Filtering the AO and normals washes out recessed branches.
		col *= 1.0 + detail * (0.35 * grain + 0.3 * (nt.b - 0.66));
		nt.rg = (nt.rg - 0.5) * 1.1 + 0.5;
		// Seasons on the baked card: autumn tint, bare crowns read as a thin grey-brown twig haze.
		col = autumn_tint(col, v_tint, ur_autumn);
		float bare = 1.0 - ur_leaf;
		col = mix(col, vec3(0.2, 0.17, 0.14), bare);
		float dith = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
		alpha *= step(dith, mix(1.0, 0.3, bare));
	}
	rough = 0.8;
	spec = 0.2;
	// Invert the Lambert azimuthal equal-area projection. The crown's
	// normal can point away from us even on a visible, two-sided card.
	vec2 disk = nt.rg * 2.0 - 1.0;
	float r2 = min(dot(disk, disk), 1.0);
	vec3 nb = vec3(2.0 * disk * sqrt(1.0 - r2), 1.0 - 2.0 * r2);
	NORMAL = normalize(nb.x * v_bx + nb.y * v_by + nb.z * v_bz);
	if (v_imp_crown > 0.5) {
		rough = 1.0;
		spec = 0.0;
		BACKLIGHT = crown_transmission(col, v_canopy);
		vec2 shelter = crown_ambient(nt.b, v_hf, v_canopy, v_stand);
		AO = shelter.x;
		AO_LIGHT_AFFECT = shelter.y;
	} else {
		// Shared average for the other seven trees and shrubs.
		BACKLIGHT = col * vec3(0.7, 0.8, 0.35) * 0.45;
		AO = nt.b * mix(1.0, ur_canopy_ao(v_canopy), 0.7 * (1.0 - smoothstep(0.35, 0.9, v_hf)));
		AO_LIGHT_AFFECT = 0.6;
	}
#endif
#if defined(FOLIAGE_TREE)
	vec3 col_bake = col;
#endif
	// Snow sits on upward facing foliage; wet surfaces darken and gloss.
#if defined(FOLIAGE_IMPOSTOR)
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
#else
	float up = dot(normalize(v_wnormal), vec3(0.0, 1.0, 0.0));
#endif
	float snow = clamp((ur_snow_cover * 1.5 - (1.0 - up) * 1.2) * 2.0, 0.0, 1.0) * step(0.001, ur_snow_cover);
	col = mix(col, vec3(0.85, 0.87, 0.9), snow * (bark ? 0.6 : 0.85));
	col *= mix(1.0, 0.65, wet * (bark ? 0.9 : 0.4));
	rough = mix(rough, 0.25, wet * 0.8);
	ALBEDO = col * ur_cloud_shadow(v_wpos, CAMERA_POSITION_WORLD);
#if defined(FOLIAGE_TREE) || defined(FOLIAGE_IMPOSTOR)
	// Approximate diffuse light scattered between neighbouring branches.
	// Both sides of the LOD switch use the same small daylight term.
	if (!bark && ur_forest_light.z > 0.0) {
		float bounce = ur_forest_light.z * mix(0.42, 1.0, smoothstep(-0.7, 0.8, up));
		EMISSION += ALBEDO * bounce * mix(0.65, 1.0, v_stand);
	}
#endif
	ROUGHNESS = rough;
#if defined(FOLIAGE_GRASS)
	SPECULAR = 0.25;
#else
	SPECULAR = spec;
#endif
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
#if defined(FOLIAGE_TREE)
	// Even DEBUG_DRAW_UNSHADED applies AO and converts linear output to
	// sRGB. Bake unlit albedo once and cancel the conversion for data.
	if (bake_mode != 0) {
		AO = 1.0;
		EMISSION = vec3(0.0);
		ALBEDO = col_bake;
		if (bake_mode == 2) {
			vec3 n = normalize(NORMAL);
			vec2 disk = n.z > -0.999999 ? n.xy / sqrt(2.0 + 2.0 * n.z) : vec2(1.0, 0.0);
			ALBEDO = srgb_to_lin(vec3(disk * 0.5 + 0.5, v_ao));
		}
	}
#endif
}
