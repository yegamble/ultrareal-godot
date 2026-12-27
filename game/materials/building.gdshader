// Procedural building materials for the protocol Material enum.
//
// Designed for box/prism components rendered through MultiMesh with a unit
// mesh scaled by the instance transform: patterns are laid out in the
// component's own (rotated, metric) frame. Exterior courses share an origin
// along each elevation, even across independently destructible components.
// Weathering (dirt streaks, ground grime, stains, cracks, moss in damp and
// north-facing places) follows the building finish or a hash of the world
// position for individual props. Bump detail uses surface-gradient bump
// mapping from the analytic pattern height (no textures besides shared noise).
//
// Per-instance data (BuildingSystem MultiMesh custom data, INSTANCE_CUSTOM):
//   x = damage 0..1 (1 - health, at least 0.35 for state 1): breaks grow
//       outwards from the middle of the component, each in the way of its
//       material: missing bricks and stepped joint cracks, render fallen off
//       its backing, snapped boards, concrete spalled to the aggregate
//   y = exterior finish category + fractional property seed (0 for interiors
//       and props). Glass uses this channel for window light instead.
//   z = 1 for interior components (no weather: wetness, moss, streaks, snow),
//       0.5 for floor / ceiling slabs (their undersides are always ceilings),
//       negative for facade finish and metric offset (BuildingSystem.facade_z),
//       0 for other exterior components
//   w = 1 + panel base height above grade / 1.2 m, clamped to [1,2],
//       marks MultiMesh instances (their unit meshes are scaled per
//       instance; normals are corrected here). Ordinary MeshInstance3D
//       (props, debris) leave it 0 and the engine corrects their normals.
// Vertex colour (detailed meshes, BuildingShapes): rgb tints the material /
// is the albedo of an override part; alpha picks the part type: 1 base
// material, 0.75 paint/plastic, 0.5 fabric, 0.25 metal, 0 glossy dark.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://materials/weather_inc.gdshaderinc"

global uniform float ur_wetness;
global uniform float ur_snow_cover;
global uniform float ur_humidity;

// Pattern ids (see MaterialLibrary.PATTERN_*).
uniform int pattern = 0;
uniform vec3 base_color : source_color = vec3(0.6);
uniform vec3 alt_color : source_color = vec3(0.5);
uniform vec3 joint_color : source_color = vec3(0.7);
uniform float roughness = 0.8;
uniform float metallic = 0.0;
uniform float porosity = 0.5;      // how much water darkens it
uniform float moss_affinity = 0.5;
uniform float crack_amount = 0.3;
uniform float dirt_amount = 0.5;
uniform float bump_strength = 1.0;
uniform vec2 module = vec2(0.225, 0.075); // brick / board / tile module (m)
// What shows where the surface breaks away (0 the material's own rough core, 1 brick, 2 studs and cavity, 3 raw wood).
uniform int substrate = 0;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
// Extents of the mesh in its own units (1 for the unit components of a
// MultiMesh; set per instance for ordinary meshes such as sandbox props).
instance uniform vec3 mesh_size = vec3(1.0);
instance uniform vec3 chunk_origin = vec3(0.0);  // rebased render position
varying vec3 v_courses;  // chunk coordinates in material axes, metres

varying vec3 v_lp;      // position in the component frame (m), centred
varying vec3 v_ln;      // normal in the component frame
varying vec3 v_size;    // component extents (m)
varying float v_hash;
varying vec3 v_wpos;
varying vec3 v_wn;
varying vec4 v_col;
varying vec4 v_custom;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// How likely the surface is to have broken at p (metres along the face): high
// near the middle of the component (r = position / half extent), ragged by
// noise (rag = share of the fine noise). Compared with a threshold that falls as damage grows. Explicit LOD:
// some callers sample one point per brick or board, which has no derivative.
float break_field(vec2 p, vec2 r, float seed, float rag) {
	float broad = textureLod(detail_tex, p * 0.21 + seed * 9.0, 1.0).r;
	float ragged = textureLod(detail_tex, p * 0.93 + seed * 3.0, 0.0).r;
	return 0.35 * (1.0 - dot(r, r)) + 0.9 * broad + 0.24 * mix(0.5, ragged, rag);
}

// Fragment pattern of a cracked surface: xy = fragment id, z = distance to the
// nearest border (cell units).
vec3 fragments(vec2 p) {
	vec2 ip = floor(p);
	vec2 best = vec2(0.0);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = ip + vec2(float(x), float(y));
			vec2 o = c + vec2(hash12(c), hash12(c + 71.3)) - p;
			float d = dot(o, o);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				best = c;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec3(best, (sqrt(d2) - sqrt(d1)) * 0.5);
}

void vertex() {
	vec3 sx = MODEL_MATRIX[0].xyz;
	vec3 sy = MODEL_MATRIX[1].xyz;
	vec3 sz = MODEL_MATRIX[2].xyz;
	vec3 sc = vec3(length(sx), length(sy), length(sz));
	v_custom = INSTANCE_CUSTOM;
	if (INSTANCE_CUSTOM.w > 0.5) {
		// MultiMesh: the engine transforms normals with the instance matrix
		// itself; dividing by the squared scale makes that the inverse
		// transpose (correct slopes on stretched prisms and detailed meshes).
		NORMAL = normalize(NORMAL / max(sc * sc, vec3(1e-8)));
	}
	v_size = sc * mesh_size;
	v_lp = VERTEX * sc;
	v_ln = NORMAL * sc;
	// A single frame and seed for the entire property. The same cladding
	// spans many separately breakable pieces around the window openings.
	vec3 inv_sc = 1.0 / max(sc, vec3(1e-6));
	mat3 axes = mat3(sx * inv_sc.x, sy * inv_sc.y, sz * inv_sc.z);
	v_courses = v_lp + transpose(axes) * (MODEL_MATRIX[3].xyz - chunk_origin);
	v_hash = INSTANCE_CUSTOM.y >= 1.0 ? fract(INSTANCE_CUSTOM.y) : hash13(floor(MODEL_MATRIX[3].xyz + ur_origin + 0.5));
	if (INSTANCE_CUSTOM.z < 0.0) {
		// Decode before interpolation. Keep the wall's local height for
		// weathering. Gable sections are cut along their local X axis.
		float finish = floor(-INSTANCE_CUSTOM.z) - 1.0;
		v_hash = (mod(finish, 128.0) + 0.5) / 128.0;
		v_custom.z = finish >= 128.0 ? -2.0 : -1.0;
		float along = (fract(-INSTANCE_CUSTOM.z) - 0.5) * 128.0;
		if (sc.x >= sc.z || pattern == 3 || pattern == 4) {
			v_courses.x = v_lp.x + along;
		} else {
			v_courses.z = v_lp.z + along;
		}
	}
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	v_wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_col = COLOR;
}

// Face-planar coordinates: u along the face's horizontal axis, v up the face.
vec2 face_uv(vec3 lp, vec3 ln) {
	vec3 a = abs(ln);
	if (a.y > a.x && a.y > a.z) return lp.xz;
	if (a.x > a.z) return vec2(lp.z, lp.y);
	return vec2(lp.x, lp.y);
}

vec3 fabric_palette(float h) {
	// Upholstery and bedding colours (linear-ish albedo).
	if (h < 0.17) return vec3(0.28, 0.29, 0.31);   // grey
	if (h < 0.33) return vec3(0.09, 0.13, 0.25);   // navy
	if (h < 0.5) return vec3(0.42, 0.37, 0.29);    // oatmeal
	if (h < 0.66) return vec3(0.2, 0.25, 0.14);    // olive
	if (h < 0.83) return vec3(0.38, 0.14, 0.09);   // rust
	return vec3(0.6, 0.58, 0.54);                  // off-white
}

void fragment() {
	vec3 lp = v_lp;
	vec3 ln = normalize(v_ln);
	bool facade = v_custom.y >= 1.0;
	bool joinery = v_custom.z < -1.5;
	bool courses = facade && (pattern == 1 || pattern == 2 || pattern == 3 || pattern == 4 || pattern == 7);
	vec2 uv = face_uv(courses ? v_courses : lp, ln);
	if (pattern == 3 && ln.y > 0.1) {
		// Courses start at the eave. Measure the run up the pitch,
		// including the two end slopes of a hip roof.
		uv = abs(ln.x) > abs(ln.z)
			? vec2(v_courses.z, (v_size.x * 0.5 - abs(lp.x)) / ln.y)
			: vec2(v_courses.x, (v_size.z * 0.5 - abs(lp.z)) / ln.y);
	}
	vec2 tuv = uv + v_hash * 17.0;
	vec4 n1 = texture(detail_tex, tuv * 0.45);
	vec4 n2 = texture(detail_tex, tuv * 2.3);
	vec3 col = base_color;
	float h = 0.0;          // pattern height (m, ~mm scale)
	float rough = roughness;
	float metal = metallic;
	float spec = 0.5;
	float part = v_col.a;
	float stock = fract(v_hash * 11.0);
	float outdoor = 1.0 - step(0.75, v_custom.z);
	bool slab = abs(v_custom.z - 0.5) < 0.25;
	float dmg = clamp(v_custom.x, 0.0, 1.0);
	bool plastered = false;   // inside face of an exterior component

	if (part < 0.875) {
		// Override parts of detailed meshes: plain albedo from the vertex colour.
		col = v_col.rgb * mix(0.94, 1.04, n2.a);
		h = n2.a * 0.0005;
		if (part > 0.625) {
			rough = 0.5;                       // paint / plastic
		} else if (part > 0.375) {
			rough = 0.95;                      // fabric
			col *= mix(0.9, 1.05, texture(detail_tex, uv * 9.0).a);
			h = texture(detail_tex, uv * 9.0).a * 0.0006;
		} else if (part > 0.125) {
			rough = 0.28;                      // metal
			metal = 1.0;
		} else {
			rough = 0.06;                      // glossy dark (glass, hob)
			spec = 0.6;
			h = 0.0;
		}
	} else if (pattern == 1) {
		// Masonry running bond (brick / stone ashlar): mortar joints recessed.
		vec2 m = module + vec2(0.01);
		float row = floor(uv.y / m.y);
		float off = mod(row, 2.0) * 0.5;
		vec2 cell = vec2(uv.x / m.x + off, uv.y / m.y);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		vec2 jw = vec2(0.01) / m;
		// Resolve joints up close and converge to mean mortar coverage at
		// distance. Measure before staggering courses to avoid row seams.
		vec2 span = fwidth(uv / m);
		vec2 face = smoothstep(vec2(0.0), jw, min(f, 1.0 - f));
		face = mix(face, 1.0 - jw, smoothstep(jw * 0.7, jw * 3.0, span));
		float mortar = 1.0 - face.x * face.y;
		float far_mix = smoothstep(0.65, 1.5, max(span.x, span.y));
		float bh = mix(hash12(id + v_hash * 31.0), 0.5, far_mix);
		vec3 brick = mix(base_color, alt_color, bh) * mix(0.85, 1.12, n2.a);
		brick *= 1.0 - smoothstep(0.75, 0.95, hash12(id * 1.7 + 3.0)) * 0.3; // a few dark bricks
		if (facade) {
			// Fired clay varies from deep red to buff. Give dressed stone
			// a separate range of cool slate to honey-coloured limestone.
			vec3 clay = mix(vec3(0.64, 0.70, 0.75), vec3(1.25, 2.05, 1.6), stock);
			clay = mix(clay, vec3(1.68, 4.8, 4.35), smoothstep(0.66, 0.92, stock));
			vec3 stone = mix(vec3(0.47, 0.56, 0.68), vec3(1.40, 1.22, 1.08), stock);
			brick *= module.x < 0.4 ? clay : stone;
		}
		col = mix(brick, joint_color * mix(0.9, 1.05, n2.r), mortar);
		h = (1.0 - mortar) * 0.008 + n2.a * 0.0015;
		rough = mix(roughness, 0.95, mortar);
	} else if (pattern == 2 && joinery) {
		// Painted wooden shutter. The raised rails frame recessed louvers.
		vec2 edge = v_size.xy * 0.5 - abs(lp.xy);
		float inset = smoothstep(0.022, 0.030, edge.x) * smoothstep(0.045, 0.055, min(edge.y, abs(lp.y)));
		float slat = uv.y / 0.044;
		float blade = mix(fract(slat), 0.5, smoothstep(0.2, 0.9, fwidth(slat)));
		col = mix(vec3(0.026, 0.058, 0.051), vec3(0.042, 0.065, 0.095), stock);
		col *= mix(0.88, 1.12, n2.a) * mix(1.0, 0.38 + 0.68 * blade, inset);
		h = (blade * 0.008 - 0.011) * inset;
		rough = 0.52;
	} else if (pattern == 2) {
		// Horizontal boards / lap siding: shadow line at each lap.
		float b = uv.y / module.y;
		float f = fract(b);
		float id = floor(b);
		// Retire the lip relief and narrow contact shadow as they fall
		// below the pixel footprint, particularly on oblique facades.
		float soften = smoothstep(0.07, 0.48, fwidth(b));
		float lap = smoothstep(0.0, 0.12, f) * (0.7 + 0.3 * f);
		float bh = hash12(vec2(id, v_hash * 13.0));
		vec4 grain = texture(detail_tex, vec2(uv.x * 0.08, uv.y * 3.0 + id * 0.37));
		col = mix(base_color, alt_color, bh * 0.6 + grain.r * 0.4);
		if (facade && stock > 0.25 && fract(v_custom.y * 13.73) >= 0.85) {
			vec3 paint = mix(vec3(0.09, 0.15, 0.18), vec3(0.26, 0.31, 0.23), smoothstep(0.25, 0.65, stock));
			paint = mix(paint, vec3(0.59, 0.52, 0.39), smoothstep(0.66, 0.97, stock));
			col = paint * mix(0.88, 1.08, bh * 0.6 + grain.r * 0.4);
		}
		col *= mix(0.88, 1.06, grain.b);
		col *= mix(mix(0.52, 1.0, smoothstep(0.0, 0.09, f)), 0.98, soften);
		h = mix(lap, 0.8, soften) * 0.012 + grain.r * 0.001;
	} else if (pattern == 3) {
		// Roof shingles: rows with staggered tabs and per-tab tone.
		vec2 m = module;
		float row = floor(uv.y / m.y);
		float off = hash12(vec2(row, v_hash));
		vec2 cell = vec2(uv.x / m.x + off, uv.y / m.y);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		vec2 span = fwidth(uv / m);
		float th = mix(hash12(id + v_hash * 7.0), 0.5, smoothstep(0.65, 1.5, max(span.x, span.y)));
		col = mix(base_color, alt_color, th) * mix(0.75, 1.15, n2.a);
		if (facade) {
			col *= mix(vec3(0.51, 0.60, 0.71), vec3(1.22, 1.12, 0.97), fract(v_hash * 7.0));
		}
		float gap = mix(smoothstep(0.0, 0.02, min(f.x, 1.0 - f.x)), 0.98, smoothstep(0.02, 0.12, span.x));
		col *= mix(0.45, 1.0, gap);
		col *= mix(0.6, 1.0, mix(smoothstep(0.0, 0.15, f.y), 0.925, smoothstep(0.12, 0.5, span.y)));
		// Damage: missing / slipped tiles.
		float dregion = dmg > 0.001 ? smoothstep(1.0 - dmg * 1.3, 1.15 - dmg * 1.3, texture(detail_tex, uv * 0.11 + v_hash * 9.0).r + 0.1) : 0.0;
		float gone = step(1.0 - dmg * 0.5, hash12(id * 3.1 + v_hash)) * step(0.2, dmg) * step(0.5, dregion);
		col = mix(col, vec3(0.05, 0.04, 0.035), gone);
		h = (f.y * 0.006) * gap * (1.0 - gone) - gone * 0.02 + n2.a * 0.001;
	} else if (pattern == 4) {
		// Corrugated metal sheet.
		float c = sin(uv.x / module.x * 6.2831);
		col = base_color * mix(0.85, 1.05, n1.r);
		h = c * 0.009;
	} else if (pattern == 5) {
		// Tiles (ceramic): square grid with grout.
		vec2 f = fract(uv / module.x);
		float grout = 1.0 - smoothstep(0.0, 0.03, f.x) * smoothstep(0.0, 0.03, 1.0 - f.x) * smoothstep(0.0, 0.03, f.y) * smoothstep(0.0, 0.03, 1.0 - f.y);
		col = mix(base_color * mix(0.95, 1.03, hash12(floor(uv / module.x))), joint_color, grout);
		rough = mix(roughness, 0.9, grout);
		h = (1.0 - grout) * 0.003;
	} else if (pattern == 6) {
		// Cast concrete: formwork panels (2.4 x 1.2 m) with tie holes, speckle.
		vec2 pf = fract(uv / vec2(2.4, 1.2));
		float seam = 1.0 - smoothstep(0.0, 0.004, pf.x) * smoothstep(0.0, 0.004, 1.0 - pf.x) * smoothstep(0.0, 0.008, pf.y) * smoothstep(0.0, 0.008, 1.0 - pf.y);
		vec2 tie = fract(uv / vec2(0.6, 0.6)) - 0.5;
		float hole = 1.0 - smoothstep(0.012, 0.02, length(tie));
		col = base_color * mix(0.86, 1.08, n1.r) * mix(0.94, 1.04, n2.a);
		col *= 1.0 - seam * 0.2 - hole * 0.45;
		h = -hole * 0.01 - seam * 0.002 + n2.a * 0.001;
	} else if (pattern == 7) {
		// Stucco / plaster: fine bumpy render.
		col = base_color * mix(0.93, 1.04, n2.a);
		h = n2.a * 0.003 + n2.r * 0.002;
	} else if (pattern == 8) {
		// Upholstery / bedding: per-instance colour from a palette, fine weave.
		vec3 fc = fabric_palette(fract(v_hash * 7.31));
		float weave = texture(detail_tex, uv * 11.0).a;
		col = fc * mix(0.85, 1.08, weave) * mix(0.93, 1.05, n1.r);
		h = weave * 0.0008;
	} else if (pattern == 9) {
		// Furniture / joinery wood: long grain along the face's u axis, per-instance stain.
		vec4 g1 = texture(detail_tex, vec2(uv.x * 0.06, uv.y * 2.4) + v_hash * 3.0);
		vec4 g2 = texture(detail_tex, vec2(uv.x * 0.25, uv.y * 9.0) + v_hash * 7.0);
		float stain = fract(v_hash * 3.7);
		vec3 wb = mix(base_color, alt_color, stain);
		col = wb * mix(0.78, 1.12, g1.r) * mix(0.9, 1.06, g2.a);
		col = mix(col, wb * 0.6, smoothstep(0.6, 0.9, g2.b) * 0.5);
		h = g2.a * 0.0006;
	} else {
		// Plain (steel, gypsum, fabric, soil, asphalt...): subtle variation only.
		col = base_color * mix(0.9, 1.06, n1.r * 0.5 + n2.a * 0.5);
		if (facade && metallic < 0.1 && stock < 0.24) {
			col *= vec3(0.115, 0.142, 0.16); // graphite enamel
		}
		h = n2.a * 0.0008;
	}
	if (part >= 0.875) {
		col *= v_col.rgb;
	}

	// Inside faces of exterior components (walls, slabs): a face whose
	// surroundings lie under a roof (ShelterMap) is inside the house:
	// painted plaster walls / ceilings, timber floor boards, no weather.
	// Slab undersides are always ceilings (the core emits slabs only inside
	// a mass's walls); the 0.8 m shelter texels cannot tell a ceiling's
	// edge from the eave beyond its wall (docs/reports/ceiling-gaps.md).
	// CPU mirror for tests: BuildingSystem.face_reads_interior.
	vec3 wn0 = normalize(v_wn);
	if (!joinery && outdoor > 0.5 && part >= 0.875 && (pattern == 1 || pattern == 2 || pattern == 4 || pattern == 6 || pattern == 7)) {
		float inner = 0.0;
		if (slab && wn0.y < -0.5) {
			inner = 1.0;
		} else if (abs(wn0.y) < 0.5) {
			// Clear the 450 mm overhang and the half diagonal of a shelter
			// texel. Otherwise whole strips of exterior wall become plaster.
			inner = ur_sheltered(v_wpos + wn0 * 1.1 + vec3(0.0, 0.2, 0.0));
		} else {
			// floors / ceilings: covered all around (not just under an eave)
			vec3 q = v_wpos + vec3(0.0, wn0.y > 0.0 ? 0.3 : -0.3, 0.0);
			inner = ur_sheltered(q + vec3(0.7, 0.0, 0.0)) * ur_sheltered(q - vec3(0.7, 0.0, 0.0)) * ur_sheltered(q + vec3(0.0, 0.0, 0.7)) * ur_sheltered(q - vec3(0.0, 0.0, 0.7));
		}
		if (inner > 0.5) {
			outdoor = 0.0;
			if (wn0.y > 0.5) {
				float bw = 0.14;
				float row = floor(uv.y / bw);
				vec4 g = texture(detail_tex, vec2(uv.x * 0.08 + row * 0.37, uv.y * 3.0));
				float seam = smoothstep(0.0, 0.03, fract(uv.y / bw)) * smoothstep(0.0, 0.03, 1.0 - fract(uv.y / bw));
				col = mix(vec3(0.34, 0.22, 0.12), vec3(0.48, 0.34, 0.2), hash12(vec2(row, v_hash * 9.0))) * mix(0.85, 1.1, g.r) * mix(0.6, 1.0, seam);
				rough = 0.45;
				h = seam * 0.001;
			} else {
				col = mix(vec3(0.8, 0.78, 0.73), vec3(0.74, 0.76, 0.74), step(0.5, fract(v_hash * 3.1))) * mix(0.96, 1.02, n2.a);
				rough = 0.9;
				h = n2.a * 0.0004;
				plastered = true;
			}
			metal = 0.0;
		}
	}

	// One finish for the property. Separate samples choose wall and roof
	// families so neighbouring houses can share one but differ in the other.
	float wear = 0.0;
	if (facade && outdoor > 0.5 && part >= 0.875) {
		float property_seed = fract(v_custom.y);
		float dye = fract(property_seed * 13.73);
		float roof = fract(property_seed * 31.31);
		wear = v_custom.y >= 3.0 ? 1.0 : (v_custom.y >= 2.0 ? 0.46 : 0.23 * fract(v_hash * 43.79));
		if (pattern == 1 && module.x < 0.4) {
			// Buff, burnt red and soot-darkened brick, retaining mortar.
			float value = dot(col, vec3(0.21, 0.72, 0.07));
			vec3 clay = mix(vec3(1.27, 1.0, 0.68), vec3(1.26, 0.64, 0.46), dye);
			col = mix(col, clay * value * (1.55 - dye), 0.68);
		} else if ((pattern == 2 || pattern == 7) && !joinery) {
			// Paint covers the brown pigment. Multiplying by coloured
			// stain left even the blues brown. Keep the grain, seams,
			// substrate relief and a minority of unpainted properties.
			if (dye < 0.85 || pattern == 7) {
				vec3 paint = dye < 0.14 ? vec3(0.13, 0.23, 0.29) : (dye < 0.30 ? vec3(0.24, 0.29, 0.19) :
					(dye < 0.44 ? vec3(0.27, 0.081, 0.053) : (dye < 0.58 ? vec3(0.56, 0.41, 0.22) :
					(dye < 0.70 ? vec3(0.25, 0.29, 0.30) : vec3(0.62, 0.58, 0.49)))));
				vec3 luma = vec3(0.21, 0.72, 0.07);
				float grain = dot(col, luma) / max(0.01, dot(mix(base_color, alt_color, 0.5), luma));
				col = mix(paint * mix(1.0, grain, 0.68), col, wear * 0.53);
			}
		} else if (pattern == 3) {
			vec3 slate = vec3(0.8, 0.92, 1.08) * dot(col, vec3(0.21, 0.72, 0.07));
			col = mix(col, slate, smoothstep(0.35, 0.68, roof)) * mix(1.08, 0.58, roof);
		} else if (pattern == 9) {
			// Exterior joinery. Preserve the relief and grain of the panel door.
			float accent = fract(v_hash * 17.97);
			vec3 enamel = accent < 0.22 ? vec3(0.021, 0.060, 0.047) : (accent < 0.42 ? vec3(0.16, 0.025, 0.019) :
				(accent < 0.65 ? vec3(0.028, 0.052, 0.081) : vec3(0.032, 0.031, 0.029)));
			if (accent < 0.85) {
				float value = dot(col, vec3(0.21, 0.72, 0.07));
				col = enamel * clamp(0.48 + 6.0 * value, 0.52, 1.45);
			}
		} else if (pattern == 0 && metal < 0.5 && stock >= 0.24) {
			col *= dye < 0.26 ? vec3(0.14, 0.17, 0.19) : (dye < 0.54 ? vec3(0.77, 0.73, 0.6) : vec3(1.0));
		}
		float bleach = wear * smoothstep(0.23, 0.7, n1.r);
		col = mix(col, vec3(dot(col, vec3(0.21, 0.72, 0.07))), bleach * 0.75);
		rough = mix(rough, 0.96, bleach);
	}

	// Per-instance tone variation.
	col *= mix(0.92, 1.08, v_hash);

	// --- weathering (outdoors only) ---
	vec3 wn = normalize(v_wn);
	float top = v_size.y * 0.5 - lp.y;            // distance below the component top
	float bottom = lp.y + v_size.y * 0.5 + 1.2 * max(v_custom.w - 1.0, 0.0);
	vec4 streak_n = texture(detail_tex, vec2(uv.x * 0.9 + v_hash * 5.0, uv.y * 0.04));
	float vertical = 1.0 - abs(wn.y);
	float streaks = smoothstep(0.45, 0.8, streak_n.r) * exp(-clamp(top, 0.0, 40.0) * 0.25) * vertical;
	float grime = (1.0 - smoothstep(0.0, 0.9, bottom)) * vertical * smoothstep(0.2, 0.7, n1.g + 0.3);
	float stains = smoothstep(0.55, 0.85, texture(detail_tex, uv * 0.07 + v_hash).r);
	float dirt = clamp((streaks * 0.7 * outdoor + grime * 0.6 + stains * 0.15) * dirt_amount * (0.6 + 0.8 * v_hash), 0.0, 1.0);
	dirt = clamp(dirt * mix(0.35, 1.0, outdoor) + wear * (0.4 * streaks + 0.55 * stains + 0.5 * grime), 0.0, 1.0);
	col = mix(col, col * vec3(0.55, 0.52, 0.47), dirt);
	// Cracks on brittle renders.
	float crack = smoothstep(0.93, 0.98, texture(detail_tex, uv * 0.18 + v_hash * 3.0).b) * crack_amount;

	// --- damage: every material breaks in its own way ---
	float spall = 0.0;
	float cavity = 0.0;   // sky light the recess does not get
	if (dmg > 0.001 && part >= 0.875 && pattern != 3) {
		vec2 half_face = max(abs(face_uv(v_size, ln)) * 0.5, vec2(0.05));
		vec2 rel = face_uv(lp, ln) / half_face;
		float limit = mix(1.32, 0.78, smoothstep(0.08, 0.95, dmg));
		limit += substrate == 3 ? 0.22 : 0.0;   // solid wood only chips
		float field = break_field(uv, rel, v_hash, 1.0);
		float px = max(max(fwidth(uv.x), fwidth(uv.y)), 1e-4);
		// Bruised, dusty zone around the breaks.
		float halo = smoothstep(limit - 0.3, limit, field);
		float reach = smoothstep(limit - 0.42, limit - 0.12, field);   // how far cracks run
		float shadow = 0.0;    // cast by the broken edge onto the recess
		float lip = 0.0;       // freshly broken edge
		vec3 inside = col;     // what the break exposes
		vec3 raw = col;        // colour of the broken edge
		float deep = 0.0;      // depth of the recess (m)
		vec2 wob = (vec2(n1.g, n2.r) - 0.5) * 0.5;

		if (metallic > 0.5) {
			// Sheet and sections dent and rust. Nothing falls off.
			// Analytic buckles: 8-bit noise is too coarse for a mirror.
			float hit = clamp(1.0 - dot(rel, rel) * 0.8, 0.0, 1.0) * dmg;
			float buckle = sin(uv.x * 4.7 + uv.y * 1.9 + v_hash * 6.0) + sin(uv.y * 5.6 - uv.x * 2.3 + v_hash * 9.0) + 0.6 * sin(uv.x * 8.3 + uv.y * 6.1);
			h += buckle * hit * 0.012;
			float rust = smoothstep(limit - 0.08, limit + 0.06, field);
			col = mix(col * (1.0 - hit * 0.3), vec3(0.085, 0.034, 0.017) * mix(0.5, 1.3, n1.g), rust);
			metal *= 1.0 - rust * 0.7;
			spec = mix(spec, 0.15, rust);
			rough = mix(rough, 0.9, rust);
			halo = 0.0;
		} else if (pattern == 1 && !plastered) {
			// Whole bricks drop out, others lose their face, and cracks
			// step along the joints.
			vec2 m = module + vec2(0.01);
			float row = floor(uv.y / m.y);
			float off = mod(row, 2.0) * 0.5;
			vec2 cell = vec2(uv.x / m.x + off, uv.y / m.y);
			vec2 id = floor(cell);
			vec2 f = cell - id;
			vec2 centre = (id + vec2(0.5 - off, 0.5)) * m;
			vec2 to_face = (centre - uv) / half_face;
			float at_brick = break_field(centre, rel + to_face, v_hash, 1.0);
			float luck = hash12(id * 2.3 + v_hash * 5.0);
			float gone = step(limit + 0.02 + luck * 0.16, at_brick);
			vec2 edge = min(f, 1.0 - f) * m;
			float in_face = smoothstep(0.004, 0.009, min(edge.x, edge.y));
			// A spalled face: the fired skin is off, the softer body shows.
			float skin = (1.0 - gone) * in_face * smoothstep(limit - 0.1, limit - 0.06, field + (luck - 0.5) * 0.2);
			col = mix(col, col * vec3(0.72, 0.6, 0.55) * mix(0.75, 1.1, n2.a), skin);
			h -= skin * (0.004 + 0.004 * n2.r);
			spall = gone;
			// The hole: old bedding mortar in the shade of the course above.
			inside = vec3(0.04, 0.032, 0.027) * mix(0.55, 1.5, n2.r);
			vec2 over = vec2(uv.x, centre.y + m.y);
			float over_off = 0.5 - off;
			vec2 over_id = vec2(floor(uv.x / m.x + over_off), row + 1.0);
			over.x = (over_id.x + 0.5 - over_off) * m.x;
			float over_gone = step(limit + 0.02 + hash12(over_id * 2.3 + v_hash * 5.0) * 0.16, break_field(over, rel + (over - uv) / half_face, v_hash, 1.0));
			shadow = (1.0 - over_gone) * (1.0 - smoothstep(0.015, 0.045, (1.0 - f.y) * m.y));
			deep = 0.03;
			h *= 1.0 - spall;
			// Joint crack: the bricks either side belong to different fragments.
			vec2 side = edge.x < edge.y ? vec2(f.x < 0.5 ? -m.x : m.x, 0.0) : vec2(f.x < 0.5 ? -m.x * 0.5 : m.x * 0.5, f.y < 0.5 ? -m.y : m.y);
			vec3 here = fragments(centre * 1.5 + v_hash * 40.0);
			vec3 there = fragments((centre + side) * 1.5 + v_hash * 40.0);
			float split = step(0.5, length(here.xy - there.xy)) * (1.0 - smoothstep(0.005, 0.006 + px, min(edge.x, edge.y)));
			crack = max(crack, split * reach * (1.0 - spall));
		} else if (pattern == 2 && !plastered) {
			// Boards snap across the grain and split along it.
			float b = uv.y / module.y;
			float id = floor(b);
			float f = b - id;
			float jitter = (hash12(vec2(id, v_hash * 23.0)) - 0.5) * 0.3;
			vec2 mid = vec2(uv.x, (id + 0.5) * module.y);
			float splinter = textureLod(detail_tex, vec2(uv.x * 0.35, uv.y * 5.0 + id * 0.37), 0.0).r - 0.5;
			float at_board = break_field(mid, vec2(rel.x, rel.y + (mid.y - uv.y) / half_face.y), v_hash, 0.2) + jitter + splinter * 0.08;
			float cut = limit + 0.04;
			spall = smoothstep(cut, cut + 0.012, at_board);
			lip = smoothstep(cut - 0.035, cut - 0.02, at_board) * (1.0 - spall);
			raw = porosity < 0.2 ? col * 0.8 : vec3(0.30, 0.205, 0.12) * mix(0.7, 1.15, n2.a);
			float stud = 1.0 - smoothstep(0.024, 0.027, abs(fract(uv.x / 0.4) - 0.5) * 0.4);
			inside = mix(vec3(0.034, 0.028, 0.024), vec3(0.15, 0.1, 0.06), stud) * mix(0.7, 1.2, n2.r);
			// The board above, where it still hangs, shades the gap.
			vec2 over = mid + vec2(0.0, module.y);
			float over_jitter = (hash12(vec2(id + 1.0, v_hash * 23.0)) - 0.5) * 0.3;
			float over_gone = step(cut, break_field(over, rel + (over - uv) / half_face, v_hash, 0.2) + over_jitter);
			shadow = (1.0 - over_gone) * (1.0 - smoothstep(0.0, 0.05, (1.0 - f) * module.y));
			h *= 1.0 - spall;
			deep = 0.02;
			float line = abs(f - 0.35 - 0.3 * hash12(vec2(id, 7.0)) - (n1.r - 0.5) * 0.25) * module.y;
			crack = max(crack, (1.0 - smoothstep(0.0015, 0.002 + px, line)) * smoothstep(limit - 0.3, limit - 0.15, at_board) * (1.0 - spall));
			halo *= 0.6;
		} else {
			// Render, plasterboard and concrete: a ragged sheet comes away
			// from what is behind it, cracked round about.
			spall = smoothstep(limit, limit + 0.012, field);
			lip = smoothstep(limit - 0.022, limit - 0.012, field) * (1.0 - spall);
			raw = col * mix(0.7, 0.95, n2.a);
			// The edge above and to the left throws a short shadow.
			vec2 up = uv + vec2(-0.012, 0.024);
			shadow = 1.0 - smoothstep(limit, limit + 0.012, break_field(up, rel + (up - uv) / half_face, v_hash, 1.0));
			deep = 0.014;
			bool on_brick = substrate == 1 || (plastered && pattern == 1);
			bool on_studs = !on_brick && (substrate == 2 || (plastered && pattern == 4));
			if (on_brick) {
				vec2 bc = vec2(uv.x / 0.225 + mod(floor(uv.y / 0.075), 2.0) * 0.5, uv.y / 0.075);
				vec2 bf = fract(bc);
				float bm = smoothstep(0.02, 0.07, min(bf.x, 1.0 - bf.x)) * smoothstep(0.05, 0.17, min(bf.y, 1.0 - bf.y));
				inside = mix(vec3(0.19, 0.175, 0.155), vec3(0.25, 0.105, 0.068) * mix(0.65, 1.15, hash12(floor(bc))), bm);
				// Render keyed into the wall leaves smears on the bricks.
				inside = mix(inside, vec3(0.27, 0.25, 0.22), smoothstep(0.56, 0.68, n1.r) * 0.55);
				h -= spall * (1.0 - bm) * 0.006;
				// The thickest losses take bricks with them.
				float hole = step(limit + 0.2 + 0.2 * hash12(floor(bc) + 5.0), field);
				inside *= mix(1.0, 0.3, hole * bm);
			} else if (on_studs) {
				float stud = 1.0 - smoothstep(0.024, 0.027, abs(fract(uv.x / 0.4) - 0.5) * 0.4);
				inside = mix(vec3(0.04, 0.033, 0.028), vec3(0.17, 0.115, 0.07), stud) * mix(0.7, 1.2, n2.r);
			} else if (substrate == 3) {
				float grain = texture(detail_tex, vec2(uv.x * 0.35, uv.y * 7.0) + v_hash).r;
				inside = vec3(0.24, 0.16, 0.092) * mix(0.5, 1.25, grain);
				deep = 0.004;
			} else {
				// The material's own core: stones in a darker matrix.
				vec4 agg = texture(detail_tex, uv * 1.9 + v_hash);
				float stone = smoothstep(0.32, 0.18, agg.g);
				inside = base_color * mix(0.42, mix(0.42, 0.74, agg.r), stone) * vec3(1.04, 1.0, 0.93);
				h += spall * stone * 0.004;
				if (pattern == 6) {
					// Reinforcement shows, rusted, where the loss is deepest.
					vec2 bar = abs(fract(uv / vec2(0.2, 0.3) + v_hash) - 0.5) * vec2(0.2, 0.3);
					float steel = 1.0 - smoothstep(0.006, 0.007 + px, min(bar.x, bar.y));
					steel *= smoothstep(limit + 0.07, limit + 0.1, field);
					inside = mix(inside, vec3(0.16, 0.07, 0.038) * mix(0.6, 1.2, n2.a), steel);
				}
			}
			vec3 frag = fragments((uv + wob * 0.16) * 2.1 + v_hash * 40.0);
			float width = 0.0012 + 0.003 * reach * dmg;
			float line = frag.z / 2.1;
			float seen = clamp(width * 2.5 / px, 0.25, 1.0);
			crack = max(crack, (1.0 - smoothstep(width, width + px, line)) * seen * reach * (1.0 - spall));
		}
		col *= 1.0 - halo * (0.12 + 0.16 * n1.g);
		col = mix(col, raw, lip * 0.8);
		col = mix(col, inside * mix(1.0, 0.42, shadow), spall);
		h -= spall * deep;
		rough = mix(rough, 1.0, max(spall, halo * 0.5));
		spec = mix(spec, 0.2, spall);
		cavity = spall * clamp(deep * 25.0, 0.0, 0.7);
	}
	col *= 1.0 - crack * 0.75;
	h -= crack * 0.006;

	// Moss: damp, shaded (north-facing, -Z), near the bottom or on up-facing ledges.
	float shade = clamp(-wn.z * 0.6 + 0.4, 0.0, 1.0);
	float damp = clamp(ur_humidity * 0.6 + ur_wetness * 0.4, 0.0, 1.0);
	float near_bottom = 1.0 - smoothstep(0.0, 1.2, bottom);
	float ledge = smoothstep(0.6, 0.9, wn.y);
	// Damp increases susceptibility. Colonies follow patches and runoff so a
	// change in slope or eave height does not produce a continuous green band.
	float patches = n1.r * 0.55 + n2.r * 0.18 + streak_n.r * 0.16 + stains * 0.14;
	float moss_m = smoothstep(0.87, 1.08, patches + shade * 0.17 + damp * 0.17 + near_bottom * 0.22 + ledge * 0.16);
	moss_m *= moss_affinity * (0.18 + 0.36 * v_hash + 1.1 * wear) * outdoor * step(0.875, part);
	vec3 moss = vec3(0.047, 0.07, 0.021) * mix(0.7, 1.2, n2.a);
	col = mix(col, moss, clamp(moss_m, 0.0, 1.0));
	rough = mix(rough, 0.95, moss_m);
	h += moss_m * 0.002 * n2.a;

	// Wetness: porous materials darken, everything gets glossier (not indoors,
	// not under a roof).
	float exposed = outdoor * (1.0 - ur_sheltered(v_wpos + wn * 0.05));
	float wet = clamp(ur_wetness, 0.0, 1.0) * (0.4 + 0.6 * clamp(wn.y + vertical * 0.7, 0.0, 1.0)) * exposed;
	col *= mix(1.0, 0.55, wet * porosity);
	rough = mix(rough, mix(0.12, 0.35, porosity), wet);

	// Snow on up-facing surfaces (roofs, ledges).
	float snow = smoothstep(0.55, 0.85, wn.y) * clamp(ur_snow_cover * 1.6 - n1.r * 0.3, 0.0, 1.0) * exposed;
	col = mix(col, vec3(0.86, 0.88, 0.92), snow);
	rough = mix(rough, 0.6, snow);
	h *= 1.0 - snow;

	// Surface-gradient bump mapping (view space).
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhdx = dFdx(h);
	float dhdy = dFdy(h);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhdx * r1 + dhdy * r2);
	float fade = 1.0 - smoothstep(30.0, 80.0, length(VERTEX));
	NORMAL = normalize(abs(det) * NORMAL - grad * bump_strength * 1.0 * fade);

	ALBEDO = col * ur_cloud_shadow(v_wpos, CAMERA_POSITION_WORLD);
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	METALLIC = metal * (1.0 - moss_m) * (1.0 - snow);
	SPECULAR = spec;
	AO = 1.0 - (grime * 0.3 + crack * 0.4 + cavity);
}
