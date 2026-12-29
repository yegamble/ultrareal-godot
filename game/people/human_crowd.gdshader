// Mid-tier people: one MultiMesh per body template (adult male / female,
// child, toddler). Limbs are animated in the vertex shader from four leg
// words per instance (two-segment skinning about template joint pivots);
// arms swing opposite to the legs. Per-instance data:
//   COLOR  = (top rgb565 | flags << 16, bottom rgb565 | skin << 16 | facial hair << 24 | parting << 27 | stoop << 28,
//             hair rgb565 | shoe << 16 | top << 18 | bag << 21 | glasses << 23 | mouth << 24 | bias << 27 | brow << 29,
//             four 6-bit arm angles, plus four jaw bits for negative alpha).
//             Negative blue marks a light brass frame.
//             Green and blue each store 30 bits in the mantissa and low exponent bits.
//             Negative green marks oval frames.
//             Curls, the alternate long part and the longer ponytail subtract 2^24 from red.
//            flags: 1 long sleeves, 2 long trousers, 4..8 hair class
//            (0 short cap, 1 long, 2 ponytail, 3 bald), 16 outdoors, upper 3 bits signed eye shift
//   CUSTOM = (left thigh + 8 * foot pitch step, left knee + 4 * signed yaw step,
//             right thigh + 8 * foot pitch step, right knee + 4 * signed load) rad
// The template mesh carries CUSTOM1 = (segment a, segment b, weight b, receding hair coverage).
// The rigid cap stores curl offsets in metres. Both segment IDs still round to zero.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://people/human_common.gdshaderinc"

uniform vec3 hip_l;
uniform vec3 knee_l;
uniform vec3 ankle_l;
uniform vec3 shoulder_l;
uniform vec3 elbow_l;
uniform vec3 head_c;
uniform vec3 jaw_pivot;
uniform vec3 head_hinge;
uniform vec3 posture;
uniform float neck_base = 0.84;
uniform float waist = 0.58;

varying vec4 v_c0;
varying flat float v_part;
varying flat uint v_face; // signed gaze (3 bits), mouth (3), lateral bias (2), brow (1), jaw (4), vertical gaze (2)
varying flat float v_glasses;
varying flat vec3 v_top;
varying flat vec3 v_bottom;
varying flat vec4 v_skin; // linear skin colour and facial hair
varying flat vec3 v_hair;
varying flat vec3 v_shoe;
varying flat vec4 v_cloth;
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

void seg_xf(int id, vec3 p, vec3 n, vec4 ang, vec4 arms, out vec3 po, out vec3 no) {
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
		float pitch_step = floor(hip * 0.125 + 0.5);
		hip -= 8.0 * pitch_step;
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
			vec3 v = p - A;
			if (pitch_step != 0.0) {
				float pitch = pitch_step * (1.0 / 128.0);
				// The crowd has no separate toe segment. Keep the last
				// two rings level beyond the ball so the tip clears the ground.
				vec3 ball = vec3(0.0, -A.y, 2.2 * A.y);
				if (pitch > 0.0 && v.z > ball.z) {
					v += rotx(ball, pitch) - ball;
				} else {
					v = rotx(v, pitch);
					no = rotx(n, pitch);
				}
			}
			po = v + a1;
		}
		return;
	}
	bool left = id <= 8;
	vec3 m = left ? vec3(1.0) : vec3(-1.0, 1.0, 1.0);
	vec3 S = shoulder_l * m;
	vec3 EL = elbow_l * m;
	float sh = left ? arms.x : arms.z;
	float el = left ? arms.y : arms.w;
	if (id == 7 || id == 9) {
		po = rotx(p - S, -sh) + S;
		no = rotx(n, -sh);
	} else {
		vec3 e1 = rotx(EL - S, -sh) + S;
		po = rotx(p - EL, -(sh + el));
		no = rotx(n, -(sh + el));
		// A folded forearm reaches across the chest, toward a strap.
		if (el > 2.0 && sh < 0.3) {
			float s = 0.66 * m.x;
			mat2 inward = mat2(vec2(0.7513, s), vec2(-s, 0.7513));
			po.xz = inward * po.xz;
			no.xz = inward * no.xz;
		}
		po += e1;
	}
}

void vertex() {
	v_c0 = CUSTOM0;
	v_part = CUSTOM0.x;
	// Exact integers. Adding 0.5 rounds odd shirt and trouser colours up above 2^23.
	bool alternate = COLOR.r < 0.0;
	// Nonzero magnitudes below one carry a signed neck angle and
	// vertical eye lead as well as the full 24-bit shirt word.
	float red = abs(COLOR.r);
	uint tilt = 28u;
	uint c0;
	if (red > 0.0 && red < 1.0) {
		uint payload = floatBitsToUint(red) - 0x02000000u;
		tilt = payload >> 24u;
		c0 = payload & 0xffffffu;
	} else {
		c0 = uint(alternate ? COLOR.r + 16777216.0 : COLOR.r);
	}
	bool oval = COLOR.g < 0.0;
	uint c1 = floatBitsToUint(abs(COLOR.g)) - 0x20000000u;
	uint c2 = floatBitsToUint(abs(COLOR.b)) - 0x20000000u;
	v_face = (c0 >> 21u) | ((c2 >> 24u) << 3u);
	v_glasses = float((c2 >> 23u) & 1u) * sign(COLOR.b) * (oval ? 2.0 : 1.0);
	uint flags = c0 >> 16u;
	v_top = rgb565(c0 & 65535u);
	v_bottom = rgb565(c1 & 65535u);
	// Keep style flat across the join between the jaw and the collar.
	// Zero is clean, 1..5 stubble, 6 trimmed and 7 full.
	float style = float((c1 >> 24u) & 7u);
	v_skin.w = style > 5.0 ? style - 4.0 : (style > 0.0 ? 0.35 + 0.1625 * (style - 1.0) : 0.0);
	v_skin.rgb = lin(hh_skin_tone(float((c1 >> 16u) & 255u) / 255.0));
	v_hair = rgb565(c2 & 65535u);
	uint shoe = (c2 >> 16u) & 3u;
	v_shoe = lin(shoe == 0u ? vec3(0.06, 0.055, 0.05) : (shoe == 1u ? vec3(0.16, 0.1, 0.06) : (shoe == 2u ? vec3(0.8, 0.8, 0.78) : vec3(0.22, 0.22, 0.24))));
	v_cloth.xy = vec2((flags & 1u) != 0u ? 1.0 : 0.42, (flags & 2u) != 0u ? 1.0 : 0.45);
	v_outdoors = (flags & 16u) != 0u ? 1.0 : 0.0;
	v_cloth.zw = vec2(float((c2 >> 18u) & 7u), float((c2 >> 21u) & 3u) * v_outdoors);
	uint hair_cls = (flags >> 2u) & 3u;
	// Reuse the ring at the base of the neck for raised outerwear.
	// Limit the lift to clear the jaw even on the shortest template.
	// Fold the front down into the opening, leaving the shirt underneath.
	if (v_part == 0.0 && CUSTOM0.y > neck_base && CUSTOM0.y < neck_base + 0.009 && v_cloth.z >= 4.0) {
		float hood = v_cloth.z == 5.0 ? 1.0 : 0.0;
		float wing = 1.0 - smoothstep(-0.005, 0.041, UV.y);
		float nape = smoothstep(0.032, 0.077, -UV.y);
		float spread = wing * (0.54 + 0.12 * hood);
		VERTEX.x *= 1.0 + spread;
		VERTEX.z -= nape * shoulder_l.y * (0.013 + 0.010 * hood);
		VERTEX.y += shoulder_l.y * (0.005 - 0.013 * hood) * nape;
		UV.x *= 1.0 + spread;
	}
	// The flat part index already travels in v_part. Reuse its smooth
	// copy for scalp coverage, keeping the collar coordinate intact.
	v_c0.x = hair_cls == 3u ? CUSTOM1.w : 0.0;
	vec4 ang = INSTANCE_CUSTOM;
	float turn_step = floor(ang.y * 0.25);
	ang.y -= 4.0 * turn_step;
	float load_step = floor(ang.w * 0.25);
	ang.w -= 4.0 * load_step;
	// Apply the same lateral shift to the torso, arms and clothing.
	// Weight by rest height so a planted shoe never follows the pelvis.
	float transfer = smoothstep(ankle_l.y * 1.6, hip_l.y, VERTEX.y);
	float shift = load_step * (0.019 / 31.0) * hip_l.y * transfer;
	// HumanPose._pack_arms: left shoulder, elbow, right shoulder, elbow.
	uint word = COLOR.a < 0.0 ? floatBitsToUint(-COLOR.a) - 0x4b000000u : uint(COLOR.a);
	uint jaw = word >> 24u;
	v_face |= (jaw << 9u) | ((tilt % 3u) << 13u);
	uvec4 bits = uvec4(word) >> uvec4(0u, 6u, 12u, 18u);
	vec4 arms = vec4(bits & uvec4(63u)) / 24.0 - vec4(1.0, 0.0, 1.0, 0.0);
	int sa = int(CUSTOM1.x + 0.5);
	int sb = int(CUSTOM1.y + 0.5);
	vec3 pa;
	vec3 na;
	seg_xf(sa, VERTEX, NORMAL, ang, arms, pa, na);
	// Most vertices, including the entire shoe, follow a single segment.
	if (sa != sb && CUSTOM1.z > 0.0) {
		vec3 pb;
		vec3 nb;
		seg_xf(sb, VERTEX, NORMAL, ang, arms, pb, nb);
		pa = mix(pa, pb, CUSTOM1.z);
		na = mix(na, nb, CUSTOM1.z);
	}
	if (v_part == 5.0) {
		// The two root rings use UV for the fall towards the heavy
		// side of the part. Higher rings store the curl normal tilt.
		bool roots = CUSTOM1.x == 0.0 && CUSTOM1.y != 0.0;
		float arc = abs(CUSTOM0.z - 0.25);
		bool right_part = (c1 & 0x08000000u) != 0u;
		if (roots) {
			vec2 fall = right_part ? UV : -UV;
			// Pull the fringe tight on a tied cut, keeping the part
			// at each temple so both sides retreat above the ears.
			bool held = hair_cls == 2u && arc < 0.15;
			pa.yz += held ? 0.45 * fall : fall;
		}
		bool curly = alternate && hair_cls == 0u;
		if (curly) {
			v_c0.x = 1.0;
			pa += CUSTOM1.xyz;
			if (!roots) {
				na.xz += UV;
			}
		} else if (hair_cls == 2u && CUSTOM1.x == 0.0) {
			// Only the two root rings carry a YZ offset with zero X.
			// Draw the same fringe up and back for a tied cut.
			// Above the ears the roots lie much closer to the scalp.
			vec2 tension = arc < 0.15 ? vec2(0.5, 0.2) : vec2(0.9, 0.58);
			pa.yz -= tension * CUSTOM1.yz;
		}
		// Mirror the sweep about the forehead with the part. The dark
		// curl rolls in the opposite direction to the straight locks.
		// Keep the arc continuous at the temples and the seam at the back.
		if (right_part == (curly && v_hair.b <= 0.11)) {
			v_c0.z = 0.5 - CUSTOM0.z;
		}
		// Straight locks cross the brow before turning into the crown.
		// Anchor their sweep just above the fringe, keeping the nape still.
		if (!curly) {
			v_c0.z += 0.12 * max(CUSTOM0.y - 0.76, 0.0);
		}
		// The two lower rings have zero lateral offset. Thin the
		// pinned tips in front of the ears more than the fringe.
		// The nape and crown fall outside this forward arc.
		bool front = CUSTOM1.x == 0.0 && arc < 0.23;
		UV = vec2(CUSTOM0.z, front ? (roots ? 0.17 : 0.32) : 0.0);
	} else if (v_part == 6.0 && alternate) {
		// Only the loose temple rings have a nonzero offset.
		pa.x += UV.x;
	} else if (v_part == 9.0 && jaw != 0u && UV.y < -0.23 && CUSTOM0.z > 0.0 && CUSTOM0.z <= 0.25) {
		// Match HumanMesh._face_weights on the front of the head. The
		// lowest face ring moves with the chin, the throat stays fixed.
		float height = UV.y + 0.5;
		float side = smoothstep(0.11, 0.27, abs(UV.x));
		float lip = 1.0 - smoothstep(0.172, 0.214, height);
		float cheek = 1.0 - smoothstep(0.05, 0.27, height);
		float weight = mix(lip, cheek, side) * smoothstep(0.0, 0.128, CUSTOM0.z);
		float angle = float(jaw) * (0.081 / 15.0);
		// The hinge rotates at most 0.081 radians in the head's rest frame.
		float c = 1.0 - 0.5 * angle * angle;
		mat2 turn = mat2(vec2(c, angle), vec2(-angle, c));
		vec2 offset = pa.yz - jaw_pivot.yz;
		vec2 travel = weight * (turn * offset - offset);
		pa.yz += travel;
		na.yz = mix(na.yz, turn * na.yz, weight);
		// The sparse row at the mouth sits above the seam on adults and
		// below it on children. Hold the upper lip in head space on both.
		// The hinge is 0.09 head heights below the eye line.
		if (height > 0.15) {
			UV.y += travel.x * (0.09 / (head_c.y - jaw_pivot.y));
		}
	} else if (v_part == 10.0 && hair_cls == 2u) {
		// Fit the free length and clear a raised hood before the head turns.
		pa.y -= alternate ? UV.y : 0.0;
		pa.z -= v_cloth.z == 5.0 ? UV.x : 0.0;
	}
	VERTEX = pa;
	VERTEX.x += shift;
	NORMAL = normalize(na);
	// Turn the face and hair about the neck together. Let the ends of
	// long hair stay closer to the shoulders as the head turns.
	// Small looks stay in the neck. Recruit the shoulders progressively
	// beyond 4.5 degrees, reaching about one fifth of a full glance.
	float follow = sign(turn_step) * max(abs(turn_step) - 5.0, 0.0) / 256.0;
	int pitch_step = int(tilt / 3u) - 9;
	if ((turn_step != 0.0 || pitch_step != 0) && v_part >= 5.0 && v_part <= 10.0) {
		float yaw = turn_step * (1.0 / 64.0);
		float attachment = 1.0;
		if (v_part == 6.0 || v_part == 10.0) {
			attachment = smoothstep(-0.23, -0.055, VERTEX.y - head_c.y);
			yaw = mix(follow, yaw, attachment);
		}
		if (pitch_step != 0) {
			// Pitch about the atlas in the head’s own frame before yaw.
			// Third-order sine keeps tip error below 0.04 mm at 0.3 m.
			float pitch = attachment * float(pitch_step) * (1.0 / 40.0);
			float pc = 1.0 - 0.5 * pitch * pitch;
			float ps = pitch * (1.0 - pitch * pitch / 6.0);
			mat2 nod = mat2(vec2(pc, ps), vec2(-ps, pc));
			VERTEX.yz = head_hinge.yz + nod * (VERTEX.yz - head_hinge.yz);
			NORMAL.yz = nod * NORMAL.yz;
		}
		float c = cos(yaw);
		float s = sin(yaw);
		mat2 turn = mat2(vec2(c, -s), vec2(s, c));
		vec2 pivot = head_c.xz + vec2(shift, 0.0);
		VERTEX.xz = pivot + turn * (VERTEX.xz - pivot);
		NORMAL.xz = turn * NORMAL.xz;
	} else if (follow != 0.0 && (v_part < 1.5 || v_part == 3.0 || v_part > 10.5)) {
		// Twist the shirt and straps together. Arms and hands inherit the
		// shoulder rotation even when the wrists swing below the waist.
		float yaw = follow;
		if (v_part == 0.0 || v_part > 10.5) {
			yaw *= smoothstep(hip_l.y, shoulder_l.y, VERTEX.y);
		}
		// At most 0.102 radians. Small-angle error below 0.1 mm at 0.5 m.
		float c = 1.0 - 0.5 * yaw * yaw;
		mat2 twist = mat2(vec2(c, -yaw), vec2(yaw, c));
		vec2 pivot = vec2(shift, 0.0);
		VERTEX.xz = pivot + twist * (VERTEX.xz - pivot);
		NORMAL.xz = twist * NORMAL.xz;
	}
	// Bend from waist to chin. Arms follow the shoulder even at the
	// bottom of a swing. Translate the turned skull as one piece.
	bool arm = v_part == 1.0 || v_part == 3.0;
	float height = arm ? shoulder_l.y : VERTEX.y;
	float rise = clamp((height - posture.x) * posture.y, 0.0, 1.0);
	float reach = posture.z * (1.0 + 1.30 * float(c1 >> 28u));
	VERTEX.z += reach * rise * rise * (3.0 - 2.0 * rise);
	if (!arm) {
		// Inverse transpose of the local shear on fabric and neck.
		NORMAL.y -= 6.0 * reach * rise * (1.0 - rise) * posture.y * NORMAL.z;
	}

	// Hair parts not worn by this instance collapse into the head.
	float part = CUSTOM0.x;
	bool drop = (part > 5.5 && part < 6.5 && hair_cls != 1u) || (part == 10.0 && hair_cls != 2u) || (part == 11.0 && UV.x != v_cloth.w) || (part > 4.5 && part < 5.5 && hair_cls == 3u);
	if (drop) {
		VERTEX = head_c;
	}
}

// A wire narrower than a pixel covers at most its diameter in pixels.
float wire_coverage(float dist, float radius, float pixel) {
	return clamp(0.5 + (radius - abs(dist)) / pixel, 0.0, min(1.0, 2.0 * radius / pixel));
}

vec2 crowd_glasses(vec2 uv, float around, bool oval) {
	// HumanMesh._glasses, in head heights. The frame stays on the skull
	// as the pupils lead a glance. Measure the signed edge before folding it.
	vec2 q = vec2(abs(uv.x), uv.y);
	// Lift the inside corner and soften the squared lower corners.
	float inset = 1.0 - smoothstep(0.025, 0.130, q.x);
	vec2 d = abs(q - vec2(0.139, 0.010 * inset));
	d -= oval ? vec2(0.026, 0.0) : vec2(0.059, 0.017);
	float edge = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - (oval ? 0.087 : 0.054);
	float pixel = max(fwidth(uv.y), 0.0001);
	float width = max(fwidth(edge), 0.5 * pixel);
	// The pinna uses its own UV chart at around = 0.75.
	if (around > 0.5 || around < -0.045 || pixel >= 0.085 || abs(q.y) > 0.12) {
		return vec2(0.0);
	}
	float hinge = smoothstep(0.17, 0.25, q.x);
	float upper = max(hinge, smoothstep(-0.054, 0.040, q.y));
	float rim = wire_coverage(edge, mix(0.0032, oval ? 0.0055 : 0.0075, upper), width);
	float arch = 0.034 - 6.0 * q.x * q.x;
	float bridge = wire_coverage(q.y - arch, 0.0048, pixel) * (1.0 - smoothstep(0.025, 0.038, q.x));
	float front = max(rim, bridge) * smoothstep(0.055, 0.10, around);
	// Turn the arm back towards the top of the ear.
	float rise = smoothstep(0.0, 0.115, around);
	float arm = wire_coverage(q.y - mix(0.036, 0.017, rise), mix(0.005, 0.008, rise), pixel);
	arm *= smoothstep(0.235, 0.250, q.x) * smoothstep(-0.045, -0.010, around);
	return vec2(max(front, arm) * (1.0 - smoothstep(0.032, 0.085, pixel)), upper);
}

void fragment() {
	HumanLook L;
	L.skin = v_part == 9.0 ? mix(v_skin.rgb, v_hair, v_c0.x) : v_skin.rgb;
	L.hair = v_hair;
	L.top = v_top;
	L.bottom = v_bottom;
	L.shoe = v_shoe;
	L.lip = mix(v_skin.rgb, lin(vec3(0.55, 0.22, 0.22)), 0.35);
	L.iris = vec3(0.15, 0.1, 0.06);
	L.frame = vec3(0.05);
	L.cut = v_cloth.z;
	L.bag = v_cloth.w;
	L.satchel_travel = 0.0;
	L.sleeve = v_cloth.x;
	L.hem = v_cloth.y;
	// Use the resident's garment instead of the template's wardrobe.
	bool raised = L.cut >= 2.0 && L.cut != 3.0;
	L.collar = neck_base + (raised ? 0.007 : -0.005);
	L.waist = waist;
	L.stubble = v_skin.w;
	L.outdoors = v_outdoors;
	L.detail = 0.0;
	L.speech = vec2(0.0);
	L.crowd_eye_y = 0.0;
	L.turn_blink = 0.0;
	L.attention = vec4(0.0);
	if (v_part == 9.0) {
		int eyes = int(v_face & 7u);
		L.attention.x = float(eyes >= 4 ? eyes - 8 : eyes) / 128.0;
		L.attention.y = float((v_face >> 3u) & 7u) * (2.0 / 7.0) - 1.0;
		L.attention.z = float((v_face >> 6u) & 3u) * 0.5 - 0.75;
		L.attention.w = float((v_face >> 8u) & 1u) - 0.5;
		L.speech.x = float((v_face >> 9u) & 15u) * (1.0 / 15.0);
		L.crowd_eye_y = (float(v_face >> 13u) - 1.0) / 128.0;
	}
	vec3 alb;
	float rough;
	float spec;
	float sss;
	float occl;
	float a;
	hh_shade(v_part, v_c0.y, v_c0.z, v_c0.w, UV, L, alb, rough, spec, sss, occl, a);
	// Follow the sweep of the cap, rolling shorter locks back into
	// the curls. Fade before neighbouring bundles alias at a distance.
	if (v_part == 5.0 && v_hair.b <= 0.11) {
		float curl = v_c0.x;
		float h = v_c0.y;
		float u = v_c0.z;
		float root = 1.0 - smoothstep(0.5, 1.0, v_c0.w - UV.y);
		float span = fwidth(u) * 18.0 + fwidth(h) * 4.0;
		float visible = 1.0 - smoothstep(0.26, 0.60, span);
		float light = 0.0;
		if (visible > 0.0) {
			float flow = u * 18.0 + h * (3.5 - 10.0 * curl);
			float bend = hh_noise(vec2(u * 31.0 + h * 2.0, h * (6.0 + 11.0 * curl)) + v_hair.rg) - 0.5;
			float ridge = sin(6.2831853 * (flow + (0.56 + 0.74 * curl) * bend));
			light = visible * mix(0.60, 1.0, smoothstep(0.0, 0.065, v_hair.r)) * (0.67 * bend + (0.16 + 0.12 * curl) * ridge);
		}
		alb *= 1.0 + light - 0.16 * root;
		// Expose scalp between the last fibres. Keep the same coverage
		// and vary density with the resolved locks instead of cutting holes.
		float skin = root * (0.71 - 0.39 * light);
		alb = mix(alb, v_skin.rgb, skin);
		sss = 0.35 * skin;
		// Break up the sheen along the same resolved ridges as the dye.
		rough -= 0.10 * light;
		spec *= (0.84 + 0.76 * light) * (1.0 - root);
	} else if (v_part == 5.0) {
		// Silver roots already expose 34% scalp in hh_shade.
		float root = 1.0 - smoothstep(0.5, 1.0, v_c0.w - UV.y);
		alb = mix(alb, v_skin.rgb, 0.49 * root);
		sss = 0.22 * root;
	} else if (v_part == 6.0) {
		// Both faces of the loose hair share one arc. Keep broader locks
		// through the bend, fading them where a pixel spans a whole lock.
		float arc = v_c0.z;
		float fall = v_c0.y;
		float span = 22.0 * fwidth(arc) + 4.0 * fwidth(fall);
		if (span < 0.98) {
			float visible = 1.0 - smoothstep(0.36, 0.98, span);
			float flow = arc * 22.0 + 0.54 * sin(16.0 * arc + 7.0 * fall);
			float bundle = hh_noise(vec2(flow, 2.9 * fall) + 7.0 * v_hair.rg);
			float ridge = visible * (smoothstep(0.12, 0.88, bundle) - 0.5);
			alb *= 1.0 + 0.91 * ridge;
			rough -= 0.13 * ridge;
			spec *= 1.0 + 0.78 * ridge;
		}
		// The loose lock crosses the cheek. Let skin show through
		// its thinning tips without cutting holes in the curtain.
		if (UV.x != 0.0) {
			float veil = smoothstep(0.29, 0.98, fall);
			alb = mix(alb, v_skin.rgb, 0.44 * veil);
			spec *= 0.86 - 0.48 * veil;
		}
	}
	if (v_part == 9.0 && v_glasses != 0.0) {
		vec2 wire = crowd_glasses(UV, v_c0.z, abs(v_glasses) > 1.5);
		// The frame is flush on the shared mesh. Darken the top rim
		// and hinge where the separate near frame shades the skin.
		vec3 brass = vec3(0.263, 0.214, 0.147) * mix(0.78, 0.33, wire.y);
		vec3 frame = v_glasses < 0.0 ? brass : vec3(0.0039, 0.0035, 0.0031);
		float cover = wire.x * (v_glasses < 0.0 ? 1.0 : 0.90);
		alb = mix(alb, frame, cover);
		rough = mix(rough, 0.36, cover);
		spec = mix(spec, 0.52, cover);
		occl *= 1.0 - 0.18 * cover;
	}
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = occl;
	AO_LIGHT_AFFECT = 0.3;
	// Thin outer ear tissue passes more light than the recessed bowl.
	float through = v_part == 9.0 && v_c0.z > 0.5 ? 0.25 + 0.18 * v_c0.w : 0.25;
	BACKLIGHT = (sss * through) * alb;
}
