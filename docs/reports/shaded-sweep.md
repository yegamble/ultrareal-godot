# Gathered hair and lower eyelids at five metres

![Laptop street, b27fdd5 above revision, front to profile](../screenshots/realism/shaded-sweep-street.png)

In [MOT17-02 at 12.30–13.80 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.30,13.80), the turn under the trees leaves a dark sweep above the ear. The forehead stays distinct. In [MOT17-09 at 14.55–15.55 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.55,15.55), a broad reflection follows loose hair. The lash shadow quickly gives way to cheek light. These are visual guides. The distances and exposures differ. All measurements below come from Godot.

## Hair in shade

![Original, first trial and revision in Laptop shade then Medium sun](../screenshots/realism/shaded-sweep-feedback.png)

The detailed shader was filtering 26 gathered locks as if there were 48. On the second walker, light vanished above the ear. Correcting the spacing and lifting the top made the first trial look grey and smooth to a separate reviewer. Shifting the lift down the sweep kept more contrast.

| Laptop shade | b27fdd5 | First trial | Revised |
|---|---:|---:|---:|
| Darker of two 4×4 patches above ear / forehead | 10.1% | 13.4% | 14.0% |
| Crown / forehead | 20.5% | 31.5% | 27.7% |
| Crown contrast | 17.2% | 8.5% | 11.5% |

Run `people_five_metres.gd` at 1600×900 with `residents Laptop shade check-socket check-tied` and `residents Medium check-lid check-tied check-rest`. The old shade capture fails the new 13–34% side range. In sun the gathered hair variation rose from 4.9% to 7.8%. Loose hair stayed at 4.7%.

![Walk at tick 42, each pair before and after, shade then sun](../screenshots/realism/shaded-sweep-walk.png)

## Eyes

The lower fold now casts less shadow when an open eye faces forward. A broader trial weakened the mean lid shadow to 31.8%, below its 32% floor. Across six shaded eyes the final mean went from 33.6% to 32.2%. Three rows below the eye, the strongest remaining shadow dropped from 31.6% to 29.2% of eye contrast. The revised check caps it at 31%. In sun the same eye at (807, 298) went from 28.4% to 25.8%. Median iris contrast held at 13.3%. The redhead's step sharpened from 29.9% to 30.7%, close to the 31% limit. Eight `blink-pulse` samples on each preset peaked at 12.2 isolated dark levels on Laptop and 23.7 on Medium, below 25.

## Turning

![Laptop shade, previous above revised](../screenshots/realism/shaded-sweep-shade.png)
![Medium sun, previous above revised](../screenshots/realism/shaded-sweep-sun.png)

At ticks 18, 36, 60, 69 and 93 of the [glance](satchel-rest.md#through-a-glance), the profile still looks very dark. At tick 60 the 12×4 patch at (316, 37) in the cast strip went from 16.2% to 19.0% of forehead brightness in shade and 26.3% to 29.6% in sun.

The opening street pair repeats the [suburb 7 orbit](ponytail-arc.md) with one detailed and 19 shared residents. Each view has 28 draws per material, previous first without clearing temporal history. The sheet shows the last draw. In profile the median of the last 14 ratios of hair to forehead brightness went from 29.8% (29.5–30.2%) to 35.0% (34.5–35.5%). Use 4×4 patches centred at (164, 82) and (182, 86) in each 320×224 crop. Both drifted during settling. This is a different light and angle from the walk check.

An independent review against both clips found little change in the street at natural size. The moving tail still has a solid black centre and speckled edges. The narrow eye openings remain dark.

## Linux costs

Godot 4.5.2 on an AMD EPYC 9V74 VM with four CPUs of quota and Vulkan llvmpipe. The [128-person test](satchel-rest.md#linux-cost) held poses fixed, switching shaders on five detailed residents with 123 shared. Repeating with the order reversed gave 16 pairs per preset, 48 measured draws per version including readback. The shader uses the existing noise samples, with no new textures or bones.

| 1600×900 | Draw calls | Primitives | Median ms, b27fdd5 → revised | Median paired change | Slower pairs |
|---|---:|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 972,387 | 1,217 → 1,255 | +26 ms | 10/16 |
| Medium shade 80% | 15 | 324,129 | 1,360 → 1,364 | +50 ms | 9/16 |

Paired differences ranged from −313 to +652 ms on Laptop and −418 to +458 ms on Medium. Median paired process CPU changes were +35 and +75 ms respectively. A slowdown is possible. Hardware GPU performance on Linux, M2 and MacBook Neo remains unverified. The [255.7 ms hitch](crowd-temple-gradient.md) remains open. See [PR #188](https://github.com/yegamble/ultrareal-godot/pull/188) for local tests and CI.
