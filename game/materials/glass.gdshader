// Window glass. Panes are unit boxes scaled per instance in their canonical
// frame (BuildingSystem: local +Z points out of the building), so the shader
// knows inside from outside.
//
// From outside: Schlick fresnel reflection of the sky / environment
// (premultiplied blending keeps the specular reflection while the pane stays
// see-through), a slight green-grey tint, dirt and rain rivulets, curtains at
// the sides, occasional slatted blinds, and - beyond the range where
// real interiors are streamed - a
// fake room behind the glass (interior mapping: back wall, side walls, floor,
// ceiling, a furniture silhouette) instead of a see-through hole.
// At night (ur_daylight low) a window with light (INSTANCE_CUSTOM.y, set from
// occupancy) glows warm: the fake room is lit from its ceiling and the pane
// emits a warm gradient also close up. INSTANCE_CUSTOM.x = damage (cracks).
// INSTANCE_CUSTOM.w selects domestic drapes (1), rental roller shades (2),
// empty (3), boarded / dirty (4), shopfront (5) or office blinds (6).
// From inside: clear glass.
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float ur_wetness;
global uniform float ur_rain;
global uniform float ur_daylight;
global uniform vec3 ur_origin;

uniform vec3 tint : source_color = vec3(0.55, 0.62, 0.6);
uniform float min_alpha = 0.12;
uniform float dirt = 0.032;
const float FABRIC_DEPTH = 0.12;
// Distance (m) over which the fake room replaces the real interior (the
// real one is rendered up to BuildingSystem.interior_range = 70 m).
uniform float fake_room_near = 28.0;
uniform float fake_room_far = 55.0;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;

varying vec3 v_lp;      // fragment position in the pane frame (m)
varying vec3 v_cam;     // camera position in the pane frame (m)
varying vec3 v_size;    // pane extents (m)
varying vec4 v_custom;
varying float v_hash;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_size = sc;
	v_lp = VERTEX * sc;
	// camera in the pane's metric frame (rotation + translation only)
	mat3 rot = mat3(MODEL_MATRIX[0].xyz / sc.x, MODEL_MATRIX[1].xyz / sc.y, MODEL_MATRIX[2].xyz / sc.z);
	v_cam = transpose(rot) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
	v_custom = INSTANCE_CUSTOM;
	v_hash = hash13(floor(MODEL_MATRIX[3].xyz + ur_origin + 0.5));
}

// Fake room behind a pane: returns colour (lit by [param lamp] and daylight).
vec3 fake_room(vec3 p, vec3 d, float lamp, float day, out float depth) {
	vec2 half_w = vec2(max(v_size.x * 0.5 + 0.9, 1.4), 0.0);
	float floor_y = -v_size.y * 0.5 - 0.85;
	float ceil_y = v_size.y * 0.5 + 0.35;
	float room_d = 3.2 + v_hash * 1.5;
	// ray p + t d, d.z < 0 (into the room)
	float tz = (-room_d - p.z) / d.z;
	float tx = d.x > 0.0 ? (half_w.x - p.x) / d.x : (-half_w.x - p.x) / d.x;
	float ty = d.y > 0.0 ? (ceil_y - p.y) / d.y : (floor_y - p.y) / d.y;
	float t = min(tz, min(tx, ty));
	vec3 h = p + d * t;
	depth = -h.z / room_d;
	vec3 wall = mix(vec3(0.62, 0.58, 0.5), vec3(0.5, 0.55, 0.58), step(0.6, fract(v_hash * 5.3)));
	vec3 c;
	if (t == ty && d.y < 0.0) {
		vec3 wood = vec3(0.32, 0.21, 0.12) * mix(0.8, 1.1, texture(detail_tex, h.xz * vec2(0.15, 2.0)).r);
		c = wood;
	} else if (t == ty) {
		c = vec3(0.75);
	} else if (t == tx) {
		c = wall * 0.85;
	} else if (v_custom.w > 2.5) {
		c = wall;
	} else {
		c = wall;
		// a picture frame and a dark furniture silhouette against the back wall
		vec2 q = vec2(h.x, h.y - floor_y);
		float sofa = step(abs(q.x - (v_hash - 0.5) * 1.2), 0.9) * step(q.y, 0.8);
		float pic = step(abs(q.x + 0.4 - v_hash), 0.3) * step(abs(q.y - 1.6), 0.22);
		c = mix(c, vec3(0.16, 0.13, 0.12) * mix(0.6, 1.4, v_hash), sofa);
		c = mix(c, vec3(0.3, 0.25, 0.2), pic * 0.8);
	}
	// lamp under the ceiling in the room centre; daylight from the window side
	vec3 lp = vec3(0.0, ceil_y - 0.4, -room_d * 0.5);
	float fall = 1.0 / (1.0 + dot(h - lp, h - lp) * 0.35);
	vec3 lamp_col = vec3(1.0, 0.72, 0.42) * lamp * fall * 1.6;
	vec3 day_col = vec3(0.6, 0.65, 0.7) * day * (0.12 + 0.18 * (1.0 - depth));
	return c * (lamp_col + day_col);
}

void fragment() {
	vec3 p = v_lp;
	vec3 d = normalize(p - v_cam);
	bool outside = v_cam.z > p.z;
	float dist = length(VERTEX);
	float cos_t = clamp(dot(normalize(-VERTEX), NORMAL), 0.0, 1.0);
	float fres = 0.04 + 0.96 * pow(1.0 - cos_t, 5.0);
	float dmg = clamp(v_custom.x, 0.0, 1.0);
	float night = 1.0 - smoothstep(0.08, 0.3, ur_daylight);
	float lamp = clamp(v_custom.y, 0.0, 1.0) * night;
	float day = clamp(ur_daylight, 0.0, 1.0);

	// Project directly onto the pane. Water and dirt drain vertically,
	// regardless of the building orientation.
	float soil = texture(detail_tex, p.xy * vec2(1.3, 0.36) + v_hash * 7.3).r;
	float abandoned = step(3.5, v_custom.w) * step(v_custom.w, 4.5);
	float dm = smoothstep(0.38, 0.9, soil) * (dirt + 0.35 * abandoned) + 0.15 * abandoned;
	float riv = smoothstep(0.7, 0.9, texture(detail_tex, p.xy * vec2(3.0, 0.3) + vec2(v_hash, TIME * 0.3)).g) * ur_rain;
	float crack = 0.0;
	if (dmg > 0.05) {
		// Ridged noise lines radiating from a point on a damaged pane.
		vec2 cp = p.xy - (vec2(v_hash, fract(v_hash * 7.1)) - 0.5) * v_size.xy * 0.6;
		float ang = atan(cp.y, cp.x);
		float radial = smoothstep(0.92, 0.99, texture(detail_tex, vec2(ang * 0.8, length(cp) * 0.05)).b);
		float ring = smoothstep(0.93, 0.99, texture(detail_tex, cp * 0.6 + v_hash).b);
		crack = clamp((radial + ring * 0.6) * smoothstep(0.05, 0.4, dmg), 0.0, 1.0);
	}

	vec3 col = tint * 0.06;
	float alpha = min_alpha;
	vec3 emit = vec3(0.0);
	if (outside) {
		float fake = smoothstep(fake_room_near, fake_room_far, dist);
		// Domestic slats sit inside the sash, fabric hangs beyond it.
		// Project both behind the jambs and filter folds below a pixel.
		float style = v_custom.w;
		bool slats = style < 1.5 && v_hash >= 0.68 && v_hash < 0.86;
		float depth_m = slats ? 0.055 : FABRIC_DEPTH;
		vec2 cloth = p.xy + d.xy * (depth_m / max(-d.z, 0.2));
		vec2 uvp = cloth / v_size.xy + 0.5;
		vec2 footprint = fwidth(cloth);
		float curtain = 0.0;
		vec3 ccol = vec3(0.64, 0.59, 0.48);
		float lining = 1.0;
		if (style < 1.5 && v_hash < 0.68) {
			// Thin cotton and heavier linings return different amounts of
			// daylight. Use a separate phase from the opening and dye.
			lining = mix(0.36, 1.0, smoothstep(0.14, 0.86, fract(v_hash * 47.3)));
			float opened = fract(v_hash * 9.1);
			float gap = opened * opened * 0.40;
			float center = 0.5 + (fract(v_hash * 19.7) - 0.5) * 0.15;
			// Partly drawn panels gather below mid-height. Keep shut pairs
			// together and limit the pull where little fabric remains.
			float y = clamp(uvp.y, 0.0, 1.0);
			float gather = smoothstep(0.08, 0.48, opened) * (0.42 - gap);
			float x = uvp.x - center;
			float side = sign(x);
			float tie = y - 0.36 - side * (fract(v_hash * 31.4) - 0.5) * 0.055;
			float strength = fract(v_hash * 23.7);
			float pull = gather * (0.10 + 0.20 * strength + side * 0.035)
				* (1.0 - smoothstep(0.0, 0.63, abs(tie)));
			float band = (1.0 - smoothstep(0.014, 0.022, abs(tie) * v_size.y))
				* smoothstep(0.04, 0.09, pull);
			pull += 0.012 * band;
			float edge = abs(x) - gap - pull;
			float aa = max(0.004, footprint.x * 0.65) / v_size.x;
			curtain = smoothstep(-aa, aa, edge);
			ccol = mix(ccol, vec3(0.32, 0.38, 0.41), step(0.65, fract(v_hash * 17.1)));
			// Pull the pleats with the free edge, fading to the fixed jamb.
			float pleat = cloth.x - side * pull * v_size.x * (1.0 - smoothstep(0.0, 0.36, edge));
			float folds = sin(pleat * 63.0 + 1.1 * sin(pleat * 18.0));
			float resolved = 1.0 - smoothstep(0.021, 0.055, max(footprint.x, footprint.y));
			float hem = 1.0 - smoothstep(0.012, 0.023, edge * v_size.x);
			ccol *= 0.79 + resolved * (0.23 * folds - 0.19 * hem - 0.26 * band);
			ccol *= 1.0 - 0.36 * smoothstep(0.77, 1.0, y);
		} else if (slats || (style >= 1.5 && style < 3.5) || style > 5.5) {
			// Standard roller shades, or 38 mm slats in offices. Vacancies
			// have the blinds down to the sill. Shop windows stay open.
			float lift = fract(v_hash * 11.7);
			if (style > 2.5 && style < 3.5) {
				lift *= 0.08;
			}
			curtain = smoothstep(lift - 0.005, lift + 0.005, uvp.y);
			ccol = vec3(0.67, 0.68, 0.63);
			if (style > 5.5 || slats) {
				float spacing = slats ? 0.041 : 0.038;
				float blade = fract((cloth.y - lift * v_size.y) / spacing);
				ccol = mix(vec3(0.37, 0.33, 0.26), vec3(0.58, 0.62, 0.63), fract(v_hash * 3.9));
				float resolved = 1.0 - smoothstep(0.009, 0.025, footprint.y);
				ccol *= mix(0.72, 0.53 + 0.4 * blade, resolved);
				curtain *= mix(0.83, smoothstep(0.04, 0.23, blade), resolved);
			}
		}
		vec3 room = vec3(0.0);
		if (fake > 0.0) {
			float depth;
			room = fake_room(p, d, lamp, day, depth);
		}
		// Behind the pane: fake room far away; near, the real interior shows
		// through (only a lamp-lit glow is added so lit windows read as lit).
		float glow_near = lamp * (0.3 + 0.7 * smoothstep(-v_size.y * 0.5, v_size.y * 0.5, p.y)) * 0.32;
		vec3 near_col = vec3(1.0, 0.7, 0.4) * glow_near;
		// Interiors are much darker than daylight outside: the pane passes
		// only part of them (reflections dominate, as on real windows).
		float near_a = max(lamp * 0.3, 0.5 * day);
		vec3 behind = mix(near_col, room, fake);
		float behind_a = mix(near_a, 1.0, fake);
		// Approximate diffuse daylight through the opening as two crossed
		// strips. An edge at signed distance x admits half the sky plus
		// half the sine of its angle from the fabric normal. Evaluate in
		// cloth space so the shadow stays on the pleats as the view moves.
		float cloth_day = day * lining;
		if (curtain > 0.0 && day > 0.0) {
			vec4 edges = v_size.xyxy * 0.5 + vec4(cloth, -cloth);
			vec4 projected = edges * inversesqrt(edges * edges + depth_m * depth_m);
			vec2 visible = 0.5 * (projected.xy + projected.zw);
			cloth_day *= mix(0.10, 1.0, visible.x * visible.y);
		}
		vec3 fabric = ccol * (vec3(1.0, 0.72, 0.42) * lamp * 0.75 + vec3(0.58, 0.65, 0.7) * cloth_day * 0.37);
		behind = mix(behind, fabric, curtain);
		behind_a = mix(behind_a, 1.0, curtain * 0.93);
		// premultiplied: transmitted / room light is emission, reflections come
		// from the specular term of the dark albedo below
		emit = behind * (1.0 - fres) * (1.0 - dm * 0.5);
		alpha = clamp(max(behind_a, min_alpha + fres * 0.9 + dm * 0.4 + riv * 0.1), 0.0, 1.0);
		col = mix(tint * 0.04, vec3(0.3, 0.29, 0.27), dm) * alpha;
	} else {
		alpha = clamp(min_alpha * 0.6 + fres * 0.5 + dm * 0.3, 0.0, 1.0);
		col = mix(tint * 0.05, vec3(0.3, 0.29, 0.27), dm) * alpha;
	}
	col = mix(col, vec3(0.75), crack * 0.8);
	alpha = max(alpha, crack * 0.85);
	ALBEDO = col;
	EMISSION = emit * (1.0 - crack);
	ROUGHNESS = mix(0.02, 0.35, dm) + riv * 0.1 + crack * 0.4;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	ALPHA = alpha;
}
