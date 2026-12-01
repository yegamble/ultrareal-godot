class_name HumanSkeleton
extends RefCounted
## The procedural humanoid rig: 21 bones, all rest rotations identity (bone
## frames aligned with the model axes: +Y up, +Z forward, +X the character's
## left), so a local pose rotation is expressed directly in the model frame of
## the rest pose. Joint positions come from BodyParams; the mesh is generated
## in the same rest pose, so the bind pose of bone i is a pure translation
## (-joint_i).

const HIPS: int = 0
const SPINE: int = 1
const CHEST: int = 2
const NECK: int = 3
const HEAD: int = 4
const L_SHOULDER: int = 5
const L_UPPER_ARM: int = 6
const L_LOWER_ARM: int = 7
const L_HAND: int = 8
const R_SHOULDER: int = 9
const R_UPPER_ARM: int = 10
const R_LOWER_ARM: int = 11
const R_HAND: int = 12
const L_UPPER_LEG: int = 13
const L_LOWER_LEG: int = 14
const L_FOOT: int = 15
const L_TOES: int = 16
const R_UPPER_LEG: int = 17
const R_LOWER_LEG: int = 18
const R_FOOT: int = 19
const R_TOES: int = 20
const BONE_COUNT: int = 21

const NAMES: PackedStringArray = [
	"Hips", "Spine", "Chest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
	"RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes",
]
const PARENTS: PackedInt32Array = [-1, 0, 1, 2, 3, 2, 5, 6, 7, 2, 9, 10, 11, 0, 13, 14, 15, 0, 17, 18, 19]

## Limb segment ids used by the crowd (mid-tier) shader: 0 trunk/head,
## 1-3 left thigh/shin/foot, 4-6 right thigh/shin/foot, 7-8 left upper arm /
## forearm+hand, 9-10 right upper arm / forearm+hand.
const SEGMENT_OF_BONE: PackedInt32Array = [0, 0, 0, 0, 0, 0, 7, 8, 8, 0, 9, 10, 10, 1, 2, 3, 3, 4, 5, 6, 6]


## Joint (bone origin) positions in the rest pose, model space.
static func joints(p: BodyParams) -> PackedVector3Array:
	var j := PackedVector3Array()
	j.resize(BONE_COUNT)
	var s: float = p.height / 1.75
	j[HIPS] = Vector3(0.0, p.hip_y, 0.0)
	j[SPINE] = Vector3(0.0, p.spine_y, -0.012 * s)
	j[CHEST] = Vector3(0.0, p.chest_y, -0.02 * s)
	j[NECK] = Vector3(0.0, p.neck_y, -0.03 * s)
	j[HEAD] = Vector3(0.0, p.head_y, -0.012 * s)
	for side: int in 2:
		var sg: float = 1.0 if side == 0 else -1.0
		var b: int = L_SHOULDER if side == 0 else R_SHOULDER
		j[b] = Vector3(sg * p.clavicle_x, p.shoulder_y - 0.01 * s, 0.01 * s)
		j[b + 1] = p.shoulder_joint(sg)
		j[b + 2] = p.elbow_joint(sg)
		j[b + 3] = p.wrist_joint(sg)
		var l: int = L_UPPER_LEG if side == 0 else R_UPPER_LEG
		j[l] = p.hip_joint(sg)
		j[l + 1] = p.knee_joint(sg)
		j[l + 2] = p.ankle_joint(sg)
		j[l + 3] = p.ball_joint(sg)
	return j


## Local rest offsets (child joint - parent joint).
static func rest_offsets(j: PackedVector3Array) -> PackedVector3Array:
	var o := PackedVector3Array()
	o.resize(BONE_COUNT)
	for i: int in BONE_COUNT:
		o[i] = j[i] if PARENTS[i] < 0 else j[i] - j[PARENTS[i]]
	return o


## Configures [param sk] (bones created on first use) for these joints.
static func apply_rest(sk: Skeleton3D, j: PackedVector3Array) -> void:
	if sk.get_bone_count() != BONE_COUNT:
		sk.clear_bones()
		for i: int in BONE_COUNT:
			sk.add_bone(NAMES[i])
		for i: int in BONE_COUNT:
			if PARENTS[i] >= 0:
				sk.set_bone_parent(i, PARENTS[i])
	var o: PackedVector3Array = rest_offsets(j)
	for i: int in BONE_COUNT:
		sk.set_bone_rest(i, Transform3D(Basis.IDENTITY, o[i]))
	sk.reset_bone_poses()


## Skin with the bind poses of these joints (inverse rest = -joint).
static func make_skin(j: PackedVector3Array) -> Skin:
	var skin := Skin.new()
	skin.set_bind_count(BONE_COUNT)
	for i: int in BONE_COUNT:
		skin.set_bind_bone(i, i)
		skin.set_bind_name(i, NAMES[i])
		skin.set_bind_pose(i, Transform3D(Basis.IDENTITY, -j[i]))
	return skin
