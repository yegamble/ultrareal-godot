// Procedural PBR terrain.
//
// Inputs (per vertex, from TerrainMeshBuilder):
//   COLOR   = splat weights grass, soil, rock, sand (protocol TERRAIN.splat)
//   CUSTOM0 = one-hot surface kind road (asphalt), sidewalk (concrete), lawn + wet bit (TERRAIN.aux)
// Every layer is synthesised from one shared RGBA noise texture (NoiseLib):
// no texture assets. Tiling is hidden with a per-region UV offset blend
// (Quilez "texture no-tile") on the main detail octave plus macro colour
// variation; finer octaves are rotated plain lookups. Steep slopes switch to
// triplanar rock. Layers blend by height, not linearly. Wetness darkens porous
// layers and lowers roughness; puddles form on flat sealed ground. Snow
// accumulates on up-facing surfaces as cover rises.
//
// Near the camera (within ~150 m) grass ground, lawns and the forest floor
// use photo-scanned tileable textures (assets/ground, GroundAssets): meadow
// turf, leaf litter under broadleaf and needle litter under conifer canopy;
// (scanned detail within ~55 m; the turf without its normal map, the cards
// carry the relief) beyond, the same layers use the textures' mean colours (so far ground
// matches near ground and the grass cards standing on it).
// The canopy raster (canopy_inc.gdshaderinc, CanopyMap) selects forest floor
// vs meadow ground, occludes the sky ambient under trees, and beyond the
// vegetation's near range colours forested ground as the canopy seen from
// above ("forest carpet"), so gaps between distant trees do not show grass.
//
// Cost control (measured: the first version cost ~40 ms at 1600x900 on an M2):
// ~7 texture fetches for a grass pixel; rock (triplanar) and artificial
// surfaces are evaluated only where their weight is non-zero (coherent
// branches), fine detail is skipped beyond ~150 m, and the scanned textures
// are fetched only within ~55 m (meadow: 1, forest floor: 2, mixed
// broadleaf/conifer floor: 4); the canopy raster is one fetch everywhere.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://materials/weather_inc.gdshaderinc"
#include "res://materials/canopy_inc.gdshaderinc"
#include "res://materials/garden_inc.gdshaderinc"
global uniform float ur_wetness;
global uniform float ur_snow_cover;
global uniform float ur_grass_dry;
global uniform float ur_autumn;

uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
#include "res://materials/rock_inc.gdshaderinc"
#include "res://materials/crossing_cover.gdshaderinc"
uniform sampler2D detail_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength = 1.0;
uniform float tiling_scale = 1.0;
// Highland Crossing only. The profile is installed with the overview.
uniform sampler2D road_profile : filter_linear, repeat_disable;
uniform float road_span = 0.0;
uniform vec2 road_origin = vec2(0.0);
// Version 1 regional trial only. A zero scale uses the ordinary AUX path.
// This world-local atlas has no effect on height, wetness or collision.
uniform sampler2D region_paving : filter_linear, repeat_disable;
uniform vec4 region_paving_uv = vec4(0.0);
uniform vec2 region_origin = vec2(0.0);
// Scanned ground (GroundAssets.apply_terrain): albedo (sRGB), normal (GL; litter only),
// tile size (m) and mean colour (sRGB, the far-distance stand-in).
uniform sampler2D meadow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float meadow_tile = 1.4;
uniform vec3 meadow_mean : source_color = vec3(0.3, 0.42, 0.18);
uniform sampler2D leaf_litter_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_litter_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float leaf_litter_tile = 3.0;
uniform vec3 leaf_litter_mean : source_color = vec3(0.45, 0.36, 0.22);
uniform sampler2D needle_litter_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D needle_litter_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float needle_litter_tile = 1.5;
uniform vec3 needle_litter_mean : source_color = vec3(0.45, 0.33, 0.22);
// Ground grade: the scans are bright, sun-lit photographs; these multipliers
// (sRGB) set the in-game ground colours (meadow / lawn / litter) and the
// far forest canopy colour.
uniform vec3 meadow_tint : source_color = vec3(0.78, 0.8, 0.62);
uniform vec3 lawn_tint : source_color = vec3(0.74, 0.8, 0.6);
uniform vec3 litter_tint : source_color = vec3(0.56, 0.55, 0.5);
uniform vec3 carpet_color : source_color = vec3(0.17, 0.25, 0.1);
uniform vec3 carpet_conifer : source_color = vec3(0.12, 0.18, 0.09);
// Distance (m) over which far forested ground turns to canopy colour.
uniform vec2 carpet_range = vec2(90.0, 260.0);

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying vec4 v_aux;

const mat2 ROT = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));

// ur_origin is periodic for the normal terrain textures. The road atlas
// uses the true world origin, including after a shift into a negative chunk.
vec2 road_distances(vec2 p) {
	vec2 uv = (p - ur_origin.xz + region_origin - region_paving_uv.xy) * region_paving_uv.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return vec2(10.2);
	}
	return textureLod(region_paving, uv, 0.0).rg * (255.0 / 25.0);
}

// Distance to the two sidewalk bands. Match the collector and local
// dimensions in core/settle/params.go, excluding the 0.3 m outer margin.
float walk_distance(vec2 d) {
	vec2 bands = abs(d - vec2(5.9, 4.75)) - vec2(0.9, 0.75);
	return min(bands.x, bands.y);
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_aux = CUSTOM0;
	// Sidewalks and driveways share the same concrete AUX value.
	// Remove only actual sidewalk samples before triangle interpolation.
	// The 3 cm tolerance includes the atlas' 2 cm quantization error.
	if (region_paving_uv.z > 0.0 && v_aux.g > 0.5) {
		if (walk_distance(road_distances(v_wpos.xz)) <= 0.03) {
			v_aux.g = 0.0;
		}
	}
}

// Tiling-free lookup: blends two offset copies chosen by a low-frequency index
// (the index comes from the caller's macro sample, saving a fetch).
vec4 tex_nt(vec2 uv, float k) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	float l = k * 8.0;
	float f = fract(l);
	float ia = floor(l);
	vec2 oa = sin(vec2(3.0, 7.0) * ia);
	vec2 ob = sin(vec2(3.0, 7.0) * (ia + 1.0));
	vec4 ca = textureGrad(detail_tex, uv + oa, dx, dy);
	vec4 cb = textureGrad(detail_tex, uv + ob, dx, dy);
	return mix(ca, cb, smoothstep(0.2, 0.8, f - 0.1 * dot(ca - cb, vec4(1.0))));
}

void fragment() {
	vec3 p = v_wpos;
	vec3 n = normalize(v_wnrm);
	float slope = 1.0 - n.y;
	float dist = length(VERTEX);
	float s = tiling_scale;
	float near = 1.0 - smoothstep(60.0, 150.0, dist);

	// Macro variation (one fetch, two channels at ~240 m / cellular ~10 m*24).
	vec3 land_pos = p;
	float land_lod = 0.0;
	if (road_span > 0.0) {
		land_pos.xz += road_origin - ur_origin.xz;
		land_lod = ur_land_lod(land_pos);
	}
	vec4 m = texture(detail_tex, land_pos.xz * 0.0041);
	float macro = m.r * 0.7 + m.b * 0.3;

	vec4 d1 = tex_nt(p.xz * 0.6 * s, m.r);                       // ~1.7 m features
	vec4 d2 = near > 0.0 ? texture(detail_tex, ROT * p.xz * 2.7 * s) : vec4(0.5); // ~0.4 m
	vec3 tn = near > 0.0 ? texture(detail_nrm, ROT * p.xz * 2.7 * s).xyz * 2.0 - 1.0 : vec3(0.0, 0.0, 1.0);

	// --- natural layers ---
	vec4 w = COLOR;
	float steep = smoothstep(0.42, 0.62, slope);
	w.b = max(w.b, steep);
	w.rga *= 1.0 - steep;

	// Canopy above this point: cover, conifer share, stand cover. Forest
	// floor needs a stand (a lone yard or street tree only shades the grass).
	// In a settlement (roads, sidewalks, lawns near) yards under trees stay
	// grassed.
	vec4 can = ur_canopy_at(p);
	float forest = ur_forest_floor(can);

	// Grass ground: scanned turf near, its mean colour far; macro patches of
	// greener / yellower grass and the ~1.7 m octave on top break the tile.
	vec3 grass_tex = meadow_mean;
	vec3 sn = vec3(0.0, 0.0, 1.0);    // scanned ground normal (tangent space), near only
	// The scanned textures are sampled inside branches, where implicit
	// derivatives are undefined (seen on Metal: wrong, blurred mips). The mip
	// level is computed here, in uniform control flow, from the screen-space
	// footprint (between the two axes, nearer the smaller: sharp at grazing
	// angles like anisotropic filtering, a little aliasing instead) for
	// 1024 px textures.
	vec2 fdx = dFdx(p.xz);
	vec2 fdy = dFdy(p.xz);
	float fa = length(fdx);
	float fb = length(fdy);
	float foot = min(fa, fb) * pow(max(fa, fb) / max(min(fa, fb), 1e-6), 0.25) * 1024.0;
	// Scanned detail only where it resolves (fades out 25-55 m; beyond, the
	// texels are sub-pixel and the mean colour is the same picture for less).
	float scan = 1.0 - smoothstep(25.0, 55.0, dist);
	vec2 guv = p.xz / meadow_tile;
	if (scan > 0.0 && forest < 0.99) {
		// Turf: albedo only (the grass cards standing on it carry the relief).
		float lod = log2(max(foot / meadow_tile, 1e-4));
		grass_tex = mix(meadow_mean, textureLod(meadow_albedo, guv, lod).rgb, scan);
	}
	vec3 grass = grass_tex * meadow_tint * mix(vec3(0.85, 0.95, 0.8), vec3(1.12, 1.04, 0.86), smoothstep(0.35, 0.85, macro));
	// Seasons: dormant / parched grass browns in patches.
	float gdry = clamp(ur_grass_dry * (0.6 + 0.8 * m.g), 0.0, 1.0);
	if (road_span > 0.0) {
		gdry = max(gdry, smoothstep(0.025, 0.38, w.a) * (0.77 + 0.23 * m.r) * (1.0 - v_aux.b));
	}
	grass = mix(grass, vec3(dot(grass, vec3(0.3, 0.59, 0.11))) * vec3(1.35, 1.05, 0.55), gdry);
	grass *= mix(0.8, 1.12, d1.r);
	grass = mix(grass, vec3(0.2, 0.15, 0.09), smoothstep(0.62, 0.9, d1.g) * 0.25);
	float grass_h = mix(0.5, d2.a, near) * 0.7 + d1.r * 0.3;

	// Forest floor: leaf litter under broadleaf canopy, needle litter under
	// conifers (both fetched only where the stand is mixed).
	if (forest > 0.01) {
		vec3 lit = mix(leaf_litter_mean, needle_litter_mean, can.g);
		vec3 lsn = vec3(0.0, 0.0, 1.0);
		if (scan > 0.0) {
			vec3 la = vec3(0.0);
			vec3 ln = vec3(0.0);
			if (can.g < 0.95) {
				vec2 luv = p.xz / leaf_litter_tile;
				float lod = log2(max(foot / leaf_litter_tile, 1e-4));
				la += textureLod(leaf_litter_albedo, luv, lod).rgb * (1.0 - can.g);
				ln += (textureLod(leaf_litter_normal, luv, lod).xyz * 2.0 - 1.0) * (1.0 - can.g);
			}
			if (can.g > 0.05) {
				vec2 nuv = ROT * p.xz / needle_litter_tile;
				float lod = log2(max(foot / needle_litter_tile, 1e-4));
				la += textureLod(needle_litter_albedo, nuv, lod).rgb * can.g;
				ln += (textureLod(needle_litter_normal, nuv, lod).xyz * 2.0 - 1.0) * can.g;
			}
			// The scans' relief reads weakly once tinted and shaded under a
			// canopy: a little more local contrast.
			la = max(lit + (la - lit) * 1.5, vec3(0.0));
			lit = mix(lit, la, scan);
			lsn = normalize(mix(vec3(0.0, 0.0, 1.0), ln, scan));
		}
		// The scans are sun-dried, orange-brown; a shaded floor is browner and
		// greyer (a quarter less saturated).
		lit = mix(lit, vec3(dot(lit, vec3(0.3, 0.59, 0.11))), 0.25);
		lit *= litter_tint * mix(0.85, 1.1, d1.r);
		// Moss and green undergrowth where light reaches (thinner canopy).
		lit = mix(lit, grass * 0.75, (1.0 - smoothstep(0.5, 0.9, can.r)) * 0.5);
		grass = mix(grass, lit, forest);
		sn = normalize(mix(sn, lsn, forest));
	}

	vec3 soil = mix(vec3(0.19, 0.135, 0.085), vec3(0.3, 0.23, 0.15), macro) * mix(0.75, 1.15, d1.r);
	float pebble = (1.0 - smoothstep(0.08, 0.2, d2.g)) * near;
	soil = mix(soil, vec3(0.42, 0.39, 0.35), pebble * 0.6);
	// Dry (low-moisture) gentle ground is thin, drier grass, not bare earth:
	// the soil layer is mostly that, bare soil shows on slopes and between.
	float thin_grass = (1.0 - smoothstep(0.12, 0.3, slope)) * mix(0.75, 0.45, smoothstep(0.5, 0.8, d1.g));
	soil = mix(soil, grass * vec3(1.08, 0.97, 0.78), thin_grass * (1.0 - forest));
	// Under a canopy bare soil is litter too.
	soil = mix(soil, grass, forest * 0.9);
	float soil_h = mix(d1.r * 0.6, 1.0, pebble);

	vec3 sand = mix(vec3(0.38, 0.24, 0.125), vec3(0.63, 0.48, 0.29), macro) * mix(0.85, 1.08, d2.a);
	float sand_h = d1.r * 0.4;
	// Wind ripples follow the eastward dune drift. Filter the phase before
	// it reaches pixel size and let exposed windward slopes carry pale sand.
	float phase = dot(land_pos.xz, vec2(34.0, 8.16)) + 8.0 * m.r + 0.6 * d1.r;
	float drift = 1.0;
	if (road_span > 0.0 && w.a > 0.01) {
		sand = ur_crossing_sand(n, m) * mix(0.82, 1.14, d2.a);
		if (near > 0.0) {
			// Warp the ridges across the prevailing wind. In patches of
			// exposed gravel the ripple train dies away to isolated tongues.
			vec4 gust = textureLod(detail_tex, land_pos.xz * vec2(0.014, 0.033), land_lod + 3.5);
			phase += 15.0 * (gust.r - 0.5) + 6.5 * (gust.b - 0.5) + 2.4 * gust.g;
			drift = smoothstep(0.18, 0.6, gust.g * 0.42 + gust.r * 0.58);
			float gravel = (1.0 - drift) * smoothstep(0.24, 0.74, d1.g + 0.22 * (d2.r - 0.5));
			sand *= mix(1.0, 0.78 + 0.41 * gust.r - 0.35 * gravel, near);
		}
	} else {
		sand *= 0.96 - 0.28 * n.x + 0.11 * (m.g - 0.5);
	}
	float footprint = fwidth(phase);
	float resolved = drift * (1.0 - smoothstep(0.6, 3.1, footprint));
	float rise = sin(phase);
	float pitch = cos(phase);
	float wave = rise * resolved;
	float wave_slope = pitch * resolved;
	if (road_span > 0.0) {
		// A second harmonic steepens the lee side as in the large dunes.
		// Filter it independently before it becomes subpixel shimmer.
		float crest = 0.2 * drift * (1.0 - smoothstep(0.3, 1.55, footprint));
		wave -= crest * (2.0 * rise * pitch);
		wave_slope -= 2.0 * crest * (2.0 * pitch * pitch - 1.0);
	}
	sand *= 1.0 + wave * 0.09;
	sand_h += 0.07 * wave;
	sand = mix(sand, grass, forest * 0.85);   // sandy ground in a stand: litter on top

	// Rock: triplanar (3 fetches + 3 normal fetches near), only where present.
	vec3 rock = vec3(0.26);
	float rock_h = 0.5;
	vec3 rock_n = n;
	float relief = 0.0;
	if (w.b > 0.01) {
		vec3 bw = pow(abs(n), vec3(4.0));
		bw /= dot(bw, vec3(1.0));
		// Fine-grained triplanar detail resolves only up close. Fade to
		// the same broad relief as the overview before leaving live land.
		vec4 r1 = vec4(0.5);
		if (near > 0.0 || road_span <= 0.0) {
			float sc = 0.35 * s;
			vec4 rx = texture(detail_tex, p.zy * sc);
			vec4 ry = texture(detail_tex, p.xz * sc);
			vec4 rz = texture(detail_tex, p.xy * sc);
			r1 = mix(r1, rx * bw.x + ry * bw.y + rz * bw.z, road_span > 0.0 ? near : 1.0);
		}
		vec4 cliff = road_span > 0.0 ? ur_crossing_cliff(land_pos, m, land_lod) : ur_cliff(land_pos, m);
		relief = cliff.a;
		rock = cliff.rgb * mix(0.8, 1.16, r1.a);
		rock *= 1.0 - smoothstep(0.78, 0.92, r1.b) * 0.55;
		rock_h = r1.r * 0.5 + r1.a * 0.5;
		if (near > 0.0) {
			float sn = 0.9 * s;
			vec3 tx = texture(detail_nrm, p.zy * sn).xyz * 2.0 - 1.0;
			vec3 ty = texture(detail_nrm, p.xz * sn).xyz * 2.0 - 1.0;
			vec3 tz = texture(detail_nrm, p.xy * sn).xyz * 2.0 - 1.0;
			float st = 1.1 * normal_strength * near;
			tx.xy *= st; ty.xy *= st; tz.xy *= st;
			tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
			ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
			tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
			rock_n = normalize(tx.zyx * bw.x + ty.xzy * bw.y + tz.xyz * bw.z);
		}
	}
	if (road_span > 0.0) {
		float strength = smoothstep(0.02, 0.18, slope) * (1.0 - 0.75 * near);
		rock_n = ur_cliff_normal(land_pos, rock_n, relief, strength);
	}

	// Under a canopy, litter covers all but the steepest rock.
	float rock_litter = forest * (1.0 - smoothstep(0.55, 0.8, slope)) * 0.85;
	rock = mix(rock, grass, rock_litter);
	rock_n = normalize(mix(rock_n, n, rock_litter));

	// Height-based blending of the natural layers.
	vec4 hw = w + vec4(grass_h, soil_h, rock_h, sand_h) * 0.6;
	float hmax = max(max(hw.x, hw.y), max(hw.z, hw.w));
	vec4 bwgt = max(hw - (hmax - 0.25), vec4(0.0)) * step(0.001, w);
	bwgt /= max(dot(bwgt, vec4(1.0)), 1e-4);
	vec3 albedo = grass * bwgt.x + soil * bwgt.y + rock * bwgt.z + sand * bwgt.w;
	float rough = 0.92 * bwgt.x + 0.95 * bwgt.y + 0.82 * bwgt.z + 0.93 * bwgt.w;
	float porosity = 0.7 * bwgt.x + 0.9 * bwgt.y + 0.35 * bwgt.z + 0.85 * bwgt.w;
	float height = grass_h * bwgt.x + soil_h * bwgt.y + rock_h * bwgt.z + sand_h * bwgt.w;
	// Grass / litter ground takes its relief from the scanned normal map.
	vec3 gtn = mix(tn, sn, clamp((bwgt.x + bwgt.y) * scan * forest, 0.0, 1.0));
	vec3 wn_planar = normalize(n + vec3(gtn.x, 0.0, -gtn.y) * 0.55 * normal_strength * near);
	wn_planar = normalize(wn_planar - vec3(0.12, 0.0, 0.029) * bwgt.w * wave_slope);
	vec3 wn = normalize(mix(wn_planar, rock_n, bwgt.z));

	// --- artificial surfaces (aux), only where present ---
	float road = v_aux.r;
	float walk = v_aux.g;
	float lawn = v_aux.b;
	if (region_paving_uv.z > 0.0) {
		vec2 d = road_distances(p.xz);
		float aa = clamp(0.5 * max(fa, fb), 0.04, 0.8);
		// Asphalt takes precedence over concrete, then grass verges.
		road = 1.0 - smoothstep(-aa, aa, min(d.x - 3.5, d.y - 3.0));
		// The driveway already has an exact slab at LOD 0 and 1. Keep
		// its concrete underlay inside the slab. A one-hot vertex fading
		// over the whole adjacent triangle paints teeth onto the lawn.
		float driveway = smoothstep(0.90, 1.0, walk);
		walk = max(driveway, 1.0 - smoothstep(-aa, aa, walk_distance(d))) * (1.0 - road);
		float verge = 1.0 - smoothstep(-aa, aa, min(d.x - 5.0, d.y - 4.0));
		lawn = min(max(lawn, verge), max(0.0, 1.0 - road - walk));
	}
	float art = clamp(road + walk + lawn, 0.0, 1.0);
	// The 1 m surface grid interpolates straight into a metre of grey
	// grass on either side of a sidewalk. Resolve the edge in the near
	// field, retaining the original coverage as the grid goes subpixel.
	if (road_span > 0.0 && walk > 0.0 && walk < 1.0) {
		float target = smoothstep(0.39, 0.61, walk + (d1.r - 0.5) * 0.14);
		float refined = mix(walk, target, near);
		float other = (1.0 - refined) / max(1.0 - walk, 0.0001);
		lawn *= other;
		road *= other;
		walk = refined;
		art = clamp(road + walk + lawn, 0.0, 1.0);
	}
	if (art > 0.01) {
		vec4 a1 = texture(detail_tex, p.xz * 4.0 * s);
		vec3 asphalt = vec3(0.075, 0.074, 0.072) * mix(0.8, 1.35, a1.a);
		asphalt = mix(asphalt, vec3(0.2), smoothstep(0.88, 0.95, a1.a) * near * 0.6);
		asphalt *= mix(0.75, 1.15, smoothstep(0.3, 0.7, m.b));
		asphalt *= 1.0 - smoothstep(0.86, 0.95, d1.b) * 0.5;
		float polish = 0.0;
		if (road_span > 0.0 && road > 0.0 && near > 0.0) {
			vec2 world = land_pos.xz;
			vec4 section = textureLod(road_profile, vec2(0.5 + world.x / road_span, 0.5), 0.0);
			float lateral = (world.y - section.r) * section.g;
			float edge = section.b - abs(lateral);
			float strength = near * section.a * smoothstep(-0.5, 0.1, edge);
			// A metre and a half between wheels. Small lateral wander
			// and broken edges keep wear from reading as another stripe.
			vec4 grain = textureLod(detail_tex, vec2(world.x * 0.021, lateral * 0.33), 0.0);
			float across = abs(lateral + (grain.r - 0.5) * 0.18) - section.b * 0.5;
			float track = abs(abs(across) - 0.76) + (d1.r - 0.5) * 0.12;
			polish = (1.0 - smoothstep(0.04, 0.46, track)) * strength * (0.38 + 0.62 * grain.g);
			asphalt *= 1.0 - 0.34 * polish;
			// Oxidised shoulders collect pale aggregate and local dust.
			float grit = strength * (1.0 - smoothstep(0.05, 0.88, edge + (d1.g - 0.5) * 0.42));
			asphalt = mix(asphalt, mix(vec3(0.16, 0.145, 0.12), sand, 0.42 * w.a), grit * a1.a);
			float seam = abs(lateral + (d1.g - 0.5) * 0.06);
			asphalt *= 1.0 - 0.38 * strength * scan * (1.0 - smoothstep(0.01, 0.05, seam));
		}
		vec2 jg = abs(fract(p.xz / 1.5) - 0.5);
		float joint = smoothstep(0.485, 0.495, max(jg.x, jg.y));
		vec3 concrete = vec3(0.46, 0.45, 0.42) * mix(0.82, 1.08, d1.r) * mix(0.9, 1.05, d2.a);
		concrete *= 1.0 - joint * 0.45 * near;
		concrete *= 1.0 - smoothstep(0.84, 0.95, d1.b) * 0.3;
		// Lawn: the same turf scan, mown (more even, a little darker).
		vec3 lawn_col = grass_tex * lawn_tint * mix(0.92, 1.05, macro);
		lawn_col = mix(lawn_col, vec3(dot(lawn_col, vec3(0.3, 0.59, 0.11))) * vec3(1.35, 1.05, 0.55), gdry * 0.8);
		if ((road_span > 0.0 || ur_garden_rect.z > 0.0) && (lawn > 0.0 || walk > 0.0)) {
			// Old slabs collect fine soil by the edge. Through the
			// rain shadow, wind-blown sand settles over their joints.
			vec4 stain = textureLod(detail_tex, land_pos.xz * 0.055, max(0.0, land_lod + 4.8));
			float edge_dirt = 1.0 - smoothstep(0.2, 0.98, v_aux.g);
			concrete *= mix(0.6, 0.91, stain.r) * (1.0 - 0.33 * edge_dirt * near);
			concrete = mix(concrete, sand, smoothstep(0.08, 0.77, w.a) *
					clamp(0.22 + edge_dirt * 0.57 + joint * near * 0.28 + stain.g * 0.3, 0.0, 1.0));
			vec4 garden = ur_garden(p.xz - ur_origin.xz);
			// Slightly cooler irrigated lawns, strips from the mower and
			// dark bark mulch behind the flowering border.
			lawn_col *= mix(vec3(0.81, 0.92, 0.85), vec3(0.58, 0.82, 0.94), garden.a);
			lawn_col *= 0.78 + 0.38 * stain.r + 0.18 * garden.a;
			vec3 mulch = vec3(0.084, 0.045, 0.023) * (0.32 + d1.a + 0.38 * d2.r);
			float bed = smoothstep(0.12, 0.7, garden.g + 0.21 * (d1.r - 0.5));
			lawn_col = mix(lawn_col, mulch, bed);
			// Even in a city court leave room for foundation planting.
			float path = smoothstep(0.36, 0.64, garden.r);
			float court = smoothstep(0.26, 0.85, garden.b) * (1.0 - bed);
			float paving = lawn * max(path, court);
			concrete *= mix(vec3(1.0), mix(vec3(0.77, 0.59, 0.46), vec3(0.68, 0.71, 0.74), garden.b), max(path, court));
			walk += paving;
			lawn -= paving;
		}
		vec3 art_col = (asphalt * road + concrete * walk + lawn_col * lawn) / max(art, 1e-4);
		float art_rough = ((0.82 - 0.16 * polish) * road + 0.78 * walk + 0.92 * lawn) / max(art, 1e-4);
		float art_por = (0.35 * road + 0.5 * walk + 0.7 * lawn) / max(art, 1e-4);
		albedo = mix(albedo, art_col, art);
		rough = mix(rough, art_rough, art);
		porosity = mix(porosity, art_por, art);
		wn = normalize(mix(wn, normalize(n + vec3(tn.x, 0.0, -tn.y) * 0.25 * near), road + walk));
	}

	// Carry valley cover through the last terrain rings. Live canopy
	// wins where it is present. Keep the estimates off graded surfaces.
	if (crossing_tree_density > 0.0 && dist > 290.0) {
		float beyond = smoothstep(290.0, 450.0, dist);
		float low = 1.0 - smoothstep(210.0, 350.0, land_pos.y);
		float fertile = 1.0 - smoothstep(0.0, 0.56, w.a);
		float free = (1.0 - art) * (1.0 - v_aux.a) * (1.0 - bwgt.z) * (1.0 - forest);
		albedo = ur_valley_cover(albedo, land_pos, m, land_lod, beyond * low * fertile * free, ur_autumn);
	}

	// --- wetness and puddles ---
	// (not under roofs: eaves, carports)
	float open_sky = 1.0 - ur_sheltered(p + vec3(0.0, 0.05, 0.0));
	float wet = clamp(max(ur_wetness, v_aux.a), 0.0, 1.0) * open_sky;
	if (wet > 0.0) {
		albedo *= mix(1.0, 0.5, wet * porosity);
		rough = mix(rough, 0.18, wet * (0.6 + 0.4 * (1.0 - porosity)));
		// Puddles collect on sealed / compacted ground (roads, paths, bare soil), not in grass.
		float flat_ground = 1.0 - smoothstep(0.02, 0.08, slope);
		float sealed = clamp(road + walk * 0.7 + bwgt.y * 0.6 + bwgt.w * 0.3, 0.0, 1.0);
		float puddle = smoothstep(0.62, 0.7, wet * 0.6 + (1.0 - m.b) * 0.5 - height * 0.25) * flat_ground * step(0.35, wet) * sealed;
		albedo = mix(albedo, albedo * 0.6, puddle);
		rough = mix(rough, 0.03, puddle);
		wn = normalize(mix(wn, n, puddle));
	}

	// --- snow on up-facing surfaces ---
	if (ur_snow_cover > 0.001 && open_sky > 0.5) {
		float up = wn.y;
		float snow = smoothstep(0.0, 0.25, ur_snow_cover * 1.4 - (1.0 - up) * 2.2 + (d1.r - 0.5) * 0.35 - height * 0.15 * (1.0 - ur_snow_cover));
		albedo = mix(albedo, vec3(0.82, 0.84, 0.88) * mix(0.92, 1.0, d2.a), snow);
		rough = mix(rough, 0.55, snow);
		wn = normalize(mix(wn, n, snow * 0.7));
		height = mix(height, 1.0, snow);
	}

	// Far forested ground: the canopy as seen from above (fills the gaps
	// between distant tree impostors). Snow still shows through in winter.
	float carpet = forest * smoothstep(carpet_range.x, carpet_range.y, dist) * (1.0 - art) * (1.0 - bwgt.z);
	if (carpet > 0.0) {
		vec3 cc = mix(carpet_color, carpet_conifer, can.g) * mix(0.8, 1.15, m.b);
		cc = mix(cc, cc * vec3(1.6, 1.1, 0.5), clamp(ur_autumn * (1.0 - can.g), 0.0, 1.0) * 0.6);
		cc = mix(cc, vec3(0.75, 0.77, 0.8) * mix(0.55, 0.8, can.g), clamp(ur_snow_cover, 0.0, 1.0) * 0.8);
		albedo = mix(albedo, cc, carpet);
		rough = mix(rough, 0.85, carpet);
	}

	ALBEDO = albedo * ur_cloud_shadow(v_wpos, CAMERA_POSITION_WORLD);
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	AO = mix(1.0, 0.55 + 0.45 * height, 0.6) * mix(1.0, ur_canopy_ao(can.r), 1.0 - carpet);
	AO_LIGHT_AFFECT = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
