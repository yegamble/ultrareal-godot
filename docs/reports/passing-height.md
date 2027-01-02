# A passing glance at five metres

![Walking in shade, previous build, trial and revision](../screenshots/realism/arc-street.png)

From [5639ae8](drape.md) through the first trial to the revision. Replay `people_street_profile.gd` with `--fixed-fps 60 --disable-render-loop` and `-- <out> suburb:7 Laptop walker`. Walking tick 65, draw 17, native crops at 0°, 43° and 90°. One detailed and 19 shared residents visible throughout. Door, foliage and exposure can vary. Draws 11–23 test temporal reconstruction at one pose.

## At rest

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.11), the lip seam reaches into the cheek on the visible side. [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.74) has too little light for a reliable comparison of its shape. The original front crop looked pursed. The detailed shader now keeps more shadow in the outer lip where it shares a pixel with skin. The profile limit stays the same.

![Faces at 5×](../screenshots/realism/arc-face.png)

At (161,125), `lip_crease` compares each three-column strip with the two rows above and below. Median weaker corner as a fraction of the centre dip went from **46% to 76% to 70%**. Trial and revision use the same shader. The local light changed. A new check requires both ends between 50% and 85% and a centre dip of 20–47 levels in a majority of draws. These bounds apply to this crop. The revision passed all 13, all 13 profile checks and all 39 combined eye checks. Profile pans peaked at 13 levels on Laptop and 10 on Medium.

## Tied ends

In [MOT17-09 at 7.8 and 8.13 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.8,8.14), loose ends overlap against the shirt. Review found that shortening the centre point and staggering the shirt side alone barely changed the outline. Moving the whole lower section closer caused contact in 17 of 324 poses. The revision lets the narrowing end follow the back, retaining clearance over a hood and separating the trailing lock by another 2 mm at nominal scale.

![Profile at 4×, draws 11, 17 and 23 in each row](../screenshots/realism/arc-detail.png)

The [foliage gap](drape.md) at y 154–161 narrowed from three pixels to two, with the widest band still 4.5 px. No terminal folds in 688 builds. No sampled hair vertices behind the shirt, collar or pack in 324 walking and talking poses or 240 tracking and release poses. Six identities, pack on and off. These checks can miss contact between samples. Ten shared meshes matched byte for byte. Near vertex and index counts did not change.

## Eyes and head

In [MOT17-02 at 8–11 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=8,11) the chin rises with the turn toward the group. In [MOT17-09 at 4–5.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,5.6) the head turns past the shoulder line over several frames. The footage suggests timing and shape. It cannot establish the precise line of sight.

![Laptop shade, previous, initial tilt and eased return for each resident](../screenshots/realism/arc-shade.png)
![Medium sun, previous and eased return for each resident](../screenshots/realism/arc-sun.png)

Outdoor idle, five residents at 5 m, 42° vertical field of view. Columns show ticks 30, 48, 60, 63, 66, 78, 93 and 111 at 60 Hz. The target approaches from 1.94 to 1.14 m forward, 0.52 m to one side and 0.48 m lower or higher. Clear it after tick 60. The new neck share starts above 0.16 radians of elevation. On tick 60 the five calculated sightlines missed the supplied target by 8.51–8.89° before and under 0.01° after. Closer targets can still exceed available travel.

![Initial return, eased return and eased in sun](../screenshots/realism/arc-release.png)

Review caught an abrupt chin lift. This sequence covers ticks 60–66, then 68, 70, 72, 75 and 78. Reusing the yaw ramp reduced the centre resident’s first pitch speed from **78.7 to 5.7°/s**. At 100 ms the eyes face forward while the head still inclines 10°. Tracking and release tests cover 30, 60 and 120 Hz. The largest remaining cue is a rigid shoulder line during turns. The crown still looks solid and the shaded eyes lose detail.

![Separate Medium walking turn, earlier and revised](../screenshots/realism/arc-turn.png)

This walking fixture does not engage the waiting glance. Moving iris contrast was 12.1–17.0%. Both blink sweeps passed. The shaded receding hair check held at 19.55%.

## Linux costs

Godot 4.5.2 on an AMD EPYC VM with four CPUs of quota, Vulkan llvmpipe. No Apple hardware or laptop GPU measurements. Upper-body updates for five near rigs in isolation, median µs over 24 alternating blocks of 1,200 updates, old → new. Idle 47.5 → 51.6, tracking 52.6 → 57.2, walking 52.2 → 51.3. The new code reuses one target check across the pose and computes the extra angle only when tracking.

The full 128-person draw test held five detailed and 123 shared residents, including the older crowd cast. Each order alternates 24 warm draws per version at 1600×900 with readback. Talking poses are held fixed. Median wall time in ms follows, old → new.

| Preset | Draws | Primitives | First order | Reversed | Pooled |
|---|---:|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 976,068 | 1,365 → 1,491 | 1,416 → 1,553 | 1,397 → 1,494 |
| Medium shade 80% | 15 | 325,356 | 1,342 → 1,320 | 1,425 → 1,381 | 1,416 → 1,362 |

Laptop was slower in 12 of 16 paired blocks, median difference +107 ms. Medium was slower in seven, median −41 ms. An identical-model Laptop control split 8/16 with a median difference of +5 ms and range −539 to +578 ms. The Laptop cost warrants rechecking on a dedicated GPU. The control cannot exclude a regression.

The pre-change local suite on 5639ae8 passed 751/752 Godot tests. High native frame 473 reached 280.99 ms with 92.48 ms in audio, 76.44 ms in people (38.91 ms ranking), 68.65 ms between frames and 34.18 ms heartbeat lateness. Laptop native peaked at 70.86 ms. This does not establish the cause of the historical 255.7 ms hitch. See [PR #184](https://github.com/yegamble/ultrareal-godot/pull/184) for final suite and CI results.
