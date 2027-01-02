# Empty hands and diagonal straps at five metres

![Laptop street, previous pose above the revision](../screenshots/realism/satchel-rest-street.png)

In [MOT17-09 at 1.4–3.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.4,3.4) the walker in green keeps one hand by the collar while the other hangs low. In [MOT17-02 at 12.45–14.45 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.45,14.45) the person in pale blue folds an arm under the bag while unladen arms swing past. The footage guides pose and timing. Distances below come from the game.

On a867179 even the empty hand on the blue jacket looked like it was holding a strap. On the white shirt the fingers missed the strap. Compare the same outdoor slot in `people_street_profile.gd`, suburb 7, Laptop, 1 detailed and 19 shared residents. Substitute `RESIDENTS[3]`, idle outdoors, no glance, tick 60 at 60 Hz. Orbit the eye pivot at 5 m with 42° vertical field of view, heading minus 0, 0.75 and 1.57 radians. Each crop is 252×304 at (674, 380) after 14 draws. The background door changed state between captures.

## Through a glance

![Medium sun then Laptop shade, before and after in each pair](../screenshots/realism/satchel-cast.png)
![Medium sun at ticks 18, 36, 60, 69 and 93, before above after](../screenshots/realism/satchel-turn.png)

Use the five residents with the [passing glance setup](shoulder-follow.md) at headings −0.65, 0.42, −0.78, 0.15 and 1.27 radians relative to the camera bearing. Use local X of +1.22 m for the first three and −1.22 m for the last two. Draw every third tick and hold tick 60 for 13 extra draws. The strip shows the settled hand through the head turn and release. It starts too late to judge the initial reach.

- Empty hands now rest beside a front pocket. Both tiers use the same elbow bend. While standing and walking at 1.4 m/s the blue jacket wearer’s wrist went from 432–449 mm above the hips to −1 through +11 mm. The first low pose put a palm 22 mm inside the hip width. After allowing for build, a point 80 mm below the wrist cleared the hip half-width by at least 37 mm across 48 cases. This is a width check only.
- A detailed satchel carrier uses the existing arm solver with a chest-relative wrist target computed at setup. At the sampled glance and four walking poses none of the original three fixtures put a finger over the stripe. The two nearest fingers on the white shirt now sit 7.8 and 11.4 mm above it. The test projects separate digits onto skinned shirt triangles before shader deformation and checks for penetration and gaps below 12 and 18 mm.
- In a separate sweep of four age and body types at five builds, 19 of 20 passed at rest. Accounting for proportionally longer hands on small rigs brought a child’s nearest finger from 15.6 to 6.1 mm and all 20 passed. The worst nearest and second gaps were 8.1 and 13.0 mm. Forced combinations with open jackets can still hover. A separate reviewer saw a closer match from all three angles. The wrist still bends sharply in profile and the thumb sticks out at three-quarter view. The strap is painted on the shirt, which limits how far the fingers can wrap around it.

## Hair in shade

![Laptop walking crop before and after](../screenshots/realism/satchel-crown.png)

The dark tied crown now returns more light along the upper sweep using the existing filtered locks. In `people_five_metres.gd` at 1600×900, `residents Laptop shade check-socket check-tied` measured 14.7% → 20.5% of forehead brightness and 13.9% → 17.2% local contrast. The original missed the new 17% brightness floor. The same check rejects a flat highlight. In `residents Medium check-lid check-tied check-rest` the lower lid step was 29.9% and median iris contrast 13.3%. The profile in the cast still reads nearly black in shade (3.9 → 5.4 out of 255 on the 12×4 patch at 316,37). The lifted tail still looks stiff.

## Linux costs

Godot 4.5.2 on an AMD EPYC 9V74 VM with four CPUs of quota and Vulkan llvmpipe. No laptop GPU or Apple hardware measurements. No change to crowd counts, meshes or preset quality.

Five detailed residents, upper body and applicable hair only, 24 alternating pairs of 1,200 updates. Median µs per set for idle 54.89 → 62.87, tracking 64.11 → 65.32, walking activity 54.31 → 57.79. Median paired increases were 7.22, 5.14 and 3.32 µs respectively. This excludes locomotion.

At 1600×900 switch the poses and material on five detailed residents, keeping the same 123 shared poses in both cases. Ten warm draws per version then four-draw blocks in ABBA BAAB BAAB ABBA order. Count the last three per block including readback. Paired deltas compare adjacent block medians.

| Preset | Draw calls | Primitives | Median ms, previous → revised | Median paired change |
|---|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 972,387 | 1,422 → 1,346 | +34 ms |
| Medium shade 80% | 15 | 324,129 | 1,278 → 1,372 | +111 ms |

Laptop slowed in four of eight pairs (−533 to +442 ms) and Medium in five (−282 to +331 ms). The counters held. The Medium slowdown needs a hardware check. These software timings cannot predict M2 or Neo frame rates. See [PR #186](https://github.com/yegamble/ultrareal-godot/pull/186) for the full suite and CI.
