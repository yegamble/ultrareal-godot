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
// Cost control (measured: the first version cost ~40 ms at 1600x900 on an M2):
// ~7 texture fetches for a grass pixel; rock (triplanar) and artificial
// surfaces are evaluated only where their weight is non-zero (coherent
// branches), and fine detail is skipped beyond ~150 m.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://materials/weather_inc.gdshaderinc"
global uniform float ur_wetness;
global uniform float ur_snow_cover;
global uniform float ur_grass_dry;

uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength = 1.0;
uniform float tiling_scale = 1.0;

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying vec4 v_aux;

const mat2 ROT = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_aux = CUSTOM0;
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
	vec4 m = texture(detail_tex, p.xz * 0.0041);
	float macro = m.r * 0.7 + m.b * 0.3;

	vec4 d1 = tex_nt(p.xz * 0.6 * s, m.r);                       // ~1.7 m features
	vec4 d2 = near > 0.0 ? texture(detail_tex, ROT * p.xz * 2.7 * s) : vec4(0.5); // ~0.4 m
	vec3 tn = near > 0.0 ? texture(detail_nrm, ROT * p.xz * 2.7 * s).xyz * 2.0 - 1.0 : vec3(0.0, 0.0, 1.0);

	// --- natural layers ---
	vec4 w = COLOR;
	float steep = smoothstep(0.42, 0.62, slope);
	w.b = max(w.b, steep);
	w.rga *= 1.0 - steep;

	vec3 grass = mix(vec3(0.055, 0.095, 0.025), vec3(0.12, 0.125, 0.05), smoothstep(0.45, 0.85, macro));
	// Seasons: dormant / parched grass browns in patches.
	grass = mix(grass, vec3(0.13, 0.11, 0.055), clamp(ur_grass_dry * (0.6 + 0.8 * m.g), 0.0, 1.0));
	grass *= mix(0.62, 1.25, mix(0.5, d2.a, near)) * mix(0.8, 1.15, d1.r);
	grass = mix(grass, vec3(0.2, 0.15, 0.09), smoothstep(0.55, 0.85, d1.g) * 0.35);
	float grass_h = mix(0.5, d2.a, near) * 0.7 + d1.r * 0.3;

	vec3 soil = mix(vec3(0.19, 0.135, 0.085), vec3(0.3, 0.23, 0.15), macro) * mix(0.75, 1.15, d1.r);
	float pebble = (1.0 - smoothstep(0.08, 0.2, d2.g)) * near;
	soil = mix(soil, vec3(0.42, 0.39, 0.35), pebble * 0.6);
	float soil_h = mix(d1.r * 0.6, 1.0, pebble);

	vec3 sand = mix(vec3(0.5, 0.44, 0.33), vec3(0.6, 0.54, 0.42), macro) * mix(0.85, 1.08, d2.a);
	float sand_h = d1.r * 0.4;

	// Rock: triplanar (3 fetches + 3 normal fetches near), only where present.
	vec3 rock = vec3(0.26);
	float rock_h = 0.5;
	vec3 rock_n = n;
	if (w.b > 0.01) {
		vec3 bw = pow(abs(n), vec3(4.0));
		bw /= dot(bw, vec3(1.0));
		float sc = 0.35 * s;
		vec4 rx = texture(detail_tex, p.zy * sc);
		vec4 ry = texture(detail_tex, p.xz * sc);
		vec4 rz = texture(detail_tex, p.xy * sc);
		vec4 r1 = rx * bw.x + ry * bw.y + rz * bw.z;
		float strata = sin(p.y * 1.7 + r1.r * 4.0) * 0.5 + 0.5;
		rock = mix(vec3(0.2, 0.195, 0.185), vec3(0.32, 0.3, 0.28), strata * 0.6 + r1.a * 0.4);
		rock *= mix(0.7, 1.1, macro);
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

	// Height-based blending of the natural layers.
	vec4 hw = w + vec4(grass_h, soil_h, rock_h, sand_h) * 0.6;
	float hmax = max(max(hw.x, hw.y), max(hw.z, hw.w));
	vec4 bwgt = max(hw - (hmax - 0.25), vec4(0.0)) * step(0.001, w);
	bwgt /= max(dot(bwgt, vec4(1.0)), 1e-4);
	vec3 albedo = grass * bwgt.x + soil * bwgt.y + rock * bwgt.z + sand * bwgt.w;
	float rough = 0.92 * bwgt.x + 0.95 * bwgt.y + 0.82 * bwgt.z + 0.93 * bwgt.w;
	float porosity = 0.7 * bwgt.x + 0.9 * bwgt.y + 0.35 * bwgt.z + 0.85 * bwgt.w;
	float height = grass_h * bwgt.x + soil_h * bwgt.y + rock_h * bwgt.z + sand_h * bwgt.w;
	vec3 wn_planar = normalize(n + vec3(tn.x, 0.0, -tn.y) * 0.55 * normal_strength * near);
	vec3 wn = normalize(mix(wn_planar, rock_n, bwgt.z));

	// --- artificial surfaces (aux), only where present ---
	float road = v_aux.r;
	float walk = v_aux.g;
	float lawn = v_aux.b;
	float art = clamp(road + walk + lawn, 0.0, 1.0);
	if (art > 0.01) {
		vec4 a1 = texture(detail_tex, p.xz * 4.0 * s);
		vec3 asphalt = vec3(0.075, 0.074, 0.072) * mix(0.8, 1.35, a1.a);
		asphalt = mix(asphalt, vec3(0.2), smoothstep(0.88, 0.95, a1.a) * near * 0.6);
		asphalt *= mix(0.75, 1.15, smoothstep(0.3, 0.7, m.b));
		asphalt *= 1.0 - smoothstep(0.86, 0.95, d1.b) * 0.5;
		vec2 jg = abs(fract(p.xz / 1.5) - 0.5);
		float joint = smoothstep(0.485, 0.495, max(jg.x, jg.y));
		vec3 concrete = vec3(0.46, 0.45, 0.42) * mix(0.82, 1.08, d1.r) * mix(0.9, 1.05, d2.a);
		concrete *= 1.0 - joint * 0.45 * near;
		concrete *= 1.0 - smoothstep(0.84, 0.95, d1.b) * 0.3;
		vec3 lawn_col = mix(vec3(0.05, 0.11, 0.025), vec3(0.08, 0.13, 0.035), macro) * mix(0.75, 1.2, d2.a);
		vec3 art_col = (asphalt * road + concrete * walk + lawn_col * lawn) / max(art, 1e-4);
		float art_rough = (0.82 * road + 0.78 * walk + 0.92 * lawn) / max(art, 1e-4);
		float art_por = (0.35 * road + 0.5 * walk + 0.7 * lawn) / max(art, 1e-4);
		albedo = mix(albedo, art_col, art);
		rough = mix(rough, art_rough, art);
		porosity = mix(porosity, art_por, art);
		wn = normalize(mix(wn, normalize(n + vec3(tn.x, 0.0, -tn.y) * 0.25 * near), road + walk));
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

	ALBEDO = albedo * ur_cloud_shadow(v_wpos, CAMERA_POSITION_WORLD);
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	AO = mix(1.0, 0.55 + 0.45 * height, 0.6);
	AO_LIGHT_AFFECT = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
