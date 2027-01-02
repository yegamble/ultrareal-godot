# Shoulders follow a passing glance

![Five-metre street angles](../screenshots/realism/follow-street.png)

In [MOT17-09 at 4–5.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,5.6), the person in green looks across the shoulder. The head redirects while the hand stays near the collar. In [MOT17-02 at 8–11 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=8,11), the person in blue raises their chin and the bag strap changes angle as the shoulders turn. These are observations about timing. Neither clip gives a calibrated angle or distance.

On 7f11270 the chest took a fixed fifth of the turn. Now a stationary person outdoors follows a wide glance with the shoulders after the head starts. The neck takes up the difference to keep the gaze steady. The top row above uses the previous pose and the bottom row uses the revision. Same paused Laptop street, suburb seed 7, one detailed and 19 shared residents in the scene. Reuse the outdoor slot, position and 42° camera in `people_street_profile.gd` with resident 1 (zero-based). At tick 60 place the camera five metres from the eye pivot at heading plus 1.10 radians, then subtract 0.75 and 1.57 radians for the other views. Native crops after 18 draws per angle.

## Turn and release

![Laptop shade, previous and revised for each person](../screenshots/realism/follow-shade.png)
![Medium sun, same sequence](../screenshots/realism/follow-sun.png)

Five outdoor rigs at 5 m. Rows show before and after for each of the three central residents. Initialize all five poses from scratch after building the preview rigs to avoid the preview’s 16 ms indoor step. Run the idle pose at 60 Hz and draw every third tick plus tick 92. Sample ticks 6, 18, 36, 60, 66, 72 and 92. Aim 1.22 m to the side, 0.35 m lower (0.10 m higher on the white shirt), starting 1.48 m forward and approaching at 1.35 m/s until 0.43 m forward. Clear the target after tick 60. These motion samples show temporal blur during fast turns.

- At 100 ms the added rotation was zero. At 300 ms it was 1.43–1.79°. At one second it was 6.07° with a bag and 7.58° without. Within 0.54 s of release it was below 0.41°. The largest change in forward head direction over 131 ticks was under 0.00003°.
- Independent review found that the jacket opening, sleeve and diagonal strap now follow the head. The hand on the white shirt still floats past the strap. The shaded crown lacks texture and the eyes still lose definition.
- Tests cover both turn signs at 30, 60 and 120 Hz. Small glances retain the old shoulder line. The motion and clearance tests each failed before the corresponding fix and passed afterward. They cover release, teleport and recovery from the shared tier.

## Hair over the shoulder

![Five residents in sun and shade, baseline, first trial and revision](../screenshots/realism/follow-cast.png)

The segment test still found contact with shirts and packs after the first trial. Let the ends ride over the shoulder as yaw passes 0.82 rad, with a little extra lift over a pack. At ±1 and ±1.1 rad, six identities with and without packs, 12 samples per turn including release, opposite target heights on the two sides, the rear segment check found **132 → 36 → 0** affected poses out of 576. Reversing the heights found 111 before and zero after in another 576. Samples can miss intersections between ticks or between vertices. The right strap moved by under 0.001 mm in hand space relative to the original pose. The separate talking grip still passed. In profile the lifted tail still looks too straight. The right hand should meet the satchel strap, currently shaded onto the shirt. The blue jacket has no bag but the hand hangs in a similar pose.

## Linux costs

Linux VM, AMD EPYC 9V74 with four CPUs of quota, Godot 4.5.2 with Vulkan llvmpipe. No laptop GPU or Apple hardware measurements. One extra float per pose. The follow uses the existing pitch blend and cancels the yaw in the neck rotation. No extra bone, mesh, texture or shared gait work.

Five detailed rigs in isolation, upper body plus applicable hair motion, median µs per set across 24 alternating blocks of 1,200 updates. Idle 47.52 → 49.07, tracking 50.44 → 53.13, walk activity tag 46.50 → 46.34. These exclude locomotion. The paired tracking increase was 3.88 µs for five.

At 1600×900, five detailed residents holding a glance and 123 shared, including the older cast. Ten warm draws per version. Alternate four-frame blocks in ABBA BAAB BAAB ABBA order and keep the last three draws per block. Times include readback, 24 draws per version. Paired values compare the medians of adjacent blocks.

| Preset | Draw calls | Primitives | Median ms, previous → revised | Median paired change |
|---|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 976,068 | 1,243 → 1,298 | +13 ms |
| Medium shade 80% | 15 | 325,356 | 1,382 → 1,288 | −107 ms |

Laptop was slower in six of eight block pairs (range −169 to +251 ms). Medium was slower in three (−254 to +741 ms). Counters held on both. These software draws leave a possible Laptop regression open. See [PR #185](https://github.com/yegamble/ultrareal-godot/pull/185) for the full suite and CI.
