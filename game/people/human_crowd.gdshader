// Mid-tier people: one MultiMesh per body template (adult male / female,
// child, toddler). Limbs are animated in the vertex shader from four leg
// angles per instance (two-segment skinning about template joint pivots);
// arms swing opposite to the legs. Per-instance data:
//   COLOR  = (top rgb565 | flags << 16, bottom rgb565 | skin << 16,
//             hair rgb565 | shoe << 16, arm flexion bias (rad))
//            flags: 1 long sleeves, 2 long trousers, 4..8 hair class
//            (0 short cap, 1 long, 2 ponytail, 3 bald), 16 outdoors
//   CUSTOM = (left thigh angle, left knee flexion, right thigh, right knee) rad
// The template mesh carries CUSTOM1 = (segment a, segment b, weight b).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://people/human_common.gdshaderinc"

uniform vec3 hip_l;
uniform vec3 knee_l;
uniform vec3 ankle_l;
uniform vec3 shoulder_l;
uniform vec3 elbow_l;
uniform vec3 head_c;
uniform float collar = 0.82;
uniform float waist = 0.58;

varying vec4 v_c0;
varying flat float v_part;
varying flat vec3 v_top;
varying flat vec3 v_bottom;
varying flat vec3 v_skin;
varying flat vec3 v_hair;
varying flat vec3 v_shoe;
varying flat vec2 v_cloth;
varying flat float v_outdoors;

vec3 rotx(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
}

// sRGB -> linear (the near shader's source_color uniforms are linearized by Godot).
vec3 lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 rgb565(uint v) {
	return lin(vec3(float((v >> 11u) & 31u) / 31.0, float((v >> 5u) & 63u) / 63.0, float(v & 31u) / 31.0));
}

void seg_xf(int id, vec3 p, vec3 n, vec4 ang, float arm, out vec3 po, out vec3 no) {
	po = p;
	no = n;
	if (id == 0) {
		return;
	}
	if (id <= 6) {
		bool left = id <= 3;
		vec3 m = left ? vec3(1.0) : vec3(-1.0, 1.0, 1.0);
		vec3 H = hip_l * m;
		vec3 K = knee_l * m;
		vec3 A = ankle_l * m;
		float hip = left ? ang.x : ang.z;
		float knee = left ? ang.y : ang.w;
		int k = left ? id : id - 3;
		vec3 k1 = rotx(K - H, -hip) + H;
		if (k == 1) {
			po = rotx(p - H, -hip) + H;
			no = rotx(n, -hip);
		} else if (k == 2) {
			po = rotx(p - K, -(hip - knee)) + k1;
			no = rotx(n, -(hip - knee));
		} else {
			vec3 a1 = rotx(A - K, -(hip - knee)) + k1;
			po = p - A + a1;
		}
		return;
	}
	bool left = id <= 8;
	vec3 m = left ? vec3(1.0) : vec3(-1.0, 1.0, 1.0);
	vec3 S = shoulder_l * m;
	vec3 EL = elbow_l * m;
	float sw = 0.5 * (left ? (ang.z - ang.x) : (ang.x - ang.z));
	float sh = arm + sw;
	float el = 0.2 + 0.35 * max(sh, 0.0) + arm * 1.1;
	if (id == 7 || id == 9) {
		po = rotx(p - S, -sh) + S;
		no = rotx(n, -sh);
	} else {
		vec3 e1 = rotx(EL - S, -sh) + S;
		po = rotx(p - EL, -(sh + el)) + e1;
		no = rotx(n, -(sh + el));
	}
}

void vertex() {
	v_c0 = CUSTOM0;
	v_part = CUSTOM0.x;
	uint c0 = uint(COLOR.r + 0.5);
	uint c1 = uint(COLOR.g + 0.5);
	uint c2 = uint(COLOR.b + 0.5);
	uint flags = c0 >> 16u;
	v_top = rgb565(c0 & 65535u);
	v_bottom = rgb565(c1 & 65535u);
	v_skin = lin(hh_skin_tone(float(c1 >> 16u) / 255.0));
	v_hair = rgb565(c2 & 65535u);
	uint shoe = c2 >> 16u;
	v_shoe = lin(shoe == 0u ? vec3(0.06, 0.055, 0.05) : (shoe == 1u ? vec3(0.16, 0.1, 0.06) : (shoe == 2u ? vec3(0.8, 0.8, 0.78) : vec3(0.22, 0.22, 0.24))));
	v_cloth = vec2((flags & 1u) != 0u ? 1.0 : 0.42, (flags & 2u) != 0u ? 1.0 : 0.45);
	v_outdoors = (flags & 16u) != 0u ? 1.0 : 0.0;
	uint hair_cls = (flags >> 2u) & 3u;
	vec4 ang = INSTANCE_CUSTOM;
	float arm = COLOR.a;
	int sa = int(CUSTOM1.x + 0.5);
	int sb = int(CUSTOM1.y + 0.5);
	vec3 pa;
	vec3 na;
	vec3 pb;
	vec3 nb;
	seg_xf(sa, VERTEX, NORMAL, ang, arm, pa, na);
	seg_xf(sb, VERTEX, NORMAL, ang, arm, pb, nb);
	VERTEX = mix(pa, pb, CUSTOM1.z);
	NORMAL = normalize(mix(na, nb, CUSTOM1.z));
	// Hair parts not worn by this instance collapse into the head.
	float part = CUSTOM0.x;
	bool drop = (part > 5.5 && part < 6.5 && hair_cls != 1u) || (part > 9.5 && hair_cls != 2u) || (part > 4.5 && part < 5.5 && hair_cls == 3u);
	if (drop) {
		VERTEX = head_c;
	}
}

void fragment() {
	HumanLook L;
	L.skin = v_skin;
	L.hair = v_hair;
	L.top = v_top;
	L.bottom = v_bottom;
	L.shoe = v_shoe;
	L.lip = mix(v_skin, lin(vec3(0.55, 0.22, 0.22)), 0.35);
	L.iris = vec3(0.15, 0.1, 0.06);
	L.frame = vec3(0.05);
	L.sleeve = v_cloth.x;
	L.hem = v_cloth.y;
	L.collar = collar;
	L.waist = waist;
	L.stubble = 0.0;
	L.outdoors = v_outdoors;
	L.detail = 0.0;
	vec3 alb;
	float rough;
	float spec;
	float sss;
	float occl;
	float a;
	hh_shade(v_part, v_c0.y, v_c0.z, v_c0.w, UV, L, alb, rough, spec, sss, occl, a);
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = occl;
	AO_LIGHT_AFFECT = 0.3;
}
