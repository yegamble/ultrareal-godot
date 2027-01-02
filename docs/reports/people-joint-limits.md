# Joint limits of people

Step 1 of 3. [`HumanAnatomy`](../../game/people/human_anatomy.gd) measures the joint angles of a posed rig and compares them with what living joints can do. [`test_anatomy.gd`](../../game/tests/test_anatomy.gd) tests the validator on synthetic poses. [`test_pose_limits.gd`](../../game/tests/test_pose_limits.gd) runs today's animation through it. No animation changed here.

**Result: the poses break limits in 56 combinations of activity, joint and axis.** The largest groups are the ankle in every gait, the elbow whenever it is folded, and the whole leg in a jump. The test lists them in `KNOWN`. A new error fails the test, and so does an entry that no longer occurs. Making an existing error worse does not fail it. Step 2 fixes the poses. The first sweep found 57: the crowd's hip passed its limit by 1.0 degree, and a later change to the crowd's gait on `main` brought it back inside.

## What is checked

- **Range.** Past a hard stop by more than 0.5 degrees is an error. Past the normal range by more than 2.5 degrees is a warning. Ball joints (spine, clavicle, shoulder, wrist, hip) use an elliptical cone for flexion and abduction together, called "swing" below. Elbow, knee, ankle and toes are checked axis by axis.
- **Coupling.** Hip flexion depends on the knee (C1), ankle dorsiflexion on the knee and on body weight (C2), knee rotation on knee flexion (C5), shoulder rotation on elevation (C6), hip rotation on hip flexion (C11), and toe extension on body weight (C12). Neck plus head share a total range (C9).
- **Speed.** Over 1.1 times a measured cap is an error, over 1.1 times a placeholder cap a warning. Trunk and neck each share one cap across their two joints. The caps are muscle limits, so a passive body is not judged.
- **Injury.** A flagged joint may pass one hard stop by up to 30 degrees and has no speed cap.
- A non-finite angle is an error.

## Angles

Neutral is standing with the arms hanging, thumbs forward and feet straight ahead. Joint j joins bone j + 1 of `HumanSkeleton` to its parent. The upper arm is measured against the chest, as a goniometer measures it.

The rig does not rest in neutral: the arms are 8 degrees out and the spine joints are offset. Each spine and limb bone therefore has a constant correction C, the shortest turn from upright or hanging to its rest direction. The hand uses its forearm's C. Hips, head, clavicles, feet and toes have none. The anatomical frame is G * C, with G the global bone rotation, and a joint's rotation is `(G_ref * C_ref)^-1 * (G * C)`.

It is split into a swing of the bone's long axis and a twist about it. Positive directions, the same on both sides of the body:

| Joint | flex | abd | twist |
|---|---|---|---|
| spine, neck, head | bend forward | bend to the right | turn to the left |
| clavicle | elevation | protraction | backward roll |
| shoulder | flexion | abduction | external rotation |
| elbow | flexion | varus (bow inward) | forearm pronation |
| wrist | palmar flexion | radial deviation | twist |
| hip | flexion | abduction | external rotation |
| knee | flexion | varus | external rotation |
| ankle | dorsiflexion | abduction (toe out) | inversion |
| toes | extension | sideways bend | twist |

At rest the rig measures 8 degrees of shoulder abduction. The line from the neck joint to the skull leans forward, so the neck reads +14 and the head -12 of flexion. The other angles are below 5 degrees. The rest pose of all four bodies has no errors or warnings.

## Limits

From the owner's R8 joint-limit research report. This block is the repository's source of record.

```text
# joint.axis: normal_min, normal_max, hard_min, hard_max (deg)
# Axis token "a_b": direction a is positive, b is negative. "@" marks the condition the line holds for.
lumbar.flex_ext: -20, 60, -30, 80
lumbar.sidebend: -25, 25, -35, 35
lumbar.twist: -7, 7, -12, 12
thoracic.flex_ext: -12, 20, -20, 30
thoracic.sidebend: -15, 15, -28, 28
thoracic.twist: -25, 25, -35, 35
neck.flex_ext: -40, 33, -50, 50
neck.sidebend: -36, 36, -48, 48
neck.twist: -34, 34, -45, 45
head.flex_ext: -25, 9, -38, 15
head.sidebend: -8, 8, -12, 12
head.twist: -38, 38, -47, 47
neck_plus_head.flex_ext: -65, 42, -83, 65
neck_plus_head.sidebend: -44, 44, -60, 60
neck_plus_head.twist: -72, 72, -90, 90
clavicle.elev_depr: -5, 30, -10, 45
clavicle.protr_retr: -20, 20, -30, 30
shoulder.flex_ext: -60, 170, -80, 190
shoulder.abd_add: -30, 160, -45, 190
shoulder.horizadd_horizabd: -55, 130, -72, 150
shoulder.extrot_introt@arm_at_side: -70, 65, -100, 95
shoulder.extrot_introt@abducted_90: -65, 90, -95, 115
elbow.flex_hyperext: 0, 145, -15, 160
forearm.pron_sup: -85, 80, -105, 95
wrist.flex_ext: -70, 80, -95, 105
wrist.radial_ulnar: -36, 22, -50, 40
hip.flex_ext@knee_bent: -15, 125, -30, 150
hip.flex_ext@knee_straight: -15, 70, -30, 95
hip.abd_add: -25, 40, -45, 55
hip.extrot_introt: -35, 40, -55, 60
knee.flex_hyperext: 0, 140, -10, 160
knee.extrot_introt@flexed_30_or_more: -15, 25, -25, 45
knee.extrot_introt@straight: 0, 0, 0, 0
ankle.dorsi_plantar@unloaded_knee_straight: -50, 10, -75, 20
ankle.dorsi_plantar@unloaded_knee_bent_20: -50, 20, -75, 35
ankle.dorsi_plantar@loaded_knee_straight: -50, 25, -75, 40
ankle.dorsi_plantar@loaded_knee_bent_20: -50, 38, -75, 52
ankle.inv_ev: -15, 30, -35, 50
toes.ext_flex: -30, 60, -45, 90

# coupling (deg); sat() clamps to 0..1
hip.flex_max_normal = min(125, 70 + 0.6 * knee.flex)
hip.flex_max_hard = min(150, 95 + 0.6 * knee.flex)
ankle.dorsi_max_normal = (loaded ? 25 + 13 * g : 10 + 10 * g), g = sat(knee.flex / 20)
ankle.dorsi_max_hard = (loaded ? 40 + 12 * g : 20 + 15 * g)
knee.rot_scale = knee.flex < 5 ? 0.1 * knee.flex : min(1, 0.5 + 0.02 * (knee.flex - 5))
shoulder.extrot_min = elevation > 90 ? 35 * (elevation - 90) / 90 : no limit
clavicle.elev = clamp(0.2 * (elevation - 30), 0, 20)
hip.extrot_max_normal = 40 - 9 * sat(hip.flex / 90)

# speed caps, deg/s: everyday, maximal (ph = placeholder)
speed.trunk.flex_ext: 105 ph, 450
speed.trunk.sidebend: 75 ph, 320 ph
speed.trunk.twist: 60 ph, 500 ph
speed.neck_plus_head.flex_ext: 140, 490 ph
speed.neck_plus_head.sidebend: 90, 410 ph
speed.neck_plus_head.twist: 350, 780
speed.clavicle.any: 35 ph, 200 ph
speed.shoulder.flex_ext: 220 ph, 1070
speed.shoulder.abd_add: 180 ph, 800 ph
speed.shoulder.rot: 130 ph, 9000 (trained overarm throw; no data for untrained adults)
speed.elbow.flex_ext: 270 ph, 1600 (2250 in a throw)
speed.forearm.pron_sup: 310 ph, 1300 ph
speed.wrist.flex_ext: 280 ph, 2870
speed.wrist.radial_ulnar: 110 ph, 500 ph
speed.hip.flex_ext: 210 (walk 1.3 m/s), 810
speed.hip.abd_add: 50, 350 ph
speed.hip.rot: 50, 700
speed.knee.flex_ext: 430 (walk 1.3 m/s), 1630
speed.knee.rot: 75 ph, 290 ph
speed.ankle.dorsi_plantar: 290 (walk 1.3 m/s), 730
speed.ankle.inv_ev: 85 ph, 450 ph
speed.toes.ext: 430 (walk 1.24 m/s), no data
```

Values the report has no row for: elbow sideways bend 0 / 5 either way, wrist twist 0 / 10, ankle abduction 10 / 20, toe sideways bend and twist 0 / 5 (normal / hard), knee varus and valgus 0 / 5 from its table, clavicle roll 30 / 45 backward and 0 / 10 forward, and 70 as the hard stop for toes under load (60 normal). The clavicle rows are textbook values the report could not verify.

Studies the report cites for the main rows:

- Hip, knee, ankle, elbow: Soucie et al. 2011 (doi:10.1111/j.1365-2516.2010.02399.x), Roaas and Andersson 1982.
- Ankle under load and with the knee bent: Baumbach et al. 2014. Straight-leg hip flexion: Boyd and Villa 2012. Hip rotation: Simoneau et al. 1998. Knee rotation: Zarins et al. 1983.
- Shoulder: Gill et al. 2020, Roy et al. 2009, Moromizato et al. 2016, Browne et al. 1990 (doi:10.1302/0301-620x.72b5.2211768).
- Spine and neck: Troke et al. 2005, Fujimori et al. 2012 and 2014, Feipel et al. 1999 (doi:10.1016/s0268-0033(98)90098-5), Ishii et al. 2004 (doi:10.1097/01.brs.0000116998.55056.3c), Zarate-Tejero et al. 2023.
- Speeds: Jessop and Pain 2016, Grossman et al. 1988 (doi:10.1007/bf00247595), and gait data of Fukuchi et al. 2017 and 2018 (doi:10.6084/m9.figshare.4543435, doi:10.6084/m9.figshare.5722711).

## Errors in today's poses

Canonical male, female, child and elder at 60 Hz after a warm-up. Walks at 0.6, 0.9, 1.3 and 1.7 m/s, runs at 2.5, 3.5 and 5.0 m/s, other moves at 1.3 m/s. The slope is 15 degrees. "Worst" is degrees past the hard stop, or the speed as a multiple of its cap. "Frames" counts a frame once when both sides fail.

| Group | Joint | Axis | Level | Worst | Frames | Bodies | Worst case flex / abd / twist |
|---|---|---|---|---|---|---|---|
| bumped: stop | ankle | dorsiflexion | limit error | 12.4 deg (child) | 381 of 1800 | all | 47 / 2 / 3 |
| bumped: stop | ankle | dorsiflexion | speed error | x1.28 cap (child) | 30 of 1800 | child | -1 / 4 / 0 |
| bumped: stop | elbow | sideways bend | limit error | 26.1 deg (elder) | 450 of 1800 | elder | 127 / -31 / -6 |
| bumped: stumble | ankle | dorsiflexion | limit error | 12.4 deg (child) | 381 of 1800 | all | 47 / 2 / 3 |
| bumped: stumble | ankle | dorsiflexion | speed error | x1.28 cap (child) | 30 of 1800 | child | -1 / 4 / 0 |
| bumped: stumble | elbow | sideways bend | limit error | 26.1 deg (elder) | 270 of 1800 | elder | 127 / -31 / -6 |
| crouch walk | ankle | dorsiflexion | limit error | 54.3 deg (child) | 960 of 960 | all | 89 / 2 / 5 |
| crouch walk | ankle | dorsiflexion | speed error | x1.44 cap (female) | 28 of 960 | all | 67 / -2 / 2 |
| crouch | ankle | dorsiflexion | limit error | 4.4 deg (child) | 651 of 960 | all | 56 / -0 / -2 |
| crouch | elbow | sideways bend | limit error | 8.8 deg (elder) | 32 of 960 | elder | 105 / -14 / 6 |
| distress | elbow | sideways bend | limit error | 31.7 deg (elder) | 2400 of 2400 | all | 131 / -37 / -10 |
| distress | shoulder | swing | limit error | 52.4 deg (child) | 1107 of 2400 | all | 115 / -69 / -76 |
| idle | elbow | sideways bend | limit error | 28.9 deg (child) | 1560 of 3840 | child, elder | 134 / -34 / -7 |
| jump | ankle | abduction | limit error | 62.4 deg (child) | 9 of 1440 | female, child | 149 / -82 / -30 |
| jump | ankle | dorsiflexion | limit error | 142.3 deg (child) | 775 of 1440 | all | 177 / 15 / -175 |
| jump | ankle | dorsiflexion | speed error | x7.26 cap (child) | 86 of 1440 | all | -54 / 2 / -4 |
| jump | ankle | inversion | limit error | 144.7 deg (elder) | 63 of 1440 | female, child, elder | -170 / -3 / -180 |
| jump | elbow | sideways bend | limit error | 26.1 deg (elder) | 470 of 1440 | all | 127 / -31 / -6 |
| jump | hip | external rotation | limit error | 128.9 deg (child) | 70 of 1440 | female, child, elder | 125 / -1 / 180 |
| jump | hip | external rotation | speed error | x8.92 cap (female) | 13 of 1440 | female, child, elder | 143 / 2 / 2 |
| jump | hip | flexion | speed error | x3.65 cap (female) | 53 of 1440 | all | 50 / -0 / -0 |
| jump | hip | swing | limit error | 146.1 deg (elder) | 41 of 1440 | all | -159 / 81 / 126 |
| jump | knee | flexion | limit error | 13.2 deg (male) | 110 of 1440 | all | 173 / 0 / 0 |
| jump | knee | flexion | speed error | x2.85 cap (child) | 38 of 1440 | all | 86 / 0 / 0 |
| run | ankle | dorsiflexion | limit error | 67.1 deg (child) | 1590 of 2160 | all | 102 / 1 / 3 |
| run | ankle | dorsiflexion | speed error | x2.27 cap (child) | 357 of 2160 | all | 49 / 1 / -1 |
| run | elbow | sideways bend | limit error | 6.9 deg (elder) | 1201 of 2160 | all | 101 / -12 / 7 |
| run | hip | flexion | speed error | x1.98 cap (child) | 166 of 2160 | all | 68 / 1 / 1 |
| run | hip | swing | limit error | 3.2 deg (child) | 7 of 2160 | all | -33 / 2 / 1 |
| run | knee | flexion | speed error | x1.86 cap (child) | 78 of 2160 | all | 78 / 0 / 0 |
| sit | elbow | sideways bend | limit error | 23.4 deg (male) | 720 of 720 | all | 51 / -28 / 40 |
| slope down | ankle | dorsiflexion | limit error | 28.7 deg (child) | 797 of 960 | all | 64 / 1 / 4 |
| slope down | ankle | dorsiflexion | speed error | x2.16 cap (child) | 46 of 960 | all | -9 / 3 / 0 |
| slope down | elbow | sideways bend | limit error | 26.1 deg (elder) | 240 of 960 | elder | 127 / -31 / -6 |
| slope down | knee | flexion | speed error | x1.60 cap (child) | 16 of 960 | all | 9 / 0 / 0 |
| slope up | ankle | dorsiflexion | limit error | 6.1 deg (child) | 111 of 960 | all | 41 / 2 / 3 |
| slope up | ankle | dorsiflexion | speed error | x1.20 cap (child) | 6 of 960 | child | 3 / -1 / 3 |
| slope up | elbow | sideways bend | limit error | 26.1 deg (elder) | 240 of 960 | elder | 127 / -31 / -6 |
| talk seated | elbow | sideways bend | limit error | 0.9 deg (elder) | 18 of 2400 | elder | 84 / -6 / -41 |
| turn r=1.5 m | ankle | dorsiflexion | limit error | 12.4 deg (child) | 243 of 1200 | all | 47 / 10 / 8 |
| turn r=1.5 m | ankle | dorsiflexion | speed error | x1.39 cap (child) | 19 of 1200 | child | -0 / 2 / -6 |
| turn r=1.5 m | elbow | sideways bend | limit error | 26.1 deg (elder) | 300 of 1200 | elder | 127 / -31 / -6 |
| turn r=5 m | ankle | dorsiflexion | limit error | 12.6 deg (child) | 250 of 1200 | all | 48 / 5 / 4 |
| turn r=5 m | ankle | dorsiflexion | speed error | x1.30 cap (child) | 22 of 1200 | child | 1 / 3 / -1 |
| turn r=5 m | elbow | sideways bend | limit error | 26.1 deg (elder) | 300 of 1200 | elder | 127 / -31 / -6 |
| uneven ground | ankle | dorsiflexion | limit error | 19.5 deg (elder) | 306 of 1200 | all | 54 / 2 / 3 |
| uneven ground | ankle | dorsiflexion | speed error | x1.83 cap (child) | 19 of 1200 | all | -12 / 4 / -0 |
| uneven ground | elbow | sideways bend | limit error | 26.1 deg (elder) | 300 of 1200 | elder | 127 / -31 / -6 |
| uneven ground | knee | flexion | speed error | x1.37 cap (child) | 3 of 1200 | child | 9 / 0 / 0 |
| walk start/stop | ankle | dorsiflexion | limit error | 16.2 deg (female) | 175 of 1440 | all | 51 / 1 / 3 |
| walk start/stop | ankle | dorsiflexion | speed error | x1.27 cap (child) | 14 of 1440 | child | 3 / 3 / 1 |
| walk start/stop | elbow | sideways bend | limit error | 26.1 deg (elder) | 360 of 1440 | elder | 127 / -31 / -6 |
| walk | ankle | dorsiflexion | limit error | 12.4 deg (child) | 767 of 3840 | all | 47 / 2 / 3 |
| walk | ankle | dorsiflexion | speed error | x1.65 cap (child) | 61 of 3840 | female, child, elder | -3 / 4 / 0 |
| walk | elbow | sideways bend | limit error | 26.1 deg (elder) | 960 of 3840 | elder | 127 / -31 / -6 |
| walk | knee | flexion | speed error | x1.22 cap (child) | 13 of 3840 | child | 19 / 0 / 0 |

No errors: work, standing talk, sleep.

### Causes

Line numbers refer to `game/people/human_pose.gd` at this revision. "Checked" means a separate calculation from raw joint positions agreed with the validator. The rest is read from the code.

- **Ankle dorsiflexion in every gait** (checked, 47 degrees for the child at 1.3 m/s). The swing foot is levelled by 49% of the swing (line 942) while the shin still trails, so the ankle folds. A real foot stays pointed down until the shin comes through. In late stance the heel rises only when the leg cannot reach (line 909), so the knee bends to about 42 degrees over a flat foot. That part is only a warning. Running lifts the ankle higher (line 933) with the same level foot. Crouching lowers the pelvis to 62% (line 665) and leaves the heels down.
- **Ankle, knee and hip speed.** Highest in the child, whose steps are quicker. Late in the swing the ankle is pulled onto the heel contact point (line 952) while the knee straightens in a few frames.
- **Elbow sideways bend** (checked). The forearm folds about the model's sideways axis (line 1501), but the upper arm hangs 8 degrees off that axis's perpendicular. The offset grows with the bend, so it shows in the strap hold and with hands to the head. On the lap the cause is different: the reach shares 60% of the palm's roll with the upper arm (line 1656), which turns the hinge away from the bend. The reported angle is the sideways part of the swing vector and grows with flexion. At 127 degrees of flexion the 31 reported degrees are a 10 degree sideways lean of the forearm, still twice the hard stop.
- **Shoulder in distress** (checked, both elbows cross to the midline at head height). The outward roll is applied outside the pitch (line 1499), so once the arm is above shoulder height it swings the arm inward.
- **Jump** (checked). The root stays at the floor height (line 666) while the feet follow the body up (line 556). The hips stay 0.90 m above the ground at every jump height, and at 0.6 m the knees are folded to 161 degrees. The player's body passes the ground below as the floor, so it should show in the game. Not looked at on screen.
- **Hip extension at a run.** The trailing leg reaches 31 to 33 degrees behind an upright pelvis. A real pelvis tips forward and turns to share it. In the crowd only the thigh angle exists; its hip is now a warning only (7.0 degrees past the normal range).

## Warnings

The test prints all of them. Summed over groups:

| Joint | Axis | Kind | Worst | Frames | Groups |
|---|---|---|---|---|---|
| ankle | dorsiflexion | limit | 15.5 deg in jump | 4400 | every gait, bumps, crouch, sleep |
| ankle | abduction | limit | 9.3 deg in jump | 54 | jump, turn r=1.5 m |
| ankle | inversion | limit | 18.7 deg in jump | 9 | jump |
| ankle | inversion | speed | x23.74 cap in jump | 22 | jump |
| clavicle | backward roll | limit | 2.8 deg in jump | 804 | every upright gait, bumps, jump, standing talk |
| clavicle | swing | limit | 3.1 deg in jump | 137 | jump, run, standing talk |
| elbow | sideways bend | limit | 5.5 deg in bumped: stumble | 25765 | all but distress, sit and the crowd |
| head | swing | limit | 5.6 deg in crouch walk | 5690 | every upright group (elder) |
| hip | swing | limit | 24.2 deg in jump | 4548 | every gait, bumps, jump, crowd |
| hip | external rotation | limit | 17.1 deg in jump | 5 | jump |
| hip | abduction | speed | x30.13 cap in jump | 24 | jump |
| knee | flexion | limit | 20.4 deg in jump | 114 | jump |
| shoulder | swing | limit | 33.7 deg in distress | 48 | distress |
| shoulder | external rotation | limit | 11.3 deg in distress | 970 | distress |
| shoulder | rotation when raised (C6) | limit | 50.6 deg in distress | 134 | distress |
| wrist | twist | limit | 4.2 deg in talk seated | 506 | seated and standing talk |

## Limits of this check

- Adult ranges are applied to the child and the elder. Children move further. The report suggests about three quarters of the normal spine and hip range for the elderly.
- Bones do not bend, so fractures cannot be represented.
- The crowd tier is checked for hip and knee flexion only, without speeds or arms.
- Fingers, jaw and hair are not checked.
- Four fixed bodies cover some of the bag and arm carriage styles. Transitions such as sitting down, standing up and lying down are not swept, nor is swimming.
- A foot flagged as planted counts as loaded, seated feet included. Lying down counts as unloaded.
- The child and the elder also jump and run at 5 m/s. In the game only the player, an adult, jumps.
- The sweep takes about 45 s on an M2.

Run with `tools/test_godot.sh test_anatomy` and `tools/test_godot.sh test_pose_limits`.
