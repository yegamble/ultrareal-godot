shader_type spatial;
// A single opaque pass. The finish tags match ParkedCar._panel.
global uniform float ur_wetness;
global uniform float ur_snow_cover;
varying vec2 surface;
varying float sky;
varying flat int finish;
varying flat float variant;
varying flat int lamps;
varying vec3 cabin_ray;
varying vec3 local;

void vertex() {
	finish = int(round(COLOR.a * 10.0));
	// Fixed kerb cars pass alpha 0..1. The fleet packs finish, light
	// flags and one turn of the wheels in the same float.
	float packed_motion = INSTANCE_CUSTOM.a;
	lamps = 0;
	variant = packed_motion;
	if (packed_motion >= 2.0) {
		int code = int(packed_motion) - 2;
		variant = float(code & 255) / 255.0;
		lamps = code >> 8;
		if (finish == 8) {
			float a = -sign(VERTEX.x) * fract(packed_motion) * TAU;
			UV = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * UV;
		}
	}
	local = VERTEX;
	vec3 c = COLOR.rgb;
	COLOR.rgb = c * (c * (c * 0.305306 + 0.682171) + 0.012523);
	surface = UV;
	cabin_ray = vec3(0.0, 0.0, 1.0);
	if (finish == 0 || finish == 5 || finish == 7) {
		float dust = variant * (1.0 - smoothstep(0.21, 0.64, VERTEX.y));
		COLOR.rgb = mix(INSTANCE_CUSTOM.rgb, vec3(0.17, 0.135, 0.10), 0.25 * dust);
		surface = vec2(0.215 + 0.09 * variant + 0.29 * dust, 0.31);
	} else if (finish == 2) {
		surface = vec2(0.1, 0.0);
		if (NORMAL.z > 0.28) {
			cabin_ray = transpose(mat3(MODEL_MATRIX)) * ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD);
		}
	} else if (finish == 4) {
		surface = vec2(0.19, 0.21);
	} else if (finish == 1 || finish == 3) {
		surface = vec2(0.37, 0.52);
	} else if (finish == 6) {
		surface = vec2(0.43, 0.14);
	} else if (finish == 8) {
		surface = vec2(0.32, 0.71);
	} else if (finish == 9) {
		surface = vec2(0.8, 0.0);
	}
	sky = smoothstep(0.58, 0.93, (MODEL_MATRIX * vec4(NORMAL, 0.0)).y) * smoothstep(0.62, 0.86, VERTEX.y);
	// Baked falloff at the underside, also present without screen-space AO.
	COLOR.rgb *= mix(0.36, 1.0, smoothstep(0.05, 0.45, VERTEX.y));
}

// Compact numeric plate. Local strokes, no font atlas or extra surfaces.
float plate_ink(vec2 uv) {
	vec2 p = (uv - vec2(0.073, 0.19)) * vec2(7.0, 1.74);
	if (p.x < 0.0 || p.x >= 6.0 || p.y < 0.0 || p.y >= 1.0) { return 0.0; }
	int digits[10] = int[10](63, 6, 91, 79, 102, 109, 125, 7, 127, 111);
	int n = int(10.0 * fract((variant + 0.13) * (floor(p.x) + 4.0) * 13.13));
	p.x = fract(p.x);
	bool horizontal = p.x > 0.15 && p.x < 0.82 && abs(p.y - round(p.y * 2.0) * 0.5) < 0.074;
	bool vertical = abs(abs(p.x - 0.49) - 0.31) < 0.079;
	int bit = horizontal ? (p.y > 0.75 ? 0 : (p.y < 0.25 ? 3 : 6)) :
			(p.x < 0.49 ? (p.y > 0.5 ? 5 : 4) : (p.y > 0.5 ? 1 : 2));
	return float((horizontal || vertical) && (digits[n] & (1 << bit)) != 0);
}

// A wheel's UV runs from the centre to the unit circle. Fold the
// angle into repeated sectors for the spokes, and five for the bolts.
// Filter at screen resolution so thin machining details fade with distance.
float wheel_finish(vec2 p) {
	float radius = length(p);
	float aa = clamp(0.55 * fwidth(radius), 0.006, 0.12);
	float angle = atan(p.y, p.x + 0.00001) / TAU + variant;
	float count = 5.0 + floor(variant * 2.99);
	float split = smoothstep(0.34, 0.87, radius) * mix(0.08, 0.19, variant);
	float branch = abs(fract(angle * count + 0.5) - 0.5);
	float distance_to_edge = abs(branch - split) * radius * TAU / count;
	float width = mix(0.096, 0.048, radius);
	float spoke = 1.0 - smoothstep(width - aa, width + aa, distance_to_edge);
	float bevel = 1.0 - smoothstep(width * 0.54 - aa, width * 0.54 + aa, distance_to_edge);
	float rotor = mix(0.18, 0.043, smoothstep(0.72 - aa, 0.72 + aa, radius));
	float value = mix(rotor, 0.45 + 0.55 * bevel, spoke);
	float hub = 1.0 - smoothstep(0.31 - aa, 0.31 + aa, radius);
	float bolt = length(vec2((fract(angle * 5.0 + 0.5) - 0.5) * 0.31, radius - 0.24));
	float cap = smoothstep(0.145 - aa, 0.145 + aa, radius);
	float stud = 1.0 - smoothstep(0.047 - aa, 0.047 + aa, bolt);
	value = mix(value, mix(0.36, 0.95, cap) - 0.76 * stud, hub);
	return mix(value, 0.97, smoothstep(0.915 - aa, 0.915 + aa, radius));
}

void fragment() {
	float snow = sky * ur_snow_cover;
	vec3 base = COLOR.rgb;
	float gloss = 0.5;
	vec2 edge = min(UV, vec2(1.0) - UV);
	if (finish == 0) {
		// A narrow compression seam and reveal between stamped panels.
		float y = smoothstep(0.24, 0.84, local.y);
		float side = smoothstep(0.78, 0.83, abs(local.x));
		float gap = abs(local.z + 0.12 + y * 0.062);
		float front = abs(local.z - 0.89 + 0.076 * (1.0 - y));
		float back = abs(local.z + 0.82 + 0.39 * y * y);
		float dist = min(gap, min(front, back));
		float aa = max(fwidth(dist), 0.001);
		float ink = 1.0 - smoothstep(0.002, 0.005 + 0.45 * aa, dist);
		base *= 1.0 - side * ink * 0.81 * min(1.0, 0.014 / aa);
		gloss = 0.57;
	} else if (finish == 2) {
		// Frit band, roof tint and curved glazing. The normal changes
		// continuously across the glass so sky highlights move with view.
		float pane = smoothstep(0.014, 0.041, min(edge.x, edge.y * 0.78));
		NORMAL = normalize(NORMAL + (VIEW - NORMAL * dot(VIEW, NORMAL)) * (0.12 * (0.55 - UV.y)));
		float reflected_y = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).y;
		base *= mix(0.18, 1.2, pane) * mix(0.27, 1.1, smoothstep(-0.22, 0.48, reflected_y));
		base *= mix(0.46, 1.0, smoothstep(0.0, 0.24, 1.0 - UV.y));
		// Project a pair of headrests onto a plane behind the windscreen.
		// At oblique angles the sky reflection dominates the cabin again.
		vec3 ray = normalize(cabin_ray);
		float facing = smoothstep(0.38, 0.86, -ray.z);
		vec2 p = UV + ray.xy * vec2(0.24, 0.54) / max(-ray.z, 0.38);
		vec2 seat = abs(vec2(abs(p.x - 0.5) - 0.245, p.y - 0.53));
		float rest = length(max(seat - vec2(0.047, 0.081), vec2(0.0)));
		float seatback = smoothstep(0.113, 0.13, seat.x + 0.18 * max(0.0, p.y - 0.28));
		float open = smoothstep(0.026, 0.046, rest) * max(seatback, smoothstep(0.413, 0.458, p.y));
		float rear = smoothstep(0.0, 0.2, min(p.x, 1.0 - p.x)) * (1.0 - smoothstep(0.59, 0.79, p.y));
		base += vec3(0.011, 0.014, 0.017) * open * rear * pane * facing * smoothstep(0.181, 0.251, p.y);
		float blade = abs(UV.y - (0.102 + 0.043 * fract(UV.x * 2.0)));
		base *= 1.0 - 0.9 * facing * pane * (1.0 - smoothstep(0.003, 0.016, blade));
		float upper = smoothstep(0.81, 0.84, UV.y);
		float mirror = 1.0 - smoothstep(0.024, 0.038, length(max(abs(vec2(UV.x - 0.5, (UV.y - 0.866) * 0.58)) - vec2(0.051, 0.003), vec2(0.0))));
		base *= 1.0 - 0.76 * facing * mirror * upper;
		// The deck obscures the lower edge of the backlight.
		float seal = smoothstep(1.31, 1.54, -local.z) * (1.0 - smoothstep(0.174, 0.196, UV.y));
		base *= mix(1.0, 0.19, seal);
		gloss = mix(0.24, 0.65, pane) * (1.0 - 0.83 * seal);
	} else if (finish == 4) {
		// A continuous optical housing from the inboard projector to
		// the side marker. The two lenses differ in diameter and depth.
		float x = UV.x;
		float y = UV.y;
		float edge_dist = min(edge.x * 3.1, edge.y);
		float bezel = smoothstep(0.027, 0.083, edge_dist);
		if (base.b > base.r) {
			vec2 p = vec2(x * 5.1, y - 0.54);
			float lens = min(length(p - vec2(0.88, 0.012)), length(p - vec2(1.86, -0.012)) * 1.24);
			float ring = 1.0 - smoothstep(0.01, 0.063, abs(lens - 0.273));
			float reflector = smoothstep(0.26, 0.365, lens) * (1.0 - smoothstep(0.38, 0.51, lens));
			float optic = 0.062 + 0.19 * smoothstep(0.14, 0.42, lens);
			optic += (0.91 * ring + 0.73 * reflector) * mix(0.28, 1.0, y);
			optic += 0.72 * (1.0 - smoothstep(0.019, 0.139, lens));
			float marker = smoothstep(0.69, 0.76, x) * (1.0 - smoothstep(0.83, 0.93, x));
			float beam = 1.0 - smoothstep(0.038, 0.096, abs(y - (0.23 - 0.08 * x)));
			base = mix(base * optic, vec3(0.76, 0.251, 0.026), marker * smoothstep(0.24, 0.48, y));
			if ((lamps & 1) != 0) { EMISSION = vec3(0.72, 0.86, 1.0) * beam * bezel; }
			base += vec3(0.51, 0.59, 0.72) * beam * (1.0 - smoothstep(0.73, 0.95, x));
		} else {
			float rail = 1.0 - smoothstep(0.07, 0.142, abs(y - 0.28 - 0.082 * x));
			float reverse = (1.0 - smoothstep(0.16, 0.21, x)) * smoothstep(0.56, 0.61, y);
			base *= 0.55 + 1.79 * rail + 0.18 * cos(y * 31.4);
			base = mix(base, vec3(0.36, 0.343, 0.32), reverse);
			if ((lamps & 1) != 0) {
				EMISSION = vec3(1.0, 0.018, 0.003) * rail * bezel * (((lamps & 2) != 0) ? 2.6 : 0.32);
				if ((lamps & 4) != 0) { EMISSION += vec3(1.1, 1.07, 0.96) * reverse * bezel; }
			}
		}
		base *= mix(0.037, 1.0, bezel);
		gloss = 0.46 * bezel;
	} else if (finish == 1 || finish == 3) {
		float x = UV.x;
		float y = UV.y;
		float inset = 1.0 - x - 0.13 * smoothstep(0.45, 1.0, y);
		float rim = min(inset * 2.4, edge.y);
		float slat = abs(fract(3.0 * y + 0.29) - 0.5);
		float glint = 1.0 - smoothstep(0.035, 0.104, slat);
		float chrome = 1.0 - smoothstep(0.028, 0.063, abs(rim - 0.045));
		base = vec3(0.008 + 0.37 * glint + 0.53 * chrome);
		if (finish == 3) {
			float lower = 1.0 - smoothstep(0.052, 0.117, abs(fract(5.0 * y) - 0.5));
			float vent = 1.0 - smoothstep(0.54, 0.57, x - 0.068 * y);
			float fog = length(vec2(5.2 * (x - 0.828), y - 0.485));
			base = vec3(0.023 + 0.046 * lower * vent);
			base += vec3(0.35) * (1.0 - smoothstep(0.146, 0.217, fog));
		}
	} else if (finish == 6) {
		base = mix(base, vec3(0.014, 0.032, 0.071), plate_ink(UV));
		if (UV.y > 0.83) { base *= vec3(0.13, 0.31, 0.58); }
	} else if (finish == 5) {
		// Tailgate reveal, curved plate recess and bumper reflectors.
		float x = UV.x;
		float y = UV.y;
		float lip = abs(y - (0.73 + 0.10 * x * x));
		float door = max(1.24 * x + y * y * 0.103 - 0.837, y - 0.858);
		float hole = max(x - 0.343 + 0.06 * y, abs(y - 0.333) - 0.311);
		float accent = 1.0 - smoothstep(0.022, 0.039, abs(y - 0.114 - 0.04 * x));
		float trim = 1.0 - smoothstep(0.0, 0.017, abs(door));
		base *= 1.0 - 0.79 * trim - 0.47 * (1.0 - smoothstep(-0.01, 0.044, hole));
		base *= 0.92 + 0.17 * smoothstep(0.0, 0.045, lip);
		base = mix(base, vec3(0.46), accent * (1.0 - smoothstep(0.29, 0.32, x)));
		float reflector = smoothstep(0.66, 0.70, x) * (1.0 - smoothstep(0.92, 0.96, x));
		base = mix(base, vec3(0.33, 0.008, 0.011), reflector * smoothstep(0.818, 0.86, y) * (1.0 - smoothstep(0.91, 0.958, y)));
	} else if (finish == 7) {
		float duct = length(vec2(max(0.0, abs(UV.x - 0.779 + 0.057 * UV.y) - 0.043) * 8.8, abs(UV.y - 0.639)));
		float slat = 1.0 - smoothstep(0.038, 0.135, abs(fract(UV.y * 6.2) - 0.5));
		base = mix(vec3(0.008 + 0.034 * slat), base, smoothstep(0.277, 0.316, duct));
		base *= 0.83 + 0.17 * smoothstep(0.04, 0.56, UV.y);
	} else if (finish == 8) {
		base *= wheel_finish(UV);
	} else if (finish == 9) {
		float bead = min(abs(UV.y - 0.26), abs(UV.y - 0.84));
		base *= mix(1.0, 0.49, smoothstep(0.4, 0.99, UV.y)) + 0.36 * (1.0 - smoothstep(0.01, 0.032, bead));
	}
	SPECULAR = gloss;
	ALBEDO = mix(base * (1.0 - ur_wetness * 0.12), vec3(0.79, 0.83, 0.87), snow);
	ROUGHNESS = mix(surface.x * (1.0 - ur_wetness * 0.32), 0.85, snow);
	METALLIC = surface.y * (1.0 - snow);
}
