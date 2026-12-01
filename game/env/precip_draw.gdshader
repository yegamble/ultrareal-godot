// Draw pass for rain streaks / snow flakes. Unlit but tinted by daylight so
// drops do not glow at night; soft-faded near the camera and with distance.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

global uniform float ur_daylight;
global uniform float ur_lightning;

uniform bool is_snow = false;
uniform float opacity = 0.45;

varying float v_dist;

void vertex() {
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float shape;
	if (is_snow) {
		shape = 1.0 - smoothstep(0.2, 1.0, length(uv));
	} else {
		shape = (1.0 - smoothstep(0.0, 1.0, abs(uv.x))) * (1.0 - smoothstep(0.6, 1.0, abs(uv.y)));
	}
	float light = clamp(0.05 + ur_daylight * 0.95 + ur_lightning * 2.0, 0.0, 1.5);
	vec3 col = is_snow ? vec3(0.95) : vec3(0.72, 0.76, 0.8);
	ALBEDO = col * light;
	float near_fade = smoothstep(0.3, 1.5, v_dist);
	float far_fade = 1.0 - smoothstep(10.0, 18.0, v_dist);
	ALPHA = shape * opacity * near_fade * far_fade * (is_snow ? 3.0 : 1.0);
}
