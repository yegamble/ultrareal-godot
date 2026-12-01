// Water: wind-driven waves (3 Gerstner waves in the vertex stage + 2 scrolling
// detail normal layers), depth-based Beer-Lambert absorption of the refracted
// scene, Schlick fresnel, a short screen-space reflection march against the
// depth buffer (falls back to the engine's sky radiance reflection), and
// shoreline foam where the water column is shallow.
//
// Transparent pass (needs the screen and depth textures), so the engine's own
// SSR does not apply to it; the in-shader march replaces it.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

global uniform vec3 ur_wind;
global uniform vec2 ur_wind_offset;
global uniform vec3 ur_origin;
global uniform float ur_rain;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D detail_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 absorption = vec3(0.42, 0.16, 0.13);   // 1/m: lake water with dissolved organics
uniform vec3 scatter_color = vec3(0.012, 0.03, 0.028);
uniform float wave_scale = 1.0;
uniform float foam_depth = 0.6;
uniform int ssr_steps = 24;

varying vec3 v_wpos;

vec3 gerstner(vec2 p, vec2 dir, float wavelength, float steep, float t, inout vec3 tangent, inout vec3 binormal) {
	float k = 6.28318 / wavelength;
	float c = sqrt(9.81 / k);
	vec2 d = normalize(dir);
	float f = k * (dot(d, p) - c * t);
	float a = steep / k;
	tangent += vec3(-d.x * d.x * steep * sin(f), d.x * steep * cos(f), -d.x * d.y * steep * sin(f));
	binormal += vec3(-d.x * d.y * steep * sin(f), d.y * steep * cos(f), -d.y * d.y * steep * sin(f));
	return vec3(d.x * a * cos(f), a * sin(f), d.y * a * cos(f));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	float ws = length(ur_wind.xz);
	vec2 wd = ws > 0.01 ? ur_wind.xz / ws : vec2(1.0, 0.0);
	// Fetch-limited wave steepness grows with wind speed (artistic fit).
	float st = clamp(ws * 0.012, 0.004, 0.16) * wave_scale;
	vec3 t = vec3(1.0, 0.0, 0.0);
	vec3 b = vec3(0.0, 0.0, 1.0);
	vec3 off = vec3(0.0);
	off += gerstner(wp.xz, wd, 9.0 + ws * 0.8, st, TIME, t, b);
	off += gerstner(wp.xz, vec2(wd.y, -wd.x) * 0.6 + wd, 4.3 + ws * 0.3, st * 0.7, TIME, t, b);
	off += gerstner(wp.xz, vec2(-wd.y, wd.x) * 0.4 + wd, 2.1, st * 0.5, TIME, t, b);
	VERTEX += off;
	NORMAL = normalize(cross(b, t));
	v_wpos = wp + off;
}

void fragment() {
	float ws = length(ur_wind.xz);
	vec2 wd = ws > 0.01 ? ur_wind.xz / ws : vec2(1.0, 0.0);
	vec2 uv1 = v_wpos.xz * 0.11 + wd * TIME * 0.035;
	vec2 uv2 = v_wpos.xz * 0.37 - vec2(wd.y, -wd.x) * TIME * 0.05;
	vec3 n1 = texture(detail_nrm, uv1).xyz * 2.0 - 1.0;
	vec3 n2 = texture(detail_nrm, uv2).xyz * 2.0 - 1.0;
	float detail_amt = clamp(0.15 + ws * 0.05 + ur_rain * 0.4, 0.1, 0.8);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wn = normalize(wn + vec3(n1.x + n2.x * 0.6, 0.0, n1.y + n2.y * 0.6) * detail_amt * 0.35);
	vec3 vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	// Scene depth behind the surface.
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec4 vpos = INV_PROJECTION_MATRIX * ndc;
	vpos.xyz /= vpos.w;
	float water_path = max(length(vpos.xyz) - length(VERTEX), 0.0);

	// Refraction: offset the lookup by the normal, but never sample in front of the water.
	vec2 ruv = SCREEN_UV + vn.xy * 0.03 * clamp(water_path, 0.0, 1.0);
	float rdepth = texture(depth_tex, ruv).r;
	vec4 rv = INV_PROJECTION_MATRIX * vec4(ruv * 2.0 - 1.0, rdepth, 1.0);
	rv.xyz /= rv.w;
	if (length(rv.xyz) < length(VERTEX)) ruv = SCREEN_UV;
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;
	vec3 trans = exp(-absorption * water_path);
	vec3 under = refr * trans + scatter_color * (1.0 - trans);

	// Screen-space reflection march (view space).
	vec3 vdir = normalize(VERTEX);
	vec3 rdir = reflect(vdir, vn);
	vec3 refl = vec3(0.0);
	float hit = 0.0;
	if (rdir.z < 0.0) {
		vec3 p = VERTEX;
		float stepl = 0.5 + length(VERTEX) * 0.02;
		for (int i = 0; i < ssr_steps; i++) {
			p += rdir * stepl;
			stepl *= 1.15;
			vec4 cp = PROJECTION_MATRIX * vec4(p, 1.0);
			vec2 suv = cp.xy / cp.w * 0.5 + 0.5;
			if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) break;
			float sd = texture(depth_tex, suv).r;
			vec4 sp = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, sd, 1.0);
			sp.xyz /= sp.w;
			if (sp.z > p.z && sp.z - p.z < stepl * 2.0) {
				vec2 edge = smoothstep(0.0, 0.1, suv) * (1.0 - smoothstep(0.9, 1.0, suv));
				hit = edge.x * edge.y;
				refl = textureLod(screen_tex, suv, 0.0).rgb;
				break;
			}
		}
	}

	float cos_t = clamp(dot(-vdir, vn), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - cos_t, 5.0);

	// Shoreline foam where the column is shallow, broken up by noise.
	float foam_n = texture(detail_tex, v_wpos.xz * 0.35 + TIME * 0.02).g;
	float foam = (1.0 - smoothstep(0.0, foam_depth, water_path)) * smoothstep(0.35, 0.75, foam_n + 0.3);

	// The refracted/absorbed scene is "emitted"; reflections come from the
	// SSR result (weighted by fresnel) and the engine's sky radiance (SPECULAR).
	ALBEDO = mix(vec3(0.0), vec3(0.85), foam);
	EMISSION = under * (1.0 - fres) * (1.0 - foam) + refl * fres * hit;
	ROUGHNESS = mix(0.03 + ur_rain * 0.08, 0.7, foam);
	METALLIC = 0.0;
	SPECULAR = mix(0.5, 0.5 * (1.0 - hit), 1.0 - foam);
	NORMAL = vn;
	ALPHA = 1.0;
}
