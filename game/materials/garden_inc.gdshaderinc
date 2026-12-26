// Local XZ, same camera window as the rain occlusion map. Both clump
// roots and ground use this profile. Keep the border outside the near
// field soft as the worker shifts the window.
global uniform sampler2D ur_garden_tex : filter_linear, repeat_disable;
global uniform vec4 ur_garden_rect;

vec4 ur_garden(vec2 local_xz) {
	if (ur_garden_rect.z <= 0.0) {
		return vec4(0.0);
	}
	vec2 uv = (local_xz - ur_garden_rect.xy) * ur_garden_rect.w;
	float radius = length(uv - 0.5);
	if (radius >= 0.5) {
		return vec4(0.0);
	}
	return textureLod(ur_garden_tex, uv, 0.0) * (1.0 - smoothstep(0.33, 0.5, radius));
}
