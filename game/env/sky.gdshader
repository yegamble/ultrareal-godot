// Ultrareal sky: single-scattering Rayleigh + Mie atmosphere (Nishita-style
// ray march over a spherical planet), ozone absorption, a ray-marched
// volumetric cloud slab, sun and moon discs (moon with phase shading), stars
// rotating with the celestial sphere, and lightning illumination.
//
// The atmosphere and clouds are rendered in the half-resolution pass and
// composited at full resolution with the sun / moon / stars, which need crisp
// sub-pixel detail. The radiance cubemap pass runs a cheaper version.
shader_type sky;
render_mode use_half_res_pass;

// Regular uniforms (not globals): global uniform updates do not reliably
// re-render the sky, so EnvSystem sets these on the material every frame.
uniform vec2 ur_wind_offset;   // integrated wind displacement (m, downwind); clouds sample at p - offset so they drift with the wind
uniform float ur_cloud_cover = 0.3;
uniform float ur_lightning;     // current flash intensity 0..1

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform vec3 sun_tint = vec3(1.0);        // direct-beam transmittance (CPU, for cloud lighting)
uniform float sun_intensity = 20.0;
uniform float moon_intensity = 0.02;
uniform float moon_phase = 0.5;
uniform mat3 star_rotation = mat3(1.0);
uniform float star_brightness = 1.0;
uniform float turbidity = 2.0;            // aerosol (Mie) density multiplier
uniform float exposure = 1.0;
uniform int cloud_steps = 16;
uniform bool temporal_clouds = true;
uniform float cloud_jitter_span = 1.0;
uniform float cloud_bottom = 1400.0;
uniform float cloud_top = 3200.0;
uniform float cloud_density = 0.035;
uniform vec3 ground_albedo = vec3(0.12, 0.11, 0.09);
uniform float time_s = 0.0;
uniform sampler2D weather_map : filter_linear_mipmap, repeat_enable;
uniform sampler3D cloud_noise : filter_linear, repeat_enable;

const float R_PLANET = 6360e3;
const float R_ATMOS = 6420e3;
const float H_R = 7994.0;
const float H_M = 1200.0;
const vec3 BETA_R = vec3(5.802e-6, 13.558e-6, 33.1e-6);
const float BETA_M_S = 3.996e-6;
const vec3 BETA_O = vec3(0.650e-6, 1.881e-6, 0.085e-6);

vec2 ray_sphere(vec3 ro, vec3 rd, float r) {
	// c = |ro|^2 - r^2 factored to avoid float32 cancellation at planet scale.
	float lo = length(ro);
	float b = dot(ro, rd);
	float c = (lo - r) * (lo + r);
	float d = b * b - c;
	if (d < 0.0) return vec2(1e12, -1e12);
	d = sqrt(d);
	return vec2(-b - d, -b + d);
}

float phase_rayleigh(float mu) { return 3.0 / (16.0 * PI) * (1.0 + mu * mu); }
float phase_hg(float mu, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5));
}

// Ozone-like absorption profile: tent around 25 km.
float ozone_density(float h) { return max(0.0, 1.0 - abs(h - 25000.0) / 15000.0); }

vec3 extinction_of(float od_r, float od_m, float od_o) {
	return BETA_R * od_r + vec3(BETA_M_S * 1.11 * turbidity) * od_m + BETA_O * od_o * 3.0;
}

// Chapman grazing-incidence function (Schueler 2012 approximation): relative
// optical depth of an exponential atmosphere along a ray with zenith cosine
// cos_chi from reduced height X = r / H. Replaces an inner light ray march.
float chapman(float X, float cos_chi) {
	float c = sqrt(X * PI * 0.5);
	if (cos_chi >= 0.0) return c / ((c - 1.0) * cos_chi + 1.0);
	float sin_chi = sqrt(max(1.0 - cos_chi * cos_chi, 0.0));
	return c / ((c - 1.0) * cos_chi - 1.0) + 2.0 * c * exp(min(X - X * sin_chi, 60.0)) * sqrt(sin_chi);
}

// Optical depths (Rayleigh, Mie, ozone) from point at radius r towards ldir.
vec3 light_depths(float r, float h, vec3 up, vec3 ldir) {
	float mu = dot(up, ldir);
	float od_r = H_R * exp(-h / H_R) * chapman(r / H_R, mu);
	float od_m = H_M * exp(-h / H_M) * chapman(r / H_M, mu);
	float od_o = 15000.0 * chapman((R_PLANET + 25000.0) / H_R, mu) * 0.9;
	return vec3(od_r, od_m, od_o);
}

// In-scattered radiance along rd (towards the first hit: ground or space).
vec3 atmosphere(vec3 rd, vec3 ldir, float intensity, int steps, out vec3 view_trans) {
	vec3 ro = vec3(0.0, R_PLANET + 2.0, 0.0);
	vec2 at = ray_sphere(ro, rd, R_ATMOS);
	float t_max = at.y;
	vec2 gt = ray_sphere(ro, rd, R_PLANET);
	if (gt.x > 0.0) t_max = min(t_max, gt.x);
	float ds = t_max / float(steps);
	float mu = dot(rd, ldir);
	float pr = phase_rayleigh(mu);
	float pm = phase_hg(mu, 0.8);
	vec3 sum_r = vec3(0.0);
	vec3 sum_m = vec3(0.0);
	float od_r = 0.0, od_m = 0.0, od_o = 0.0;
	for (int i = 0; i < steps; i++) {
		vec3 p = ro + rd * (ds * (float(i) + 0.5));
		float r = length(p);
		float h = r - R_PLANET;
		float hr = exp(-h / H_R) * ds;
		float hm = exp(-h / H_M) * ds;
		od_r += hr; od_m += hm; od_o += ozone_density(h) * ds;
		vec3 up = p / r;
		// Planet shadow: the light ray hits the ground.
		if (ray_sphere(p, ldir, R_PLANET).x > 0.0) continue;
		vec3 l = light_depths(r, h, up, ldir);
		vec3 att = exp(-extinction_of(od_r + l.x, od_m + l.y, od_o + l.z));
		sum_r += hr * att;
		sum_m += hm * att;
	}
	view_trans = exp(-extinction_of(od_r, od_m, od_o));
	vec3 col = intensity * (sum_r * BETA_R * pr + sum_m * BETA_M_S * turbidity * pm);
	if (gt.x > 0.0) {
		// Hit the ground: lit albedo seen through the atmosphere (ambient ~ sky term).
		float ndl = max(ldir.y, 0.0);
		col += view_trans * ground_albedo * intensity * 0.03 * (ndl + 0.15 * smoothstep(-0.1, 0.1, ldir.y));
	}
	return col;
}

float remap(float v, float a, float b, float c, float d) {
	return c + (clamp(v, a, b) - a) / max(b - a, 1e-4) * (d - c);
}

float cloud_density_at(vec3 p, float hfrac, float lod) {
	vec2 wuv = (p.xz - ur_wind_offset) / 24000.0;
	// One weather texel spans 94 m. Implicit derivatives here include
	// the random march offset (hundreds of metres on grazing rays) and
	// select unrelated mip levels on adjacent pixels.
	float weather = textureLod(weather_map, wuv, 0.0).r;
	float cover = clamp(ur_cloud_cover, 0.0, 1.0);
	float base = remap(weather, 1.0 - cover * 1.05 - 0.02, 1.0, 0.0, 1.0);
	// Cumulus height profile: flat-ish base, rounded top; overcast fills the slab.
	float profile = smoothstep(0.0, 0.12, hfrac) * mix(1.0 - smoothstep(0.35, 1.0, hfrac), 1.0 - smoothstep(0.8, 1.0, hfrac), cover);
	float d = base * profile;
	if (d <= 0.0) return 0.0;
	vec3 q = vec3(p.x - ur_wind_offset.x * 1.2, p.y, p.z - ur_wind_offset.y * 1.2) / 2600.0;
	float n = texture(cloud_noise, q + vec3(0.0, time_s * 0.002, 0.0)).r;
	if (lod < 0.5) {
		float n2 = texture(cloud_noise, q * 3.7).r;
		n = n * 0.75 + n2 * 0.25;
	}
	d = remap(d, n * (1.0 - 0.6 * cover), 1.0, 0.0, 1.0);
	return d;
}

// Ray-marched cloud slab between two spheres; returns premultiplied colour, alpha = opacity.
vec4 clouds(vec3 rd, vec3 sky_horizon, vec3 zenith_ambient, int steps, float lod, float jitter) {
	if (steps <= 0 || rd.y < -0.02 || ur_cloud_cover < 0.01) return vec4(0.0);
	vec3 ro = vec3(0.0, R_PLANET + 2.0, 0.0);
	float t0 = ray_sphere(ro, rd, R_PLANET + cloud_bottom).y;
	float t1 = ray_sphere(ro, rd, R_PLANET + cloud_top).y;
	t1 = min(t1, t0 + 9000.0);
	if (t0 > 70000.0) return vec4(0.0);
	// Anchor coarse samples to distance shells. Marching by fixed height
	// slices flattens the volume into horizontal streaks at grazing angles.
	// Each shell covers the same fraction of distance. Adjacent rays see
	// the same billow at the same depth, even when one enters a step later.
	bool coarse = steps <= 8;
	int budget = coarse ? steps + steps / 2 : steps;
	float log_step = log2(cloud_top / cloud_bottom) / float(budget);
	float scale = exp2(log_step);
	float first = ceil(log2(t0 / cloud_bottom) / log_step - jitter) + jitter;
	float shell = cloud_bottom * exp2(first * log_step);
	float count = float(steps) * mix(2.0, 1.0, clamp(rd.y * 4.0, 0.0, 1.0));
	steps = coarse ? budget : int(ceil(count));
	float stride = (t1 - t0) / count;
	float trans = 1.0;
	vec3 col = vec3(0.0);
	float mu = dot(rd, sun_dir);
	float phase = mix(phase_hg(mu, 0.6), phase_hg(mu, -0.25), 0.3) * 4.0 * PI;
	float mu_m = dot(rd, moon_dir);
	float phase_m = mix(phase_hg(mu_m, 0.6), phase_hg(mu_m, -0.25), 0.3) * 4.0 * PI;
	vec3 sun_l = sun_tint * sun_intensity * 0.055 * step(-0.05, sun_dir.y);
	vec3 moon_l = vec3(0.6, 0.7, 1.0) * moon_intensity * 0.055 * step(-0.02, moon_dir.y);
	float sigma = cloud_density;
	for (int i = 0; i < steps; i++) {
		if (trans < 0.02) break;
		float t = coarse ? shell : t0 + stride * (float(i) + jitter);
		if (t >= t1) break;
		float ds = coarse ? t * (scale - 1.0) * inversesqrt(scale) : stride;
		shell *= scale;
		vec3 p = ro + rd * t;
		float h = length(p) - R_PLANET;
		float hfrac = clamp((h - cloud_bottom) / (cloud_top - cloud_bottom), 0.0, 1.0);
		vec3 pw = vec3(p.x, h, p.z);
		float d = cloud_density_at(pw, hfrac, lod);
		// Fade at the far work limit instead of clipping a complete shell.
		if (coarse) d *= smoothstep(0.0, ds, t1 - t);
		if (d <= 0.001) continue;
		// Light march towards the sun (3 taps, growing step).
		float od = 0.0;
		vec3 ld = sun_dir.y > 0.0 ? sun_dir : moon_dir;
		for (int j = 1; j <= 3; j++) {
			float tl = float(j * j) * 90.0;
			vec3 pl = pw + ld * tl;
			float hf = clamp((pl.y - cloud_bottom) / (cloud_top - cloud_bottom), 0.0, 1.0);
			od += cloud_density_at(pl, hf, 1.0) * 90.0 * float(2 * j - 1);
		}
		// Multiple-scattering approximation (Wrenninge 2013): 3 octaves with
		// reduced extinction, energy and phase anisotropy.
		float light = 0.0;
		float aa = 1.0, bb = 1.0;
		for (int o = 0; o < 3; o++) {
			light += aa * exp(-sigma * od * bb);
			aa *= 0.5; bb *= 0.45;
		}
		float powder = 1.0 - exp(-sigma * od * 2.0 - 0.15);
		light *= mix(1.0, powder * 1.6, 0.35);
		// Ambient: hemispherical sky irradiance, desaturated (clouds scatter
		// white light); darker towards the cloud base, and dimmer under overcast.
		float zl = dot(zenith_ambient, vec3(0.2126, 0.7152, 0.0722));
		vec3 amb_col = mix(vec3(zl), zenith_ambient, 0.15) * 2.6 + sky_horizon * 0.2;
		vec3 ambient = amb_col * mix(0.4, 1.0, hfrac) * mix(1.0, 0.8, ur_cloud_cover);
		// Diffuse transmission of sunlight through a thick deck (isotropic).
		vec3 deck = (sun_l + moon_l) * 0.35 / (1.0 + sigma * od * 0.15);
		vec3 s = (sun_l * phase + moon_l * phase_m) * light + ambient + deck;
		s += vec3(0.75, 0.8, 1.0) * ur_lightning * 6.0 * (1.0 - hfrac);
		float dt = d * sigma * ds;
		float a = exp(-dt);
		col += trans * s * (1.0 - a);
		trans *= a;
	}
	float alpha = 1.0 - trans;
	// Aerial perspective: distant clouds fade into the horizon sky.
	float fade = exp(-t0 / 36000.0);
	return vec4(mix(sky_horizon * alpha, col, fade), alpha * fade);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

vec3 stars(vec3 rd) {
	vec3 d = star_rotation * rd;
	vec3 col = vec3(0.0);
	for (int layer = 0; layer < 2; layer++) {
		float scale = layer == 0 ? 180.0 : 420.0;
		vec3 c = floor(d * scale);
		vec3 h = hash33(c + float(layer) * 17.0);
		if (h.x > (layer == 0 ? 0.985 : 0.95)) {
			vec3 sp = (c + 0.25 + 0.5 * h) / scale;
			float dist = length(normalize(sp) - d) * scale;
			float mag = pow(h.y, 6.0) * (layer == 0 ? 14.0 : 2.0);
			float tw = 0.75 + 0.25 * sin(time_s * (3.0 + h.z * 6.0) + h.x * 60.0);
			vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.85, 0.7), h.z);
			col += tint * mag * tw * exp(-dist * dist * 40.0);
		}
	}
	// Faint Milky Way band along a great circle.
	float band = exp(-pow(dot(d, normalize(vec3(0.3, 0.2, 0.93))) * 5.0, 2.0));
	float n = texture(weather_map, d.xz * 1.5 + d.y).r;
	col += vec3(0.6, 0.65, 0.8) * band * n * 0.04;
	return col;
}

vec3 moon_disc(vec3 rd) {
	float ang = 0.0047; // angular radius (rad)
	float c = dot(rd, moon_dir);
	if (c < cos(ang * 1.5)) return vec3(0.0);
	vec3 right = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0) + vec3(1e-4, 0.0, 0.0)));
	vec3 up = cross(right, moon_dir);
	vec2 uv = vec2(dot(rd - moon_dir, right), dot(rd - moon_dir, up)) / ang;
	float r2 = dot(uv, uv);
	if (r2 > 1.0) return vec3(0.0);
	vec3 n = uv.x * right + uv.y * up - sqrt(1.0 - r2) * moon_dir; // faces the viewer
	n = -n;
	// Sun direction as seen from the moon (sun at infinity) gives the phase terminator.
	vec3 ls = normalize(sun_dir - moon_dir * 0.0026);
	float lit = max(dot(n, ls), 0.0);
	float maria = texture(weather_map, uv * 0.35 + 0.5).r;
	float albedo = mix(0.55, 1.0, smoothstep(0.35, 0.65, maria));
	float earthshine = 0.015;
	return vec3(1.0, 0.97, 0.92) * albedo * (lit * 1.6 + earthshine);
}

// Below the horizon the world (or a bounded world's horizon plane) is seen
// through a long air path near the horizon: blend from the ground radiance
// toward the horizon haze, so no dark band of 'lower sky' shows between the
// far ground and the horizon (also what aerial-perspective fog samples).
vec3 below_horizon(vec3 rd, vec3 col, int steps) {
	if (rd.y >= 0.0) {
		return col;
	}
	vec3 tr_h;
	vec3 rh = normalize(vec3(rd.x, 0.002, rd.z));
	vec3 haze = atmosphere(rh, sun_dir, sun_intensity, steps, tr_h);
	if (moon_intensity > 0.0005) haze += atmosphere(rh, moon_dir, moon_intensity, steps, tr_h);
	return mix(col, haze * 0.92, exp(-abs(rd.y) * 22.0));
}

void sky() {
	vec3 rd = normalize(EYEDIR);
	if (AT_CUBEMAP_PASS) {
		vec3 tr;
		vec3 col = atmosphere(rd, sun_dir, sun_intensity, 8, tr);
		if (moon_intensity > 0.0005) col += atmosphere(rd, moon_dir, moon_intensity, 6, tr);
		col = below_horizon(rd, col, 6);
		vec3 tr_z;
		vec3 zen = atmosphere(vec3(0.0, 1.0, 0.0), sun_dir, sun_intensity, 6, tr_z) + vec3(0.002, 0.003, 0.006) * moon_intensity * 20.0;
		vec4 cl = clouds(rd, col, zen, max(cloud_steps / 3, 4), 1.0, 0.5);
		col = col * (1.0 - cl.a) + cl.rgb;
		col += vec3(0.0012, 0.0018, 0.0036);
		COLOR = col * exposure;
	} else if (AT_HALF_RES_PASS) {
		vec3 tr;
		vec3 col = atmosphere(rd, sun_dir, sun_intensity, 16, tr);
		if (moon_intensity > 0.0005) col += atmosphere(rd, moon_dir, moon_intensity, 8, tr);
		col = below_horizon(rd, col, 10);
		vec3 tr_z;
		vec3 zen = atmosphere(vec3(0.0, 1.0, 0.0), sun_dir, sun_intensity, 6, tr_z) + vec3(0.002, 0.003, 0.006) * moon_intensity * 20.0;
		// Sample in actual half-resolution pixels. A fixed UV multiplier
		// aliases the interleaved pattern into lines on scaled viewports.
		vec2 pixel = SCREEN_UV / fwidth(SCREEN_UV);
		float cycle = temporal_clouds ? fract(time_s * 7.0) * 37.0 : 0.0;
		float ign = fract(52.9829189 * fract(dot(pixel + vec2(cycle), vec2(0.06711056, 0.00583715))));
		// Without a temporal history a whole step of jitter turns thin
		// clouds into a permanent screen door. Integrate near the midpoint
		// instead. Ramp up the sampling interval as step lengths shrink.
		vec4 cl = clouds(rd, col, zen, cloud_steps, 0.0, 0.5 + (ign - 0.5) * cloud_jitter_span);
		col = col * (1.0 - cl.a) + cl.rgb;
		col += vec3(0.0012, 0.0018, 0.0036); // airglow
		col += vec3(0.5, 0.55, 0.7) * ur_lightning * 0.4 * smoothstep(-0.05, 0.3, rd.y);
		COLOR = col * exposure;
		// Alpha: transmittance through clouds and atmosphere for the discs and stars.
		ALPHA = (1.0 - cl.a) * dot(tr, vec3(0.333));
	} else {
		vec4 half_res = HALF_RES_COLOR;
		vec3 col = half_res.rgb;
		float vis = half_res.a * step(0.0, rd.y);
		// Sun disc with limb darkening.
		float cs = dot(rd, sun_dir);
		float sun_r = 0.00465;
		float x = clamp((1.0 - cs) / (1.0 - cos(sun_r)), 0.0, 1.0);
		if (x < 1.0) {
			float mu = sqrt(1.0 - x);
			float limb = 1.0 - 0.6 * (1.0 - mu);
			col += sun_tint * sun_intensity * 40.0 * limb * vis * exposure;
		}
		float dark = 1.0 - smoothstep(-0.2, -0.04, sun_dir.y);
		col += moon_disc(rd) * 0.6 * vis * exposure * mix(0.25, 1.0, dark);
		col += stars(rd) * star_brightness * dark * vis * exposure;
		COLOR = col;
	}
}
