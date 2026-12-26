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

// Highland Crossing. Pixel footprint in log2 metres, including the rise of
// steep faces. Calculate outside material branches so Metal can select a
// stable mip level even where the rock mask cuts through a pixel quad.
float ur_land_lod(vec3 p) {
	vec3 area = cross(dFdx(p), dFdy(p));
	return 0.25 * log2(max(dot(area, area), 1e-12));
}

// Two perpendicular cuts through the same uplifted beds. A single face
// projection stretches into stripes wherever it looks along a hillside.
// The third, nearly horizontal cut carves runoff channels through both.
// LOD offsets account for 512 texture samples per repeat at each scale.
vec4 ur_crossing_cliff(vec3 p, vec4 warp, float lod) {
	vec2 strike = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p.xz;
	float bed = p.y + 0.16 * strike.x + 0.07 * strike.y + 5.0 * (warp.r - 0.5);
	vec4 layers = textureLod(detail_tex, vec2(strike.x * 0.0023, bed * 0.0055), lod + 1.0);
	vec4 blocks = textureLod(detail_tex, vec2(strike.y * 0.0075, bed * 0.0045)
			+ 0.024 * (layers.rg - 0.5), lod + 1.6);
	vec2 slope_uv = strike + vec2(0.17, -0.2) * p.y + (warp.rb - 0.5) * 3.0;
	vec4 cuts = textureLod(detail_tex, slope_uv * 0.012, lod + 2.6);
	float seams = smoothstep(0.57, 0.82, max(cuts.b, blocks.b));
	float ledges = smoothstep(0.29, 0.7, 0.52 * layers.r + 0.28 * blocks.r + 0.2 * warp.b);
	float outcrop = smoothstep(0.18, 0.68, 0.65 * blocks.g + 0.35 * cuts.r);
	vec3 stone = mix(vec3(0.086, 0.092, 0.104), vec3(0.325, 0.288, 0.239), ledges);
	stone *= (0.83 + 0.38 * outcrop) * (0.8 + 0.45 * cuts.r) * (1.0 - 0.37 * seams);
	float relief = 2.3 * ledges + 1.8 * blocks.r + 0.85 * outcrop + 1.5 * cuts.r - 0.52 * seams;
	return vec4(stone, relief);
}

// Coarse sand is left in darker swales. The eastward wind picks up the
// lighter fraction and deposits it along the lee side of the dune.
vec3 ur_crossing_sand(vec3 n, vec4 warp) {
	float drift = dot(n.xz, vec2(0.97, 0.233));
	float silt = smoothstep(0.18, 0.77, 0.64 * warp.r + 0.36 * warp.b + 0.37 * drift);
	vec3 sediment = mix(vec3(0.314, 0.174, 0.084), vec3(0.635, 0.47, 0.276), silt);
	return sediment * (0.98 - 0.18 * drift + 0.14 * (warp.g - 0.5));
}

// Surface gradient from neighbouring pixels. Limit the apparent slope of
// sub-pixel fractures so grazing angles don't throw black, sparkling flecks.
vec3 ur_cliff_normal(vec3 p, vec3 n, float relief, float strength) {
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 u = cross(dy, n);
	vec3 v = cross(n, dx);
	float det = dot(dx, u);
	vec3 grad = (u * dFdx(relief) + v * dFdy(relief)) * sign(det) / max(abs(det), 1e-6);
	return normalize(n - grad * (strength * inversesqrt(1.0 + 0.8 * dot(grad, grad))));
}
