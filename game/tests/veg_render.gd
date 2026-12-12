class_name VegRender
extends RefCounted
## Headless CPU specimen render (no GPU, no window): rasterises tree meshes
## (MeshAccum, as VegetationMeshGen builds them) in perspective with a
## z-buffer, alpha-testing the foliage cards against the scanned atlas (mip 1),
## and shades them roughly like foliage_inc: scanned albedo x the species tint,
## a sun term dimmed by the baked crown AO (AO_LIGHT_AFFECT 0.6), sky ambient
## x AO, the crown core with the shader's noise holes, bark from the scan's
## mean colour. Not the game's lighting (no shadows, no SSAO, no tonemapper):
## a tool to judge shapes, branching and crown structure without a windowed
## launch (devtools/veg_render_cpu.gd), and the source of the silhouette
## metrics in the tests ([method foliage_mask]).

const SUN: Vector3 = Vector3(0.45, 0.72, 0.53)
const SUN_I: float = 2.4
const AMB: float = 0.55
## The shader's sky fill on crown-shaded quads (global ur_foliage_fill, the
## game's default).
static var sky_fill: float = float((ProjectSettings.get_setting("shader_globals/ur_foliage_fill", {"value": 0.0}) as Dictionary)["value"])

var w: int
var h: int
var cam: Transform3D
var focal: float
var zb := PackedFloat32Array()
var rgb := PackedFloat32Array()   # linear colour
var kind := PackedByteArray()      # 0 sky / ground, 1 foliage card, 2 bark, 3 crown core
var skip_core: bool = false        # diagnosis: draw without the crown cores
var skip_leaves: bool = false      # limb visibility: wood only
var crown_keep: float = 1.0        # Settings veg_crown (High 0.5): LOD0 crown cards kept

static var _atlas_rgba: Dictionary = {}   # atlas -> [PackedByteArray, w, h]
static var _detail: Image


func _init(width: int, height: int, cam_pos: Vector3, target: Vector3, fov_deg: float = 50.0, ground: bool = true) -> void:
	w = width
	h = height
	cam = Transform3D(Basis.IDENTITY, cam_pos).looking_at(target, Vector3.UP)
	focal = (h * 0.5) / tan(deg_to_rad(fov_deg) * 0.5)
	zb.resize(w * h)
	zb.fill(INF)
	rgb.resize(w * h * 3)
	kind.resize(w * h)
	var inv: Transform3D = cam.affine_inverse()
	for y: int in h:
		for x: int in w:
			# Sky gradient above the horizon, a flat lawn below.
			var d: Vector3 = cam.basis * Vector3((x + 0.5 - w * 0.5) / focal, -(y + 0.5 - h * 0.5) / focal, -1.0)
			var c: Color
			if d.y < 0.0 and ground:
				var t: float = -cam_pos.y / d.y
				var dist: float = t * d.length()
				c = Color(0.06, 0.1, 0.028).lerp(Color(0.32, 0.38, 0.42), clampf(dist / 2500.0, 0.0, 0.6))
			else:
				var e: float = clampf(d.normalized().y, 0.0, 1.0)
				c = Color(0.42, 0.52, 0.66).lerp(Color(0.16, 0.3, 0.6), pow(e, 0.6))
			var o: int = (y * w + x) * 3
			rgb[o] = c.r
			rgb[o + 1] = c.g
			rgb[o + 2] = c.b
	var _u: Transform3D = inv


## Atlas colour + alpha at mip 1 (bytes RGBA, width, height).
static func atlas_rgba(atlas: String) -> Array:
	if _atlas_rgba.has(atlas):
		return _atlas_rgba[atlas]
	var img: Image = VegetationAssets.atlas_albedo(atlas).get_image().duplicate()
	img.decompress()
	var lw: int = img.get_width() >> 1
	var lh: int = img.get_height() >> 1
	var off: int = img.get_mipmap_offset(1)
	var data: PackedByteArray = img.get_data().slice(off, off + lw * lh * 4)
	_atlas_rgba[atlas] = [data, lw, lh]
	return _atlas_rgba[atlas]


static func _lin(c: Color) -> Color:
	return c.srgb_to_linear()


## Draws [param acc] placed by [param xf]. [param look]: the species look
## (VegetationLibrary.SPECS), [param atlas] / [param bark] its textures,
## [param leaf] 1 summer .. 0 bare (deciduous cards drop like the shader's).
func add(acc: MeshAccum, xf: Transform3D, look: Dictionary, atlas: String, bark: String, leaf: float = 1.0, deciduous: bool = true) -> void:
	var al: Array = atlas_rgba(atlas)
	var adata: PackedByteArray = al[0]
	var aw: int = al[1]
	var ah: int = al[2]
	if _detail == null:
		_detail = NoiseLib.detail().get_image().duplicate()
		_detail.clear_mipmaps()
	var tint: Color = _lin(look.get("leaf_tint", Color.WHITE))
	var tint2: Color = _lin(look.get("leaf_tint_alt", look.get("leaf_tint", Color.WHITE)))
	var core_col: Color = _lin(VegetationSpecies.twig_mean_color(atlas)) * _lin(look.get("core_tint", Color(0.42, 0.46, 0.36)))
	var bm: Array = VegetationAssets.doc()["bark"][bark]["mean_linear"]
	var bark_col: Color = Color(float(bm[0]), float(bm[1]), float(bm[2])) * _lin(look.get("bark_tint", Color.WHITE))
	var bstyle: int = int(look.get("bark_style", 0))
	var inv: Transform3D = cam.affine_inverse()
	var n: int = acc.verts.size()
	var sx := PackedFloat32Array()
	var sy := PackedFloat32Array()
	var sz := PackedFloat32Array()
	sx.resize(n)
	sy.resize(n)
	sz.resize(n)
	var wp := PackedVector3Array()
	wp.resize(n)
	var wn := PackedVector3Array()
	wn.resize(n)
	for i: int in n:
		var p: Vector3 = xf * acc.verts[i]
		wp[i] = p
		wn[i] = (xf.basis * acc.normals[i]).normalized()
		var q: Vector3 = inv * p
		sz[i] = -q.z
		if -q.z > 0.05:
			sx[i] = w * 0.5 + q.x / -q.z * focal
			sy[i] = h * 0.5 - q.y / -q.z * focal
	var sun: Vector3 = SUN.normalized()
	var top_y: float = 0.0
	for p: Vector3 in acc.verts:
		top_y = maxf(top_y, p.y)
	var idx: PackedInt32Array = acc.indices
	for t: int in range(0, idx.size(), 3):
		var i0: int = idx[t]
		var i1: int = idx[t + 1]
		var i2: int = idx[t + 2]
		if sz[i0] <= 0.05 or sz[i1] <= 0.05 or sz[i2] <= 0.05:
			continue
		var part: int = posmod(int(floor(acc.uv2s[i0].x + 0.01)), 4)
		var rnd: float = acc.uv2s[i0].y
		var fade: float = 1.0
		var crown_shaded: bool = false
		if part == VegetationMeshGen.PART_LEAF and rnd >= 16.0:
			rnd -= 16.0
			crown_shaded = true
		if part == VegetationMeshGen.PART_LEAF and rnd >= 8.0:
			# Leaf-cluster quad: dissolves edge-on (foliage_inc).
			rnd -= 8.0
			var gn: Vector3 = (wp[i1] - wp[i0]).cross(wp[i2] - wp[i0]).normalized()
			var vd: Vector3 = (cam.origin - wp[i0]).normalized()
			fade = smoothstep(0.12, 0.42, absf(gn.dot(vd)))
			if fade <= 0.0:
				continue
		if part == VegetationMeshGen.PART_LEAF and rnd >= 4.0:
			# One-sided cluster quad: dropped when it faces away from the camera
			# (seen from the crown centre, as foliage_inc does).
			rnd -= 4.0
			var cull_n: Vector3 = wn[i0]
			if crown_shaded:
				cull_n = xf.basis * Vector3(acc.tangents[i0 * 4], acc.tangents[i0 * 4 + 1], acc.tangents[i0 * 4 + 2])
			if cull_n.dot(cam.origin - (xf * Vector3(0.0, top_y * 0.6, 0.0))) < 0.0:
				continue
		if rnd >= 2.0:
			rnd -= 2.0
			if part == VegetationMeshGen.PART_LEAF and fmod(rnd * 17.31, 1.0) >= crown_keep:
				continue   # thinned by the crown-density setting (foliage_inc)
		if part == VegetationMeshGen.PART_LEAF and deciduous and rnd * 0.98 + 0.01 > leaf:
			continue
		if part == VegetationMeshGen.PART_CORE and ((deciduous and leaf < 0.6) or skip_core):
			continue
		if skip_leaves and part != VegetationMeshGen.PART_BARK:
			continue
		var ax: float = sx[i0]
		var ay: float = sy[i0]
		var bx: float = sx[i1]
		var by: float = sy[i1]
		var cx: float = sx[i2]
		var cy: float = sy[i2]
		var area: float = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
		if absf(area) < 1e-6:
			continue
		var x0: int = maxi(int(minf(ax, minf(bx, cx))), 0)
		var x1: int = mini(int(maxf(ax, maxf(bx, cx))) + 1, w - 1)
		var y0: int = maxi(int(minf(ay, minf(by, cy))), 0)
		var y1: int = mini(int(maxf(ay, maxf(by, cy))) + 1, h - 1)
		if x0 > x1 or y0 > y1:
			continue
		var ua: Vector2 = acc.uvs[i0]
		var ub: Vector2 = acc.uvs[i1]
		var uc: Vector2 = acc.uvs[i2]
		var ca: Color = acc.colors[i0]
		var cb: Color = acc.colors[i1]
		var cc: Color = acc.colors[i2]
		var na: Vector3 = wn[i0]
		var nb: Vector3 = wn[i1]
		var nc: Vector3 = wn[i2]
		var tmix: float = clampf(rnd * 0.6 + 0.2, 0.0, 1.0)
		var leaf_tint: Color = tint.lerp(tint2, tmix)
		for py: int in range(y0, y1 + 1):
			var fy: float = py + 0.5
			for px: int in range(x0, x1 + 1):
				var fx: float = px + 0.5
				var w0: float = ((bx - fx) * (cy - fy) - (by - fy) * (cx - fx)) / area
				var w1: float = ((cx - fx) * (ay - fy) - (cy - fy) * (ax - fx)) / area
				var w2: float = 1.0 - w0 - w1
				if w0 < 0.0 or w1 < 0.0 or w2 < 0.0:
					continue
				var z: float = sz[i0] * w0 + sz[i1] * w1 + sz[i2] * w2
				var k: int = py * w + px
				if z >= zb[k]:
					continue
				var nrm: Vector3 = (na * w0 + nb * w1 + nc * w2).normalized()
				var ao: float = ca.a * w0 + cb.a * w1 + cc.a * w2
				var alb: Color
				if part == VegetationMeshGen.PART_LEAF:
					var uv: Vector2 = ua * w0 + ub * w1 + uc * w2
					var tx: int = clampi(int(uv.x * aw), 0, aw - 1)
					var ty: int = clampi(int(uv.y * ah), 0, ah - 1)
					var o: int = (ty * aw + tx) * 4
					if adata[o + 3] * fade < 128.0:
						continue
					alb = Color(adata[o] / 255.0, adata[o + 1] / 255.0, adata[o + 2] / 255.0).srgb_to_linear() * leaf_tint
				elif part == VegetationMeshGen.PART_CORE:
					var pw: Vector3 = wp[i0] * w0 + wp[i1] * w1 + wp[i2] * w2
					var an: Vector3 = nrm.abs()
					var m: Vector2 = Vector2(pw.x, pw.z) if an.y > maxf(an.x, an.z) else (Vector2(pw.z, pw.y) if an.x > an.z else Vector2(pw.x, pw.y))
					if VegCoverage.core_open(_detail, m):
						continue
					alb = core_col * lerpf(0.7, 1.1, fmod(absf(m.x * 3.1 + m.y * 1.7), 1.0)) * lerpf(0.55, 1.0, smoothstep(-0.8, 0.1, nrm.y))
				else:
					alb = bark_col
					if bstyle == 1 and rnd > 0.06:
						alb = Color(0.2, 0.2, 0.18)
					elif bstyle == 2:
						alb = Color(0.1, 0.1, 0.09)
					if rnd < 0.03:
						alb *= 0.7
				var vdir: Vector3 = (cam.origin - (wp[i0] * w0 + wp[i1] * w1 + wp[i2] * w2)).normalized()
				if part == VegetationMeshGen.PART_LEAF and nrm.dot(vdir) < 0.0 and not crown_shaded:
					nrm = -nrm
				var ndl: float = maxf(nrm.dot(sun), 0.0)
				var back: float = 0.0
				if part == VegetationMeshGen.PART_LEAF:
					back = maxf(-nrm.dot(sun), 0.0) * 0.25
				if crown_shaded:
					# The shader's crown_backlight and crown_ao_floor (foliage_inc; the
					# material sets them from these constants).
					back *= VegetationMeshGen.CROWN_BACKLIGHT
					ao = maxf(ao, VegetationMeshGen.CROWN_AO_FLOOR)
				var fill: float = sky_fill * SUN_I * lerpf(0.5, 1.0, ao) if crown_shaded else 0.0   # the shader's sky fill
				var light: float = fill + (ndl + back) * SUN_I * lerpf(1.0, ao, 0.6 if part != VegetationMeshGen.PART_CORE else 0.8) + AMB * ao * (0.6 + 0.4 * maxf(nrm.y, 0.0))
				zb[k] = z
				kind[k] = 2 if part == VegetationMeshGen.PART_BARK else (3 if part == VegetationMeshGen.PART_CORE else 1)
				var o3: int = k * 3
				rgb[o3] = alb.r * light
				rgb[o3 + 1] = alb.g * light
				rgb[o3 + 2] = alb.b * light


## The render as an sRGB image (a simple filmic curve on the linear light).
func image() -> Image:
	var data := PackedByteArray()
	data.resize(w * h * 3)
	for i: int in w * h * 3:
		var v: float = rgb[i]
		v = v / (1.0 + v * 0.6) * 1.15
		var s: float = v * 12.92 if v <= 0.0031308 else 1.055 * pow(v, 1.0 / 2.4) - 0.055
		data[i] = clampi(int(s * 255.0 + 0.5), 0, 255)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGB8, data)


## Mask of the foliage pixels (cards and cores) as bytes 0 / 1.
func foliage_mask() -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(w * h)
	for i: int in w * h:
		m[i] = 1 if kind[i] == 1 or kind[i] == 3 else 0
	return m


## Crown silhouette metrics of one tree mesh seen from the side (a narrow
## perspective from far away, close to orthographic; [param yaw] turns the
## view): {"masses": foliage masses on the outline (peaks of the outline's
## distance from the crown centroid within +-19 degrees, at least 4 % of the
## mean radius above the dips on both sides), "concavity": 1 - area inside the outline row spans /
## area of their convex hull (0 for an oval, larger for a lumpy outline),
## "gaps": share of the pixels inside the row spans that see through the
## crown (sky / ground between the masses), "bark_seen": share of them whose
## first hit is a limb (bare wood showing inside the crown), "limb_visible":
## of the wood in the crown's rows (rendered alone), the share still seen
## first with the foliage (limbs not hidden by leaves; the trunk between the
## crown base and the fork counts too), "core_seen": share of the crown's
## foliage pixels whose first hit is a crown core rather than a card
## ([param below]: seen from under the tree, looking up; [param keep]: the
## LOD0 crown density, High 0.5),
## "width", "height" (m) and "base" (lowest foliage, m)}.
static func crown_metrics(acc: MeshAccum, height: float, atlas: String, yaw: float = 0.0, res: int = 200, below: bool = false, keep: float = 1.0) -> Dictionary:
	# Framed on the larger of the height and the width (shrubs are wide).
	var ext: float = height
	for p: Vector3 in acc.verts:
		ext = maxf(ext, maxf(absf(p.x), absf(p.z)) * 2.0)
	var d: float = ext * 6.0
	var fov: float = rad_to_deg(2.0 * atan(ext * 0.62 / d))
	var cp := Vector3(sin(yaw) * d, height * 0.5, cos(yaw) * d)
	if below:
		# From under the tree looking up (a stand's interior sees crowns so).
		cp = Vector3(sin(yaw) * d * 0.05, height * 0.5 - d, cos(yaw) * d * 0.05)
	var vr := VegRender.new(res, res, cp, Vector3(0.0, height * 0.5, 0.0), fov, false)
	vr.crown_keep = keep
	vr.add(acc, Transform3D.IDENTITY, {}, atlas, "oak_bark", 1.0, false)
	# The wood alone, for the share of it the foliage leaves visible.
	var vw := VegRender.new(res, res, cp, Vector3(0.0, height * 0.5, 0.0), fov, false)
	vw.skip_leaves = true
	vw.add(acc, Transform3D.IDENTITY, {}, atlas, "oak_bark", 1.0, false)
	var wood_rows: int = 0
	var m_per_px: float = (2.0 * d * tan(deg_to_rad(fov) * 0.5)) / res
	var n: int = res
	var fol: int = 0
	var core: int = 0
	var bark_in: int = 0   # bark seen first inside the crown's row spans
	var span_area: int = 0
	var pts: Array[Vector2] = []
	var cx: float = 0.0
	var cy: float = 0.0
	var top: int = n
	var bottom: int = -1
	var xmin: int = n
	var xmax: int = -1
	for y: int in n:
		var first: int = -1
		var last: int = -1
		for x: int in n:
			var k: int = vr.kind[y * n + x]
			if k == 1 or k == 3:
				fol += 1
				core += 1 if k == 3 else 0
				cx += x
				cy += y
				if first < 0:
					first = x
				last = x
		if first >= 0:
			span_area += last - first + 1
			for x: int in range(first, last + 1):
				if vr.kind[y * n + x] == 2:
					bark_in += 1
			for x: int in n:
				if vw.kind[y * n + x] == 2:
					wood_rows += 1
			pts.append(Vector2(first, y))
			pts.append(Vector2(last + 1, y))
			pts.append(Vector2(first, y + 1))
			pts.append(Vector2(last + 1, y + 1))
			top = mini(top, y)
			bottom = maxi(bottom, y)
			xmin = mini(xmin, first)
			xmax = maxi(xmax, last)
	if fol == 0:
		return {}
	cx /= fol
	cy /= fol
	var hull: PackedVector2Array = Geometry2D.convex_hull(PackedVector2Array(pts))
	var hull_area: float = 0.0
	for i: int in hull.size() - 1:
		hull_area += hull[i].x * hull[i + 1].y - hull[i + 1].x * hull[i].y
	hull_area = absf(hull_area) * 0.5
	# Outline radius per angle (furthest foliage pixel from the centroid).
	const BINS: int = 96
	var rad := PackedFloat32Array()
	rad.resize(BINS)
	for y: int in n:
		for x: int in n:
			var k: int = vr.kind[y * n + x]
			if k != 1 and k != 3:
				continue
			var dx: float = x + 0.5 - cx
			var dy: float = y + 0.5 - cy
			var b: int = posmod(int(floor((atan2(dy, dx) / TAU + 0.5) * BINS)), BINS)
			rad[b] = maxf(rad[b], sqrt(dx * dx + dy * dy))
	var sm := PackedFloat32Array()
	sm.resize(BINS)
	var mean: float = 0.0
	for i: int in BINS:
		sm[i] = (rad[posmod(i - 1, BINS)] + rad[i] * 2.0 + rad[(i + 1) % BINS]) * 0.25
		mean += sm[i] / BINS
	var masses: int = 0
	for i: int in BINS:
		var is_max: bool = true
		var lo_l: float = INF
		var lo_r: float = INF
		for j: int in range(1, 6):
			if sm[posmod(i - j, BINS)] > sm[i] or sm[(i + j) % BINS] > sm[i]:
				is_max = false
				break
			lo_l = minf(lo_l, sm[posmod(i - j, BINS)])
			lo_r = minf(lo_r, sm[(i + j) % BINS])
		if is_max and sm[i] - maxf(lo_l, lo_r) >= 0.04 * mean:
			masses += 1
	# Central third of the crown (middle third of its width and of its height):
	# share that is foliage (a hollow ring of masses scores low).
	var cfol: int = 0
	var cn: int = 0
	var cx0: int = xmin + (xmax - xmin) / 3
	var cx1: int = xmax - (xmax - xmin) / 3
	var cy0: int = top + (bottom - top) / 3
	var cy1: int = bottom - (bottom - top) / 3
	for y: int in range(cy0, cy1 + 1):
		for x: int in range(cx0, cx1 + 1):
			cn += 1
			var kk: int = vr.kind[y * n + x]
			if kk == 1 or kk == 3:
				cfol += 1
	return {"masses": masses, "concavity": 1.0 - float(span_area) / maxf(hull_area, 1.0), "gaps": 1.0 - float(fol) / maxf(span_area, 1.0),
		"centre_fill": float(cfol) / maxf(cn, 1.0),
		"core_seen": float(core) / fol, "bark_seen": float(bark_in) / maxf(span_area, 1.0),
		"limb_visible": float(bark_in) / maxf(wood_rows, 1.0), "width": (xmax - xmin + 1) * m_per_px, "height": (bottom - top + 1) * m_per_px,
		"base": height * 0.5 + (n * 0.5 - (bottom + 1)) * m_per_px}


## Shading of a crown (side view, shaded render, [param keep] crown density):
## the foliage luminance split into a crown-scale part (blurred over ~1/5 of
## the crown) and a mass-scale part (a ~2 px blur minus the crown-scale one).
## {"mass": std of the mass-scale part, "crown": spread (p90 - p10) of the
## crown-scale part, "ratio": mass / crown}. A crown lit as one volume (a lit
## and a shaded side) has a small ratio; masses each lit as a little box
## (bright top, dark sides, the "popcorn" look) a large one.
static func shading_metrics(acc: MeshAccum, height: float, atlas: String, look: Dictionary, keep: float = 0.5, res: int = 160, backlit: bool = false) -> Dictionary:
	var ext: float = height
	for p: Vector3 in acc.verts:
		ext = maxf(ext, maxf(absf(p.x), absf(p.z)) * 2.0)
	var d: float = ext * 6.0
	var fov: float = rad_to_deg(2.0 * atan(ext * 0.62 / d))
	# Backlit: the camera on the side away from the sun (the shaded side).
	var cp: Vector3 = Vector3(-SUN.x, 0.0, -SUN.z).normalized() * d if backlit else Vector3(d * 0.5, 0.0, d * 0.866)
	var vr := VegRender.new(res, res, Vector3(cp.x, height * 0.55, cp.z), Vector3(0.0, height * 0.55, 0.0), fov, false)
	vr.crown_keep = keep
	vr.add(acc, Transform3D.IDENTITY, look, atlas, "oak_bark", 1.0, false)
	var n: int = res
	var lum := PackedFloat32Array()
	lum.resize(n * n)
	var m := PackedFloat32Array()
	m.resize(n * n)
	var xmin: int = n
	var xmax: int = -1
	for i: int in n * n:
		if vr.kind[i] == 1:
			lum[i] = vr.rgb[i * 3] * 0.3 + vr.rgb[i * 3 + 1] * 0.59 + vr.rgb[i * 3 + 2] * 0.11
			m[i] = 1.0
			xmin = mini(xmin, i % n)
			xmax = maxi(xmax, i % n)
	if xmax < 0:
		return {}
	var big: int = maxi(3, (xmax - xmin) / 10)
	var small_l: PackedFloat32Array = _masked_blur(lum, m, n, 2)
	var big_l: PackedFloat32Array = _masked_blur(lum, m, n, big)
	var res_v := PackedFloat32Array()
	var cr := PackedFloat32Array()
	for i: int in n * n:
		if m[i] > 0.5:
			res_v.append(small_l[i] - big_l[i])
			cr.append(big_l[i])
	var mean: float = 0.0
	for x: float in res_v:
		mean += x / res_v.size()
	var var_: float = 0.0
	for x: float in res_v:
		var_ += (x - mean) * (x - mean) / res_v.size()
	cr.sort()
	var spread: float = cr[int(cr.size() * 0.9)] - cr[int(cr.size() * 0.1)]
	# Shaded side / lit side: crown-scale luminance, low vs high decile band.
	var lo_m: float = 0.0
	var hi_m: float = 0.0
	var nb: int = maxi(1, int(cr.size() * 0.15))
	for j: int in nb:
		lo_m += cr[int(cr.size() * 0.05) + j] / nb
		hi_m += cr[int(cr.size() * 0.8) + j] / nb
	# The brightest fifth of the crown under the same neutral sun. Sample
	# only visible leaves, so gaps, branches and the sky cannot shift the hue.
	var lit := Vector3.ZERO
	var bright: float = cr[int(cr.size() * 0.8)]
	for i: int in n * n:
		if m[i] > 0.5 and big_l[i] >= bright:
			lit += Vector3(vr.rgb[i * 3], vr.rgb[i * 3 + 1], vr.rgb[i * 3 + 2])
	# As displayed (the render's tone curve and sRGB), as a reference image is judged.
	return {"mass": sqrt(var_), "crown": spread, "ratio": sqrt(var_) / maxf(spread, 1e-4), "side": _display(lo_m) / maxf(_display(hi_m), 1e-4),
		"lit_rgb": lit / maxf(lit.y, 1e-5)}


## Linear light to the displayed 0..1 value ([method image]'s curve).
static func _display(v: float) -> float:
	v = v / (1.0 + v * 0.6) * 1.15
	return v * 12.92 if v <= 0.0031308 else 1.055 * pow(v, 1.0 / 2.4) - 0.055


## Box blur of [param v] over the pixels where [param m] is 1 (normalised by
## the mask), radius [param r], via summed-area tables.
static func _masked_blur(v: PackedFloat32Array, m: PackedFloat32Array, n: int, r: int) -> PackedFloat32Array:
	var sv := PackedFloat64Array()
	var sm := PackedFloat64Array()
	sv.resize((n + 1) * (n + 1))
	sm.resize((n + 1) * (n + 1))
	for y: int in n:
		var rv: float = 0.0
		var rm: float = 0.0
		for x: int in n:
			rv += v[y * n + x] * m[y * n + x]
			rm += m[y * n + x]
			sv[(y + 1) * (n + 1) + x + 1] = sv[y * (n + 1) + x + 1] + rv
			sm[(y + 1) * (n + 1) + x + 1] = sm[y * (n + 1) + x + 1] + rm
	var out := PackedFloat32Array()
	out.resize(n * n)
	for y: int in n:
		for x: int in n:
			var x0: int = maxi(x - r, 0)
			var x1: int = mini(x + r + 1, n)
			var y0: int = maxi(y - r, 0)
			var y1: int = mini(y + r + 1, n)
			var a: float = sv[y1 * (n + 1) + x1] - sv[y0 * (n + 1) + x1] - sv[y1 * (n + 1) + x0] + sv[y0 * (n + 1) + x0]
			var b: float = sm[y1 * (n + 1) + x1] - sm[y0 * (n + 1) + x1] - sm[y1 * (n + 1) + x0] + sm[y0 * (n + 1) + x0]
			out[y * n + x] = a / maxf(b, 1e-6)
	return out

