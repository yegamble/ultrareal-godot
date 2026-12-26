// Distant land, the fallback plane below it and the wall at the far clip.
// Use the same meadow / forest grade and weather on all three surfaces.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

uniform vec3 land_color = vec3(0.13, 0.17, 0.09);
uniform float mottle = 0.0;
global uniform vec3 ur_origin;
global uniform float ur_snow_cover;
global uniform float ur_wetness;

// The generic origin wraps every 4096 m. Crossing needs the full east offset.
uniform vec2 crossing_origin = vec2(0.0);
uniform bool relief = false;
uniform bool ring = false;
uniform sampler2D coverage : filter_nearest, repeat_disable;
uniform sampler2D flags : filter_nearest, repeat_disable;
uniform sampler2D heights : filter_nearest, repeat_disable;
uniform int tiles = 64;
uniform float cell_m = 16.0;
uniform float floor_y = 0.0;

varying vec3 ground_normal;
varying float sea;

void vertex() {
	// The ring is lit like level ground too.
	ground_normal = vec3(0.0, 1.0, 0.0);
	sea = 0.0;
	if (relief) {
		ivec2 tile = ivec2(INSTANCE_ID % tiles, INSTANCE_ID / tiles);
		if (texelFetch(coverage, tile, 0).r > 0.5) {
			// Streamed terrain already occupies this tile, including edits.
			VERTEX = vec3(0.0);
		} else {
			int last = textureSize(heights, 0).x - 1;
			int cells = last / tiles;
			ivec2 p = tile * cells + ivec2(round(VERTEX.xz / cell_m + 0.5 * float(cells)));
			// Keep shared tile vertices identical. Use neighbours across
			// tile boundaries for continuous finite-difference normals.
			float h = texelFetch(heights, p, 0).r;
			int edge = min(min(p.x, p.y), last - max(p.x, p.y));
			float blend = smoothstep(0.0, float(last) * 0.1, float(edge));
			// Overview marks wet ground, but has no inland water levels.
			// Approximate only the wet samples below sea level as sea.
			if (h < 0.0 && texelFetch(flags, p, 0).r > 3.5 / 255.0) {
				h = 0.0;
				sea = blend;
			} else if (edge > 0) {
				float dx = texelFetch(heights, p - ivec2(1, 0), 0).r - texelFetch(heights, p + ivec2(1, 0), 0).r;
				float dz = texelFetch(heights, p - ivec2(0, 1), 0).r - texelFetch(heights, p + ivec2(0, 1), 0).r;
				ground_normal = normalize(vec3(dx * blend, 2.0 * cell_m, dz * blend));
			}
			// Meet the streamed skirts slightly below their lip. The last
			// rows roll down into the fallback instead of a hard cutoff.
			VERTEX.y = mix(floor_y - 0.5, h - 0.3, blend);
		}
	}
}

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), u.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	// Crown-sized patches in world metres, filtered at the horizon.
	vec2 local_xz = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec2 wp = local_xz + ur_origin.xz;
	vec2 q = wp / 9.0;
	float fine = 1.0 - smoothstep(0.25, 0.8, length(fwidth(q)));
	float coarse = 1.0 - smoothstep(0.25, 0.8, length(fwidth(q / 4.0)));
	float n = (vnoise(q) - 0.5) * 0.65 * fine + (vnoise(q / 4.0 + 7.3) - 0.5) * 0.5 * coarse;
	if (ring) {
		n = 0.0;
	}
	vec3 up = normalize(ground_normal);
	float east = crossing_origin.y * smoothstep(1550.0, 2650.0, local_xz.x + crossing_origin.x);
	vec3 ground = mix(land_color, vec3(0.51, 0.44, 0.315), east);
	vec3 land = ground * (1.0 + (1.0 - east) * mottle * n * 1.4) * (1.0 - 0.35 * ur_wetness);
	float snow = smoothstep(0.0, 0.25, ur_snow_cover * 1.4 - (1.0 - up.y) * 2.2);
	vec3 frost = mix(vec3(0.8, 0.82, 0.86), vec3(0.42, 0.44, 0.46), mottle);
	ALBEDO = mix(land, frost * (1.0 + mottle * n * 0.4), snow);
	ALBEDO = mix(ALBEDO, vec3(0.042, 0.095, 0.12), smoothstep(0.25, 0.75, sea));
	ROUGHNESS = 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
}
