# How light crosses a cheek

A level shadow linked the base of the nose almost to the ear on the second walker. Turning off directional shadows in a diagnostic render left it in place. The mesh uses fine horizontal rings to shape the nose. Their normals changed too quickly on the smoother plane below the eye.

In [MOT17-09, 14.4–15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4,15.3) the highlight turns down gradually towards the mouth. In the darker [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) the nose catches a small highlight while the cheek stays in broad shade. Independent review caught a sample that crossed the shadow of a nostril. Moving the strip out onto skin changed the reading substantially. These are two people of similar apparent head size with different exposures, compression and unknown distances.

![Original above revision, Laptop in sun and shade, Medium in sun, near profile, near front](../screenshots/realism/cheek-light.png)

[Enlarged](../screenshots/realism/cheek-light-zoom.png) · [Five residents](../screenshots/realism/cheek-light-cast.png) · [Front, three-quarter and profile](../screenshots/realism/cheek-light-poses.png) · [Pan](../screenshots/realism/cheek-light-pan.png) · [Head turn](../screenshots/realism/cheek-light-turn.png)

## Checking the boundary

Use the [five-metre setup](gaze-contrast.md) with `residents Laptop`, append `shade` or `pan`, and use `residents Medium` with and without `side`. At 1600×900 the second walker is 5.09 m from the camera in plan. Use the 10×10 patch starting at (569,338), measuring greyscale in the original frame. For the last pair of cast views only, all five wear a ponytail under alternate headings. Compare each row mean with the one two pixels below it as a fraction of the upper value. Count columns that darken over 20% at the steepest step. Compare the first and last two rows to check that the cheek retains volume.

The six sunlit street frames gave peaks of 3.8–6.1%, the shaded frame 7.8%, with zero columns above 20% at the peak in both clips. Lighting differs too much for these to be universal limits.

| View | Two-row drop | Columns over 20% | Total drop |
| --- | ---: | ---: | ---: |
| Laptop sun | 28.9 → 17.0% | 9 → 2 | 36.1 → 35.9% |
| Laptop shade | 12.6 → 10.0% | 0 → 0 | 15.0 → 15.1% |
| Medium sun | 25.4 → 15.1% | 8 → 2 | 31.8 → 30.7% |

## What survived the second view

Extending the short smoothing filter reduced the Laptop peak to 26.5% but still left nine columns darkening together. Following a longer arc between the lower cheek and the bone reduced it to 16.7%. That trial failed the existing one-degree limit on the side of two canonical heads. We kept the limit, narrowed the arc to the front and used the filtered endpoints. Review found a brighter block in profile, so the final mesh also curves the normals across the rings toward the temple. All of this runs once at build time on near heads. The positions, eyes, nose tip, lip, shader and distant models stay intact.

![Original, short filter, vertical curve alone, both curves](../screenshots/realism/cheek-light-trials.png)

![Original, vertical curve, shorter lateral curve, selected lateral curve](../screenshots/realism/cheek-light-profiles.png)

For the bearded resident in Medium side light, average rows 304–306. Between x = 812 and 795, find the steepest relative drop going left by two pixels. The four columns above give 27.4%, 33.6%, 31.1% and 26.7%. Two rows lower the final step is still harsher than the original (25.6% vs 20.1%). On the red-haired walker in profile, y = 344, the peak as a fraction of the two lit columns rose from 20.9% to 24.1%, down from 29.8% with only the vertical curve. The rectangular shadow near the beard and stiff ponytail remain visible. Tier 2 Characters stays open.

![Live suburb, Laptop, original left and revision right](../screenshots/realism/cheek-light-street.png)

Suburb seed 7 at 08:15, 42° vertical field of view, tracking the same walking resident from five metres. The street and footfall advance between runs. Use the fixed-pose comparisons above for measurements.
