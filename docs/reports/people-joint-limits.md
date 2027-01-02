# Joint limits of people

Steps 1 and 2 of 3. [`HumanAnatomy`](../../game/people/human_anatomy.gd) measures the joint angles of a posed rig and compares them with what living joints can do. [`test_anatomy.gd`](../../game/tests/test_anatomy.gd) tests the validator on synthetic poses. [`test_pose_limits.gd`](../../game/tests/test_pose_limits.gd) runs today's animation through it. [`test_gait.gd`](../../game/tests/test_gait.gd) compares the walk with measured human gait. Step 1 added the validator. Step 2 replaced the leg motion.

**Result: the poses break limits in 17 combinations of activity, joint and axis, down from 56.** No near-tier leg error is left in the sweep. The rest are 16 elbow entries and the shoulder in distress. The test lists them in `KNOWN`. A new error fails the test, and so does an entry that no longer occurs. Making an existing error worse does not fail it. The first sweep found 57: the crowd's hip passed its limit by 1.0 degree, and a later change to the crowd's gait on `main` brought it back inside.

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
| bumped: stop | elbow | sideways bend | limit error | 26.1 deg (elder) | 450 of 1800 | elder | 127 / -31 / -6 |
| bumped: stumble | elbow | sideways bend | limit error | 26.1 deg (elder) | 270 of 1800 | elder | 127 / -31 / -6 |
| crouch | elbow | sideways bend | limit error | 8.8 deg (elder) | 32 of 960 | elder | 105 / -14 / 6 |
| distress | elbow | sideways bend | limit error | 31.7 deg (elder) | 2400 of 2400 | all | 131 / -37 / -10 |
| distress | shoulder | swing | limit error | 52.4 deg (child) | 1107 of 2400 | all | 115 / -69 / -76 |
| idle | elbow | sideways bend | limit error | 28.9 deg (child) | 1560 of 3840 | child, elder | 134 / -34 / -7 |
| jump | elbow | sideways bend | limit error | 26.1 deg (elder) | 439 of 1440 | all | 127 / -31 / -6 |
| run | elbow | sideways bend | limit error | 6.8 deg (elder) | 1219 of 2160 | all | 101 / -12 / 7 |
| sit | elbow | sideways bend | limit error | 23.4 deg (male) | 720 of 720 | all | 51 / -28 / 40 |
| slope down | elbow | sideways bend | limit error | 26.1 deg (elder) | 240 of 960 | elder | 127 / -31 / -6 |
| slope up | elbow | sideways bend | limit error | 26.1 deg (elder) | 240 of 960 | elder | 127 / -31 / -6 |
| talk seated | elbow | sideways bend | limit error | 0.9 deg (elder) | 18 of 2400 | elder | 84 / -6 / -41 |
| turn r=1.5 m | elbow | sideways bend | limit error | 26.1 deg (elder) | 300 of 1200 | elder | 127 / -31 / -6 |
| turn r=5 m | elbow | sideways bend | limit error | 26.1 deg (elder) | 300 of 1200 | elder | 127 / -31 / -6 |
| uneven ground | elbow | sideways bend | limit error | 26.1 deg (elder) | 300 of 1200 | elder | 127 / -31 / -6 |
| walk start/stop | elbow | sideways bend | limit error | 26.1 deg (elder) | 360 of 1440 | elder | 127 / -31 / -6 |
| walk | elbow | sideways bend | limit error | 26.1 deg (elder) | 960 of 3840 | elder | 127 / -31 / -6 |

No errors: crouch walk, crowd walk, work, standing talk, sleep.

### Causes

"Checked" means a separate calculation from raw joint positions agreed with the validator. The rest is read from the code.

- **Elbow sideways bend** (checked). The forearm folds about the model's sideways axis (`_upper_body`), but the upper arm hangs 8 degrees off that axis's perpendicular. The offset grows with the bend, so it shows in the strap hold and with hands to the head. On the lap the cause is different: the reach (`_reach_arm`) shares 60% of the palm's roll with the upper arm, which turns the hinge away from the bend. The reported angle is the sideways part of the swing vector and grows with flexion. At 127 degrees of flexion the 31 reported degrees are a 10 degree sideways lean of the forearm, still twice the hard stop.
- **Shoulder in distress** (checked, both elbows cross to the midline at head height). The outward roll is applied outside the pitch, so once the arm is above shoulder height it swings the arm inward.
- **Hip extension in the crowd** is a warning only, 7.0 degrees past the normal range. The trailing leg reaches back from an upright pelvis. Only the thigh angle exists there, so the pelvis cannot share it.

## Step 2: legs that walk like the measured ones

[`GaitData`](../../game/people/gait_data.gd) holds the joint curves of healthy adults: walking at 0.8, 1.3 and 1.8 m/s (Fukuchi, Fukuchi and Duarte 2018, 24 young adults) and running at 2.5, 3.5 and 4.5 m/s (2017, 39 runners). Other leg lengths use the speed with the same Froude number. The near tier in [`human_pose.gd`](../../game/people/human_pose.gd) now does this:

- **Contact.** The foot lands on its heel with the toes up, rolls flat about the heel, and rises about the ball late in the stance. A planted foot never slides. The step event now comes at heel strike.
- **Swing.** The foot follows the measured path under the moving body, so it points down until the shin comes through. It is led to the heel strike planned on the ground.
- **Pelvis.** Its path is fitted so that a leg solved from hip to planted foot repeats the measured angles. It lowers ahead of a step onto lower ground. At a run it tilts 10 degrees forward to share the hip extension, and the lower spine turns back by the same amount.
- **Ankle.** A loaded ankle that would fold past 33 degrees lifts the heel, which also covers slopes and crouching.
- **Jump.** The whole body rises. From a stand the body dips about 9 cm, pushes off the toes and leaves the ground about 0.13 s after the player's capsule. The visible body catches up with the capsule 0.42 s after take-off. In the air each joint moves at a limited speed. The knees are bent on landing and give a little further. A jump on the move lands in a step.

Key points at 1.3 m/s, in degrees, or per cent of the stride for "at" and toe-off. "Before" is the old walk.

| Key point | Healthy range | Before, male / female | Now, male / female |
|---|---|---|---|
| Knee at heel strike | 0 to 6 | 20.7 / 21.1 | 4.6 / 5.2 |
| Stance knee peak | 10 to 20 | 32.7 / 33.7 | 14.8 / 15.3 |
| at | 10 to 18 | 8.1 / 8.2 | 14.1 / 14.0 |
| Lowest knee in late stance | below 8 | 15.8 / 16.0 | 4.3 / 4.3 |
| Swing knee peak | 55 to 68 | 72.9 / 73.9 | 62.3 / 62.5 |
| at | 68 to 78 | 82.6 / 82.5 | 73.8 / 73.9 |
| Ankle dorsiflexion peak | 9 to 17 | 38.6 / 39.7 | 16.8 / 16.7 |
| at | 40 to 50 | 45.7 / 44.3 | 44.6 / 44.2 |
| Toes up at heel strike | 15 to 25 | 0.0 / 0.0 | 21.2 / 21.6 |
| Toe-off | 60 to 64 | 62.0 / 62.0 | 60.5 / 60.0 |

At 0.8 and 1.8 m/s knee, foot pitch and ankle are compared with the data at 0, 16 and 60 % of the stride. The largest difference is 5.5 degrees (knee at heel strike, 0.8 m/s). The test allows 6. The knee is never straighter than 4.3 degrees, because the solver needs a bend to keep its direction, while the data reach -0.8.

Not solved, or not measured:

- The two fastest runs leave the ground 1.0 and 4.6 % of a stride earlier than the data. A leg that ends the stance straight would unbend its ankle faster than the cap.
- The controller gives no notice of a jump, so the crouch happens while the capsule already rises.
- The crowd tier keeps its older cycle, and the switch between tiers shows it. See below.
- Sprinting from rest still breaks speed caps, and the sweep does not cover it. The player controller reaches full speed in about 0.07 s. In a separate run with that acceleration, starting to and stopping from 5.5 m/s gave 13 bad frames, with the hip up to 2.2 times its cap (old legs: 177 to 186 frames, ankle also up to 89 degrees past its limit). 3.5 m/s gave 2 or 3 frames and the 1.6 m/s walk none.
- Outside the sweep, a child running or jumping at 5 m/s or more passes hip and ankle speed caps by up to about 1.35 times.
- No child or elder gait data are used. They only have to pass the validator.
- The result has not been looked at on screen.

### The switch between near and crowd

[The crowd's walk](crowd-step.md) was matched to the old near walk. At the same phase it now differs from the measured one. Worst case over a stride, near minus crowd:

| Walker | Hip height | Ankle height | Ankle fore-aft | Foot pitch |
|---|---:|---:|---:|---:|
| Male at 1.30 m/s | 56 mm | 66 mm | 46 mm | 42 deg |
| Male at 1.49 m/s | 64 mm | 71 mm | 62 mm | 41 deg |
| Female at 1.05 m/s | 42 mm | 55 mm | 39 mm | 39 deg |
| Child at 1.15 m/s | 40 mm | 43 mm | 37 mm | 41 deg |

The hips differ most at heel strike, where the crowd bends its knees and the measured walk lands on a nearly straight leg. A walker who becomes near starts at the height the crowd showed and rises to the measured path, at most 20 mm in one frame. One who joins the crowd drops 42 to 68 mm in one frame. `test_crowd_walk_height_through_handoff` allows 22 mm between frames and 30 mm between the tiers, so it fails.

In a trial the crowd used the same curves, in `update_crowd` only, without a change to the shader or its packing. The hips then agreed within 6 mm and the foot pitch within 0.3 degrees, and a crowd update took 7.8 instead of 5.6 microseconds. It is not part of this change. It still needs work on sole contact (up to 6 mm into the ground, 19 mm of slide at the ball) and new expected values in five other crowd tests.


## Warnings

The test prints all of them. Summed over groups:

| Joint | Axis | Kind | Worst | Frames | Groups |
|---|---|---|---|---|---|
| ankle | dorsiflexion | limit | 15.2 deg in crouch walk | 1058 | 7 groups |
| clavicle | backward roll | limit | 2.8 deg in jump | 790 | 12 groups |
| clavicle | swing | limit | 3.1 deg in jump | 135 | jump, run, talk standing |
| elbow | sideways bend | limit | 5.5 deg in bumped: stumble | 25796 | 18 groups |
| head | swing | limit | 3.2 deg in distress | 70 | distress |
| hip | swing | limit | 13.1 deg in walk start/stop | 1785 | 9 groups |
| shoulder | external rotation | limit | 11.3 deg in distress | 970 | distress |
| shoulder | rotation when raised | limit | 50.6 deg in distress | 134 | distress |
| shoulder | swing | limit | 33.7 deg in distress | 48 | distress |
| toes | extension | limit | 6.4 deg in crouch walk | 21 | crouch walk |
| wrist | twist | limit | 4.2 deg in talk seated | 506 | talk seated, talk standing |

## Limits of this check

- Adult ranges are applied to the child and the elder. Children move further. The report suggests about three quarters of the normal spine and hip range for the elderly.
- Bones do not bend, so fractures cannot be represented.
- The crowd tier is checked for hip and knee flexion only, without speeds or arms.
- Fingers, jaw and hair are not checked.
- Four fixed bodies cover some of the bag and arm carriage styles. Transitions such as sitting down, standing up and lying down are not swept, nor is swimming.
- A foot flagged as planted counts as loaded, seated feet included. Lying down counts as unloaded.
- The child and the elder also jump and run at 5 m/s. In the game only the player, an adult, jumps.
- The sweep takes about 22 s on an idle M2.

Run with `tools/test_godot.sh test_anatomy`, `tools/test_godot.sh test_pose_limits` and `tools/test_godot.sh test_gait`.
