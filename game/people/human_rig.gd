class_name HumanRig
extends Skeleton3D
## Near-tier character: a pooled Skeleton3D (21 bones, HumanSkeleton) with one
## skinned MeshInstance3D child. Re-targeted to another person by
## [method assign] (new rests, mesh, skin and look); posed every frame from a
## HumanPose ([method apply_pose]). Two nodes per rig, no per-frame allocation.

const SHADER: Shader = preload("res://people/human.gdshader")
static var _material: ShaderMaterial

var mesh_instance: MeshInstance3D
var person_id: int = 0
var params: BodyParams
var _outdoors: float = -1.0


func _init() -> void:
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Body"
	add_child(mesh_instance)
	for i: int in HumanSkeleton.BONE_COUNT:
		add_bone(HumanSkeleton.NAMES[i])
	for i: int in HumanSkeleton.BONE_COUNT:
		if HumanSkeleton.PARENTS[i] >= 0:
			set_bone_parent(i, HumanSkeleton.PARENTS[i])
	mesh_instance.skeleton = NodePath("..")
	mesh_instance.material_override = material()
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## Switches this rig to another person.
func assign(id: int, p: BodyParams, mesh: ArrayMesh, skin: Skin, joints: PackedVector3Array) -> void:
	person_id = id
	params = p
	HumanSkeleton.apply_rest(self, joints)
	mesh_instance.mesh = mesh
	mesh_instance.skin = skin
	_outdoors = -1.0
	apply_look(p, true)


func apply_look(p: BodyParams, outdoors: bool) -> void:
	var mi: MeshInstance3D = mesh_instance
	mi.set_instance_shader_parameter(&"skin_col", p.skin_color)
	mi.set_instance_shader_parameter(&"hair_col", p.hair_color)
	mi.set_instance_shader_parameter(&"top_col", p.top_color)
	mi.set_instance_shader_parameter(&"bottom_col", p.bottom_color)
	mi.set_instance_shader_parameter(&"shoe_col", p.shoe_color)
	mi.set_instance_shader_parameter(&"lip_col", p.lip_tint)
	mi.set_instance_shader_parameter(&"iris_col", p.iris_color)
	mi.set_instance_shader_parameter(&"frame_col", Color(0.05, 0.045, 0.04) if (p.seed & 4) == 0 else Color(0.55, 0.5, 0.42))
	mi.set_instance_shader_parameter(&"cloth", look_cloth(p))
	set_outdoors(outdoors)


func set_outdoors(outdoors: bool) -> void:
	var o: float = 1.0 if outdoors else 0.0
	if o == _outdoors or params == null:
		return
	_outdoors = o
	var stubble: float = 1.0 if (params.sex == BodyParams.SEX_MALE and params.age >= 18.0 and not params.beard) else 0.0
	mesh_instance.set_instance_shader_parameter(&"misc", Vector4(stubble * (0.35 + 0.65 * float(params.seed % 5) / 4.0), o, 0.0, 0.0))


## Sleeve, hem, collar and waist band (trunk coordinate = y / H) for the shader.
static func look_cloth(p: BodyParams) -> Vector4:
	var collar: float = (p.neck_y - p.neckline) / p.height
	var waist: float = (p.hip_y + 0.11 * (p.shoulder_y - p.hip_y)) / p.height
	return Vector4(p.sleeve, p.hem, collar, waist)


## Writes the pose's local bone rotations and the hips position.
func apply_pose(pose: HumanPose) -> void:
	set_bone_pose_position(HumanSkeleton.HIPS, pose.hips_pos)
	for i: int in HumanSkeleton.BONE_COUNT:
		set_bone_pose_rotation(i, pose.rot[i])
