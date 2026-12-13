// Cliff detail in absolute metres, shared by live and overview terrain.
// The large beds run along the strike. A second set of nearly vertical
// fissures cuts through them. Alpha is surface relief in metres.
vec4 ur_cliff(vec3 p, vec4 warp) {
	vec2 face = vec2(p.x - p.z * 0.83, p.y + p.x * 0.12 + p.z * 0.16);
	vec4 beds = texture(detail_tex, face * vec2(0.0021, 0.0049) + (warp.rg - 0.5) * 0.031);
	vec4 joints = texture(detail_tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * face * 0.009 + beds.rg * 0.018);
	float strata = smoothstep(0.22, 0.73, beds.r * 0.72 + warp.b * 0.28);
	vec3 stone = mix(vec3(0.105, 0.102, 0.098), vec3(0.34, 0.292, 0.238), strata);
	float cracks = smoothstep(0.62, 0.9, max(joints.b, beds.b));
	stone *= mix(0.64, 1.22, joints.r) * (1.0 - 0.38 * cracks);
	float relief = 2.6 * beds.r + 1.65 * joints.r - 0.75 * cracks;
	return vec4(stone, relief);
}

// Surface gradient from neighbouring pixels. Unlike a flat projection
// this keeps the apparent depth of a fracture on a steep, oblique slope.
vec3 ur_cliff_normal(vec3 p, vec3 n, float relief, float strength) {
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 u = cross(dy, n);
	vec3 v = cross(n, dx);
	float det = dot(dx, u);
	vec3 grad = u * dFdx(relief) + v * dFdy(relief);
	return normalize(n - grad * (strength * sign(det) / max(abs(det), 1e-6)));
}
