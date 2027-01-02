# Different heights for walking glances

In [MOT17-09 at 13–15.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13,15.5) a walker by the shop holds her chin slightly up with narrow eyes. In [MOT17-02 at 8–11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=8,11.3) the person in blue lifts her chin beside the person in purple. That larger movement happens while stopped. Neither clip resolves pupil timing. The angles and timing below are game measurements.

## Five metres

![Medium sun, original above revision](../screenshots/realism/height-sun.png)
![Laptop shade, original above revision](../screenshots/realism/height-shade.png)

Use the five RESIDENTS from people_five_metres.gd, 1600×900, 42° vertical field of view. Place the resting eye anchors at 5 m, 270 px apart, facing 0.22, 1.05, 0.17, −0.65 and 1.21 radians off the camera ray. After 16 ms at rest, walk straight at 1.28 m/s at 60 Hz, compensating for horizontal travel to hold distance. Align the spontaneous turns at ticks 429, 86, 113, 96 and 481. Read the head's forward axis after another 24 ticks and hold ten draws. Each tile is a 138×123 crop at display scale.

On 2ec3dc3 the five heads spanned only 0.21°. An eye-only trial still measured 0.21° and failed the neck test. Letting the neck take up to 60% of the height after a 50 ms eye lead gave −2.39°, +2.12°, +1.77°, −2.33° and +2.00°, a 4.51° spread. At 50 ms all five retained their original inclination. Tests at 20 and 60 Hz include the shared renderer's rounding. Both test glances move the encoded iris before the neck. Small sustained iris offsets still round to zero on shared faces.

![One draw per walking tick on Medium](../screenshots/realism/height-motion.png)

Read ticks −1, 2, 14, 24, 45 and 56. The lift stays small. The chin returns towards level while the eyes shift down. The face stays soft. At tick 45 a sparse replay left four detached pixels above the crown before and one after. Drawing every tick, neither version had any in ten samples from tick 32 to 56. Count luma below 100 in columns 174–238 of the five tiles, at least three rows above the first row with six dark pixels.

![Laptop street, original above revision](../screenshots/realism/height-street.png)

Laptop, suburb 7 at 17.25 h clear, one detailed and 19 shared. Hold the second walker at tick 110 with the camera 5 m from the resting eye, 0°, 43° and 90° from her turned heading. Compare draws 15–28 at each angle. In the 54 px square about the face in each crop (top left 133,68), median fractions changing by more than eight luma levels were 5.2%, 12.5% and 12.0%. Consecutive draws within a pose had medians at most 1.1%. Independent review found the correction subtle head-on and hard to read in shade, clearer in the oblique and profile views. The ponytail still projects stiffly behind the shoulder.

## Limits

On the first trial, the existing stoop test measured 6.17° against the 3° limit in CI and locally. The first cap passed that test but exceeded 3° in 24 sampled frames. The revision reserves more pitch for the stoop. With appearance seeds 607 + 187i for i = 0…99, cycle the same five bodies, set stoop to 0, 0.5 and 1, head along 0.77 rad and trigger the first glance at 1 s. The peak across 36,000 frame samples (2 s per walk) was 2.79°.

Small corrections stay level after a 5° glance nudged the Laptop lower-lid shadow to 31.7%, below its 32% floor. Repeating the [five-metre checks](shaded-sweep.md) restored 32.3% average and 47.5% deepest in shade. Medium's weakest iris held at 5.5%.

## Linux cost

Godot 4.5.2 on a four-CPU-quota EPYC 9V74 VM. The headless comparison advanced 5 detailed and 123 shared walkers at 1.28 m/s and 60 Hz. Repeat RESIDENTS with seeds 1–128, pin to one vCPU, warm up six blocks per version, then rotate all six orders of main, trial and revision. Each of 36 blocks per version measures 120 updates. The turning case adds 0.006 rad per tick.

| Path | Median wall ms before → after | Median paired change | Slower blocks |
|---|---:|---:|---:|
| Straight | 2.37 → 2.47 | +0.017 ms | 18/36 |
| Continuous turn | 2.32 → 2.43 | +0.207 ms | 23/36 |

Dropped an early return on straight paths after two longer runs measured higher costs. The revision shares the neck blend, computes the pitch cap once per event and skips vertical work on level shared faces. No reliable speedup. The [255.7 ms hitch](crowd-temple-gradient.md) remains open.

[128-person draw test](satchel-rest.md#linux-cost) at 1600×900. Hold the 123 shared poses constant and alternate the five detailed poses with their original counterparts. Both versions retained 35 calls and 975,354 primitives on Laptop sun at 75%, 15 and 325,118 on Medium shade at 80%. With 24 measured Vulkan llvmpipe draws including readback per version, median wall time went from 1,365 to 1,500 ms on Laptop and 1,353 to 1,423 ms on Medium. Median paired block changes were −4.5 ms (4/8 slower) and +90.4 ms (5/8 slower). Large variation, software rendering only. No M2, Neo or hardware GPU test. [PR #191](https://github.com/yegamble/ultrareal-godot/pull/191) tracks the suite and CI.
