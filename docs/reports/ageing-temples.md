# Receding hair and older cheeks at five metres

![Original on left, revised on right](../screenshots/realism/ageing-temples-street-zoom.png)

[Native pairs](../screenshots/realism/ageing-temples-street.png) · [Street views](../screenshots/realism/ageing-temples-views.png) · [Two lighting directions](../screenshots/realism/ageing-temples-cast-zoom.png) · [Five walkers](../screenshots/realism/ageing-temples-light.png)

The red hoodie walker in suburb 7 is 61. His grey hair ended in a level shelf behind the ear. At five metres I could still count the stripes. His cheek also looked as full as a younger walker's.

## Reference checks

- [MOT17-13 at 19.50–19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.65). From behind, thinning hair rises around the exposed crown and thickens near the nape. The short hair has variation in several directions. The vertical bands measured 1.7–3.0% of local luma.
- [MOT17-02 at 10.3–10.7 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.3,10.7). The shaded silver temple blends more gradually into skin. Vertical bands were 0.6–1.8%. The edge is partly blurred.
- [MOT17-09 at 3.5–4.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.5,4.4). The cheeks catch light high under the eyes with broad uneven shade toward the mouth. Hat and glasses obscure parts of the brow. At 6.5–7.4 s fuller grey curls show more variation, including 7–9% vertical contrast. Different cuts, motion blur, exposure and compression limit direct comparisons.

## What changed

![Five successive trials](../screenshots/realism/ageing-temples-choices-zoom.png)

Read left to right. The original stripes tilted in the first attempt. A finer fragment shader muted them but left a sharp wedge. Reorienting shorter tufts in the mesh and following the neck lower down retained more texture. Independent review then spotted dark flecks at the lower edge in the street shot. A wider transition in coverage and scalp colour reduced flicker during the pan. All versions use the same 352 vertices. The face shader keeps light on the upper cheek and shades the hollow below, moving with the smile.

To measure banding in a 10×8 patch, average down each column. Take the RMS difference of each interior column from the mean of its neighbours two columns away, divided by mean patch brightness. For local variation, take the RMS before averaging down columns. A flat patch fails the second check.

![Medium original, narrow fade and wider fade, then Laptop original and wider fade](../screenshots/realism/ageing-temples-temporal-zoom.png)

Run `res://devtools/people_five_metres.gd` at 1600×900 with `--fixed-fps 60 --disable-render-loop` and an output directory followed by `age Medium side check-age`, `age Laptop side check-age` or `age Medium check-age`. The first walker reuses the street appearance. Four controls vary age, complexion, hair and glasses.

- At (363,265) the Medium side view started with 11.5% vertical bands. The first sweep measured 7.5%, the extra shader 1.8% and the final mesh 2.2%.
- Across eight camera steps of one pixel each at the five-metre plane, track the 18×26 patch at (355,258). The original Medium peak change was 10 luma levels. The narrow fade reached 26. The wider fade peaked at 8. Laptop went from 13 to 7.
- In the front view, compare 3×3 mean brightness at (353,278) and (348,284). The upper cheek was 1.2 levels brighter than the hollow on Medium and 0.6 darker on Laptop before this change. It is now 11.5 levels brighter on Medium and 11.9 on Laptop (unrounded channel weights).

![Walking glance at six-tick intervals, original above](../screenshots/realism/ageing-temples-glance-zoom.png)

The rear street camera was inside the café wall. For the [separate rear comparison](../screenshots/realism/ageing-temples-rear.png), use a scratch copy of the Medium side fixture with headings 2.32, −2.18, π, 2.50 and −2.10 radians. The dark cut still looks too regular from behind. For the glance use `age Medium turn`. For the additional daylight and skylight controls keep the side headings in a scratch copy with default sun or sun hidden.

## On the street

In suburb 7 at 17:15 pause the nearest outdoor adult walker with stubble and no full beard. Use the same pose on Laptop at three clear headings, 42° camera, 5 m from eye height. Swap the mesh and material on the same rig. Wait 16 draws each time. One detailed rig and 19 crowd walkers remained submitted. The camera history can affect fine edges.

The final street pair at (814,451) shows 14.3% banding before and 3.5% after. Moving the sample one pixel in any direction gives 13.4–16.2% and 2.9–3.7%. Across columns 817–822, the transition from warm scalp to grey hair widened from 2.1 to 5.1 pixels. This is the 15–85% change in mean red minus blue over rows 443–455. In the earlier pair the starting pose differed slightly, giving 12.5% before and 3.8% after.

A few faint dots persist behind the ear. On the white-haired walker in the controlled Medium pan, a single outer silhouette pixel changed by 24 levels instead of 15. Independent inspection found no repeated flash, but that edge still needs watching. The shallow ear, smooth forehead and similar dark eye sockets remain conspicuous.
