// Near-tier procedural human (skinned by the Skeleton3D; appearance per
// MeshInstance3D through instance uniforms set by HumanRig).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

instance uniform vec4 skin_col : source_color = vec4(0.7, 0.52, 0.42, 1.0);
// Hair alpha selects short (0), dark receding (0.5), long silver or
// dark/silver tied (0.75), or other (1) scalp locks.
instance uniform vec4 hair_col : source_color = vec4(0.1, 0.06, 0.04, 1.0);
instance uniform vec4 top_col : source_color = vec4(0.3, 0.35, 0.5, 1.0);
instance uniform vec4 bottom_col : source_color = vec4(0.15, 0.17, 0.22, 1.0);
instance uniform vec4 shoe_col : source_color = vec4(0.08, 0.07, 0.07, 1.0);
instance uniform vec4 lip_col : source_color = vec4(0.62, 0.32, 0.3, 0.5);
instance uniform vec4 iris_col : source_color = vec4(0.25, 0.15, 0.08, 0.5);
instance uniform vec4 frame_col : source_color = vec4(0.05, 0.05, 0.05, 0.5);
// sleeve, hem, collar (y/H), waist (y/H)
instance uniform vec4 cloth = vec4(1.0, 1.0, 0.82, 0.58);
// stubble, outdoors, top style, bag
instance uniform vec4 misc = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 speech = vec4(0.0); // jaw, rounding, turn blink (negative on reopening), gaze weight
instance uniform vec3 lip_travel = vec3(0.0);
instance uniform vec4 folds = vec4(0.0); // left hip/knee, right hip/knee
instance uniform vec2 hem_hold = vec2(0.0);
instance uniform float satchel_travel = 0.0;
instance uniform vec4 attention = vec4(0.0); // pupil xy, brow, cheek release

uniform float sss_scale = 1.0;

#define HH_RESTING_FACE
#include "res://people/human_common.gdshaderinc"

varying vec4 v_c0;
varying flat float v_part;

void vertex() {
	v_c0 = CUSTOM0;
	v_part = CUSTOM0.x;
	// Short locks use CUSTOM0.z for fibre flow. Reuse their angular UV
	// for a soft roll over the ears, wrapping before interpolation.
	if (v_part == 5.0 && hair_col.a < 0.5) {
		float radial = abs(fract(UV.x - 0.25) - 0.5);
		float side = abs(radial - clamp(radial, 0.18, 0.25));
		float roll = 1.0 - smoothstep(0.04, 0.12, side);
		roll *= 1.0 - smoothstep(0.045, 0.135, abs(CUSTOM0.y - 0.69));
		float silver = smoothstep(0.11, 0.15, hair_col.b);
		UV.x = 0.39 * roll * silver;
		// Break up parallel bands without moving the silhouette.
		v_c0.z += 0.043 * UV.x * (hh_hash(CUSTOM0.zy) - 0.5);
		// Below the roll, negative UV.x carries skin coverage at the
		// nape. Leave the crown ribbons and the front taper alone.
		// Darker dyes already have a soft transition from the mesh.
		if (CUSTOM0.y < 0.46) {
			float taper = 1.0 - smoothstep(0.106, 0.164, radial);
			UV.x -= 0.94 * silver * taper * (1.0 - smoothstep(0.765, 1.0, CUSTOM0.w));
		}
	} else if (v_part == 5.0 && hair_col.a == 0.5) {
		// On dark receding cuts the temple and upper fades overlap
		// behind the ear. Follow the local coverage across that bend,
		// leaving more skin at the tip than under the denser tufts.
		float radial = abs(fract(UV.x - 0.25) - 0.5);
		float side = smoothstep(0.05, 0.11, radial);
		side *= smoothstep(0.45, 0.55, CUSTOM0.y) * (1.0 - smoothstep(0.73, 0.79, CUSTOM0.y));
		// Leave the darkest roots and the exposed crown alone.
		side *= smoothstep(0.33, 0.59, -UV.y) * smoothstep(-0.84, -0.78, UV.y);
		// Both ears lie a quarter turn from the nape. Fade the dense
		// tufts toward the forehead without shortening the sideburn.
		float tip = smoothstep(0.245, 0.302, radial);
		float core = smoothstep(0.46, 0.83, CUSTOM0.w) * (1.0 - tip);
		float thinning = smoothstep(0.56, 0.69, CUSTOM0.y);
		// Let the overlapping roots thin before they reach the ear.
		float rear = 1.0 - smoothstep(0.15, 0.193, radial);
		float dense = mix(0.37 - 0.15 * rear, 0.53 - 0.025 * rear, thinning);
		float scalp = mix(0.98, dense, core);
		// At the upper corner the forward tufts are already sparse.
		// Continue their fade even after the dense band has ended.
		UV.y = mix(UV.y, -scalp, max(side, tip * thinning));
		// Let scalp show through the last short fibres before coverage
		// falls below the cutout. Keep the dense band against the ear.
		float sparse = smoothstep(0.61, 0.79, CUSTOM0.y) * (1.0 - smoothstep(0.46, 0.89, CUSTOM0.w));
		// Behind the ear the light scalp cuts into the dark band.
		// Carry a trace of the roots into the last visible row.
		UV.y = mix(UV.y, -1.0 + 0.07 * rear, sparse);
		// Flow uses CUSTOM0.z. Carry the gap fraction in the spare
		// angular coordinate. Overlapping roots expose less skin than
		// the thinner temple hairs, even when the tufts share a pixel.
		UV.x = 0.56 - mix(0.35, 0.21, thinning) * core * side * rear;
	}
	// The jaw opens independently. Push the lip pad along the head
	// axis for rounded sounds and draw it back slightly when spread.
	// The front arc excludes ears and the matching UVs on the nape.
	// Keep the moustache attached as the underlying skin moves.
	if (speech.y != 0.0 && (v_part == 9.0 || v_part == 7.0) && CUSTOM0.z > 0.10) {
		float pad = 1.0 - smoothstep(0.018, 0.075, abs(UV.y + 0.304));
		pad *= 1.0 - smoothstep(0.024, 0.112, abs(UV.x));
		VERTEX += lip_travel * pad;
	}
	// On a hoodie the shoulder seam runs from the collar to the
	// armhole. Keep it in the shirt's rest coordinates as the arm lifts.
	if (v_part == 0.0 && misc.z == 5.0 && CUSTOM0.y < cloth.z && CUSTOM0.y > cloth.z - 0.17) {
		float drop = 1.75 * (cloth.z - CUSTOM0.y);
		float x = abs(UV.x);
		float yoke = smoothstep(0.048, 0.115, x) * smoothstep(0.03, 0.085, abs(UV.y));
		yoke *= smoothstep(0.032, 0.073, drop) * (1.0 - smoothstep(0.19, 0.29, drop));
		float seam = x - (0.062 + drop * (0.64 - 0.69 * drop));
		// Compare skinned depth with the same panel at rest, scaling
		// both by height. A shoulder moving forward gathers the front
		// while releasing the back. Limit the response during a bend.
		float draw = (VERTEX.z * CUSTOM0.y - UV.y * VERTEX.y / 1.75) * sign(UV.y);
		// Opposite hip flexion draws the fabric diagonally. Pivot the
		// loose fold near the armhole, leaving the sewn edge in place.
		// Reverse on the back panel. Equal hip flexion adds no twist.
		float twist = 0.32 * (folds.z - folds.x) * sign(UV.x * UV.y);
		float gather = clamp(0.66 + 7.0 * draw + twist, 0.30, 1.0);
		float pitch = 0.54 + twist;
		float line = drop + pitch * (x - 0.17) - 0.1712 + 0.023 * gather;
		// Parallel profiles for the seam, its rolled edge and the fold.
		vec3 widths = vec3(0.025, 0.032, 0.046);
		vec3 t = clamp(vec3(seam, seam + 0.024, line) / widths, vec3(-1.0), vec3(1.0));
		vec3 mask = 1.0 - smoothstep(vec3(0.0), vec3(1.0), abs(t));
		vec3 height = vec3(-0.0025, 0.003, -0.004 * gather);
		VERTEX += NORMAL * (yoke * dot(height, mask));
		v_c0.w -= yoke * (0.58 * mask.x + 0.36 * gather * mask.z);
		// Negative slopes of the same profiles turn the normal toward
		// the lowered fabric. Soften on a coarse skinned triangle.
		vec3 slope = height * (6.0 * t * (1.0 - abs(t))) / widths;
		vec2 tilt = (slope.x + slope.y) * vec2(1.0, 0.64 - 1.38 * drop);
		tilt += slope.z * vec2(pitch, -1.0);
		tilt.x *= sign(UV.x);
		NORMAL = normalize(NORMAL + vec3(tilt * (0.65 * yoke), 0.0));
	}
	// A rising thigh pushes its own front panel out. Fade at the waist
	// and side seam. The opening and relief follow the same hip load.
	if (v_part == 0.0 && (misc.z == 4.0 || misc.z == 6.0) && UV.y > 0.0) {
		float height = (CUSTOM0.y - cloth.w) / (cloth.z - cloth.w);
		float hem = smoothstep(-0.007, 0.004, height) * (1.0 - smoothstep(0.035, 0.34, height));
		float load = UV.x > 0.0 ? folds.x + hem_hold.x : folds.z + hem_hold.y;
		float swing = load * hem * smoothstep(0.0, 0.085, UV.y);
		float edge = abs(UV.x) - (1.0 - CUSTOM0.w);
		VERTEX += NORMAL * (0.009 * swing * smoothstep(-0.012, 0.022, edge));
		v_c0.w -= 0.016 * swing;
	}
	// Scale the skinned folds and their shadow together. Keep the front
	// of a bent knee taut while the fabric behind it gathers.
	if (v_part == 2.0 && abs(UV.x) > 1.5) {
		vec2 flex = UV.x > 0.0 ? folds.xy : folds.zw;
		float amount = mix(0.24, 1.28, flex.x);
		if (CUSTOM0.y > 0.75) {
			amount = mix(1.0, 0.60, flex.y);
		} else if (CUSTOM0.y > 0.32) {
			float front = 1.0 - smoothstep(0.0, 0.25, abs(CUSTOM0.z - 0.25));
			amount = mix(0.45, 1.32, flex.y) * (1.0 - front * flex.y);
		}
		VERTEX += NORMAL * (UV.y * (amount - 1.0));
		v_c0.w = 1.0 - (1.0 - CUSTOM0.w) * amount;
	}
	if (v_part == 11.0 && misc.y < 0.5) { VERTEX = vec3(0.0); }
}

void fragment() {
	HumanLook L;
	L.skin = skin_col.rgb;
	L.hair = hair_col.rgb;
	L.top = top_col.rgb;
	L.bottom = bottom_col.rgb;
	L.shoe = shoe_col.rgb;
	L.lip = lip_col.rgb;
	L.iris = iris_col.rgb;
	L.frame = frame_col.rgb;
	L.cut = misc.z;
	L.bag = misc.w * misc.y;
	L.satchel_travel = satchel_travel;
	L.sleeve = cloth.x;
	L.hem = cloth.y;
	L.collar = cloth.z;
	L.waist = cloth.w;
	L.stubble = misc.x;
	L.outdoors = misc.y;
	L.detail = 1.0;
	L.speech = speech.xy;
	L.crowd_eye_y = 0.0;
	L.eye_up = dot(NORMAL, VIEW_MATRIX[1].xyz);
	// Horizontal turn relative to the sightline, even off camera centre.
	L.eye_side = NORMAL.x * VIEW.z - NORMAL.z * VIEW.x;
	L.turn_blink = speech.z;
	L.attention = vec4(attention.xyz, speech.w);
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
	float through = v_part > 4.5 && v_part < 6.5 ? 1.25 : 0.25;
	float scatter = sss * sss_scale;
	if (v_part > 8.5 && v_part < 9.5) {
		if (v_c0.z > 0.5) {
			// The ear has a separate UV chart. Transmit light through
			// the rim while retaining the dark folds in the bowl.
			through += 0.9 * v_c0.w;
		} else if (UV.y > 0.16) {
			// Screen-space diffusion leaves rings inside exposed scalps
			// against sky. Fade it as a pixel spans 1.5 to 4 mm of skin.
			float focal_px = 0.5 * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]);
			float unresolved = smoothstep(0.0015 * focal_px, 0.004 * focal_px, -VERTEX.z);
			scatter *= 1.0 - 0.78 * unresolved * smoothstep(0.16, 0.31, UV.y);
		}
	}
	SSS_STRENGTH = scatter;
	AO = occl;
	AO_LIGHT_AFFECT = 0.3;
	BACKLIGHT = vec3(sss * through) * alb;

	if (v_part == 5.0 && hair_col.a == 0.5) {
		// The darkest cropped fibres expose skin between tufts.
		// -UV.y is the minimum scalp coverage before root thinning.
		// Keep the scalp's transmitted light without blending bright
		// sky into the hair through screen-space diffusion.
		float skin = -UV.y;
		float gaps = UV.x * (1.0 - skin);
		// A cutout at the temple used to end the sky reflection in
		// one row. Let exposed scalp reflect like the adjacent skin
		// while dense areas retain the variation along each lock.
		ROUGHNESS = mix(rough, 0.50, skin);
		SPECULAR = mix(spec, 0.30, skin);
		// Short dark roots screen the red light from the scalp.
		// Preserve the bare skin colour at the thinning upper edge.
		float cover = 1.0 - smoothstep(0.66, 0.84, skin);
		vec3 roots = L.skin;
		roots.r = mix(roots.r, roots.g, 0.50 * cover);
		ALBEDO = mix(alb, roots, gaps);
		BACKLIGHT = (0.35 * 0.25 * mix(skin, 1.0, gaps)) * roots;
	}
}
