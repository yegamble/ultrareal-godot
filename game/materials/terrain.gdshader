// Procedural PBR terrain.
//
// Inputs (per vertex, from TerrainMeshBuilder):
//   COLOR   = splat weights grass, soil, rock, sand (protocol TERRAIN.splat)
//   CUSTOM0 = one-hot surface kind road (asphalt), sidewalk (concrete), lawn + wet bit (TERRAIN.aux)
// Every layer is synthesised from one shared RGBA noise texture (NoiseLib):
// no texture assets. Tiling is hidden with a per-region UV offset blend
// (Quilez "texture no-tile", variant 3) plus macro colour variation.
// Steep slopes switch to triplanar rock. Layers blend by height, not linearly.
// Wetness darkens porous layers and lowers roughness; puddles form on flat
// ground. Snow accumulates on up-facing surfaces as cover rises.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

global uniform vec3 ur_origin;
global uniform float ur_wetness;
global uniform float ur_snow_cover;
global uniform float ur_rain;

uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_strength = 1.0;
uniform float tiling_scale = 1.0;

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying vec4 v_aux;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_aux = CUSTOM0;
}

// Tiling-free lookup: blends two offset copies chosen by a low-frequency index.
vec4 tex_nt(sampler2D s, vec2 uv) {
	float k = texture(detail_tex, uv * 0.0137).r;
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	float l = k * 8.0;
	float f = fract(l);
	float ia = floor(l);
	float ib = ia + 1.0;
	vec2 oa = sin(vec2(3.0, 7.0) * ia);
	vec2 ob = sin(vec2(3.0, 7.0) * ib);
	vec4 ca = textureGrad(s, uv + oa, dx, dy);
	vec4 cb = textureGrad(s, uv + ob, dx, dy);
	return mix(ca, cb, smoothstep(0.2, 0.8, f - 0.1 * dot(ca - cb, vec4(1.0))));
}

vec3 nrm_sample(vec2 uv) {
	return tex_nt(detail_nrm, uv).xyz * 2.0 - 1.0;
}

// Whiteout-blended triplanar normal (world space).
vec3 triplanar_normal(vec3 p, vec3 n, vec3 bw, float scale, float strength) {
	vec3 tx = nrm_sample(p.zy * scale);
	vec3 ty = nrm_sample(p.xz * scale);
	vec3 tz = nrm_sample(p.xy * scale);
	tx.xy *= strength; ty.xy *= strength; tz.xy *= strength;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * bw.x + ty.xzy * bw.y + tz.xyz * bw.z);
}

vec4 triplanar(vec3 p, vec3 bw, float scale) {
	return tex_nt(detail_tex, p.zy * scale) * bw.x + tex_nt(detail_tex, p.xz * scale) * bw.y + tex_nt(detail_tex, p.xy * scale) * bw.z;
}

// Planar (top-down) detail normal applied around the surface normal.
vec3 planar_normal(vec2 uv, vec3 n, float strength) {
	vec3 t = nrm_sample(uv);
	return normalize(n + vec3(t.x, 0.0, -t.y) * strength);
}

void fragment() {
	vec3 p = v_wpos;
	vec3 n = normalize(v_wnrm);
	float slope = 1.0 - n.y;
	float dist = length(VERTEX);
	float s = tiling_scale;

	// Macro variation (tens to hundreds of meters).
	float m1 = texture(detail_tex, p.xz * 0.0041).r;
	float m2 = texture(detail_tex, p.xz * 0.019 + 0.37).r;
	float macro = m1 * 0.6 + m2 * 0.4;

	// Detail samples (shared by several layers).
	vec4 d1 = tex_nt(detail_tex, p.xz * 0.6 * s);   // ~1.7 m features
	vec4 d2 = tex_nt(detail_tex, p.xz * 2.7 * s);   // ~0.4 m features
	float micro_fade = 1.0 - smoothstep(40.0, 140.0, dist);

	// --- natural layers ---
	vec4 w = COLOR;
	float steep = smoothstep(0.42, 0.62, slope);
	w.b = max(w.b, steep);
	w.rga *= 1.0 - steep;

	// Grass (seen from above: blades + soil showing through).
	vec3 grass_lush = vec3(0.105, 0.17, 0.05);
	vec3 grass_dry = vec3(0.26, 0.25, 0.11);
	vec3 grass = mix(grass_lush, grass_dry, smoothstep(0.35, 0.75, macro));
	grass *= mix(0.62, 1.25, d2.a) * mix(0.8, 1.15, d1.r);
	grass = mix(grass, vec3(0.2, 0.15, 0.09), smoothstep(0.55, 0.85, d1.g) * 0.35 * micro_fade);
	float grass_h = d2.a * 0.7 + d1.r * 0.3;

	// Soil with pebbles (cellular).
	vec3 soil = mix(vec3(0.19, 0.135, 0.085), vec3(0.3, 0.23, 0.15), macro);
	soil *= mix(0.75, 1.15, d1.r);
	float pebble = 1.0 - smoothstep(0.08, 0.2, d2.g);
	soil = mix(soil, vec3(0.42, 0.39, 0.35), pebble * 0.6 * micro_fade);
	float soil_h = mix(d1.r * 0.6, 1.0, pebble);

	// Rock: triplanar, horizontal strata and cracks.
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= dot(bw, vec3(1.0));
	vec4 r1 = triplanar(p, bw, 0.35 * s);
	vec4 r2 = triplanar(p, bw, 1.6 * s);
	float strata = sin(p.y * 1.7 + r1.r * 4.0) * 0.5 + 0.5;
	vec3 rock = mix(vec3(0.3, 0.29, 0.27), vec3(0.45, 0.42, 0.38), strata * 0.6 + r2.r * 0.4);
	rock *= mix(0.7, 1.1, macro);
	rock *= 1.0 - smoothstep(0.78, 0.92, r1.b) * 0.55;
	float rock_h = r1.r * 0.5 + r2.r * 0.5;

	// Sand / gravel.
	vec3 sand = mix(vec3(0.5, 0.44, 0.33), vec3(0.6, 0.54, 0.42), macro) * mix(0.85, 1.08, d2.a);
	float sand_h = d1.r * 0.4;

	// --- artificial surfaces (aux) ---
	float road = v_aux.r;
	float walk = v_aux.g;
	float lawn = v_aux.b;
	float wet_bit = v_aux.a;
	// Asphalt: dark binder, light aggregate, cracks, repair patches.
	vec4 a1 = tex_nt(detail_tex, p.xz * 4.0 * s);
	vec3 asphalt = vec3(0.075, 0.074, 0.072) * mix(0.8, 1.35, a1.a);
	asphalt = mix(asphalt, vec3(0.2), smoothstep(0.88, 0.95, a1.a) * micro_fade * 0.6);
	asphalt *= mix(0.75, 1.15, smoothstep(0.3, 0.7, m2));
	asphalt *= 1.0 - smoothstep(0.86, 0.95, d1.b) * 0.5;
	// Concrete slabs with joints every 1.5 m (world axes).
	vec2 jg = abs(fract(p.xz / 1.5) - 0.5);
	float joint = smoothstep(0.485, 0.495, max(jg.x, jg.y));
	vec3 concrete = vec3(0.46, 0.45, 0.42) * mix(0.82, 1.08, d1.r) * mix(0.9, 1.05, d2.a);
	concrete *= 1.0 - joint * 0.45 * micro_fade;
	concrete *= 1.0 - smoothstep(0.84, 0.95, d1.b) * 0.3;
	vec3 lawn_col = mix(vec3(0.09, 0.18, 0.045), vec3(0.14, 0.2, 0.06), macro) * mix(0.75, 1.2, d2.a);

	// Height-based blending of the natural layers.
	float hk = 0.6;
	vec4 hw = w + vec4(grass_h, soil_h, rock_h, sand_h) * hk;
	float hmax = max(max(hw.x, hw.y), max(hw.z, hw.w));
	vec4 bwgt = max(hw - (hmax - 0.25), vec4(0.0)) * step(0.001, w);
	bwgt /= max(dot(bwgt, vec4(1.0)), 1e-4);
	vec3 albedo = grass * bwgt.x + soil * bwgt.y + rock * bwgt.z + sand * bwgt.w;
	float rough = 0.92 * bwgt.x + 0.95 * bwgt.y + 0.82 * bwgt.z + 0.93 * bwgt.w;
	float porosity = 0.7 * bwgt.x + 0.9 * bwgt.y + 0.35 * bwgt.z + 0.85 * bwgt.w;
	float height = grass_h * bwgt.x + soil_h * bwgt.y + rock_h * bwgt.z + sand_h * bwgt.w;
	vec3 wn_planar = planar_normal(p.xz * 2.7 * s, n, 0.55 * normal_strength * micro_fade);
	vec3 wn_rock = triplanar_normal(p, n, bw, 0.9 * s, 1.1 * normal_strength);
	vec3 wn = normalize(mix(wn_planar, wn_rock, bwgt.z));

	float art = clamp(road + walk + lawn, 0.0, 1.0);
	vec3 art_col = (asphalt * road + concrete * walk + lawn_col * lawn) / max(art, 1e-4);
	float art_rough = (0.82 * road + 0.78 * walk + 0.92 * lawn) / max(art, 1e-4);
	float art_por = (0.35 * road + 0.5 * walk + 0.7 * lawn) / max(art, 1e-4);
	albedo = mix(albedo, art_col, art);
	rough = mix(rough, art_rough, art);
	porosity = mix(porosity, art_por, art);
	wn = normalize(mix(wn, planar_normal(p.xz * 4.0 * s, n, 0.25 * normal_strength), (road + walk)));

	// --- wetness and puddles ---
	float wet = clamp(max(ur_wetness, wet_bit), 0.0, 1.0);
	albedo *= mix(1.0, 0.5, wet * porosity);
	rough = mix(rough, 0.18, wet * (0.6 + 0.4 * (1.0 - porosity)));
	float flat_ground = 1.0 - smoothstep(0.02, 0.08, slope);
	float puddle = smoothstep(0.62, 0.7, wet * 0.6 + (1.0 - m2) * 0.5 - height * 0.25) * flat_ground * step(0.35, wet);
	albedo = mix(albedo, albedo * 0.6, puddle);
	rough = mix(rough, 0.03, puddle);
	wn = normalize(mix(wn, n, puddle));

	// --- snow on up-facing surfaces ---
	float up = dot(wn, vec3(0.0, 1.0, 0.0));
	float snow = smoothstep(0.0, 0.25, ur_snow_cover * 1.4 - (1.0 - up) * 2.2 + (d1.r - 0.5) * 0.35 - height * 0.15 * (1.0 - ur_snow_cover));
	snow *= step(0.001, ur_snow_cover);
	albedo = mix(albedo, vec3(0.82, 0.84, 0.88) * mix(0.92, 1.0, d2.a), snow);
	rough = mix(rough, 0.55, snow);
	wn = normalize(mix(wn, n, snow * 0.7));

	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	AO = mix(1.0, 0.55 + 0.45 * height, 0.6 * (1.0 - snow));
	AO_LIGHT_AFFECT = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
