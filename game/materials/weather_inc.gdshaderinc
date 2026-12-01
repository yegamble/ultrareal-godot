// Shared weather lookups for opaque world materials (building, terrain).
//
// ur_shelter_height(p): highest roof / floor slab surface above Godot-local
// x/z of world position p (ShelterMap, R32F metres; very low when none or
// outside the map). ur_sheltered(p): 1 under a roof, 0 in the open.
// ur_cloud_shadow(p): direct-light attenuation of the sky's cloud layer at p.

global uniform sampler2D ur_shelter_tex;
global uniform vec4 ur_shelter_rect;   // x0, z0, size, 1/size (Godot local)
global uniform vec3 ur_origin;

float ur_shelter_height(vec3 wpos) {
	if (ur_shelter_rect.z <= 0.0) {
		return -100000.0;
	}
	vec3 lp = wpos - ur_origin;
	vec2 uv = (lp.xz - ur_shelter_rect.xy) * ur_shelter_rect.w;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0) {
		return -100000.0;
	}
	ivec2 sz = textureSize(ur_shelter_tex, 0);
	return texelFetch(ur_shelter_tex, ivec2(uv * vec2(sz)), 0).r;
}

float ur_sheltered(vec3 wpos) {
	return step(wpos.y - ur_origin.y + 0.05, ur_shelter_height(wpos));
}

// Cloud shadows: the sky shader's cloud layer (same weather map, 3D noise,
// wind offset and time; sky.gdshader cloud_density_at at 35 % of the slab
// height), seen from [param wpos] toward the sun. The sky's cloud space is
// camera-relative, so is this lookup ([param cam] = camera, Godot local).
// Returns the factor for the albedo (shadowed ground keeps the ambient share);
// fades out under full overcast (the sun light is already dimmed then) and
// with a low sun.
global uniform sampler2D ur_weather_tex;
global uniform sampler3D ur_cloud_noise;
global uniform float ur_cloud_cover;
global uniform vec2 ur_wind_offset;
global uniform vec3 ur_sun_dir;
global uniform float ur_cloud_time;

const float UR_CLOUD_H = 2030.0;      // sky.gdshader cloud_bottom + 0.35 * (top - bottom)
const float UR_R_PLANET = 6360e3;

float ur_cloud_density(vec2 rel) {
	float cover = clamp(ur_cloud_cover, 0.0, 1.0);
	float weather = texture(ur_weather_tex, (rel - ur_wind_offset) / 24000.0).r;
	float lo = 1.0 - cover * 1.05 - 0.02;
	float d = (clamp(weather, lo, 1.0) - lo) / max(1.0 - lo, 1e-4);
	if (d <= 0.0) {
		return 0.0;
	}
	vec3 q = vec3(rel.x - ur_wind_offset.x * 1.2, UR_R_PLANET + UR_CLOUD_H, rel.y - ur_wind_offset.y * 1.2) / 2600.0;
	float n = texture(ur_cloud_noise, q + vec3(0.0, ur_cloud_time * 0.002, 0.0)).r;
	float a = n * (1.0 - 0.6 * cover);
	return (clamp(d, a, 1.0) - a) / max(1.0 - a, 1e-4);
}

float ur_cloud_shadow(vec3 wpos, vec3 cam) {
	float cover = clamp(ur_cloud_cover, 0.0, 1.0);
	vec3 sun = normalize(ur_sun_dir);
	float weight = (1.0 - smoothstep(0.7, 0.95, cover)) * smoothstep(0.03, 0.15, sun.y) * step(0.01, cover);
	if (weight <= 0.0) {
		return 1.0;
	}
	vec3 lp = wpos - ur_origin;
	vec3 c = lp + sun * ((UR_CLOUD_H - lp.y) / sun.y);
	float d = ur_cloud_density(c.xz - cam.xz);
	float trans = 1.0 - smoothstep(0.0, 0.3, d) * 0.9;
	return mix(1.0, mix(0.42, 1.0, trans), weight);
}
