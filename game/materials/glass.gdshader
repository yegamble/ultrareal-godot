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
// From inside: clear glass.
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float ur_wetness;
global uniform float ur_rain;
global uniform float ur_daylight;
global uniform vec3 ur_origin;

uniform vec3 tint : source_color = vec3(0.55, 0.62, 0.6);
uniform float min_alpha = 0.12;
uniform float dirt = 0.12;
// Distance (m) over which the fake room replaces the real interior (the
// real one is rendered up to BuildingSystem.interior_range = 70 m).
uniform float fake_room_near = 28.0;
uniform float fake_room_far = 55.0;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;

varying vec3 v_wpos;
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
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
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

	float dm = smoothstep(0.4, 0.9, texture(detail_tex, v_wpos.xy * 0.4 + v_wpos.zx * 0.3).r) * dirt;
	float riv = smoothstep(0.7, 0.9, texture(detail_tex, vec2(v_wpos.x * 3.0 + v_wpos.z * 3.0, v_wpos.y * 0.3 + TIME * 0.3)).g) * ur_rain;
	// cracks (damaged panes): ridged noise lines radiating from a point
	vec2 cp = p.xy - (vec2(v_hash, fract(v_hash * 7.1)) - 0.5) * v_size.xy * 0.6;
	float ang = atan(cp.y, cp.x);
	float radial = smoothstep(0.92, 0.99, texture(detail_tex, vec2(ang * 0.8, length(cp) * 0.05)).b);
	float ring = smoothstep(0.93, 0.99, texture(detail_tex, cp * 0.6 + v_hash).b);
	float crack = clamp((radial + ring * 0.6) * smoothstep(0.05, 0.4, dmg), 0.0, 1.0);

	vec3 col = tint * 0.06;
	float alpha = min_alpha;
	vec3 emit = vec3(0.0);
	if (outside) {
		float fake = smoothstep(fake_room_near, fake_room_far, dist);
		// curtains drawn to the sides (per window colour), visible from out
		vec2 uvp = p.xy / v_size.xy + 0.5;
		float cw = 0.1 + 0.12 * fract(v_hash * 3.3);
		float curtain = (1.0 - smoothstep(cw - 0.02, cw, uvp.x)) + smoothstep(1.0 - cw, 1.0 - cw + 0.02, uvp.x);
		curtain *= step(0.35, fract(v_hash * 11.7));
		vec3 ccol = mix(vec3(0.55, 0.5, 0.42), vec3(0.3, 0.12, 0.08), step(0.7, fract(v_hash * 17.1))) * (0.85 + 0.15 * sin(p.x * 60.0));
		// A few residents have lowered a blind behind the glass. Project
		// onto the plane 55 mm inside the sash to get parallax on approach.
		vec2 blind_p = p.xy + d.xy * ((-0.055 - p.z) / min(-0.001, d.z));
		float drop = v_size.y * (0.25 + 0.46 * fract(v_hash * 8.27));
		float down = v_size.y * 0.5 - blind_p.y;
		float band = down / 0.041;
		float slat = mix(fract(band), 0.5, smoothstep(0.2, 0.9, fwidth(band)));
		float blind = step(0.64, fract(v_hash * 11.7)) * step(abs(blind_p.x), v_size.x * 0.5);
		blind *= step(0.0, down) * (1.0 - smoothstep(drop - 0.01, drop, down));
		vec3 fabric = mix(vec3(0.37, 0.33, 0.26), vec3(0.58, 0.62, 0.63), fract(v_hash * 3.9));
		ccol = mix(ccol, fabric * (0.58 + slat * 0.57), blind);
		curtain = max(curtain, 0.96 * blind);
		float depth;
		vec3 room = fake_room(p, d, lamp, day, depth);
		room = mix(room, ccol * (vec3(1.0, 0.72, 0.42) * lamp * 1.2 + vec3(0.6, 0.65, 0.7) * day * 0.25), curtain);
		// Behind the pane: fake room far away; near, the real interior shows
		// through (only a lamp-lit glow is added so lit windows read as lit).
		float glow_near = lamp * (0.3 + 0.7 * smoothstep(-v_size.y * 0.5, v_size.y * 0.5, p.y)) * 0.32;
		vec3 near_col = vec3(1.0, 0.7, 0.4) * glow_near + ccol * curtain * (0.15 * day + 0.6 * lamp);
		// Interiors are much darker than daylight outside: the pane passes
		// only part of them (reflections dominate, as on real windows).
		float near_a = max(max(curtain * 0.9, lamp * 0.3), 0.5 * day);
		vec3 behind = mix(near_col, room, fake);
		float behind_a = mix(near_a, 1.0, fake);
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
