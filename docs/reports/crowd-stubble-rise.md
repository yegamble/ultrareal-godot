# Clipped hair and the shaded eye at five metres

Tier 2 Characters remains open. Top rows show e714431. Bottom rows show this revision. Laptop street replay, fixed speaking pose, 1600×900, 42° vertical FOV. Run `people_street_profile.gd` with `--fixed-fps 60 --disable-render-loop` and arguments `<directory> suburb:7 Laptop hold-lid`. One detailed and 19 shared residents were visible. Background activity and exposure history varied.

![Front, 43°, profile and rear quarter](../screenshots/realism/crowd-stubble-rise-street.png)

## Above the ear

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) and [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28) clipped hair thins towards the scalp. The steepest one-row increase in contrast (1 − hair luminance / skin luminance, three pixels each) measured 6.6 and 1.6 percentage points, medians across nine and seven frames over six and four rows. Haircuts, blur, light and scale differ.

Raising the thinning rows alone hardened the front edge in some views. Independent review favoured a second pass that fades sparse fibres into skin. Younger receding cuts gained up to 9.31 mm across 1,270 shells, with no inverted rows or geometry change at 65. The fade applies to dark receding cuts at all ages.

Over eight rows, the central strip above the ear fell from 10.9 to 4.2 pp in profile and 10.8 to 6.4 pp at 43°. Taking the worst of five adjacent strips per frame first gave 11.5 → 5.9 pp in profile (13 frames) and 12.4 → 7.3 pp at 43° (39). Behind the ear this worsened from 7.3 to 7.6 pp. The temple seam fell from 1.01% to 0.51%. The side stayed visible at both heights in 13/13 profiles. The bare crown still looks too smooth and the expression stiff.

![Medium backlit profile in motion](../screenshots/realism/crowd-stubble-rise-walk.png)

## Eye colour and lower lid

Compare (R−G)/(R+G+B) across a 3×2 lash patch against skin five pixels below. Three shaded [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) samples measured +0.017 to +0.037. Six in mixed light in [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) measured +0.021 to +0.172. The +0.13 ceiling guards this shaded replay against a red outline.

![Detail at 3×. Profile, three 43° samples, front](../screenshots/realism/crowd-stubble-rise-eye.png)

An initial trial exceeded the shaded eye blue limit (+3.34 pp versus +0.60). A warmer trial lost iris contrast as the camera turned. Keeping the upper lash dark along the arc recovered 34.0% to 38.5% in that first block, still below the original 42.9%. Front right contrast rose from 42.1% to 44.5%. Exposure drift limits attribution.

With the new colour check alongside the original brightness tests, 12/65 eye samples passed on the old images and 65/65 on the new ones. The right eye's median excess warmth fell from +0.155 to +0.095. In an extended 168-draw frontal hold the last 13 left-eye samples still showed an intermittent lower line. Median brightness dip fell from 4.75% to 4.29%, with 8 → 10 brightness passes. Across six shaded eyes the median dark area reached the 8/21 pixel limit. Both blink sweeps passed.

![Five residents under direct light on Medium](../screenshots/realism/crowd-stubble-rise-still.png)

## Linux cost

Reusing symmetric torso and neck relief before draping clothes cut evaluations per ring from 52 to 27 near and 14 to 8 far. This optimization alone preserved 180 meshes byte for byte. Across five residents, median thread CPU per detailed build was 47.47 → 45.71 ms in eight alternating batches of ten per revision. Batch times ranged from 38 to 89 ms.

| Five detailed plus 123 shared | Wall ms | Process CPU ms | Draws | Primitives |
| --- | --- | --- | --- | --- |
| Laptop sun, 0.75 | 1,233 → 1,231 | 2,400 → 2,390 | 35 | 974,985 |
| Medium shade, 0.80 | 1,310 → 1,280 | 2,630 → 2,555 | 15 | 324,995 |

Godot 4.5.2, Vulkan llvmpipe on a four-CPU Linux VM. After ten warmup draws each, ABBA, BAAB, BAAB and ABBA kept the final three of four draws per block. Medians include readback over 24 samples per version. CPU sums threads at 10 ms resolution. Paired wall differences ranged from −261 to +99 ms on Laptop and −166 to +173 ms on Medium. These noisy results establish neither a speedup nor M2 or MacBook Neo performance. The [historical 255.7 ms hitch](crowd-temple-gradient.md) remains open.
