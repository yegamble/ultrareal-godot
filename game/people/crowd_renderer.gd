class_name CrowdRenderer
extends RefCounted
## Mid-tier people: one RenderingServer MultiMesh per body template, its
## buffer uploaded once per frame if any visible slot changed.
## Templates: adult male, adult female, child (5-12), toddler (< 5); each
## instance is scaled to the person's height and tinted / posed through its
## colour and custom data (see human_crowd.gdshader). No nodes.

const SHADER: Shader = preload("res://people/human_crowd.gdshader")
const KINDS: PackedStringArray = ["male", "female", "child", "toddler"]
# Green and blue use exponents 64..191. The top two bits select
# a range of 32 exponents, leaving 23 bits for the mantissa.
const WORD_SCALE: Array[float] = [pow(2.0, -86), pow(2.0, -54), pow(2.0, -22), pow(2.0, 10)]
const STRIDE: int = 20   # 12 transform + 4 colour + 4 custom
const WRITE_BASIS := 1
const WRITE_LOOK := 2
const WRITE_TILT := 4
const WRITE_REUSED := 8
const WRITE_FULL := 16

var capacity: int = 160
var templates: Array[BodyParams] = []
var meshes: Array[ArrayMesh] = []
var materials: Array[ShaderMaterial] = []
var _mm: Array[RID] = []
var _inst: Array[RID] = []
var _all := PackedFloat32Array()   # 4 templates x capacity x STRIDE, written in place
# A slot often keeps its orientation and clothing while the person walks.
# Cache the exact values by buffer offset, independent of resident order.
var _basis: Array[Basis] = []
var _scale := PackedVector3Array()
var _look: Array[Vector3i] = []
var _count := PackedInt32Array([0, 0, 0, 0])
var _last := PackedInt32Array([0, 0, 0, 0])
# One bit per template. A skipped commit must leave this set until upload.
var _pending_upload := 0
var last_write_flags := 0   # Only sampled while FrameProbe is enabled.
var _shadows: bool = true
var stat_instances: int = 0


func setup(scenario: RID, cap: int = 160) -> void:
	capacity = cap
	_pending_upload = 0
	_all.resize(4 * capacity * STRIDE)
	_basis.resize(4 * capacity)
	_scale.resize(4 * capacity)
	_basis.fill(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO))
	_look.resize(4 * capacity)
	# A valid zero word must still be encoded on its first use.
	_look.fill(Vector3i(0, 0, 1 << 30))
	for k: int in KINDS.size():
		var p: BodyParams = BodyParams.from_identity(BodyParams.canonical(KINDS[k]))
		templates.append(p)
		var mesh: ArrayMesh = HumanMesh.to_mesh(HumanMesh.build(p, true), true)
		meshes.append(mesh)
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		var j: PackedVector3Array = HumanSkeleton.joints(p)
		mat.set_shader_parameter(&"hip_l", j[HumanSkeleton.L_UPPER_LEG])
		mat.set_shader_parameter(&"knee_l", j[HumanSkeleton.L_LOWER_LEG])
		mat.set_shader_parameter(&"ankle_l", j[HumanSkeleton.L_FOOT])
		mat.set_shader_parameter(&"shoulder_l", j[HumanSkeleton.L_UPPER_ARM])
		mat.set_shader_parameter(&"elbow_l", j[HumanSkeleton.L_LOWER_ARM])
		# Waist to jaw in template space. The third component is one
		# percent of stature, the relaxed head offset on the near rig.
		mat.set_shader_parameter(&"posture", Vector3(p.spine_y, 1.0 / (p.chin_y - p.spine_y), 0.01 * p.height))
		mat.set_shader_parameter(&"head_c", Vector3(0.0, p.eye_y, -0.01))
		mat.set_shader_parameter(&"jaw_pivot", j[HumanSkeleton.JAW])
		mat.set_shader_parameter(&"head_hinge", j[HumanSkeleton.HEAD])
		mat.set_shader_parameter(&"neck_base", p.neck_y / p.height)
		mat.set_shader_parameter(&"waist", p.hip_y / p.height)
		materials.append(mat)
		var mm: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(mm, mesh.get_rid())
		RenderingServer.multimesh_allocate_data(mm, capacity, RenderingServer.MULTIMESH_TRANSFORM_3D, true, true)
		RenderingServer.multimesh_set_visible_instances(mm, 0)
		var inst: RID = RenderingServer.instance_create2(mm, scenario)
		RenderingServer.instance_geometry_set_material_override(inst, mat.get_rid())
		RenderingServer.instance_set_custom_aabb(inst, AABB(Vector3(-4000, -4000, -4000), Vector3(8000, 8000, 8000)))
		_mm.append(mm)
		_inst.append(inst)



func set_scenario(scenario: RID) -> void:
	for inst: RID in _inst:
		RenderingServer.instance_set_scenario(inst, scenario)


func set_shadows(on: bool) -> void:
	_shadows = on
	for inst: RID in _inst:
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst, RenderingServer.SHADOW_CASTING_SETTING_ON if on else RenderingServer.SHADOW_CASTING_SETTING_OFF)


static func template_for(p: BodyParams) -> int:
	if p.age < 5.0:
		return 3
	if p.age < 13.0:
		return 2
	return 1 if p.sex == BodyParams.SEX_FEMALE else 0


static func pack565(c: Color) -> int:
	return (clampi(roundi(c.r * 31.0), 0, 31) << 11) | (clampi(roundi(c.g * 63.0), 0, 63) << 5) | clampi(roundi(c.b * 31.0), 0, 31)


## Per-person constant colour words (computed once per person).
static func pack_look(p: BodyParams, skin_v: float) -> Vector3i:
	var hair_cls: int = 0
	match p.hair_style:
		BodyParams.HAIR_LONG:
			hair_cls = 1
		BodyParams.HAIR_PONYTAIL:
			hair_cls = 2
		BodyParams.HAIR_BALD:
			hair_cls = 3
	var flags: int = (1 if p.sleeve > 0.9 else 0) | (2 if p.hem > 0.9 else 0) | (hair_cls << 2)
	var shoe: int = 0
	var sc: Color = p.shoe_color
	if sc.r > 0.6:
		shoe = 2
	elif sc.b < sc.r * 0.6:
		shoe = 1
	elif sc.r > 0.15:
		shoe = 3
	# Reserve bits 21–23 of the first word for signed eye displacement.
	var wear: int = shoe | (p.top << 2) | (p.bag << 5)
	var skin_word := pack565(p.bottom_color) | (clampi(roundi(skin_v * 255.0), 0, 255) << 16)
	# Match the near rig's five stubble levels and the two beard shapes.
	var facial_hair := 0
	if p.beard:
		facial_hair = 6 if p.seed % 3 == 0 else 7
	elif p.sex == BodyParams.SEX_MALE and p.age >= 18.0:
		facial_hair = 1 + posmod(p.seed, 5)
	skin_word |= facial_hair << 24
	# HumanMesh._hair_shell places the part on positive X for odd seeds.
	skin_word |= (p.seed & 1) << 27
	# The near spine adds about 5% of stature at full stoop. Four
	# positions 1.3% apart track it up to the shared rig limit.
	skin_word |= clampi(roundi(3.8 * p.stoop), 0, 3) << 28
	# The near rig derives both controls from the wearer's seed. Keep
	# eight mouth heights and the centres of four left/right bias bins.
	var rest := HumanRig.resting_expression(p.seed)
	var mouth := roundi(7.0 * rest.x)
	var bias := mini(3, floori(4.0 * rest.z))
	# Preserve the direction of the resting brow lift independently
	# of a smile or gaze shift.
	var brow := int(rest.y >= 0.5)
	var hair_word := pack565(p.hair_color) | (wear << 16) | (mouth << 24) | (bias << 27) | (brow << 29)
	if p.glasses:
		# The sign picks the same light metal frames as HumanRig.apply_look.
		hair_word |= 1 << 23
		if (p.seed & 4) != 0:
			hair_word = -hair_word
		# The complement distinguishes oval frames even on an all-zero word.
		if posmod(p.seed, 3) == 0:
			skin_word = ~skin_word
	# Shift the alternate cut into [-2^24, -1]. The low 24 bits stay intact so
	# add() can still OR in the outdoor and gaze bits before upload.
	var shirt_word := pack565(p.top_color) | (flags << 16)
	# Match HumanMesh._temple_locks, where the loose side opposes the part.
	var right_lock := hair_cls == 1 and (p.seed & 1) == 0
	# The long half of the near ponytail's 43-phase cosine.
	var long_tail := false
	if hair_cls == 2:
		var phase := posmod(p.seed, 43)
		long_tail = phase <= 10 or phase >= 33
	if p.hair_style == BodyParams.HAIR_CURLY or right_lock or long_tail:
		shirt_word -= 1 << 24
	return Vector3i(shirt_word, skin_word, hair_word)


func begin() -> void:
	for k: int in 4:
		_count[k] = 0


## Adds one instance; [param look] from [method pack_look]; returns false when full.
func add(kind: int, xf: Transform3D, look: Vector3i, outdoors: bool, arm: float, hl: float, kl: float, hr: float, kr: float, load_side: float = 0.0, head_yaw: float = 0.0, eye_x: float = 0.0, body_scale: Vector3 = Vector3.ONE, jaw: float = 0.0, head_pitch: float = 0.0, eye_y: float = 0.0) -> bool:
	var n: int = _count[kind]
	if n >= capacity:
		if FrameProbe.enabled:
			last_write_flags = WRITE_FULL
		return false
	var slot: int = kind * capacity + n
	var o: int = slot * STRIDE
	# Translation changes every step. Only rescale the axes on a turn
	# or a change of occupant or body dimensions.
	var basis_changed := _basis[slot] != xf.basis or _scale[slot] != body_scale
	if basis_changed:
		_basis[slot] = xf.basis
		_scale[slot] = body_scale
		var bs := xf.scaled_local(body_scale).basis
		_all[o] = bs.x.x; _all[o + 1] = bs.y.x; _all[o + 2] = bs.z.x
		_all[o + 4] = bs.x.y; _all[o + 5] = bs.y.y; _all[o + 6] = bs.z.y
		_all[o + 8] = bs.x.z; _all[o + 9] = bs.y.z; _all[o + 10] = bs.z.z
	if outdoors:
		look.x |= 16 << 16
	if eye_x != 0.0:
		look.x |= (clampi(roundi(eye_x * 128.0), -3, 3) & 7) << 21
	# Reserve 25 signed bits in the cache key for the shirt, cut and
	# lateral gaze. Each of 19 neck angles has three vertical eye steps.
	var shirt := look.x
	var tilt := 0
	if head_pitch != 0.0 or eye_y != 0.0:
		tilt = 3 * clampi(roundi(head_pitch * 40.0), -9, 9) + clampi(roundi(eye_y * 128.0), -1, 1)
		look.x += tilt << 25
	var last := _look[slot]
	var look_changed := last != look
	if FrameProbe.enabled:
		last_write_flags = (WRITE_BASIS if basis_changed else 0) | (WRITE_LOOK if look_changed else 0) | (WRITE_TILT if tilt != 0 else 0)
	if look_changed:
		_look[slot] = look
		if tilt == 0:
			_all[o + 12] = float(shirt)
		else:
			# Use normal floats strictly between zero and one. Offset the
			# green word exponent by -60, yielding 0x02000000 + payload.
			var payload := (shirt & 0xffffff) | ((tilt + 28) << 24)
			var bits := (0x800000 | (payload & 0x7fffff)) << ((payload >> 23) & 31)
			var red := float(bits) * WORD_SCALE[payload >> 28] * pow(2.0, -60)
			_all[o + 12] = -red if shirt < 0 else red
		# A gaze shift changes only the first word.
		if look.y != last.y or look.z != last.z:
			# All 30 bits round-trip in a normal float32 with exponent
			# 64..191. Keep the oval frame sign independent of posture.
			var raw := ~look.y if look.y < 0 else look.y
			var mag := float((0x800000 | (raw & 0x7fffff)) << ((raw >> 23) & 31)) * WORD_SCALE[raw >> 28]
			_all[o + 13] = -mag if look.y < 0 else mag
			# The brass frame uses the sign. Its frame bit ensures nonzero magnitude.
			var blue := absi(look.z)
			var value := float((0x800000 | (blue & 0x7fffff)) << ((blue >> 23) & 31)) * WORD_SCALE[blue >> 28]
			_all[o + 14] = -value if look.z < 0 else value
	# Keep all four 6-bit arm angles exact. Speech uses the negative
	# range, with the high arm bit and four jaw bits in the exponent.
	# Magnitude starts at 2^23 (float32 bits 0x4b000000).
	if jaw >= 0.5 / 15.0:
		var word := int(arm) | (mini(15, roundi(15.0 * jaw)) << 24)
		arm = -float((0x800000 | (word & 0x7fffff)) << (word >> 23))
	# Encode the head turn in the left knee word at 1/64 radian.
	kl += 4.0 * roundi(64.0 * head_yaw)
	# Knee flexion stays in [0, PI]. Each 4-radian interval carries
	# one load level. Float32 knee error stays below 0.00001 radians.
	kr += 4.0 * roundi(31.0 * load_side)
	_count[kind] = n + 1
	# Stop comparing once any slot requires the whole template to upload.
	# Compare all eight remaining words at float32 precision, without an epsilon.
	var mask := 1 << kind
	if (_pending_upload & mask) == 0:
		if (not basis_changed and not look_changed
				and Vector4(xf.origin.x, xf.origin.y, xf.origin.z, arm) == Vector4(_all[o + 3], _all[o + 7], _all[o + 11], _all[o + 15])
				and Vector4(hl, kl, hr, kr) == Vector4(_all[o + 16], _all[o + 17], _all[o + 18], _all[o + 19])):
			if FrameProbe.enabled:
				last_write_flags |= WRITE_REUSED
			return true
		_pending_upload |= mask
	_all[o + 3] = xf.origin.x
	_all[o + 7] = xf.origin.y
	_all[o + 11] = xf.origin.z
	_all[o + 15] = arm
	_all[o + 16] = hl
	_all[o + 17] = kl
	_all[o + 18] = hr
	_all[o + 19] = kr
	return true


func commit() -> void:
	var total: int = 0
	for k: int in 4:
		if _count[k] > 0 and (_pending_upload & (1 << k)) != 0:
			RenderingServer.multimesh_set_buffer(_mm[k], _all.slice(k * capacity * STRIDE, (k + 1) * capacity * STRIDE))
			_pending_upload &= ~(1 << k)
		if _last[k] != _count[k]:
			RenderingServer.multimesh_set_visible_instances(_mm[k], _count[k])
			_last[k] = _count[k]
		total += _count[k]
	stat_instances = total


func count() -> int:
	return _count[0] + _count[1] + _count[2] + _count[3]


func free_rids() -> void:
	for inst: RID in _inst:
		RenderingServer.free_rid(inst)
	for mm: RID in _mm:
		RenderingServer.free_rid(mm)
	_inst.clear()
	_mm.clear()
