// Window glass: thin transparent pane with Schlick fresnel. Reflections come
// from the engine's radiance (sky / reflection probes); transmission is
// darkened by the interior (unknown here, so a dim tint) and by dirt/rain.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float ur_wetness;
global uniform float ur_rain;
global uniform vec3 ur_origin;

uniform vec3 tint : source_color = vec3(0.55, 0.62, 0.6);
uniform float min_alpha = 0.18;
uniform float dirt = 0.15;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;

varying vec3 v_wpos;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
}

void fragment() {
	float cos_t = clamp(dot(normalize(-VERTEX), NORMAL), 0.0, 1.0);
	float fres = 0.04 + 0.96 * pow(1.0 - cos_t, 5.0);
	float d = smoothstep(0.4, 0.9, texture(detail_tex, v_wpos.xy * 0.4 + v_wpos.zx * 0.3).r) * dirt;
	// Rain rivulets: vertical streaks scrolling down when it rains.
	float riv = smoothstep(0.7, 0.9, texture(detail_tex, vec2(v_wpos.x * 3.0 + v_wpos.z * 3.0, v_wpos.y * 0.3 + TIME * 0.3)).g) * ur_rain;
	ALBEDO = mix(tint * 0.08, vec3(0.35, 0.33, 0.3), d);
	ROUGHNESS = mix(0.02, 0.35, d) + riv * 0.1;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	ALPHA = clamp(min_alpha + fres * 0.8 + d * 0.5 + riv * 0.1, 0.0, 1.0);
}
