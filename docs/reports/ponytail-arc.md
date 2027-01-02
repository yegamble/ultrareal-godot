# Tied hair over a turning shoulder

![Laptop street at five metres, previous pose above revision](../screenshots/realism/ponytail-arc-street.png)

In [MOT17-09 at 12.18–13.68 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12.18,13.68) the walker in grey has a narrow tie, a fuller middle and ends falling back towards the shirt. In [MOT17-02 at 14.35–15.35 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=14.35,15.35) loose ends trail the shoulder in shade. The second clip gives a sense of weight only. Neither walker holds the game's wide glance. Measurements below are from the game.

For the street pair, pause the Laptop suburb 7 scene after the outdoor slot in `people_street_profile.gd` becomes available. Keep 1 detailed and 19 shared residents. Apply `RESIDENTS[1]` at tick 60 of the glance below. Orbit at 5 m around the eye pivot at 42° vertical field of view, heading +1.10 radians minus 0, 0.75 and 1.57. Crop 320×224 at (640, 360) after 18 draws per angle. Both rows share a session with continuous temporal history. A reviewer saw more curve in profile and fullness at three-quarter view. The front face, collar and wall look grainier in the second row despite identical materials. The front view gives no clear evidence of improvement.

## Turn and release

![Medium sun, original, first bend and revised bend](../screenshots/realism/ponytail-arc-sun.png)
![Laptop shade, same rows](../screenshots/realism/ponytail-arc-shade.png)

Read left to right at ticks 18, 36, 60, 69 and 93 of the [five-metre glance](satchel-rest.md#through-a-glance). The trial row also includes an early eye-lighting experiment. At the hold in column three the original hair points out like a straight bar. The revision pivots the lower hair around the lifted tip. The existing skin weights keep the tie fixed and let the middle bow. This affects detailed ponytails without a pack during wide passing glances. The lever is computed once per resident and the rig writes a new bone position only when it changes.

| At tick 60, second resident | 6c33169 | First bend | Revised |
|---|---:|---:|---:|
| Middle behind a rigid sweep to the same tip bearing | <0.1 mm | 10.0 mm | 13.9 mm |
| Centre of the shaded lock, x in pixels | 280.5 | 277 | 276 |

For the pixel check use the original 1060×318 cast crop, y 91, x 252–311. Take the midpoint of the first run below 15/255 Rec.709 luma, allowing one missing pixel. The tip moved just 0.7 mm from the original. At tick 69 the middle and tip matched the original again. A separate reviewer preferred the stronger arc. The tail still looks narrower and stands farther from the shoulder than the filmed one. Two wider mesh trials lost taper or asymmetry and were dropped.

`test_ponytail_bends_over_the_turning_shoulder` failed on 6c33169 with 0.012 and 0.014 mm of bend. It checks 4–16 mm on both sides, retained clearance, frame steps below 4.5 mm, release, demotion and rig reuse. All 12 ponytail tests passed. A separate sweep of six builds with and without packs, four bearings, two target heights and 12 samples through release found zero intersections with shirts, collars or packs in 1,152 poses on each version.

![Five residents at tick 60, before and after in sun then shade](../screenshots/realism/ponytail-arc-cast.png)

## Eye trial rejected

The dark eye above the blue jacket barely changed at five metres. Adding reflected light around the pupil softened the Medium lower lid step from 29.9% to 29.1% but reduced median iris contrast from 13.3% to 12.8%. During `people_five_metres.gd` with `residents Medium blink-pulse`, frame 15 went from 13.5 to 63.0 levels of isolated darkness at worst. The failed sample was on the tied-haired resident at strip pixel (159, 40). The previous shader remains in use. Its worst samples were 23.7 on Medium and 12.2 on Laptop against the unchanged limit of 25. The shaded crown and lower lid still need work.

## Linux costs

Godot 4.5.2, AMD EPYC 9V74 VM with four CPUs of quota, Vulkan llvmpipe. For five tied residents, restoring the tail position only when the bend releases saved a median 0.34 µs at idle, 0.29 µs tracking and 0.17 µs in walking activity compared with the first implementation (24 alternating pairs of 6,800 hair updates). The street shot preceded this change. All ten sun and shade cast crops matched byte for byte on recapture.

In the [mixed five and 128-person tests](satchel-rest.md#linux-cost), median upper body and hair times in µs per five were 67.46 → 67.27 idle, 71.89 → 74.35 tracking and 61.24 → 59.09 walking activity. Median paired changes were −0.17, +0.18 and −0.52 µs. This excludes locomotion and rig submission.

| 1600×900, 5 detailed and 123 shared | Draws | Primitives | Median ms including readback, 6c33169 → revised | Median paired change |
|---|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 972,387 | 1,342 → 1,414 | +71 ms |
| Medium shade 80% | 15 | 324,129 | 1,350 → 1,327 | +87 ms |

The 24 draws per version and preset cover eight pairs. Laptop slowed in five pairs (−349 to +414 ms), Medium in six (−106 to +241 ms). The initial run before the CPU change had median paired differences of −9 and −19 ms. Possible slowdown remains despite identical geometry counts, quality and shaders. No hardware GPU, M2 or MacBook Neo measurements. The historical [255.7 ms hitch](crowd-temple-gradient.md) remains open. See [PR #187](https://github.com/yegamble/ultrareal-godot/pull/187) for the local suite and CI.
