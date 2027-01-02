# How the ponytail hangs in a downward glance

![Laptop at five metres, original above revision](../screenshots/realism/downward-street.png)

In [MOT17-09, 12.18–13.68 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12.18,13.68) the tied hair opens below the tie and falls toward the shirt. [MOT17-02, 14.35–15.35 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=14.35,15.35) shows loose ends trailing close to the shoulder in shadow. Neither walker holds this exact turn. All measurements below use game pixels or skinned positions.

## Two lifts

![Medium profile at tick 60, main, first trial and revision](../screenshots/realism/downward-hold.png)

A nod tilted the tail outward even after the shoulder had lifted it. The first trial used the walking allowance. The revision keeps the bend over the shoulder and progressively cancels the extra tilt as the head turns. Broad backs, hoods and packs keep their clearance.

At tick 60 of the [glance](satchel-rest.md#through-a-glance), compare the lowest tip's horizontal distance from the tie with a level turn. Repeat on both sides. The difference was 25.1 and 22.6 mm on 66645c5, then 11.2 and 8.2 mm. Both failed the new 8 mm check. The revision measured 0.3 and 3.6 mm. Twelve ponytail tests passed. Across six builds with and without a pack, four bearings, two target heights and twelve ticks, no sampled tail vertex went behind the trunk, collar or pack in 1,152 paired poses.

![Laptop shade, original above revision](../screenshots/realism/downward-shade.png)
![Medium sun, original above revision](../screenshots/realism/downward-sun.png)

Read left to right at ticks 18, 36, 60, 69 and 93. In the 1060×318 cast strip count the longest bright run bounded by dark pixels on x=251–315 for each row y=93–108 at tick 60. Median shirt gap fell from 12.5 to 7.5 px on both presets at display luma 17 in shade and 85 in sun. The first trial reached 9.5 in sun. Independent review preferred the final curve and cautioned against merging the tips into the jacket. The upper length still looks narrow and stiff.

For the [suburb 7 orbit](ponytail-arc.md), use one detailed and 19 shared residents. Draw 28 times per version and angle, keeping the last 14 with continuous temporal history. At profile the median of each draw's median gap fell from 13 to 9 px on x=104–150 and y=126–137 at luma 105. The change is small at three quarters and hard to see from the front.

## Why the release still sparkles

![Medium release. Original sparse draws, native, more frequent draws, revised sparse draws](../screenshots/realism/downward-release.png)

In the original turn, every projected scanline across the core at y=76–93 was connected even without the loose locks. At tick 69 in sun, count rows with multiple dark runs below luma 75 across x=270–298, stopping at 295 from y=85. Medium at 80% with FSR2, drawing every third tick and holding at 60, split 5/18 rows on both versions. Drawing every tick from 61 to 69 on main cut this to 0/18. At luma 45 one row still split. The native control at 100% without AA showed none at either threshold. This points to sensitivity to temporal history. No extra geometry, upscaler change or quality cut.

## Eyes

![Five residents, original shade and sun, then revised shade and sun](../screenshots/realism/downward-walk.png)

In [the shaded walk](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.3,13.8) and [shopfront](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.55,15.55), the lower edge blends into the cheek. Returning light across the whole opening weakened the faintest Medium iris from 5.5% to 4.9% and failed the Laptop shadow minimum at 31.5%. Limiting it to exposed corners kept that iris at 5.5%, raised median contrast from 13.3% to 13.9% and softened the redhead's step from 30.7% to 30.1%. Width stayed five pixels, centre contrast fell from 52.7% to 52.4%.

Use the [five-metre checks](shaded-sweep.md) with the same flags. Laptop's deepest lower rim fell from 50.3% to 47.5% of lash contrast, below the new 50% cap. The weakest shaded eye fell from 60.0% to 59.2%. Across eight blink draws per preset, peak isolated darkness held at 12.2 levels on Laptop and 23.7 on Medium. Sixteen focused tests passed. Review found slightly softer corners enlarged but little difference at normal size. The heavy, similarly lowered gazes remain conspicuous.

## Linux costs

Godot 4.5.2, EPYC 9V74 VM, four CPUs of quota, Vulkan llvmpipe. In 24 alternating pairs of 5,000 calls each, the median paired change in time to run hair motion for five tied styles was +0.45 µs idle, −0.14 tracking and −0.66 in walking activity. These isolate hair motion after 90 pose ticks and exclude locomotion and rig submission.

[128 people](satchel-rest.md#linux-cost), five detailed and 123 shared at 1600×900. Reversed both preset and A/B order on the second run. Each version has 48 measured draws per preset, including readback.

| Preset | Draw calls | Primitives | Median ms before → after | Median paired change | Slower pairs |
|---|---:|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 972,387 | 1,195 → 1,214 | +0.4 ms | 8/16 |
| Medium shade 80% | 15 | 324,129 | 1,303 → 1,312 | −68.8 ms | 7/16 |

The paired medians reversed sign on both presets between runs. No reliable speedup or Mac performance claim. No hardware GPU, M2 or Neo test. The [255.7 ms hitch](crowd-temple-gradient.md) remains open. See [PR #190](https://github.com/yegamble/ultrareal-godot/pull/190) for the full suite and CI.
