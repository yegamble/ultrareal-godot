// GPU precipitation: particles live in a box around the emitter (which follows
// the camera) and wrap around its edges, so the volume never "runs out" and the
// emitter can move freely. Velocity = terminal fall speed + global wind
// (+ flutter for snow). Intensity hides a fraction of the particles.
shader_type particles;
render_mode disable_velocity;

global uniform vec3 ur_wind;

uniform vec3 box_extents = vec3(18.0, 12.0, 18.0);
uniform float fall_speed = 9.0;      // m/s terminal velocity (rain ~6-9, snow ~1)
uniform float wind_coupling = 1.0;   // how strongly drops follow the wind
uniform float flutter = 0.0;         // m/s lateral random motion (snow)
uniform float intensity = 1.0;       // 0..1 fraction of particles visible
uniform float particle_scale = 1.0;

float hash(uint n) {
	n = (n << 13u) ^ n;
	n = n * (n * n * 15731u + 789221u) + 1376312589u;
	return float(n & 0x7fffffffu) / float(0x7fffffff);
}

void start() {
	vec3 r = vec3(hash(INDEX * 3u + RANDOM_SEED), hash(INDEX * 3u + 1u + RANDOM_SEED), hash(INDEX * 3u + 2u + RANDOM_SEED));
	TRANSFORM = mat4(1.0);
	TRANSFORM[3].xyz = EMISSION_TRANSFORM[3].xyz + (r * 2.0 - 1.0) * box_extents;
	CUSTOM = vec4(hash(INDEX * 7u + 5u), hash(INDEX * 11u + 3u), 0.0, 0.0);
}

void process() {
	float id = CUSTOM.x;
	vec3 v = vec3(0.0, -fall_speed * (0.85 + 0.3 * CUSTOM.y), 0.0) + ur_wind * wind_coupling;
	if (flutter > 0.0) {
		float t = TIME * (0.6 + id) + id * 50.0;
		v += vec3(sin(t * 1.3), 0.0, cos(t * 1.1)) * flutter;
	}
	VELOCITY = v;
	vec3 pos = TRANSFORM[3].xyz + v * DELTA;
	vec3 c = EMISSION_TRANSFORM[3].xyz;
	vec3 rel = pos - c;
	rel = mod(rel + box_extents, box_extents * 2.0) - box_extents;
	pos = c + rel;
	float vis = step(id, intensity) * particle_scale;
	TRANSFORM = mat4(1.0);
	TRANSFORM[0].x = vis;
	TRANSFORM[1].y = vis;
	TRANSFORM[2].z = vis;
	TRANSFORM[3].xyz = pos;
	ACTIVE = true;
}
