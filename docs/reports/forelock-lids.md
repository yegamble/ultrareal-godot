# Short hair and lower eyelids at five metres

![Five-metre replay on Laptop, then Medium. Each pair shows the old hairline above the revised one at pan offsets 0, 3, 6 and 8.](../screenshots/realism/forelock-lids-forelock-zoom.png)

## Where the fringe meets the temples

In [MOT17-09 at 4–4.4 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,4.4) grey hair crosses the forehead in a shallow, uneven sweep. The game had a steep step to the right of the part. Soften the notch where the temples recede and spread the rise across the inside of the hairline. An earlier attempt lowered the temples too far and failed the existing ageing test. Keep the original rise. Across 128 appearances of the 61-year-old fixture, the median steepest two-column slope on the third mesh ring fell from 1.29 to 0.63. At 23 it held at 0.41.

Use `people_five_metres.gd` with fixed 60 Hz, render loop disabled and output path followed by `age Laptop forelock` or `age Medium forelock`. For this capture only, give the first walker a short cut. Advance 122 walk ticks, face the glance at 5 m and hold the pose. Move the camera one output pixel per frame. In the 30×25 window starting at (787 − frame, 438), find the first skin row in each column at red minus blue above 16, 20, 24 and 28. Reject missing crossings and peaks outside 1–6 pixels.

![All nine aligned frames, Laptop then Medium. Before above after in each pair.](../screenshots/realism/forelock-lids-track-zoom.png)

| Largest change in nine frames | Laptop before → after | Medium before → after |
| --- | ---: | ---: |
| Adjacent columns, pixels | 9 → 6 | 10 → 5 |
| Same column between frames, pixels | 7 → 4 | 3 → 1 |
| Aligned luma change, p99 / max out of 255 | 5 / 36 → 5 / 36 | 6 / 28 → 6 / 28 |

Separately, average 2×2 blocks before tracing the contour to allow for video chroma sampling. Use a 25×25 patch above the eyes, four alignments and thresholds 18–30 at intervals of four. At both video frames the median largest step is two pixels. At the start of both game pans it falls from six to four. Parting, lighting and camera angle differ. The silver lock still looks like a separate cap with a dark underside.

## Open eyes in shade

![Before and after on Laptop in shade, then Medium in sun. Same five residents and poses.](../screenshots/realism/forelock-lids-eye-zoom.png)

In [MOT17-02 at 13–13.2 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) the upper lash remains dark in shade. In [MOT17-09 at 14.7–15.2 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.2) a narrow strip below the eye catches light before the cheek. The game carried dark sockets down the face. Return some skylight to the rounded lower lid as it opens. Keep the inner end sheltered. The first trial made the sunlit transition too abrupt at 31.3% of cheek luma. The revised roll keeps it at 29.9% with a six-pixel eye and 59.8% contrast.

Use `residents Laptop shade check-socket` and `residents Medium check-lid`. Average seven columns. Measure darkness two rows below the eye relative to the darkest of its three central rows and the cheek five to six rows below. Across six eyes in shade, the remaining fraction fell from 51.7% to 45.7% and the weakest contrast held at 67.6%. Require mean residual 32–49.5% with contrast at least 55%. In sun the mean fell from 42.5% to 40.2%. The two shaded and four brighter video samples had medians of 34% and 36%. A one-row shift changes those estimates considerably. Use them for direction only. The centre resident's right-hand patch still retains 65% in shade.

![Older walkers in two views. Five residents in sun, shade and side light. Each pair shows the original above the revision.](../screenshots/realism/forelock-lids-cast-zoom.png)

## Held-out views

![Same grey-haired woman in a Laptop pan. Original, selected shape, then two narrower variants. Frames 0, 4, 5, 6, 7 and 8.](../screenshots/realism/forelock-lids-oblique-zoom.png)

On the oblique walker in `age Laptop bridge`, the largest change in a 23×17 fringe patch from (349 − frame, 278) rose from 18 to 30 luma levels. One tip glints between frames six and seven. The 99th percentile held at five. The largest shift in a 3×3 mean rose from 2.11 to 4.22. Two narrower slopes tested after review spread that change to 7.78 and 8.56 respectively. Keep the broader slope. The same Medium measure held at 7.22.

![Open gaze left, centre and right, followed by the two extreme gazes under shut lids.](../screenshots/realism/forelock-lids-gaze-zoom.png)

With `gaze Medium` the two darkest pairs of columns still travel two and three pixels from left to right. In the 27×8 window from (783,321) the maximum left–right difference is 58/255 open and zero shut.

![The first walker during a glance at 0, 12, 24, 42, 72 and 108 ticks. Laptop above Medium.](../screenshots/realism/forelock-lids-motion-zoom.png)

## Paused street

![Paused street at native pixel scale. Left original, right revised. Laptop front, Medium oblique, Laptop profile.](../screenshots/realism/forelock-lids-street.png)

In a scratch replay of suburb seed 7, clear at 17:15, pause the same walking resident. Override the cut only for the comparison and replay the 122-tick walk at 1.492 m/s. Orbit the eye pivot at 5 m with a 42° field of view. Alternate old and revised mesh and shader twice, allowing 16 draws for each. Keep the other residents present. In the separate five-person comparisons the camera holds the group at 5 m depth, so outer walkers are a little farther away. The walker behind the first head crosses the crop in the glance sequence.

![Front, three-quarter and profile views enlarged twice. Laptop then Medium for each angle. Original and revised twice per row.](../screenshots/realism/forelock-lids-angles-zoom.png)

Extend the frontal patch down five rows in this light to cover the highest cutoff. On Laptop the largest step in the two pairs went from 7 to 6 and 7 to 5. On Medium it went from 7 to 5 and 8 to 5. Both eyes show less shadow below them. Exposure drifts between repeats, so use the controlled captures for the size of the effect.

## Next comparison

Independent review found the hair in profile much too evenly lit. In Laptop profile the 8×8 patch near the nape (782,474) is 2–3% brighter than the crown (798,451). Comparable lower patches in [MOT17-09 at 6.5–8 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,8) and the rear view in MOT17-02 were 35–52% darker. Hair colour, exposure and viewpoint differ. Test broad variation from crown to nape under side light without flattening individual locks. Tier 2 Characters stays open.

The [Linux timing runs](../../BENCHMARKS.md#forelock-and-lower-eyelids--2026-12-27) include the first failed walk and its unchanged repeat. The faster visibility scan still samples every resident. The crowd test submitted all 128 in every frame.

![Laptop street replay after integrating the visibility change.](../screenshots/realism/forelock-lids-combined.png)

The final two captures use the updated visibility scan. One near rig and 19 crowd residents remained visible in each. The resident had moved along the street on this new run, so these are a check on integration. The fixed comparisons above use the same world position within each sequence.
