class_name BodyParams
extends RefCounted
## Body proportions, skeleton joint positions and appearance of one person,
## derived from an NpcIdentity (docs/PROTOCOL.md "Population") and its
## appearance seed. Pure data (worker-thread safe).
##
## Frame: metres, feet on y = 0, the character faces +Z, its left side is +X.
## Proportions follow adult anthropometric ratios (stature-relative segment
## lengths, e.g. Drillis & Contini / NASA STD-3000 style tables) blended toward
## child proportions by age (head 1/4 of stature at 1 year, ~1/6 at 6, ~1/7.5
## adult; legs ~0.38 H at 2 years, ~0.5 H adult).

const SEX_FEMALE: int = 0
const SEX_MALE: int = 1

const HAIR_SHORT: int = 0
const HAIR_MEDIUM: int = 1
const HAIR_LONG: int = 2
const HAIR_BALD: int = 3
const HAIR_PONYTAIL: int = 4
const HAIR_CURLY: int = 5

const FLAG_GLASSES: int = 1
const FLAG_BEARD: int = 2

## Protocol hair colours (0 black .. 7 white) as linear-ish sRGB albedo.
const HAIR_COLORS: Array[Color] = [
	Color(0.035, 0.03, 0.028), Color(0.09, 0.055, 0.035), Color(0.2, 0.12, 0.06), Color(0.36, 0.25, 0.14),
	Color(0.57, 0.45, 0.31), Color(0.39, 0.205, 0.125), Color(0.5, 0.49, 0.47), Color(0.82, 0.81, 0.78),
]

# --- identity --------------------------------------------------------------------------
var id: int = 0
var sex: int = SEX_MALE
var age: float = 35.0
var occupation: int = 2
var build: float = 0.5        # 0 slender .. 1 heavy
var height: float = 1.75
var hair_style: int = HAIR_SHORT
var hair_color_index: int = 1
var glasses: bool = false
var beard: bool = false
var seed: int = 0

# --- appearance (linear-ish sRGB colours for the shader) --------------------------------
var skin_color := Color(0.7, 0.52, 0.42)
var hair_color := Color(0.09, 0.055, 0.035)
var top_color := Color(0.3, 0.35, 0.5)
var bottom_color := Color(0.15, 0.17, 0.22)
var shoe_color := Color(0.08, 0.07, 0.07)
var lip_tint := Color(0.62, 0.32, 0.3)
var iris_color := Color(0.25, 0.15, 0.08)
## Sleeve length as a fraction of the arm (0 = sleeveless, 0.45 = short, 1 = long).
var sleeve: float = 1.0
## Trouser hem as a fraction of the leg (0.4 = shorts, 1 = long trousers).
var hem: float = 1.0
## Neckline drop below the neck base (m).
var neckline: float = 0.02
## Order is shared with human_common.gdshaderinc and the crowd colour word.
enum Top { TEE, STRIPE, SHIRT, KNIT, JACKET, HOODIE, OVERSHIRT, VEST }
enum Bag { NONE, PACK, SATCHEL }
# A stooped chest rotates the hip bag toward the standing thigh.
const SATCHEL_STANDOFF: float = 0.045
var top: Top = Top.TEE
var bag: Bag = Bag.NONE
var ease: float = 0.0  # extra cloth radius, metres at 1.75 m
var cuff: float = 0.0  # trouser half width at the ankle, same scale
var shirt_y: float = 0.0

# --- proportions -------------------------------------------------------------------------
var head_h: float = 0.23      # vertex to chin
var head_w: float = 0.155     # full width
var head_d: float = 0.195     # full depth
var neck_r: float = 0.055
var shoulder_half: float = 0.2   # acromion half width
var chest_half_w: float = 0.16
var chest_d: float = 0.23
var waist_half_w: float = 0.14
var waist_d: float = 0.2
var hip_half_w: float = 0.17
var hip_d: float = 0.22
var bust: float = 0.0         # protrusion (m) of the bust (women)
var belly: float = 0.0        # extra front protrusion at the navel (m)
var girth: float = 1.0        # torso girth factor
var limb_girth: float = 1.0
var stoop: float = 0.0        # 0 upright .. 1 marked kyphosis (rad scale applied in the pose)

# --- joint positions (rest pose, arms hanging slightly away from the body) -----------------
var hip_y: float = 0.9        # hip joint height
var hip_x: float = 0.085      # lateral offset of each hip joint
var knee_y: float = 0.48
var ankle_y: float = 0.075
var foot_len: float = 0.26
var heel_back: float = 0.055  # heel behind the ankle
var ball_fwd: float = 0.15    # ball of the foot ahead of the ankle
var spine_y: float = 1.0
var chest_y: float = 1.22
var neck_y: float = 1.47      # neck base
var head_y: float = 1.56      # head pivot (atlas, under the skull centre)
var chin_y: float = 1.52
var eye_y: float = 1.635
var shoulder_y: float = 1.43
var clavicle_x: float = 0.03
var elbow_drop: float = 0.33  # shoulder -> elbow length
var forearm_len: float = 0.26
var hand_len: float = 0.19
var arm_out: float = 0.14     # rest abduction (rad) so the arms clear the hips


static func from_identity(d: Dictionary) -> BodyParams:
	var p := BodyParams.new()
	p.id = int(d.get("id", 0))
	p.sex = int(d.get("sex", SEX_MALE))
	p.age = float(d.get("age_years", 35))
	p.occupation = int(d.get("occupation", 2))
	p.build = clampf(float(d.get("build", 128)) / 255.0, 0.0, 1.0)
	p.height = clampf(float(d.get("height_m", 1.72)), 0.6, 2.3)
	p.hair_style = clampi(int(d.get("hair_style", 0)), 0, 5)
	p.hair_color_index = clampi(int(d.get("hair_color", 1)), 0, 7)
	var fl: int = int(d.get("flags", 0))
	p.glasses = (fl & FLAG_GLASSES) != 0
	p.beard = (fl & FLAG_BEARD) != 0 and p.sex == SEX_MALE and p.age >= 16.0
	p.seed = int(d.get("appearance_seed", p.id))
	var skin_v: float = clampf(float(d.get("skin", 100)) / 255.0, 0.0, 1.0)
	p.top_color = _fabric_tone(_lin(d.get("top_rgb", Color(0.3, 0.35, 0.5))), p.seed ^ 0x7354)
	p.bottom_color = _fabric_tone(_lin(d.get("bottom_rgb", Color(0.15, 0.17, 0.22))), p.seed ^ 0x4a4e)
	p._derive(skin_v)
	return p


# Vary dye depth and fading within the supplied colour. Both tiers
# consume this once per identity, independent of the garment RNG.
static func _fabric_tone(base: Color, key: int) -> Color:
	var bits := hash(key)
	var depth := lerpf(0.81, 1.07, float(bits & 255) / 255.0)
	var wear := float((bits >> 8) & 255) / 255.0
	var warmth := float((bits >> 16) & 255) / 255.0
	var fibre := Color(0.67, 0.72, 0.76).lerp(Color(0.84, 0.74, 0.60), warmth)
	var dyed := Color(base.r * depth, base.g * depth, base.b * depth)
	return _lin(dyed.lerp(fibre, 0.14 * wear * wear))


## Converts an sRGB clothing colour to the albedo the shader expects
## (source_color uniforms are sRGB; keep sRGB but avoid pure black/white).
static func _lin(c: Variant) -> Color:
	var col: Color = c if c is Color else Color(0.4, 0.4, 0.4)
	return Color(clampf(col.r, 0.03, 0.92), clampf(col.g, 0.03, 0.92), clampf(col.b, 0.03, 0.92))


## Linear interpolation over an (age -> value) table.
static func _by_age(age: float, ages: PackedFloat32Array, vals: PackedFloat32Array) -> float:
	if age <= ages[0]:
		return vals[0]
	for i: int in range(1, ages.size()):
		if age <= ages[i]:
			var t: float = (age - ages[i - 1]) / (ages[i] - ages[i - 1])
			return lerpf(vals[i - 1], vals[i], t)
	return vals[vals.size() - 1]


func _derive(skin_v: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var H: float = height
	var female: bool = sex == SEX_FEMALE
	var adult: float = clampf((age - 12.0) / 6.0, 0.0, 1.0)   # 0 child .. 1 adult body
	var elder: float = clampf((age - 62.0) / 20.0, 0.0, 1.0)
	# Head height and leg (hip joint) height as fractions of stature.
	var ages := PackedFloat32Array([1.0, 2.0, 4.0, 6.0, 9.0, 12.0, 15.0, 18.0])
	var head_frac: float = _by_age(age, ages, PackedFloat32Array([0.25, 0.22, 0.19, 0.172, 0.157, 0.146, 0.137, 0.13]))
	var leg_frac: float = _by_age(age, ages, PackedFloat32Array([0.33, 0.37, 0.415, 0.44, 0.465, 0.48, 0.495, 0.505]))
	if female:
		leg_frac -= 0.006 * adult
		head_frac += 0.002 * adult
	leg_frac += rng.randf_range(-0.008, 0.008)
	head_h = head_frac * H
	# Absolute head size grows slowly; keep the width/depth ratio of an adult head
	# (children's heads are rounder).
	head_w = head_h * lerpf(0.82, 0.68, adult) * rng.randf_range(0.96, 1.04)
	head_d = head_h * lerpf(0.9, 0.85, adult) * rng.randf_range(0.97, 1.03)
	build = clampf(build, 0.0, 1.0)
	# Children are slenderer; the elderly lose some muscle but keep the belly.
	girth = lerpf(0.84, 1.36, build) * lerpf(0.92, 1.0, adult)
	limb_girth = lerpf(0.86, 1.24, build) * lerpf(0.9, 1.0, adult) * lerpf(1.0, 0.94, elder)
	var s: float = H / 1.75
	# Torso landmarks.
	hip_y = leg_frac * H
	ankle_y = 0.04 * H
	knee_y = ankle_y + (hip_y - ankle_y) * 0.495
	chin_y = H - head_h
	eye_y = H - head_h * 0.5
	head_y = chin_y + head_h * 0.2
	var neck_len: float = lerpf(0.035, 0.052, adult) * H
	neck_y = chin_y - neck_len * 0.45
	shoulder_y = neck_y - lerpf(0.024, 0.032, adult) * H
	spine_y = hip_y + (shoulder_y - hip_y) * 0.25
	chest_y = hip_y + (shoulder_y - hip_y) * 0.62
	# Widths (half) and depths.
	var sh_frac: float = (0.228 if not female else 0.205) * adult + 0.2 * (1.0 - adult)
	shoulder_half = sh_frac * H * 0.5 * lerpf(0.97, 1.08, build) * rng.randf_range(0.97, 1.03)
	var hip_frac: float = (0.185 if not female else 0.205) * adult + 0.175 * (1.0 - adult)
	hip_half_w = hip_frac * H * 0.5 * lerpf(0.9, 1.25, build)
	chest_half_w = shoulder_half * lerpf(0.8, 0.86, build)
	waist_half_w = hip_half_w * (0.9 if not female else 0.78) * lerpf(0.88, 1.22, build) * lerpf(1.0, 1.06, elder)
	chest_d = (0.135 if not female else 0.125) * H * lerpf(0.88, 1.3, build) * lerpf(0.9, 1.0, adult)
	waist_d = 0.112 * H * lerpf(0.82, 1.45, build) * lerpf(0.92, 1.0, adult)
	hip_d = (0.124 if not female else 0.132) * H * lerpf(0.86, 1.3, build)
	neck_r = 0.036 * H * (1.0 if not female else 0.86) * lerpf(0.9, 1.2, build) * lerpf(0.85, 1.0, adult)
	bust = (0.032 + 0.03 * build + rng.randf_range(-0.008, 0.01)) * s * adult if female else 0.0
	belly = maxf(0.0, build - 0.55) * 0.12 * s * adult + elder * 0.012 * s
	hip_x = hip_half_w * 0.52
	clavicle_x = neck_r * 0.6
	# Arms: upper arm 0.186 H, forearm 0.146 H, hand 0.108 H (adult).
	elbow_drop = 0.186 * H * lerpf(0.96, 1.0, adult)
	forearm_len = 0.146 * H * lerpf(0.95, 1.0, adult)
	hand_len = 0.108 * H * lerpf(1.04, 1.0, adult)
	arm_out = lerpf(0.11, 0.17, build)
	foot_len = 0.152 * H * lerpf(1.06, 1.0, adult) * (0.96 if female else 1.0)
	heel_back = foot_len * 0.2
	ball_fwd = foot_len * 0.58
	stoop = elder * rng.randf_range(0.5, 1.0)
	# --- colours ---
	skin_color = skin_tone(skin_v, rng.randf_range(-1.0, 1.0))
	var hc: Color = HAIR_COLORS[hair_color_index]
	# Vary depth as a whole. Independent channel jitter made pale hair
	# turn green or violet. Preserve the three draws for later traits.
	var value := rng.randf_range(0.90, 1.10)
	var warmth := rng.randf_range(-0.035, 0.035)
	var tint := rng.randf_range(-0.015, 0.015)
	hair_color = Color(hc.r * (value + warmth), hc.g * (value + tint), hc.b * (value - warmth))
	if hair_style == HAIR_BALD:
		beard = beard and true
	lip_tint = skin_color.lerp(Color(0.55, 0.22, 0.22), 0.28 if not female else 0.42)
	var irises: Array[Color] = [Color(0.22, 0.12, 0.05), Color(0.12, 0.07, 0.03), Color(0.25, 0.35, 0.45), Color(0.28, 0.33, 0.2), Color(0.35, 0.28, 0.15)]
	iris_color = irises[rng.randi_range(0, 1)] if skin_v > 0.45 else irises[rng.randi_range(0, irises.size() - 1)]
	var shoes: Array[Color] = [Color(0.06, 0.055, 0.05), Color(0.16, 0.1, 0.06), Color(0.8, 0.8, 0.78), Color(0.22, 0.22, 0.24), Color(0.3, 0.2, 0.12)]
	shoe_color = shoes[rng.randi_range(0, shoes.size() - 1)]
	sleeve = 1.0 if rng.randf() < 0.62 else 0.42
	hem = 1.0 if rng.randf() < (0.86 if adult > 0.5 else 0.7) else 0.45
	neckline = rng.randf_range(0.0, 0.025) * s
	# Consume only the tail of this stream. Changing a coat must never change
	# the person's face, limb lengths or stride.
	if sleeve < 0.9:
		top = [Top.TEE, Top.TEE, Top.STRIPE, Top.SHIRT][rng.randi_range(0, 3)]
	else:
		top = [Top.KNIT, Top.SHIRT, Top.JACKET, Top.HOODIE, Top.OVERSHIRT, Top.VEST][rng.randi_range(0, 5)]
	var outer: bool = top >= Top.JACKET
	ease = rng.randf_range(0.007, 0.019) + (0.016 if outer else 0.0)
	cuff = rng.randf_range(0.044, 0.072)
	shirt_y = hip_y + (rng.randf_range(-0.05, -0.012) if outer else rng.randf_range(-0.035, 0.04)) * s
	# A loose button-down worn open has the two fronts of a light
	# jacket. Share that cut in both tiers but retain its thinner fit.
	if top == Top.SHIRT and sleeve > 0.9 and ease >= 0.013:
		top = Top.JACKET
		shirt_y = minf(shirt_y, hip_y - 0.015 * s)
	var carry: float = rng.randf()
	if age >= 5.0:
		if occupation == 1 or occupation == 7:
			bag = Bag.PACK if carry < 0.68 else Bag.NONE
		elif carry < 0.16:
			bag = Bag.PACK
		elif carry < 0.39:
			bag = Bag.SATCHEL


## Skin albedo for the protocol tone (0 lightest .. 1 darkest) with a small
## warm/cool undertone shift (sRGB, ranges after measured skin reflectance:
## ~0.75 light to ~0.12 dark at 550 nm).
static func skin_tone(v: float, undertone: float) -> Color:
	var light := Color(0.86, 0.68, 0.58)
	var mid := Color(0.66, 0.46, 0.33)
	var dark := Color(0.27, 0.17, 0.12)
	var c: Color = light.lerp(mid, v / 0.55) if v < 0.55 else mid.lerp(dark, (v - 0.55) / 0.45)
	return Color(clampf(c.r + undertone * 0.015, 0.0, 1.0), clampf(c.g - absf(undertone) * 0.01, 0.0, 1.0), clampf(c.b - undertone * 0.015, 0.0, 1.0))


## Depth behind the chest centre at the standard height of 1.75 m.
func clothed_back_depth() -> float:
	return 0.5 * chest_d / (height / 1.75) + ease


## Space behind the neck, allowing for both the body and the fabric.
func ponytail_room() -> float:
	if top == Top.HOODIE:
		return 0.0
	return 1.0 - smoothstep(0.138, 0.154, clothed_back_depth())


## Mean leg length hip joint -> ankle (used by the gait).
func leg_length() -> float:
	return hip_y - ankle_y


func thigh_length() -> float:
	return hip_y - knee_y


func shin_length() -> float:
	return knee_y - ankle_y


## Centre of a cross-section from the bottom (0) to the strap (1).
func satchel_center(t: float) -> Vector3:
	var s := height / 1.75
	return Vector3(hip_half_w * (0.83 - t * 0.13), hip_y + (t * 0.213 - 0.046) * s,
			0.43 * hip_d + (0.046 - t * 0.006) * s + belly * 0.6)


func strap_center(side: float) -> Vector3:
	var s: float = height / 1.75
	# Unloaded webbing rests on the jacket. The grip solver pulls
	# from this same point when the thumb slips underneath.
	var depth := chest_d * 0.39 + (ease - 0.026) * s + 0.09 * bust
	depth += 0.004 * s * (1.0 - smoothstep(1.3, 1.6, height))
	return Vector3(side * shoulder_half * 0.69, shoulder_y - 0.025 * s, depth)


## Shoulder joint (upper-arm pivot) of side [param side] (+1 left/+X, -1 right).
func shoulder_joint(side: float) -> Vector3:
	return Vector3(side * shoulder_half * 0.86, shoulder_y - 0.035 * height / 1.75, -0.01)


func elbow_joint(side: float) -> Vector3:
	var sj: Vector3 = shoulder_joint(side)
	return sj + Vector3(side * sin(arm_out) * elbow_drop, -cos(arm_out) * elbow_drop, 0.0)


func wrist_joint(side: float) -> Vector3:
	var ej: Vector3 = elbow_joint(side)
	var a: float = arm_out * 0.8
	return ej + Vector3(side * sin(a) * forearm_len, -cos(a) * forearm_len, 0.015)


func hip_joint(side: float) -> Vector3:
	return Vector3(side * hip_x, hip_y, 0.0)


func knee_joint(side: float) -> Vector3:
	return Vector3(side * hip_x * 0.92, knee_y, 0.005)


func ankle_joint(side: float) -> Vector3:
	return Vector3(side * hip_x * 0.88, ankle_y, -0.005)


func ball_joint(side: float) -> Vector3:
	var a: Vector3 = ankle_joint(side)
	return Vector3(a.x + side * 0.008, 0.02 * height / 1.75, a.z + ball_fwd)


## A canonical identity (tests, crowd templates, the player body).
static func canonical(kind: String) -> Dictionary:
	match kind:
		"female":
			return {"id": 2, "sex": 0, "age_years": 34, "occupation": 2, "build": 110, "skin": 90, "hair_color": 2, "hair_style": 2, "flags": 0, "height_m": 1.65, "appearance_seed": 22, "top_rgb": Color(0.55, 0.2, 0.25), "bottom_rgb": Color(0.15, 0.18, 0.3)}
		"child":
			return {"id": 3, "sex": 1, "age_years": 8, "occupation": 1, "build": 100, "skin": 90, "hair_color": 3, "hair_style": 0, "flags": 0, "height_m": 1.28, "appearance_seed": 33, "top_rgb": Color(0.2, 0.45, 0.25), "bottom_rgb": Color(0.2, 0.2, 0.25)}
		"toddler":
			return {"id": 4, "sex": 0, "age_years": 3, "occupation": 0, "build": 120, "skin": 90, "hair_color": 4, "hair_style": 1, "flags": 0, "height_m": 0.95, "appearance_seed": 44, "top_rgb": Color(0.8, 0.6, 0.2), "bottom_rgb": Color(0.3, 0.3, 0.5)}
		"elder":
			return {"id": 5, "sex": 1, "age_years": 78, "occupation": 5, "build": 150, "skin": 70, "hair_color": 7, "hair_style": 0, "flags": 1, "height_m": 1.7, "appearance_seed": 55, "top_rgb": Color(0.45, 0.42, 0.35), "bottom_rgb": Color(0.3, 0.28, 0.25)}
	return {"id": 1, "sex": 1, "age_years": 36, "occupation": 2, "build": 128, "skin": 100, "hair_color": 1, "hair_style": 0, "flags": 0, "height_m": 1.78, "appearance_seed": 11, "top_rgb": Color(0.25, 0.32, 0.45), "bottom_rgb": Color(0.17, 0.17, 0.2)}
