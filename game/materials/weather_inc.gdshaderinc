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

float ur_cloud_shadow(vec3 wpos) {
	return 1.0;
}
