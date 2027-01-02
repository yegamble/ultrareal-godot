// Shared surface shading for the procedural humans (near rigs and crowd).
// Parts and coordinates come from HumanMesh (CUSTOM0 = part, coord, around, ao;
// UV = face coordinates on the head). All colours are sRGB albedo.

global uniform float ur_wetness;

float hh_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hh_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hh_hash(i), hh_hash(i + vec2(1.0, 0.0)), u.x), mix(hh_hash(i + vec2(0.0, 1.0)), hh_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Ellipse membership with a soft edge of width e (in normalized units).
float hh_ellipse(vec2 p, vec2 c, vec2 r, float e) {
	vec2 d = (p - c) / r;
	float l = length(d);
	return 1.0 - smoothstep(1.0 - e, 1.0 + e, l);
}

// Skin albedo for protocol tone v (0 light .. 1 dark), matching BodyParams.skin_tone.
vec3 hh_skin_tone(float v) {
	vec3 light = vec3(0.86, 0.68, 0.58);
	vec3 mid = vec3(0.66, 0.46, 0.33);
	vec3 dark = vec3(0.27, 0.17, 0.12);
	return v < 0.55 ? mix(light, mid, v / 0.55) : mix(mid, dark, (v - 0.55) / 0.45);
}

struct HumanLook {
	vec3 skin;
	vec3 hair;
	vec3 top;
	vec3 bottom;
	vec3 shoe;
	vec3 lip;
	vec3 iris;
	vec3 frame;
	float cut;
	float bag;
	float satchel_travel;
	float sleeve;     // fraction of the arm covered
	float hem;        // fraction of the leg covered
	float collar;     // trunk coord (y / H) of the neckline
	float waist;      // trunk coord of the shirt / trouser boundary
	float stubble;    // 0 clean, up to 1 stubble, crowd only 2 trimmed or 3 full beard
	float outdoors;   // 1 = gets wet in rain
	float detail;     // 1 near (full face), 0 crowd
	float turn_blink;
	vec2 speech;      // jaw opening, lip rounding
	float crowd_eye_y;
#ifdef HH_RESTING_FACE
	float eye_up;
	float eye_side;
#endif
	vec4 attention;   // near: gaze, brow, paired. Crowd: horizontal gaze, lip lift, bias, resting brow
};

// The crowd has no separate eye geometry. Only run this on the
// part of the face where the lids and brows are still resolved.
void hh_crowd_eyes(vec2 uv, vec2 q, vec2 socket, float orbit, float detail, float pixel,
		HumanLook L, inout vec3 albedo, inout float occl, inout float spec) {
	// The cheek rises under the lower lid on a smile. Keep the
	// upper lash and iris in place, including during a glance.
	float cheek = smoothstep(0.22, 0.92, L.attention.y) * (0.84 + 0.20 * sign(uv.x) * L.attention.z);
	// The rounded lower lid shares a pixel with the opening at street
	// distance. Carry its lit plane up to the margin as the cheek rises.
	float small = smoothstep(0.008, 0.025, pixel);
	float lower = hh_ellipse(q, vec2(0.147, -0.049 + 0.012 * small + 0.010 * cheek),
			vec2(0.084, 0.017 + 0.007 * small), 0.77);
	float inner = hh_ellipse(q, vec2(0.082, 0.032), vec2(0.046, 0.053), 0.82);
	float lid = orbit * smoothstep(0.018, 0.052, q.y);
	albedo *= 1.0 + detail * ((0.14 + 0.16 * small) * lower + 0.34 * lid - 0.20 * inner);
	occl += detail * (0.42 * orbit - 0.12 * inner);
	// Match the near brow's fuller inner end and finer temple hairs.
	float brow_x = (q.x - 0.156) * 10.0;
	float brow_y = 0.089 + 0.008 * uv.x - 0.023 * brow_x * brow_x;
	// As on the detailed rig, lift the inner end more than the tail.
	brow_y += (0.016 * L.attention.w + 0.004 * sign(uv.x) * L.attention.z) * clamp(0.42 - 0.84 * brow_x, 0.0, 1.0);
	float brow_tail = smoothstep(0.140, 0.254, q.x);
	float brow = smoothstep(0.038, 0.078, q.x) * (1.0 - brow_tail);
	brow *= 1.0 - smoothstep(0.005, 0.032, abs(q.y - brow_y) + 0.007 * brow_tail);
	// Even silver hairs shade the skin beneath.
	albedo = mix(albedo, min(L.hair * 0.85, albedo * 0.45), 0.58 * detail * brow);
	// Taper both lids to the same corners. Keep the lash on
	// the skull while the iris leads a glance.
	if (abs(q.y) < 0.045 && abs(q.x - socket.x) < 0.072) {
		float x = (q.x - socket.x) / 0.064;
		float arc = max(0.0, 1.0 - x * x);
		float y = q.y + 0.003 - 0.004 * x;
		float upper = y - 0.021 * arc;
		float opening = smoothstep(-0.012, 0.012, y + (0.017 - 0.005 * cheek) * arc) - smoothstep(-0.012, 0.012, upper);
		float lash = (1.0 - smoothstep(0.002, 0.023, abs(upper))) * (1.0 - smoothstep(0.52, 1.10, abs(x)));
		vec2 offset = q - socket - vec2(sign(uv.x) * L.attention.x, 0.001 + L.crowd_eye_y);
		float radius = length(offset);
		vec3 iris = mix(vec3(0.046, 0.016, 0.010), vec3(0.78, 0.61, 0.57) * L.iris, smoothstep(0.004, 0.019, radius));
		// The two exposed wedges pick up warm light from the lids.
		vec3 sclera = vec3(1.08, 0.83, 0.67) * (0.093 + 0.28 * L.skin.r);
		sclera *= (0.72 + 0.28 * arc + 0.08 * x) * (1.0 - 0.18 * lash);
		float rim = smoothstep(0.016, 0.031, radius);
		vec3 globe = mix(iris, sclera, rim);
		// Bounce from the lower lid reaches the exposed corners. Follow
		// the moving iris with a darker centre sheltered by the upper lash.
		globe += L.skin * ((0.06 + 0.22 * rim) * (1.0 - lash));
		opening *= detail * detail;
		// Keep reflected skylight on the cornea as the dark lash and
		// iris merge into one or two pixels at street scale.
		float sky = 0.008 + 0.021 * small;
		globe += sky * (1.0 - rim);
		albedo = mix(albedo, globe, 0.84 * opening) * (vec3(1.0) - vec3(0.13, 0.33, 0.46) * detail * lash);
		occl = mix(occl, 1.0, opening);
		// Preserve the dark iris under reflected sky as the pupil moves.
		spec *= (1.0 - 0.30 * detail * lash) * (1.0 - 0.54 * opening * (1.0 - rim));
	}
}

void hh_crowd_nose(vec2 q, float detail, inout vec3 albedo, inout float occl) {
	// Widen the shaded flanks as the bridge runs into the tip.
	float span = 1.0 - smoothstep(0.036, 0.092, abs(q.y + 0.083));
	float ridge = 1.0 - smoothstep(0.0, 0.050, q.x);
	float flank = abs(q.x - 0.055 + 0.13 * (q.y + 0.110));
	float wall = 1.0 - smoothstep(0.0, 0.046, flank);
	// The upper sidewalls receive less sky than the bridge and cheeks.
	// Offset AO_LIGHT_AFFECT on the sunlit face as on the detailed rig.
	float shelter = 0.25 * detail * span * smoothstep(0.016, 0.078, -q.y);
	shelter *= 1.0 - smoothstep(0.0, 0.055, flank);
	occl *= 1.0 - shelter;
	albedo *= 1.0 + 0.30 * shelter;
	// One soft shadow per wing, with a lighter septum between.
	float tip = hh_ellipse(q, vec2(0.0, -0.136), vec2(0.044, 0.021), 0.78);
	float nostril = hh_ellipse(q, vec2(0.043, -0.181 + 0.24 * q.x), vec2(0.030, 0.017), 0.85);
	albedo *= 1.0 + detail * (span * (0.11 * ridge - 0.145 * wall) + 0.15 * tip - 0.57 * nostril);
}

float hh_lip_tint(vec2 q, float lift, float detail, inout vec3 albedo) {
	float tint = hh_ellipse(q, vec2(0.0, -0.305 + lift), vec2(0.109, 0.023), 0.68);
	albedo *= vec3(1.0) - vec3(0.32, 0.49, 0.44) * tint * (1.0 - 0.25 * detail);
	return tint;
}

float hh_crowd_lips(vec2 uv, vec2 q, float detail, float pixel, HumanLook L, inout vec3 albedo, inout float spec) {
	// Match the near face's resting lift and left/right bias. Keep the
	// centre of the bow still as the cheek draws one corner up and out.
	float rest = L.attention.y;
	float smile = smoothstep(0.22, 0.92, rest);
	float trait = hh_hash(L.skin.rg + L.hair.gb);
	float mx = q.x / ((0.102 + 0.014 * trait) * (1.0 + 0.08 * smile));
	float width = max(0.0, 1.0 - mx * mx);
	float bow = 1.0 - smoothstep(0.0, 0.30, abs(mx - 0.26));
	float corner = 0.013 * rest + 0.019 * sign(uv.x) * L.attention.z + 0.012 * smile;
	// Release the corners as the jaw opens. Most separation comes
	// from the lower lip, tapering to a closed seam on either side.
	float opening = smoothstep(0.0, 0.56, L.speech.x);
	corner *= 1.0 - opening;
	float gap = 0.014 * L.speech.x * width * (0.45 + 0.55 * width);
	float lift = smoothstep(0.06, 0.82, mx) * corner;
	// The broad colour follows the crease partway. Fade its offset
	// before the edge of the detailed lip patch and on distant heads.
	float tint_lift = 0.65 * lift * detail * (1.0 - smoothstep(0.10, 0.14, q.x));
	float tint = hh_lip_tint(q, tint_lift - 0.74 * gap, detail, albedo);
	// The closed line follows the Cupid's bow. Once separated, the
	// lower lip follows a smooth arc without duplicating that notch.
	float seam = mix((0.007 * bow - 0.005) * width, -0.0014 * width, opening);
	float dy = q.y + 0.305 - lift - seam + 0.74 * gap;
	// The raised side bunches into a fuller roll. Let contact fade
	// earlier on the relaxed side, keeping the ends inside the lip.
	float compression = clamp(8.0 * lift, -0.15, 0.15);
	float fullness = width * (1.0 + compression);
	// Keep the contact line visible across the outer third at street
	// scale. Fade it before the cheek without darkening the centre.
	float taper = 1.0 - smoothstep(0.41, 1.10, mx - compression * width);
	float lips = (1.0 - smoothstep(0.47, 1.11, mx)) * (1.0 - smoothstep(0.004, 0.027, abs(dy) - gap - 0.014 * fullness));
	float cleft = taper * (0.224 + 0.122 * width - 0.065 * bow) * (1.0 - smoothstep(0.0, 0.022, abs(dy)));
	float roll = fullness * (1.0 - smoothstep(0.0, 0.023, abs(dy + gap + 0.022)));
	float hollow = width * width * (1.0 - smoothstep(0.0, 0.028, abs(dy + 0.4 * gap + 0.055)));
	albedo = mix(albedo, L.lip * vec3(1.05, 0.78, 0.84), 0.30 * detail * lips);
	albedo *= 1.0 + detail * (0.19 * roll - cleft - 0.18 * hollow - 0.04 * lips * smoothstep(0.0, 0.015, dy));
	spec *= 1.0 - 0.72 * detail * cleft;
	if (gap > 0.0) {
		// A pixel often covers both the dark recess and the lit lower
		// lip. Soften that edge and lose the highlight inside the mouth.
		float feather = clamp(0.60 * pixel, 0.007, 0.018);
		float inside = detail * smoothstep(0.0, feather, gap) * smoothstep(-feather, feather, gap - abs(dy));
		float recess = 0.75 + 0.25 * smoothstep(-gap, gap, dy);
		// A little light returns from the lining of the mouth. Limit it
		// by the surrounding skin so it cannot glow on a darker face.
		vec3 bounce = min(vec3(0.036, 0.013, 0.012), 0.26 * L.skin);
		vec3 cavity = max(albedo * vec3(0.22, 0.15, 0.17), bounce);
		albedo = mix(albedo, cavity, inside * recess);
		spec *= 1.0 - 0.90 * inside;
	}
	// Follow the moving corners and keep the lower lip free of hair.
	float seal = smoothstep(0.0, 0.32, max(max(lips, roll), 4.0 * cleft));
	return mix(tint, max(tint, seal), detail);
}

// Soft coverage on the shared jaw. Fade before the UV chart turns
// into the neck and keep the natural falloff towards the ears.
void hh_crowd_beard(vec2 q, float around, float mouth, float detail, HumanLook L,
		inout vec3 albedo, inout float rough, inout float spec, inout float sss) {
	float skin = (1.0 - mouth) * smoothstep(0.06, 0.103, around);
	if (L.stubble < 1.5) {
		skin *= smoothstep(-0.443, -0.389, q.y);
		// The same shallow dip beside the mouth as the close rig.
		float offset = q.x - 0.157;
		float dip = max(0.0, 1.0 - 45.0 * offset * offset);
		float jaw = smoothstep(0.185, 0.30, -q.y - 0.106 * dip * dip);
		// Keep light under the lower lip where the rim and stubble
		// collapse into a single pixel on the shared jaw.
		jaw *= smoothstep(0.061, 0.087, abs(q.y + 0.318) + 9.0 * q.x * q.x);
		albedo *= vec3(1.0) - vec3(0.25, 0.21, 0.15) * (skin * jaw * L.stubble);
	} else {
		// Match HumanMesh._beard in head heights. The folded arc
		// runs from 0 at the ear to 0.25 at the bridge.
		float v = q.y + 0.5;
		float side = 1.0 - smoothstep(0.0, 0.25, around);
		// Round the bottom of the beard into the forward chin, then
		// let the lower edge rise towards the ear.
		skin *= smoothstep(0.002, 0.085, v - 0.067 * side * side);
		float cheek = v - 0.177 - 0.238 * side;
		float beard = 1.0 - smoothstep(-0.053, 0.073, cheek);
		beard *= smoothstep(-0.04, 0.016 + 0.25 * side * side, v);
		if (L.stubble < 2.5) {
			beard *= 1.0 - smoothstep(0.104, 0.211, q.x + max(0.0, v - 0.16) * 0.56);
		}
		float arch = 0.262 - 0.052 * smoothstep(0.043, 0.135, q.x);
		float upper = 1.0 - smoothstep(0.008, 0.058, abs(v - arch));
		upper *= 1.0 - smoothstep(0.091, 0.157, q.x);
		// Preserve the shadow gradient on dark hair. Light fibres
		// scatter more light and need stronger coverage over skin.
		float pale = smoothstep(0.10, 0.45, L.hair.g);
		float density = mix(0.37, 0.55, step(2.5, L.stubble));
		float cover = skin * max(beard, upper) * mix(density, 0.84, pale) * (0.70 + 0.30 * detail);
		albedo = mix(albedo, L.hair * (0.80 + 0.32 * pale), cover);
		rough += 0.16 * cover;
		spec *= 1.0 - 0.38 * cover;
		sss *= 1.0 - 0.42 * cover;
	}
}

float hh_checks(float x, float h) {
	vec2 line = abs(fract(vec2(x, h * 0.57) * 11.0) - 0.5);
	return 0.62 + 0.27 * smoothstep(0.05, 0.19, line.x) + 0.27 * smoothstep(0.05, 0.19, line.y);
}

// Paired yarn stripes in the rest pose. Dissolve to the mean when
// the narrow band would alias at a grazing angle.
float hh_polo(float line) {
	float band = abs(fract(line) - 0.5);
	float aa = clamp(fwidth(line), 0.015, 0.30);
	float yarn = 1.0 - smoothstep(0.04 - aa, 0.04 + aa, band);
	yarn += 0.6 * (1.0 - smoothstep(0.02 - aa, 0.02 + aa, abs(band - 0.16)));
	return mix(yarn, 0.13, smoothstep(0.12, 0.30, aa));
}

void hh_shade(float part, float coord, float around, float ao, vec2 uv, HumanLook L,
		out vec3 albedo, out float rough, out float spec, out float sss, out float occl, out float alpha) {
	albedo = L.skin;
	rough = 0.52;
	spec = 0.32;
	sss = 0.0;
	occl = 1.0;
	alpha = 1.0;
	bool skin = false;
	float cloth_k = 0.0;
	// BodyParams.Top, 0 tee, 1 striped, 2 shirt, 3 knit, 4 jacket,
	// 5 hoodie, 6 overshirt, 7 quilted vest. Work in the rest pose so
	// plackets, straps and edges follow the skin through a whole stride.
	if (part > 10.5 && part < 11.5) {
		rough = 0.7;
		vec3 leather = mix(vec3(0.027, 0.018, 0.013), L.bottom, 0.24);
		if (uv.x < 1.5) { leather = mix(leather, L.top, 0.28); }
		if (L.detail > 0.5 && uv.x < 1.5) {
			// Reinforced bottom and a curved seam around the lid.
			float x2 = uv.y * uv.y;
			float seam = coord - 0.855 + 0.19 * x2 * x2;
			albedo = leather * mix(0.52, 1.32, smoothstep(0.085, 0.10, coord));
			albedo *= 0.68 + 0.32 * smoothstep(0.003, 0.014, abs(seam));
		} else if (uv.x > 3.5) {
			float x = uv.y;
			float line = coord - 0.74 - 0.045 * x * x;
			float aa = clamp(fwidth(line), 0.005, 0.08);
			float zipper = (1.0 - smoothstep(0.009, 0.009 + aa, abs(line))) * min(1.0, 0.026 / aa);
			float piping = smoothstep(0.89, 0.95, abs(x));
			albedo = mix(leather, L.top, 0.20) * (1.65 - 0.76 * piping);
			albedo *= mix(0.65, 1.0, smoothstep(0.03, 0.12, coord));
			albedo *= 0.45 + 0.55 * smoothstep(0.01, 0.05, abs(line));
			albedo = mix(albedo, vec3(0.26, 0.24, 0.21), zipper * 0.78);
			float pull = abs(x - (around < 0.5 ? -0.64 : 0.64) - line * 0.15);
			if (pull < 0.045 && line > -0.17 && line < 0.02) {
				albedo = vec3(0.38, 0.34, 0.27);
				rough = 0.32;
			}
		} else if (uv.x > 2.5) {
			albedo = mix(vec3(0.018, 0.014, 0.012), L.bottom, 0.24);
			albedo *= 1.0 + 0.35 * smoothstep(0.68, 0.9, abs(uv.y));
		} else {
			float edge = 0.58 + 0.085 * uv.y * uv.y;
			float flap = smoothstep(edge - 0.012, edge, coord);
			albedo = leather * (0.9 + flap * 0.5);
			if (L.detail > 0.5) {
				albedo *= 0.6 + 0.4 * smoothstep(0.0, 0.022, abs(coord - edge));
				if (abs(uv.y - 0.21) < 0.074 && abs(coord - edge) < 0.045) {
					albedo = vec3(0.26, 0.21, 0.13);
				}
			}
		}
	} else if (part > 11.5 && part < 12.5) {
		albedo = L.top * mix(0.7, 1.12, coord);
		cloth_k = 1.0;
	} else if (part < 0.5) {
		float x = abs(uv.x);
		float front = step(0.0, uv.y);
		// Wrap the neckline around the throat without a step at the side.
		float throat = smoothstep(-0.035, 0.035, uv.y);
		float dip = 0.021 * (1.0 - smoothstep(0.0, 0.085, x));
		float back = 0.0;
		float trim_width = 0.009;
		if (L.detail < 0.5 && coord > L.collar - 0.060) {
			// Keep the nape below the last trunk ring. Otherwise the face UVs
			// can carry shirt dye around the front of a short neck.
			back = (L.cut == 2.0 || L.cut >= 4.0 ? 0.003 : 0.014) * (1.0 - smoothstep(-0.05, 0.05, uv.y));
			// The shirt opens to a point. The tee under a jacket stays round.
			if (L.cut == 2.0) {
				dip = max(0.0, 0.036 - 0.50 * x);
				trim_width = 0.017;
			} else if (L.cut == 3.0 || L.cut == 5.0 || L.cut == 7.0) {
				// Knit and outer layers sit higher with a heavier rolled edge.
				dip *= 0.68;
				trim_width = 0.015;
			}
		}
		float neck_edge = L.collar - throat * dip + back;
		float h = (coord - L.waist) / (L.collar - L.waist);
		if (coord > neck_edge) {
			skin = true;
			// Height is normalized by stature. Keep contact local to the
			// first centimetre above the sewn edge on the near rig.
			if (L.detail > 0.5) {
				occl = mix(0.59, 1.0, smoothstep(0.0, 0.006, coord - neck_edge));
				// The underside of the jaw shields the throat from skylight.
				occl *= 1.0 - 0.43 * throat * smoothstep(0.006, 0.043, coord - L.collar);
				// The three upper throat rings share the jaw's vertex shadow.
				// Carry it across the UV seam, avoiding double darkening where
				// the collar or throat already blocks more of the sky.
				// Allow for panel openings, which store values above 0.90.
				occl = min(occl, 1.12 * ao);
			} else {
				occl -= 0.31 * throat * (1.0 - smoothstep(0.0, 0.009, coord - neck_edge));
			}
		} else if (h > 0.0) {
			cloth_k = 1.0;
			albedo = L.top;
			if (L.cut == 4.0 || L.cut == 6.0) {
				float opening = L.detail > 0.5 ? 1.0 - ao : 0.052 + 0.038 * smoothstep(0.54, 0.98, h)
					- 0.034 * smoothstep(0.84, 1.0, h);
				float lapel = x - opening;
				if (L.detail > 0.5 && L.cut == 6.0) {
					albedo *= hh_checks(uv.x, h);
				}
				if (throat > 0.0) {
					albedo *= 0.58 + 0.42 * smoothstep(0.001, 0.009, abs(lapel));
					vec3 tee = mix(vec3(0.64, 0.59, 0.49), L.top, 0.22);
					if (L.detail > 0.5 && uv.x > 0.0 && abs(lapel - 0.011) < 0.005 && abs(fract(h * 6.0) - 0.5) < 0.048) {
						albedo = mix(albedo, vec3(0.55), 0.54);
					}
					albedo = mix(albedo, tee * (0.62 + 0.38 * smoothstep(0.0, 0.018, -lapel)), throat * (1.0 - smoothstep(-0.002, 0.002, lapel)));
				}
			} else if (L.cut == 1.0) {
				albedo = mix(albedo, vec3(0.68, 0.66, 0.6), 0.39 * (1.0 - smoothstep(0.07, 0.15, abs(fract(h * 9.0) - 0.5))));
			} else if (L.detail > 0.5) {
				bool polo = L.cut == 2.0 && L.sleeve < 0.9;
				if (polo) {
					float weave = hh_polo(h * 9.0);
					albedo = mix(albedo, vec3(0.62, 0.59, 0.53), 0.28 * weave);
				}
				if (L.cut == 3.0 && ao < 0.97) {
					// Subtle knitted border on the looser jumpers.
					float band = abs(h - 0.68);
					float repeat_x = uv.x * 23.0;
					float cable = abs(fract(repeat_x) - 0.5);
					float motif = 1.0 - smoothstep(0.004, 0.015, abs(band - cable * 0.096));
					float trim = 1.0 - smoothstep(0.002, 0.011, abs(band - 0.068));
					float coverage = 1.0 - smoothstep(0.14, 0.42, max(fwidth(repeat_x), 9.0 * fwidth(h)));
					albedo = mix(albedo, vec3(0.54, 0.47, 0.38), coverage * (0.26 * motif + 0.18 * trim));
				}
				if (L.cut == 3.0) { albedo *= mix(0.72, 1.0, smoothstep(0.068, 0.08, h)); }
				if (L.cut == 7.0) {
					albedo *= mix(0.55, 1.0, smoothstep(0.0, 0.12, abs(fract(7.0 * h) - 0.5)));
				}
				if (front > 0.5 && L.cut == 2.0 && !polo) {
					// Breast pocket, top welt and a shallow pointed base.
					float side = abs(uv.x - 0.096);
					float lower = 0.51 + side * 0.52;
					float hem = min(0.055 - side, min(0.74 - h, h - lower));
					albedo *= 1.0 - 0.36 * (1.0 - smoothstep(0.001, 0.006, abs(hem)));
					if (hem > 0.0) { albedo *= h > 0.706 ? 0.78 : 1.09; }
				}
				if (front > 0.5 && (L.cut == 2.0 || L.cut >= 5.0) && (!polo || h > 0.73)) {
					if (polo && x < 0.012) { albedo = L.top; }
					albedo *= 0.58 + 0.42 * smoothstep(0.002, 0.006, abs(x - 0.009));
					if (L.cut == 2.0 && x < 0.005 && abs(fract(h * 6.0) - 0.5) < 0.055) {
						albedo = mix(albedo, vec3(0.55), 0.45);
					}
					if (L.cut != 2.0 && x < 0.003) { albedo = vec3(0.12); }
				}
			}
			float drop = neck_edge - coord;
			float trim = 0.68 + 0.32 * smoothstep(0.007, 0.011, drop);
			if (L.detail < 0.5 && drop < 0.024 && throat > 0.0) {
				// Light on the fold, shade just below it. Keep the nape unchanged.
				float rim = 1.0 - smoothstep(0.0, trim_width, drop);
				float seam = 1.0 - smoothstep(0.0, 0.007, abs(drop - trim_width));
				trim = mix(trim, 0.98 + 0.10 * rim - 0.26 * seam, throat);
			}
			albedo *= trim;
			albedo *= 0.77 + 0.23 * smoothstep(0.025, 0.045, h);
			if (L.bag > 0.5 && (L.detail < 0.5 || L.bag > 1.5)) {
				float strap = (L.bag < 1.5) ? abs(x - (0.173 - 0.067 * h)) : abs(uv.x - (0.163 - h * 0.29));
				// The lower strap disappears behind the lifted satchel.
				if (L.satchel_travel > 0.0 && front > 0.5) {
					strap = max(strap, 0.32 * L.satchel_travel - h);
				}
				float width = L.bag < 1.5 ? 0.022 : 0.014;
				vec3 webbing = mix(vec3(0.018, 0.014, 0.012), L.bottom, 0.24);
				albedo = mix(webbing, albedo, smoothstep(width - 0.002, width + 0.002, strap));
			}
		} else {
			albedo = L.bottom * (0.52 + 0.48 * smoothstep(0.0, 0.055, -h));
			cloth_k = 2.0;
		}
	} else if (part < 1.5) {
		if (coord < L.sleeve) {
			albedo = (L.cut == 7.0 ? mix(vec3(0.36, 0.32, 0.29), L.top, 0.34) * ao : L.top);
			if (L.detail > 0.5 && L.cut == 2.0 && L.sleeve < 0.9) {
				float stripes = hh_polo(8.0 - 9.0 * coord);
				albedo = mix(albedo, vec3(0.62, 0.59, 0.53), 0.28 * stripes * (1.0 - smoothstep(0.34, 0.37, coord)));
			}
			if (L.detail > 0.5 && L.cut == 6.0) {
				albedo *= hh_checks(uv.x, (uv.y - L.waist) / (L.collar - L.waist));
			}
			albedo *= mix(0.65, 1.0, smoothstep(0.042, 0.052, L.sleeve - coord));
			cloth_k = 1.0;
		} else { skin = true; }
	} else if (part < 2.5) {
		if (coord < L.hem) {
			albedo = L.bottom * ao * mix(0.75, 1.0, smoothstep(0.026, 0.034, L.hem - coord));
			cloth_k = 2.0;
		} else if (coord > 0.9) {
			albedo = mix(vec3(0.18), L.shoe, 0.6);
			cloth_k = 2.0;
		} else { skin = true; }
	} else if (part < 3.5) {
		skin = true;
		occl = mix(0.85, 1.0, coord);
	} else if (part < 4.5) {
		albedo = L.shoe;
		// Brown leather has a thin dark welt. Trainers have a deeper rubber sole.
		bool leather = L.shoe.b < 0.60 * L.shoe.r;
		rough = leather ? 0.43 : 0.62;
		float sole = leather ? 0.011 : 0.019 + 0.006 * (1.0 - smoothstep(0.1, 0.6, uv.x));
		if (uv.y < sole) {
			vec3 rim = leather ? vec3(0.035, 0.021, 0.012) : mix(vec3(0.38, 0.36, 0.32), L.shoe, 0.25);
			albedo = uv.y < 0.005 ? vec3(0.016) : rim;
			rough = 0.8;
		} else if (L.detail > 0.5) {
			float panel = abs(uv.x - (leather ? 0.74 : 0.66) + (uv.y - 0.02) * (leather ? 1.4 : 4.7));
			albedo *= 0.6 + 0.4 * smoothstep(0.0, 0.025, panel);
			// Keep the tongue and laces on the instep.
			float side = (around - 0.25) * 10.0;
			if (!leather) {
				// Recess the mesh between the heel counter and rubber toe guard.
				float guard = smoothstep(0.77, 0.80, uv.x + 1.7 * (0.05 - uv.y));
				float heel = 1.0 - smoothstep(0.15, 0.18, uv.x);
				albedo *= 0.59 + 0.35 * (guard + heel);
				albedo *= 0.54 + 0.46 * smoothstep(sole, sole + 0.008, uv.y);
			}
			if (uv.y > 0.045 && uv.x > 0.33 && uv.x < 0.62 && abs(side) < 1.0) {
				albedo *= leather ? 0.85 : 0.40;
				float row = (uv.x - 0.33) * 14.0;
				vec2 crosses = abs(fract(row + vec2(-0.44, 0.44) * side) - 0.5);
				float lace = 1.0 - smoothstep(0.05, 0.16, min(crosses.x, crosses.y));
				vec3 cord = leather ? L.shoe * 0.36 : mix(L.shoe, vec3(0.72), 0.63);
				albedo = mix(albedo, cord, lace);
			}
		}
	} else if (part < 7.5) {
		// Broad locks first, then narrower strands following the flow
		// coordinate baked by the near mesh. Crowd caps share a simpler root mask.
		albedo = L.hair;
		if (part < 6.5) {
			// A dark fibre bundle still scatters light between shafts.
			// Keep the same base response on both meshes, before the
			// near shader shades individual locks and the exposed scalp.
			albedo += vec3(1.0, 0.96, 0.89) * max(0.0, 0.0125 - 0.35 * L.hair.r);
		}
		rough = 0.65;
		spec = 0.28;
		if (part < 5.5 || part > 6.5) {
			alpha = ao;
		}
		if (L.detail > 0.5) {
			bool hanging = part > 5.5 && part < 6.5;
			// The shaft can occupy a fraction of a pixel. Retain the broader
			// flow of a lock as individual fibres become unresolved.
			float span = fwidth(around);
			float lock_y = coord * (hanging ? 2.6 : 7.0);
			float lock_count = 48.0;
#ifdef HH_RESTING_FACE
			// A gathered crown has coarser locks. Filter at their actual
			// spacing so the light above the ear survives a turn.
			bool gathered = part < 5.5 && hair_col.a == 0.75;
			if (gathered && L.hair.b <= 0.11) {
				lock_count = 26.0;
			}
#endif
			float broad = 1.0 - smoothstep(0.74, 2.5, span * lock_count);
			float scalp = -uv.y;
			float tapered = 0.0;
			float separated = 0.0;
			float shafts = 320.0;
			float bend = 3.0;
#ifdef HH_RESTING_FACE
			// Short locks catch light in broken sections along the sweep.
			if (part < 5.5 && hair_col.a < 0.5) {
				// Ease the shelter encoded in UV.y where the thinning
				// tips expose skin. Only short cuts repurpose UV.x.
				float tips = max(0.0, -uv.x);
				scalp = max(scalp, tips);
				occl = 1.0 - 2.75 * max(0.0, min(uv.y, 0.70) - coord - 0.15 * tips);
				// Reduce coarse contrast after sampling the fine strands.
				// The vertex roll eases the change from crown to temple.
				float crown = clamp(3.5 * min(coord - uv.y, uv.y - 0.38), 0.0, 0.52);
				// Silver cuts resolve narrower groups between the broad
				// locks and the individual shafts. Ease the bend along the
				// sweep and favour these fibres at the sheltered nape.
				if (L.hair.b > 0.11) {
					tapered = broad * clamp(4.5 * (uv.y - coord), 0.2, 1.0);
					shafts = 124.0;
					// Keep the darker groups above the ear distinct as the roots thin.
					separated = 1.0 - smoothstep(0.62, 0.82, coord);
					crown *= 0.64;
					lock_count = 72.0;
					bend = 1.65;
					// Let silver highlights break into shorter runs along a lock.
					// Vary along existing fibres, keeping the nape sheltered.
					float temple = smoothstep(0.64, 0.82, coord);
					lock_y += (coord - 0.77) * 18.0 + (coord - 0.79) * 25.0 * temple;
				} else {
					// Soften the ridges on short dark hair.
					// Keep the fine strands and the cutout at the roots.
					float dark = 1.0 - smoothstep(0.04, 0.13, L.hair.r);
					broad *= 1.0 - 0.39 * dark;
					lock_y += (coord - 0.77) * 17.0;
				}
				broad *= 1.0 - max(max(crown, 0.34 * uv.x), 0.55 * tapered);
			} else if (gathered) {
				// Return skylight down the side of a dark sweep, keeping
				// the roots shaded and the valleys between locks distinct.
				separated = broad * smoothstep(0.49, 0.88, coord) * max(0.0, 1.0 - 30.0 * L.hair.r);
				albedo += vec3((0.034 - 0.029 * coord) * separated);
				broad *= 0.51 + 0.24 * separated;
			}
#endif
			float locks = hh_noise(vec2(around * lock_count, lock_y));
			// Short facial hairs break up the colour more than the cutout.
			vec2 frequency = part > 6.5 ? vec2(580.0, 64.0) : vec2(shafts, 17.0);
			float fine = 1.0 - (part > 6.5 ? 1.0 : 0.82) * smoothstep(0.45, 1.8, span * frequency.x);
			fine = max(fine, tapered);
			// Fully filtered beard fibres contribute their mean. Skip the
			// four hash evaluations when the pixel spans many strands.
			float strands = 0.5;
			if (fine > 0.0) {
				strands = mix(0.5, hh_noise(vec2(around, coord) * frequency + vec2(bend * locks, 0.0)), fine);
			}
			locks = mix(0.5, locks, broad);
			float fibers = 0.42 * locks + 0.58 * strands;
			if (part < 6.5) {
				// Wider groups survive downsampling. Vary the sheen along
				// their direction instead of a uniform highlight on the shell.
				float contrast = 1.0 - smoothstep(0.04, 0.42, L.hair.r);
				// Grey and white fibres scatter more light. The blue channel
				// separates them from even the lightest blond in linear RGB.
				if (L.hair.b > 0.11) {
					float pale = smoothstep(0.11, 0.40, L.hair.b);
					sss = 0.14 * pale;
					if (!hanging) {
						// Some light returns through shorter hair from the scalp.
						float undercoat = 1.0 - smoothstep(0.35, 0.88, coord);
						albedo = mix(albedo, L.skin, 0.28 * pale * undercoat);
					}
				}
				fibers = mix(fibers, locks, 0.27 + 0.19 * contrast - 0.25 * tapered);
				// A band of lighter fibres curves over each lock. Break it
				// at the valleys and keep recessed roots out of the sheen.
				float crest = smoothstep(0.38, 0.86, locks);
				float rim = smoothstep(0.50, 0.93, ao);
				spec = (0.05 + 0.12 * strands + 0.17 * crest) * rim;
				albedo *= 0.84 + 0.20 * rim + (locks - 0.5) * (0.41 + 0.38 * contrast + 0.18 * separated);
			}
			albedo *= mix(0.54, 1.56, fibers) * mix(0.72, 1.0, smoothstep(0.5, 0.93, ao));
			rough = part < 6.5 ? mix(0.77, 0.61, fibers) : mix(0.71, 0.54, fibers);
			if (hanging) {
				// Coherent gaps at loose edges and ends. The two faces
				// share their flow coordinate, including through the hem.
				alpha = ao + 0.74 * (locks - 0.5) + 0.14 * (strands - 0.5);
				// The narrow cheek locks have full coverage and flow below
				// 0.08. Only the shoulder curtain needs broader groups when
				// several of the 48 finer locks fall into one pixel.
				float panel = max(around - 0.08, 0.99 - ao);
				float footprint = max(15.0 * span, 24.0 * fwidth(coord));
				if (panel > 0.0 && coord > 0.20 && footprint < 1.0) {
					float visible = smoothstep(0.0, 0.05, panel) * smoothstep(0.20, 0.44, coord);
					visible *= (1.0 - smoothstep(0.55, 1.0, footprint)) * (1.0 - 0.65 * broad);
					float group = hh_noise(vec2(around * 15.0 + 0.36 * coord, lock_y));
					float relief = (group - 0.5) * visible;
					albedo *= 1.0 + 0.82 * relief;
					spec *= 1.0 + relief;
				}
			} else if (part > 6.5) {
				alpha += (strands - 0.5) * 0.075;
				float root = 1.0 - smoothstep(0.40, 0.84, ao);
				float base = 0.055 + root * (0.66 - 0.10 * strands);
				// A pixel can span several hairs and the skin between them.
				float small = smoothstep(0.008, 0.022, fwidth(uv.y));
				// Short fibres thin toward the throat. Let skin return
				// gradually before the edge disappears below a pixel.
				float underside = 1.0 - smoothstep(0.018, 0.135, coord);
				float taper = small * (0.08 + 0.42 * underside);
				float skin_fraction = underside * (0.46 + taper - 0.28 * fibers);
				// Keep the cheek edge and parting below the nose sparse.
				float cheek = smoothstep(0.105, 0.195, abs(uv.x));
				float cleft = smoothstep(0.20, 0.26, coord) * (1.0 - smoothstep(0.0, 0.038, abs(uv.x)));
				float gaps = 0.055 + 0.32 * cheek + 0.23 * cleft + 0.18 * root;
				skin_fraction = mix(skin_fraction, 1.0, small * gaps * (1.28 - 0.56 * locks));
				// The cheek buries the roots at the rim. Let skin show
				// through the short white fibres just inside that edge.
				if (L.hair.b > 0.11) {
					float fringe = (1.0 - smoothstep(0.65, 1.0, ao)) * smoothstep(0.135, 0.235, coord);
					float lateral = smoothstep(0.157, 0.205, abs(uv.x));
					skin_fraction = mix(skin_fraction, 1.0, 0.72 * small * lateral * fringe);
				} else {
					// A distant pixel takes in the dark moustache tips and
					// upper lip together. Thin the tips towards the lip,
					// leaving the existing parting and jaw shading intact.
					float tips = 1.0 - smoothstep(0.0, 0.060, abs(coord - 0.230));
					tips *= 1.0 - max(cheek, cleft);
					// Light brown fibres already blend into the skin. On
					// darker beards let more skin through above the jaw.
					// Around is 0.25 at the lips. Follow the rising edge
					// on both cheeks, even inside the fully opaque shell.
					float dark = clamp(0.29 - 0.69 * L.hair.r, 0.0, 0.23);
					float side = cheek * smoothstep(0.045, 0.145, coord - 1.08 * abs(around - 0.25));
					skin_fraction = mix(skin_fraction, 1.0, small * dark * (tips + 2.2 * side));
				}
				albedo = mix(albedo, L.skin, mix(base, 1.0, skin_fraction));
				sss = 0.35 * skin_fraction;
			} else {
				// Let scalp show between sparse strands without a transparent pass.
				float fringe = 1.0 - smoothstep(0.62, 0.95, ao);
				alpha += (strands - 0.5) * (0.33 + 0.28 * fringe);
				float root = 1.0 - smoothstep(0.40, 0.96, ao);
				albedo = mix(albedo, L.skin, max(scalp, root * (0.53 - 0.31 * strands)));
			}
		} else if (part < 5.5 && L.hair.b > 0.11) {
			float pale = smoothstep(0.11, 0.40, L.hair.b);
			float scalp = 0.28 * pale * (1.0 - smoothstep(0.35, 0.88, coord));
			// Follow the part in rest space. Let highlights run farther
			// along each bundle than across it, then fade to the mean.
			float sweep = coord * (16.0 - 6.0 * coord);
			vec2 flow = vec2(around * 52.0 + sweep, coord * 12.0);
			vec2 footprint = fwidth(flow);
			float span = max(footprint.x, footprint.y);
			float light = 0.0;
			if (span < 1.55) {
				float bundle = hh_noise(flow + 8.0 * L.hair.rg);
				float visible = 1.0 - smoothstep(0.52, 1.55, span);
				light = visible * (smoothstep(0.14, 0.86, bundle) - 0.5);
			}
			// Let the scalp show farther between locks than under them.
			// UV.y tapers off above the fringe. Keep the cutout fixed.
			float root = 1.0 - smoothstep(0.5, 1.0, ao - uv.y * (1.32 - 1.45 * light));
			albedo *= 1.0 - 0.18 * root + 0.68 * light;
			albedo = mix(albedo, L.skin, mix(scalp, 0.76, root));
			occl *= 1.0 - 0.16 * root;
			sss = 0.22 * root;
			spec = (0.19 + 0.15 * light) * (1.0 - root);
		}
	} else if (part < 8.5) {
		albedo = L.frame;
		rough = 0.3;
		spec = 0.6;
	} else if (part < 9.5) {
		skin = true;
	} else if (L.detail > 0.5) {
		// Follow the tied length in the rest pose. The same broad locks
		// catch the light and shelter the darker fibres between them.
		float flow = around * 13.0 + coord * (2.8 - 1.9 * coord);
		float locks = hh_noise(vec2(flow, coord * 3.25));
		// Average at grazing angles and on the strip that wraps from
		// column 9 to 0. Its angular coordinate runs nine times faster.
		float limit = clamp(5.0 * fwidth(coord), 0.001, 0.056);
		float resolved = 1.0 - smoothstep(0.5 * limit, limit, fwidth(around));
		resolved *= smoothstep(0.0, 0.12, min(coord, 1.0 - coord));
		float crest = mix(0.5, smoothstep(0.22, 0.78, locks), resolved);
		albedo = L.hair * mix(0.65, 1.37, crest);
		// The dark tail scatters light between shafts like the crown.
		// Follow the filtered locks so the loose tips share their mean.
		float scatter = max(0.0, 0.0125 - 0.35 * L.hair.r);
		albedo += vec3(1.0, 0.96, 0.89) * scatter * (0.52 + 1.20 * crest);
		rough = mix(0.74, 0.61, crest);
		spec = mix(0.08, 0.42, crest);
	} else {
		float strands = hh_noise(vec2(around * 60.0, coord * 9.0));
		albedo = L.hair * mix(0.68, 1.25, strands);
		rough = 0.62;
		spec = 0.28;
	}
	if (skin) {
		albedo = L.skin;
		if (part < 0.5) { albedo *= occl; }
		// The template interpolates one shadow across the jaw and
		// throat. Use the same skin response on both sides of the seam.
		bool head = part > 8.5 && part < 9.5;
		if (head || (part < 0.5 && L.detail < 0.5)) {
			albedo *= mix(vec3(0.65, 0.44, 0.39), vec3(1.0), ao);
		}
		sss = 0.35;
		rough = 0.5;
		spec = 0.3;
		// Sample skin variation once. Reuse it for sheen and edge detail.
		float grain = 0.5;
		if (L.detail > 0.5) {
			grain = hh_noise(uv * 70.0 + vec2(coord * 50.0));
			rough += 0.07 * (grain - 0.5);
		}
		if (part > 2.5 && part < 3.5) {
			albedo *= mix(vec3(0.84, 0.71, 0.69), vec3(1.0), ao);
		}
		if (head) {
			// UV is in head heights above the eye line. Outside the frontal
			// arc skip the face work entirely. Ear folds carry their own AO.
			vec2 q = vec2(abs(uv.x), uv.y);
			float chin = L.stubble > 1.5 ? -0.50 : -0.46;
			if (around > 0.06 && around < 0.44 && q.y > chin && q.y < 0.25) {
				vec2 socket = vec2(0.139, 0.0);
				float orbit = hh_ellipse(q, socket, vec2(0.085, 0.05), 0.7);
				albedo *= 1.0 - 0.34 * orbit;
				occl = 1.0 - 0.42 * orbit;
				if (L.detail < 0.5) {
					// Let fine landmarks merge into the socket and lip shadows
					// once the projected head falls below about twenty pixels.
					float pixel = fwidth(uv.y);
					float detail = 1.0 - smoothstep(0.032, 0.085, pixel);
					float eye = hh_ellipse(q, socket, vec2(0.067, 0.023), 0.65);
					albedo *= 1.0 - (0.44 - 0.25 * detail) * eye;
					// The broad lip tint remains visible under a foreshortened crease.
					float mouth = 0.0;
					if (detail > 0.0 && q.y < -0.23 && q.y > -0.41 && q.x < 0.14) {
						mouth = hh_crowd_lips(uv, q, detail, pixel, L, albedo, spec);
					} else if (abs(q.y + 0.305) < 0.04) {
						mouth = hh_lip_tint(q, 0.0, detail, albedo);
					}
					if (detail > 0.0) {
						if (q.x < 0.12 && q.y > -0.235 && q.y < 0.009) {
							hh_crowd_nose(q, detail, albedo, occl);
						}
						if (q.y > -0.08 && q.y < 0.135 && q.x < 0.26) {
							hh_crowd_eyes(uv, q, socket, orbit, detail, pixel, L, albedo, occl, spec);
						}
					}
					if (L.stubble > 0.0 && q.y < -0.065) {
						hh_crowd_beard(q, around, mouth, detail, L, albedo, rough, spec, sss);
					}
				} else {
					// Once a head spans roughly 50 pixels, narrow creases and
					// brows fall below one sample. Preserve their soft penumbra.
					vec2 face_pixel = fwidth(uv);
					float small = smoothstep(0.008, 0.022, face_pixel.y);
					float age = smoothstep(0.32, 0.82, coord);
					float mature = small * smoothstep(0.17, 0.87, age);
					float trait = hh_hash(L.skin.rg + L.iris.gb);
					vec3 rest = vec3(0.0);
#ifdef HH_RESTING_FACE
					rest = vec3(lip_col.a, iris_col.a, frame_col.a) * 2.0 - 1.0;
#endif
					// Lift one corner a little more than the other. Release
					// the lip and cheek tension as speech takes over.
					float quiet = 1.0 - smoothstep(0.0, 0.38, max(L.speech.x, abs(L.speech.y)));
					float smile = smoothstep(0.22, 0.92, rest.x) * quiet;
					float side = sign(uv.x) * rest.z;
					// Return to the surrounding skin over the temples, forehead
					// and chin. The cheekbone rises towards the ear, so the
					// transition below the lid curves up at its outer end.
					float face = smoothstep(0.06, 0.15, around) * smoothstep(0.0, 0.09, min(0.25 - q.y, q.y + 0.46));
					float cheek = smoothstep(0.078, 0.158, min(q.x, -0.13 * face - 2.0 * q.y));
					sss *= 1.0 - (0.38 + 0.34 * small) * (1.0 - cheek) * face;
					float wall = hh_ellipse(q, vec2(0.057 - 0.12 * (q.y + 0.13), -0.101), vec2(0.024, 0.085), 0.85);
					albedo *= 1.0 - small * 0.15 * wall;
					if (age > 0.17 && q.x < 0.105 && q.y > -0.156 && q.y < 0.032) {
						// Shelter the sloping walls from skylight. Fade into the
						// inner sockets above and the existing tip light below.
						float bridge = mature * (1.0 - smoothstep(0.042, 0.094, abs(q.y + 0.062)));
						float shelter = 0.30 * bridge * wall;
						float ridge = 1.0 - smoothstep(0.0, 0.038, q.x);
						occl *= 1.0 - shelter;
						// Offset the direct-light share of AO (0.30 in human.gdshader)
						// so a sunlit wall keeps its own modelling from the mesh.
						albedo *= 1.0 + 0.30 * shelter + 0.058 * bridge * ridge;
					}
					float hollow = hh_ellipse(q, vec2(0.127, 0.013), vec2(0.094, 0.075), 0.58);
					// The orbital recess already shades the upper lid. At street
					// scale keep a narrow plane of skin between lash and brow.
					albedo *= vec3(1.0) - vec3(0.13, 0.22, 0.20) * hollow;
					albedo *= 1.0 + 0.21 * small * orbit;
					occl += 0.13 * small * orbit;
					// Vary cheek colour with the resident, even at rest.
					float warmth = 0.25 + 0.65 * trait + 0.10 * side;
					float flush = hh_ellipse(q, vec2(0.178, -0.125), vec2(0.101, 0.102), 0.83);
					albedo *= vec3(1.0) + vec3(0.155, -0.104, -0.146) * (warmth * flush * face);
					// Gradual colour zones, independent of the light direction.
					vec3 skin_tint = mix(vec3(0.95, 0.987, 1.02), vec3(1.06, 1.035, 0.925), smoothstep(-0.32, 0.12, q.y));
					albedo *= mix(vec3(1.0), skin_tint, face);
					// Let the lower lid roll into a diagonal crease towards
					// the temple. The cheek pushes up against it in a smile.
					float orbit_edge = q.y + 0.068 - 2.25 * (q.x - 0.136) * (q.x - 0.136) - smile * 0.016;
					float tear = 1.0 - smoothstep(0.0, 0.017, abs(orbit_edge));
					albedo *= 1.0 - tear * hollow * (0.11 + 0.32 * age);
					// A delayed release on the turning side draws the lower
					// fold out with the mouth corner. Keep its nasal root fixed.
					float relax = 0.0;
#ifdef HH_RESTING_FACE
					relax = max(0.0, sign(uv.x) * attention.w) * quiet;
#endif
					float cheek_spread = relax * smoothstep(0.18, 0.29, -q.y);
					float fold = q.x - (0.093 - (q.y + 0.21) * 0.34) - 0.011 * cheek_spread;
					float brow_fold = abs(q.y - 0.157 + q.x * q.x * 0.5);
					albedo *= 1.0 - 0.12 * age * (1.0 - smoothstep(0.0, 0.006, brow_fold)) * (1.0 - smoothstep(0.115, 0.19, q.x));
					// Carry cheek compression along the nasolabial fold.
					float nasolabial = hh_ellipse(vec2(fold, q.y), vec2(0.0, -0.252),
							vec2(0.009 + 0.014 * small, 0.078 + 0.007 * small), 0.8);
					nasolabial *= 1.0 - 0.28 * cheek_spread;
					albedo *= 1.0 - (0.05 + 0.15 * age + small * (0.14 + 0.13 * smile)) * nasolabial;
					// As the lower cheek loses fullness, keep light on the
					// bone and shelter the broad plane below. The hollow
					// rises towards the ear and lifts with the cheek.
					if (age > 0.17 && q.y < -0.04 && q.y > -0.41) {
						float relief = mature * face;
						float slope = q.y - 0.54 * (q.x - 0.206) - 0.016 * smile;
						float under = hh_ellipse(vec2(q.x, slope), vec2(0.206, -0.238), vec2(0.068, 0.063), 0.84);
						albedo *= 1.0 + relief * (0.23 * flush * cheek - 0.28 * under - 0.18 * nasolabial);
						occl *= 1.0 - 0.18 * relief * under;
					}
					if (q.y < -0.075 && q.y > -0.235 && q.x < 0.105) {
						// Separate the two nostrils with a narrow strip of skin.
						float nostril = hh_ellipse(vec2(q.x, q.y + 0.22 * (q.x - 0.044)),
								vec2(0.041, -0.169), vec2(0.013, 0.008 + 0.004 * small), 0.76);
						float tip = hh_ellipse(q, vec2(0.0, -0.144), vec2(0.068, 0.054), 0.52);
						albedo *= vec3(1.0) + vec3(0.09, -0.036, -0.055) * tip;
						// At street scale each opening is about one pixel. Carry its
						// shadow up the wing, keeping the septum between them lit.
						float base = hh_ellipse(q, vec2(0.040, -0.182 + 0.27 * q.x), vec2(0.029, 0.022), 0.76);
						// A lower tip shelters the curved strip of skin between
						// the nostrils. Roll its highlight off before the underside.
						float under_tip = mature * tip * smoothstep(0.150, 0.176, -q.y);
						occl *= 1.0 - 0.68 * under_tip * (1.0 - 0.85 * base);
						albedo *= 1.0 + 0.17 * (tip * small - under_tip) * (1.0 - base);
						albedo *= (1.0 - 0.85 * nostril) * (1.0 - 0.48 * small * base);
						sss *= 1.0 - 0.53 * nostril;
					}
					if (q.y < -0.185) {
						float mx = q.x / (mix(0.094, 0.119, trait) * (1.0 - 0.24 * L.speech.y + 0.09 * smile));
						// Let the corner widen by about 3 mm without pulling
						// the centre of the lip seam or the Cupid's bow across.
						mx *= 1.0 - 0.11 * relax * smoothstep(0.30, 0.95, mx);
						float width = max(0.0, 1.0 - mx * mx);
						float seam = -0.305 + mx * mx * (trait - 0.33) * 0.019 + uv.x * (0.04 - trait * 0.08);
						// Lift the outer third with the cheek. Let the two
						// corners engage unevenly, releasing during speech.
						float still = small * quiet;
						// Keep the close profile for speech. At five metres a
						// one-sided lift would otherwise disappear into one pixel.
						vec3 weights = mix(vec3(0.012, 0.006, 0.018), vec3(0.013, 0.019, 0.012), small);
						float lift = quiet * (weights.x * rest.x + weights.y * side) + weights.z * smile;
						lift += relax * (0.009 + 0.004 * small - lift);
						seam += smoothstep(0.12 - 0.06 * small, 1.0 - 0.18 * small, mx) * lift;
						seam -= quiet * mx * mx * (trait - 0.33) * 0.013;
						float bow = 1.0 - smoothstep(0.0, 0.28, abs(mx - 0.26));
						// Central upper-lip fullness dips into the contact line.
						// Fade to the existing corner positions during speech.
						seam += (0.005 * bow - 0.0035 + still * 0.0025 * (bow - 0.5)) * width;
						// The jaw bone already stretches the strip between the lips.
						// Open a narrow gap in rest UVs, keeping the corners sealed.
						float gap = L.speech.x * width * width * (0.012 + 0.002 * L.speech.y);
						float dy = q.y - seam + gap * 0.25;
						// At a grazing angle one pixel can span both sides of
						// the lip seam. Filter its coverage in rest UV space.
						float feather = min(0.5 * fwidth(dy), 0.010) * smoothstep(0.0, 0.003, gap);
						float edge_y = abs(dy) - gap;
						float fullness = 0.85 + 0.42 * trait - 0.10 * age;
						float height = (dy > 0.0 ? 0.025 + 0.008 * bow : 0.034 + 0.005 * bow) * fullness * width - gap * 0.72;
						float lips = 1.0 - smoothstep(-0.004, 0.009, edge_y - height);
						lips *= 1.0 - smoothstep(0.82, 1.1, mx);
						if (L.stubble > 0.0) {
							// The beard line dips beside the mouth, then climbs
							// toward the ear. Keep the upper lip and chin covered.
							float offset = q.x - 0.157;
							float dip = max(0.0, 1.0 - 45.0 * offset * offset);
							float jaw = smoothstep(0.185, 0.3, -q.y - 0.106 * dip * dip) * (1.0 - lips);
							jaw *= (0.64 + 0.84 * grain) * smoothstep(0.06, 0.12, around);
							albedo *= 1.0 - jaw * L.stubble * vec3(0.25, 0.21, 0.15);
						}
						float lower = smoothstep(-0.032, -0.013, dy + gap);
						// Vary the reflected band across the curved lower lip.
						float roll = lower * (0.50 + 0.50 * width);
						vec3 tint = L.lip * (dy > 0.0 ? 0.59 + 0.12 * width : 0.62 + 0.51 * roll);
						// The wet lower lip catches light, the upper lip
						// faces down, and the corners sink into the cheeks.
						float highlight = width * (1.0 - smoothstep(0.0, 0.017, abs(dy + gap + 0.019)));
						tint *= vec3(1.13, 0.88, 0.93) + (0.31 + 0.52 * still) * highlight;
						float row = max(face_pixel.y, 0.02);
						float parted = 0.0;
#ifdef HH_RESTING_FACE
						// On a small closed mouth the vermilion and neighbouring
						// skin share pixels. Fade before the stubble rim takes
						// over or a single sample can flash during a camera pan.
						float front_lip = still * (1.0 - smoothstep(0.96 * row, 1.37 * row, face_pixel.x));
						// The same pixel covers more lip as the head turns.
						// Narrow the shadow of a relaxed opening in that view.
						parted = mix(still, front_lip, 0.45) * smoothstep(0.41, 0.81, -rest.x) * width * width;
						tint *= vec3(1.0) + front_lip * vec3(-0.16, 0.08, 0.065);
						// Break up the lit shelf between the nose and Cupid's bow.
						float groove = hh_ellipse(vec2(mx, dy), vec2(0.0, 0.065), vec2(0.47, 0.057), 0.82);
						albedo *= 1.0 - 0.26 * front_lip * groove;
#endif
						// A closed lower lip casts a short soft shadow in
						// the hollow above the chin. Leave its edge lit.
						float shade = 1.0 - smoothstep(0.0, 0.029, abs(dy + 0.055 * fullness));
						albedo *= 1.0 - 0.48 * still * shade * width * width;
						// The raised corner compresses into the cheek. Let the
						// opposite end fade earlier as the lip relaxes, leaving
						// the centre and the opening during speech intact.
						float compression = clamp(8.0 * lift, -0.15, 0.15);
						float taper = still * smoothstep(0.16, 0.84, mx - compression);
						float corner_width = 0.22;
#ifdef HH_RESTING_FACE
						// In profile the near corner shares a pixel with the
						// crease. Spread its shadow slightly into the cheek.
						// Stubble has its own grazing response below.
						if (L.stubble == 0.0) {
							float profile = smoothstep(0.22, 0.70, -sign(uv.x) * L.eye_side);
							// At street scale the outer lip shares a pixel with
							// skin. Preserve part of its shadow into each corner
							// without thickening the seam in profile.
							taper *= 0.50 - 0.32 * profile;
							corner_width += still * (0.06 + 0.07 * profile);
						}
#endif
						lips *= 1.0 - 0.42 * taper;
						albedo = mix(albedo, tint, lips);
						float corner = hh_ellipse(vec2(mx, dy), vec2(0.91, -0.003), vec2(corner_width, 0.017), 0.73);
						// Light falls off into the corners as the lips part.
						// Reuse the lip and crease masks to keep the centre roll lit.
						float recess = (1.0 - small) * (1.0 - quiet) * max(lips, corner) * (1.0 - width);
						occl *= 1.0 - 0.86 * recess;
						albedo *= 1.0 - 0.38 * corner * (1.0 - taper) - 0.41 * recess;
						// Let the lower lip drop more than the upper. Only
						// speech can expose the teeth or open the jaw.
						float contact = abs(dy + 0.006 * parted) - gap - 0.010 * parted;
						float edge = 0.009 + 0.006 * small + feather + 0.005 * parted;
						float mouth = 1.0 - smoothstep(0.0008 - feather, edge, contact);
						// The jaw already stretches the lip rows. In a small
						// speaking face a pixel often spans *both* edges of
						// the opening. Integrate that interval once, including
						// a millimetre of contact shadow across the two rims.
						float aperture = gap + 0.002;
						float cover = min(2.0 * aperture, aperture + 0.5 * row - abs(dy));
						float opening = smoothstep(0.0, 0.006 + 0.65 * feather, gap);
						float exposed = small * opening;
						mouth = mix(mouth, clamp(cover / row, 0.0, 1.0), exposed);
						mouth *= 1.0 - smoothstep(0.9, 1.08, mx);
						mouth *= 1.0 - 0.6 * taper;
						// The cavity replaces the covered fraction below.
						// Leave the uncovered lip catching light at its edge.
						albedo *= 1.0 - (0.42 + 0.34 * width) * mouth * (1.0 - exposed);
						sss *= 1.0 - 0.58 * mouth;
						rough = mix(rough, 0.38, lips);
						// At a grazing angle the lower lip and the stubble below
						// share a pixel. Keep the contact dull and return light
						// to the rounded surface immediately below the crease.
						if (L.stubble > 0.0 && still > 0.0) {
							float side_view = smoothstep(1.12 * row, 1.86 * row, face_pixel.x);
							float rim = still * side_view * smoothstep(0.0, 0.7, L.stubble)
									* (1.0 - smoothstep(0.76, 1.48, mx));
							float fold = rim * (1.0 - smoothstep(0.002, 0.023, abs(dy)));
							rough = mix(rough, 0.85, fold);
							spec *= 1.0 - 0.71 * fold;
							occl *= 1.0 - 0.41 * fold;
							// Keep the crease narrow. Share the reflected light
							// between the wet rim and the hollow below it when
							// the stubble and the lip fall in the same pixel.
							albedo *= 1.0 - 0.40 * fold;
							albedo *= 1.0 + 0.45 * rim * shade;
							albedo += L.skin * rim * 0.34 * (1.0 - smoothstep(0.0, 0.024, abs(dy + 0.033)));
						}
						if (gap > 0.0 && mouth > 0.0) {
							float inside = opening * mouth;
							// The incisors sit behind the lip. Their lower edge follows
							// the dental arch independently of the moving lip bow.
							float tooth_y = q.y + 0.305 - 0.008 * mx * mx;
							// Soften the junction of the central incisors at distance.
							float join_width = 0.006 + min(feather, 0.006);
							float join_shadow = 1.0 - smoothstep(0.0, join_width, q.x);
							tooth_y -= 0.0009 * join_shadow;
							float enamel = smoothstep(-0.002 - feather, 0.002 + feather, tooth_y);
							enamel *= smoothstep(0.0015, 0.005, gap) * (1.0 - smoothstep(0.32, 0.69, mx));
							enamel *= 1.0 - smoothstep(-0.002 - feather, 0.003 + feather, dy - gap);
							enamel *= 1.0 - smoothstep(-0.25, 0.65, L.speech.y);
							vec3 cavity = mix(vec3(0.064, 0.013, 0.014), vec3(0.018, 0.003, 0.005), smoothstep(-gap, 0.0, dy));
							albedo = mix(albedo, mix(cavity, vec3(0.31, 0.22, 0.15), enamel * (1.0 - 0.18 * join_shadow)), inside);
							sss *= 1.0 - inside;
							spec *= 1.0 - 0.9 * inside;
						}
					}
					if (q.y > 0.0 && q.y < 0.15 && q.x < 0.26) {
						// The wider inner head follows the rim down toward the
						// bridge. The finer outer hairs thin out over the arch.
						float bx = (q.x - 0.144) / 0.1;
						float medial = small * (1.0 - smoothstep(-0.76, -0.06, bx));
						// Vary the inner slope independently of the resting height.
						// Ease the dip on a glance, leaving room for the listener's
						// brow lift. Use stable traits so the brow stays off the
						// syllable rhythm of the jaw.
						float ease = small * (1.0 - smoothstep(-0.74, 0.22, bx));
						ease *= (0.36 + 0.64 * hh_hash(rest.xz)) * (1.0 - 0.45 * L.attention.z);
						float brow_y = 0.068 + trait * 0.019 - (0.010 + 0.019 * trait) * bx * bx + 0.005 * bx + uv.x * 0.018;
						brow_y += 0.016 + 0.006 * small + (0.014 * rest.y + 0.009 * side) * (1.0 - 0.44 * bx);
						brow_y += 0.017 * L.attention.z * (0.9 - 0.27 * bx + uv.x);
						brow_y += 0.032 * ease - (0.010 - 0.006 * trait) * medial;
						float dy = q.y - brow_y;
						float tail = smoothstep(0.0, 1.0, bx);
						// Spread the unresolved hairs up from the moving root.
						// Leave the lower edge clear of the lid as the brow drops.
						float arch = mature * (1.0 - tail);
						float rise = 0.0025 * arch;
						float bw = (0.009 + 0.005 * trait + 0.002 * grain + 0.003 * small) * (1.0 - tail);
						float feather = 0.007 + 0.005 * small + 0.003 * medial;
						float taper = smoothstep(-1.0 - 0.24 * small, -0.62, bx) * (1.0 - smoothstep(0.69, 1.06, bx));
						taper *= smoothstep(0.0, 0.018, min(q.y, 0.15 - q.y));
						float brow = taper * (1.0 - smoothstep(-feather, feather + 0.001, abs(dy - rise) - rise - bw - 0.002 * medial));
						// Inner hairs point up, then sweep down past the arch.
						// At street scale fade the tips into the skin and keep
						// a darker root even when the scalp has gone grey.
						float tips = clamp(0.5 - 32.0 * dy * bx, 0.0, 1.0);
						float density = 0.77 + 0.12 * grain - 0.22 * small + 0.15 * medial;
						density -= small * (0.11 * tips + 0.06 * tail);
						density += arch * (0.075 + 0.045 * medial);
						vec3 root = min(L.hair * 0.85, L.skin * (0.45 - mature * (0.14 + 0.13 * medial)));
						albedo = mix(albedo, root, brow * density);
						// Carry the penumbra below the moving arch. Let it
						// narrow into the tail and stop above the lash.
						float shelter = 0.30 * medial * (1.0 - 0.5 * ease) + 0.145 * arch;
						occl *= 1.0 - shelter * taper * (1.0 - smoothstep(0.0, 0.047 + 0.019 * arch, abs(dy + 0.017)));
						// On a smooth lid the brow ridge still shades the hollow
						// above the lash. Follow the moving arch, leaving the margin
						// lit where it rolls forward. A deeper fold already casts
						// this shadow through the occlusion term above.
						float under_brow = smoothstep(0.018, 0.054, min(q.y, 0.016 - dy));
						// Shade the inner corner more deeply as it meets the bridge.
						albedo *= 1.0 - (0.15 + 0.26 * medial) * (small - mature) * taper * hollow * under_brow;
					}
					// At a grazing angle the canthus and the lash merge into
					// one sample. Carry the skin fold a little farther toward
					// the temple and lift the outer end with the cheek.
					if (q.x > 0.171 && q.x < 0.294 && abs(q.y) < 0.047) {
						float slant = smoothstep(0.80 * face_pixel.y, 1.28 * face_pixel.y + 0.001, face_pixel.x);
#ifdef HH_RESTING_FACE
						// The near eye can turn into profile without a strong
						// UV gradient. Recover its shadow inside the original
						// fold so the upper tip still fades into the temple.
						float side = -sign(uv.x) * L.eye_side;
						slant = max(slant, smoothstep(0.12, 0.55, side));
#endif
						float line = 0.002 + 0.09 * (q.x - 0.232) + 0.006 * smile;
						float canthus = hh_ellipse(q, vec2(0.232, line), vec2(0.034, 0.016), 0.78);
						// A lash still shades the outer corner on smooth skin.
						// A deeper crease adds shadow as the face ages.
						albedo *= 1.0 - (0.56 * small + 0.12 * mature) * slant * canthus;
					}
					if (abs(q.y) < 0.08 && abs(q.x - socket.x) < 0.073) {
						// Partners share a turn clock but still blink independently.
						float beat = fract(TIME / (3.05 + 2.2 * trait) + trait);
						float blink = smoothstep(0.0, 0.017, beat) * (1.0 - smoothstep(0.021, 0.052, beat));
						// Temporal reconstruction can retain the previous iris
						// or lash. At street scale lead both parts of the blink.
						float turn = abs(L.turn_blink);
						float closing_lead = 0.65;
						// The lifting lid eases out with a cubic. Separate the
						// two curves so overlapping blinks meet continuously.
						blink += (beat < 0.021 ? closing_lead : -1.0 - blink) * small * blink * (1.0 - blink);
						turn += (L.turn_blink >= 0.0 ? closing_lead : -1.0 - turn) * small * turn * (1.0 - turn);
						blink = max(blink, turn);
						float glance = smoothstep(0.42, 0.44, beat) * (1.0 - smoothstep(0.60, 0.63, beat));
						vec2 drift = vec2((trait - 0.5) * 0.021, -0.003) * glance;
						vec2 gaze = mix(drift, L.attention.xy, L.attention.w);
						float x = (q.x - socket.x) / 0.062;
						float arc = max(0.0, 1.0 - x * x);
						float tilt = mix(-0.003, 0.007, trait) - age * 0.003;
						float lower = -0.004 + tilt * x - arc * (0.014 - 0.24 * gaze.y);
						lower += arc * 0.005 * smile;
						float follow = 0.40 * gaze.y + 0.004 * L.attention.z;
						follow += 0.008 * rest.y - 0.005 * smile;
						// The lower lid rises a little to meet the upper one.
						// Keep both corners fixed. Allow the upper lid to overlap
						// the iris a little as their edges become subpixel.
						float closing = arc * blink;
						// Most lower lid travel occurs as the lids meet.
						lower += 0.0065 * closing * blink;
						float upper = lower + arc * (0.033 + 0.007 * trait - 0.003 * small + follow) * (1.0 - blink);
						// Filter the two lids separately. A narrow aperture can
						// fall between pixel centres, a closed one stays closed.
						float pixel = 0.0025 + 0.0075 * small;
						float above_lower = smoothstep(-pixel, pixel, q.y - lower);
						float eye = above_lower - smoothstep(-pixel, pixel, q.y - upper);
						vec2 pupil = vec2(sign(uv.x) * socket.x, 0.001) + gaze;
						float radius = length(uv - pupil);
						// Shade the exposed curve and inner corner when looking aside.
						vec3 color = mix(vec3(0.11, 0.061, 0.05), vec3(0.28, 0.255, 0.23), arc * smoothstep(-1.0, -0.57, x));
						color *= 0.63 + 0.37 * smoothstep(0.0, 0.012, q.y - lower);
						// At distance the lid casts a continuous shadow across
						// the narrow ends of the eye, beyond the edge of the iris.
						color *= 1.0 - 0.18 * small * (1.0 - arc);
						vec3 iris = mix(L.iris, vec3(dot(L.iris, vec3(0.3, 0.6, 0.1))), 0.23);
						// A centred iris can occupy just two dark columns. Blend
						// the rim there, keeping it distinct against the exposed
						// white of the eye as the pupil reaches either corner.
						float centred = 1.0 - smoothstep(0.004, 0.024, abs(gaze.x));
						// Smooth, exposed lower rims return light mainly at the
						// corners. As a fold forms, keep the softer lid response.
						float clear_rim = 1.0 - smoothstep(0.0, 0.17, age);
						// A sideways glance leaves a narrow crescent of white.
						// Filter its boundary as it crosses a pixel, keeping
						// the darker centre of a forward-looking eye distinct.
						float aside = smoothstep(0.0, 0.6, 1.0 - centred);
						float limbus = pixel + small * mix(0.005, 0.019, aside);
						float pigment_width = limbus;
#ifdef HH_RESTING_FACE
						// Soften the bright flanks of a steady gaze. Back off
						// with the gaze weight as the eyes return to drift.
						// Keep the sharper footprint for the cornea and lids.
						float steady = small * (1.0 - blink) * (1.0 - aside) * L.attention.w;
						pigment_width += 0.026 * clear_rim * steady;
#endif
						float ring = 0.026 + 0.0038 * small * clear_rim;
						float rim = smoothstep(ring - limbus, ring + limbus, radius);
						float pigment = smoothstep(ring - pigment_width, ring + pigment_width, radius);
						color = mix(iris * mix(0.83, 0.38, smoothstep(0.015, 0.025, radius)), color, pigment);
						color = mix(vec3(0.006 + (0.025 - 0.006 * clear_rim) * small), color, smoothstep(0.011 - pixel, 0.011 + pixel, radius));
						color *= 0.52 + 0.48 * smoothstep(0.0, 0.022, upper - q.y);
						// Preserve catchlight energy as its footprint shrinks
						// below one pixel, avoiding isolated white flashes.
						float spread = 1.0 + 1.9 * small;
						color += vec3(0.39 / (spread * spread)) * hh_ellipse(uv, pupil + vec2(-0.007, 0.007), vec2(0.005 * spread), 0.52);
						float edge = 1.0 - smoothstep(0.83, 1.15, abs(x));
						// A closed lash should narrow to a line at street scale.
						float lash_width = 0.010 + (0.026 + 0.006 * abs(x)) * small * (1.0 - 0.53 * blink);
						float lash = 1.0 - smoothstep(0.0025, lash_width, abs(q.y - upper));
						// The filtered upper lash can spill onto skin below the
						// eye corners. Keep the lower margin tied to the lid.
						float open_lid = small * (1.0 - blink);
						lash *= 1.0 - open_lid * (1.0 - above_lower) * (0.80 - 0.60 * arc);
						// Under the brow arch more of the outer lid is exposed.
						// Let the crease rise with that brow, fading on closure.
						float arch = open_lid * clamp(0.48 + 0.92 * x, 0.0, 1.0);
						arch *= 0.70 + 0.20 * rest.y + 0.10 * side;
						float fold_y = upper + 0.012 + 0.012 * trait + 0.021 * closing + 0.0053 * arch;
						float crease = (1.0 - 0.78 * blink) * (1.0 - smoothstep(0.001, 0.009, abs(q.y - fold_y)));
						// On smooth skin the wet rim and its shadow are less than
						// a pixel apart at street scale. Let their footprints overlap
						// instead of drawing a second lash below the opening.
						// A glance exposes more of the bright rim beside the
						// pupil. Spread that light over a wider patch of skin.
						float overlap = open_lid * clear_rim * (1.0 - 0.70 * centred * centred);
						float bag = 1.0 - smoothstep(0.0, 0.018 + 0.008 * overlap,
								abs(q.y - lower + 0.023 - 0.008 * overlap));
#ifdef HH_RESTING_FACE
						// When the lid faces us the folded skin can share a pixel
						// with the lash. Fade that shadow towards the cheek.
						float front_lid = 1.0 - smoothstep(0.0, 0.34, abs(L.eye_side));
						bag *= 1.0 - 0.46 * arc * open_lid * centred * front_lid;
#endif
						// A mature lower lid rolls into the tear trough farther
						// below the lash. Broaden the lit arc as it descends.
						// Follow the cheek up and ease back during a blink.
						float softening = mature * (1.0 - blink);
						float shelf = softening * (1.0 - 0.60 * smile);
						// Where the wet rim overlaps the trough, carry the reflected
						// light slightly lower so the two highlights do not stack.
						// Taper to zero at the socket boundary (y = -0.080)
						// with the same smoothstep as the arc.
						float distance_to_roll = abs(q.y - lower + 0.020 + 0.017 * shelf + 0.015 * overlap);
						float roll = 1.0 - smoothstep(0.0, 0.032, max(distance_to_roll, -2.0 * q.y - 0.128));
						float lower_roll = open_lid * mix(arc, 1.0, 0.72 * shelf) * roll * (0.94 + 0.15 * x);
						// The rounded margin of a younger lid catches sky closer
						// to the opening. Fade before the trough and as it shuts.
						float margin = open_lid * (1.0 - age) * (1.0 - above_lower);
						margin *= (0.85 + 0.12 * x) * (1.0 - 0.84 * overlap)
								* (1.0 - smoothstep(0.0, 0.026 + 0.029 * overlap, lower - q.y));
						float lid = 1.0 - smoothstep(0.008, 0.032, abs(q.y - upper - 0.026));
						lid *= 1.0 - smoothstep(0.07, 0.08, q.y);
						// Keep the lash dark at its root.
						// The upper lid catches sky as it replaces the iris.
						// A closed lash shares a pixel with that exposed skin.
						float seal = small * blink * blink;
						float plane = max(arch, 0.80 * seal) * lid;
						lash *= 1.0 - 0.54 * seal;
						lash *= 1.0 - 0.42 * plane;
						// The brow blocks more skylight near the corners. Keep a
						// narrow lit plane above the lash in direct sun.
						float lid_falloff = 1.0 - smoothstep(0.017, 0.052, abs(q.y - upper));
						float corner = (1.0 - arc) * lid_falloff;
						float cover = small * edge * (0.16 * lid + 0.14 * corner);
						occl *= 1.0 - cover;
						albedo *= 1.0 + (0.24 + 0.14 * small) * edge * lid;
						// Keep a narrow lash visible out to the temple without
						// widening the shadow above or below the corner.
						float lash_tip = softening * smoothstep(0.29, 0.71, x) * lash;
						float outer = (softening - lash_tip) * rim;
						// Ease the dark fold in proportion to its depth. Use
						// ambient light for the rest so sunlit skin stays soft.
						// When the rim covers the trough in a sideways glance,
						// carry its light onto the cheek-facing side of the roll.
						albedo *= 1.0 - edge * ((0.87 - 0.16 * small - 0.14 * outer) * lash
								+ (0.34 - 0.27 * small) * crease + (0.09 + 0.23 * age + 0.20 * open_lid - 0.29 * overlap) * bag
								- (0.012 + 0.288 * age + 0.11 * shelf + 0.21 * overlap * (1.0 - centred)) * lower_roll);
						albedo *= 1.0 + 0.30 * edge * margin;
						// Resolve the reflected lid at subpixel apertures.
						// Keep the iris darker than the exposed corners during a turn.
						color = mix(color, L.skin, 0.045 * small * arc);
						albedo = mix(albedo, color * (1.0 - (0.32 + 0.24 * (1.0 - rim)) * small), eye);
						// A sideways glance exposes a narrow bright rim. A
						// forward gaze leaves a weaker, broader reflection on
						// the cheek. Both fade on closure.
						float cheek_roll = 1.0 - smoothstep(0.0, 0.018 + 0.009 * centred, abs(orbit_edge - 0.022));
						albedo *= 1.0 + (0.63 - 0.46 * centred) * arc * clear_rim * open_lid * cheek_roll;
						// Seen from the street, the upper lashes share a pixel
						// with the exposed iris. Even at the outer corner the
						// shadow should attenuate all three colour channels.
						float lash_shadow = small * edge * lash;
						albedo *= 1.0 - lash_shadow * (vec3(0.25, 0.34, 0.42) + 0.39 * eye - 0.24 * outer);
						// An open eye exposes a taper of sclera. At a distance
						// the lashes merge into it before they reach the corners.
						float taper = open_lid * edge * rim;
						// At the corners only the exposed eye and its lower rim
						// can catch this light. The lash covers both on closure.
						float wet_edge = taper * clear_rim * (1.0 - arc);
						wet_edge *= mix(margin, 1.0, eye);
						albedo *= 1.0 - (0.55 * small - 0.22 * softening) * edge * corner * (1.0 - 0.56 * taper);
						// Keep the upper lash dark along its arc even when the
						// iris slides aside and exposes brighter sclera.
						albedo *= 1.0 + (0.56 - 0.30 * arc - 0.28 * lash_tip) * taper * lash;
						rough = mix(rough, 0.23 + 0.61 * small, eye);
						sss *= (1.0 - eye) * (1.0 - edge * lash);
						// The unresolved lid shares the eye's skylight. Reduce
						// lash glare and spread the corneal reflection across the pixel.
						float exposed = mix((1.0 - 0.35 * age) * lower_roll, 1.0, margin);
						occl = mix(occl, 1.0, edge * max(max(eye, small * lash), max(exposed, plane)));
						// At street distance reflected light across the cornea
						// can wash out the two pixels carrying the gaze. Hold
						// the iris dark under the lids, leaving the corners lit.
						float core = small * (1.0 - rim);
						// The lower lid returns warm light below the lash. Keep
						// the pupil in shadow during glances and hide it on closure.
						float bounce = smoothstep(0.0, 0.034, upper - q.y);
						float reflected = (0.85 + centred * (0.60 + 0.64 * mature + 2.80 * bounce)) * core * eye;
						reflected *= 1.0 - 0.46 * clear_rim * core;
						albedo += vec3(0.023, 0.008, 0.001) * reflected;
#ifdef HH_RESTING_FACE
						// When the brow shades the eye, the lower lid still reflects
						// some light onto the cornea. Keep the sunlit iris dark.
						float shelter = smoothstep(0.0, 0.24, -L.eye_up);
						// The near eye also picks up the cheek in the outer
						// curve of the cornea, especially at grazing angles.
						float oblique = smoothstep(0.18, 0.64, -sign(uv.x) * L.eye_side);
						// Both the incoming and outgoing light pass the opening.
						float cheek_light = (0.024 + 0.065 * oblique) * steady * (1.0 - blink);
						albedo += L.skin * (clear_rim * (0.39 * shelter + cheek_light) * reflected);
#endif
						// Let the skin tint the light from the lower lid and
						// exposed corners. The sky contribution is less red.
						// Keep the pupil dark as the iris moves under the lid.
						float return_light = edge * open_lid * (0.32 + 0.68 * rim);
						// The light strip along the lid is narrower than
						// the exposed white. Soften their combined highlight.
						float visible_rim = (1.0 - 0.47 * aside * rim) * rim;
						return_light *= (1.0 - eye * (1.0 - visible_rim)) * (1.0 - 0.68 * lash_tip);
						return_light *= 0.26 * lash + (0.65 + 0.12 * x) * (bounce * eye + margin);
						occl = mix(occl, 1.0, return_light);
						return_light += 0.40 * wet_edge * (1.0 - lash);
#ifdef HH_RESTING_FACE
						// When the iris is centred, let the exposed corners
						// catch the lower rim without lighting the pupil.
						return_light += 2.3 * wet_edge * bounce * steady * eye;
#endif
						albedo += return_light * (vec3(0.072, 0.033, 0.006) + 0.27 * L.skin);
						// During a turn, shade the narrowing opening and nearby
						// skin under the upper lid. Keep spontaneous blinks alone
						// unchanged and fade out when either blink shuts the eye.
						albedo *= 1.0 - 2.1 * (arc * turn) * open_lid * lid_falloff;
						// At street scale the pupil shares a pixel with the lid.
						// Keep a little reflected light in the deepest shadows
						// so temporal reconstruction does not retain black flecks.
						albedo += 0.72 * core * eye * max(0.080 * L.skin - albedo, vec3(0.0));
						spec = mix(spec * (1.0 - 0.64 * lash_shadow), 0.162 + 0.70 * small - 0.84 * core, eye);
					}
				}
			}
		}
		if (L.detail > 0.5) {
			albedo *= mix(0.946, 1.053, grain);
		}
	}
	if (cloth_k > 0.5) {
		// Weave / knit micro texture and a faint seam line at the sides.
		if (L.detail > 0.5) {
			float n = hh_noise(vec2(around * 420.0, coord * 260.0));
			albedo *= mix(0.9, 1.06, n);
		}
		rough = 0.86;
		spec = 0.22;
		float seam = 1.0 - smoothstep(0.0, 0.006, min(abs(around - 0.0), min(abs(around - 0.5), abs(around - 1.0))));
		albedo *= 1.0 - 0.12 * seam;
		// Rain darkens fabric outdoors.
		albedo *= mix(1.0, 0.62, clamp(ur_wetness, 0.0, 1.0) * L.outdoors);
		rough = mix(rough, 0.55, clamp(ur_wetness, 0.0, 1.0) * L.outdoors);
	}
	occl *= ao < 0.9 && part < 0.5 ? mix(0.7, 1.0, ao) : 1.0;
	if (part > 8.5 && part < 9.5) {
		occl *= mix(0.8, 1.0, ao);
		if (L.detail > 0.5 && around > 0.7) {
			// Pinna UVs run forward and up from the ear centre. Shelter
			// the bowl below the ridge, leaving the rim and lobe lit.
			float bowl = hh_ellipse(uv, vec2(0.006, -0.013), vec2(0.042, 0.063), 0.57);
			bowl *= 1.0 - smoothstep(0.10, 0.76, ao);
			occl *= 1.0 - 0.34 * bowl;
			spec *= 1.0 - 0.58 * bowl;
			sss *= 1.0 - 0.35 * bowl;
		} else if (L.detail > 0.5 && uv.y < -0.20) {
			// The jaw rises towards the ear. Move the sheltered side of
			// this plane back from the chin and into the upper throat.
			float under = uv.y + 0.296 + 0.89 * around;
			float shelter = smoothstep(-0.03, 0.055, around) * smoothstep(-0.582, -0.468, uv.y);
			shelter *= 1.0 - smoothstep(-0.058, 0.06, under);
			// The chin projects past the neck. Ease the shadow up over
			// the underside while leaving the pad below the lips lit.
			float pad = 1.0 - smoothstep(-0.505, -0.417, uv.y);
			shelter = mix(shelter, 0.46 * pad, smoothstep(0.15, 0.22, around));
			occl *= 1.0 - 0.24 * shelter;
			albedo *= 1.0 - 0.25 * shelter;
		}
	}
}
