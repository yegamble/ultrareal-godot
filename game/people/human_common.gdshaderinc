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
	float sleeve;     // fraction of the arm covered
	float hem;        // fraction of the leg covered
	float collar;     // trunk coord (y / H) of the neckline
	float waist;      // trunk coord of the shirt / trouser boundary
	float stubble;    // 0..1 darker lower face (adult men without a beard)
	float outdoors;   // 1 = gets wet in rain
	float detail;     // 1 near (full face), 0 crowd
};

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
	if (part < 0.5) {
		// Trunk (below the head): neck skin above the collar, then top, then bottom.
		float front = smoothstep(0.1, 0.25, around) - smoothstep(0.25, 0.4, around);
		float collar = L.collar - front * 0.008;
		if (coord > collar) {
			skin = true;
		} else if (coord > L.waist) {
			albedo = L.top;
			cloth_k = 1.0;
		} else {
			albedo = L.bottom;
			cloth_k = 2.0;
		}
	} else if (part < 1.5) {
		if (coord < L.sleeve) { albedo = L.top; cloth_k = 1.0; } else { skin = true; }
	} else if (part < 2.5) {
		if (coord < L.hem) { albedo = L.bottom; cloth_k = 2.0; } else { skin = true; }
	} else if (part < 3.5) {
		skin = true;
		occl = mix(0.85, 1.0, coord);
	} else if (part < 4.5) {
		// Shoe: upper, darker sole band, slightly lighter toe cap.
		albedo = L.shoe;
		if (uv.y < 0.16) { albedo = mix(vec3(0.05), L.shoe * 0.6, 0.4); rough = 0.8; } else { rough = 0.45; spec = 0.4; }
	} else if (part < 7.5) {
		// Hair / long hair / beard: strand noise along the fall direction.
		float strands = hh_noise(vec2(around * 380.0, coord * 18.0)) * 0.5 + hh_noise(vec2(around * 900.0, coord * 40.0)) * 0.5;
		albedo = L.hair * mix(0.72, 1.18, strands);
		rough = mix(0.42, 0.6, strands);
		spec = 0.45;
		// Shell coverage (scalp / beard area) cut with alpha scissor: crisp,
		// smooth hairline independent of the mesh rings.
		if (part < 5.5 || part > 6.5) {
			alpha = ao + (hh_noise(vec2(around * 700.0, coord * 90.0)) - 0.5) * 0.25;
			albedo *= mix(0.8, 1.0, smoothstep(0.5, 0.9, ao));
		}
	} else if (part < 8.5) {
		albedo = L.frame;
		rough = 0.3;
		spec = 0.6;
	} else if (part < 9.5) {
		skin = true;
	} else {
		float strands = hh_noise(vec2(around * 60.0, coord * 30.0));
		albedo = L.hair * mix(0.75, 1.15, strands);
		rough = 0.5;
		spec = 0.45;
	}
	if (skin) {
		albedo = L.skin;
		sss = 0.35;
		rough = 0.5;
		spec = 0.3;
		if (part > 8.5 && part < 9.5) {
			// Face, painted in face coordinates (x, y - eye) / head height,
			// on the front of the head only.
			float frontm = smoothstep(0.08, 0.16, around) * (1.0 - smoothstep(0.34, 0.42, around));
			vec2 q = vec2(abs(uv.x), uv.y);
			// Cheeks and lips.
			albedo = mix(albedo, albedo * vec3(1.04, 0.92, 0.9), hh_ellipse(q, vec2(0.2, -0.13), vec2(0.09, 0.07), 0.6) * 0.5 * frontm);
			float lips = hh_ellipse(q, vec2(0.0, -0.305), vec2(0.105, 0.034), 0.25) * frontm;
			albedo = mix(albedo, L.lip, lips * 0.85);
			float mouth = hh_ellipse(q, vec2(0.0, -0.305), vec2(0.1, 0.006), 0.5) * frontm;
			albedo = mix(albedo, L.lip * 0.35, mouth * 0.8);
			rough = mix(rough, 0.35, lips);
			// Stubble shadow on the lower face.
			float jaw = (1.0 - smoothstep(-0.3, -0.18, uv.y)) * smoothstep(-0.05, 0.25, around) * (1.0 - smoothstep(0.25, 0.55, around));
			albedo = mix(albedo, albedo * vec3(0.78, 0.78, 0.8), jaw * L.stubble * 0.55 * (1.0 - lips));
			// Nostrils.
			albedo *= 1.0 - 0.5 * hh_ellipse(q, vec2(0.045, -0.165), vec2(0.018, 0.01), 0.6) * frontm;
			// Eyebrows.
			float bx = (q.x - 0.14) / 0.09;
			float brow_y = 0.105 + 0.02 * (1.0 - bx * bx);
			float brow = (1.0 - smoothstep(0.8, 1.05, abs(bx))) * (1.0 - smoothstep(0.006 + 0.006 * (1.0 - abs(bx)), 0.014 + 0.006 * (1.0 - abs(bx)), abs(uv.y - brow_y))) * frontm;
			albedo = mix(albedo, L.hair * 0.8, brow * 0.85);
			// Eyes: sclera, iris, pupil, upper lid line.
			vec2 ec = vec2(0.139, 0.0);
			float eye = hh_ellipse(q, ec, vec2(0.052, 0.021), 0.25) * frontm * (1.0 - smoothstep(0.012, 0.02, uv.y - ec.y + 0.012 * (1.0 - pow((q.x - ec.x) / 0.052, 2.0))));
			vec3 eyecol = vec3(0.74, 0.72, 0.68);
			float iris = hh_ellipse(q, ec + vec2(0.0, -0.002), vec2(0.022, 0.022), 0.2);
			eyecol = mix(eyecol, L.iris, iris);
			eyecol = mix(eyecol, vec3(0.02), hh_ellipse(q, ec + vec2(0.0, -0.002), vec2(0.009, 0.009), 0.25));
			eyecol += vec3(0.25) * hh_ellipse(q, ec + vec2(-0.008, 0.009), vec2(0.004, 0.004), 0.5) * L.detail;
			albedo = mix(albedo, eyecol, eye);
			float lid = (1.0 - smoothstep(0.004, 0.012, abs((q.y - 0.024 + 3.0 * (q.x - 0.139) * (q.x - 0.139)) ))) * (1.0 - smoothstep(0.05, 0.075, abs(q.x - 0.139))) * frontm;
			albedo = mix(albedo, albedo * 0.35, lid * 0.8);
			rough = mix(rough, 0.15, eye);
			sss *= 1.0 - eye;
			occl = 1.0 - 0.25 * hh_ellipse(q, ec + vec2(0.0, 0.01), vec2(0.09, 0.06), 0.8) * frontm * (1.0 - eye);
		}
		// Subtle skin mottling.
		albedo *= mix(0.95, 1.04, hh_noise(uv * 70.0 + vec2(coord * 50.0)));
	}
	if (cloth_k > 0.5) {
		// Weave / knit micro texture and a faint seam line at the sides.
		float n = hh_noise(vec2(around * 420.0, coord * 260.0));
		albedo *= mix(0.9, 1.06, n);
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
	}
}
