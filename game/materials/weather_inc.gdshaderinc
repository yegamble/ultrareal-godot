// Shared weather lookups for opaque world materials (building, terrain).
//
// ur_sheltered(p): 1 where a roof or floor of a building lies above world
// position p (rain occluder height map), 0 in the open.
// ur_cloud_shadow(p): direct-light attenuation of the sky's cloud layer at p.

float ur_sheltered(vec3 wpos) {
	return 0.0;
}

float ur_cloud_shadow(vec3 wpos) {
	return 1.0;
}
