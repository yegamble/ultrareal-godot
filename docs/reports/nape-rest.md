# Light under a short cut and the shape of resting lips

## Light from above

![Short grey cut in diffuse light on Laptop and direct light on Medium. Original, mild, selected and strong shelter.](../screenshots/realism/nape-rest-trials-zoom.png)

The [previous street comparison](forelock-lids.md#next-comparison) found grey hair as bright under the skull as on top. In [MOT17-09 at 6.5–8 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,8) the nape stays darker as the person passes. The rear view in [MOT17-02 at 12.9–13.2 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.2) has a similar gradient.

One corner of the old 8×8 window approached the outer contour. Now compare three 4×4 patches inside the lower hair with three inside the crown. In the game use (782,470), (785,473), (783,477) and (793,451), (798,448), (803,451), subtracting the pan offset from x. Report one minus the ratio of the two mean lumas, taking the median over nine shared one-pixel shifts. The corresponding interior regions in four frames per clip gave 39–45% and 42–49%. Colour, direction and exposure vary. The strongest trial reached 47% on Laptop but made a black streak, with a minimum of just 26/255 in the lower patches. Independent review preferred the third column.

Use the existing near hair mesh to carry the shelter from the back of the head below 70% of skull height. The material retains the original fibre direction, coverage, highlights and partial response to direct sun. The new term vanishes above the ear line on the crown and towards the face.

![Nine aligned frames at five metres. Laptop before and after, then Medium before and after.](../screenshots/realism/nape-rest-pan-zoom.png)

Run `people_five_metres.gd` with the output path and `age Laptop nape` or `age Medium nape`, fixed 60 Hz and render loop disabled. Use the same short cut and 122-tick walk as the frontal test. Orbit the eye pivot by −1.5 radians and pan one pixel at a time. Require 18–47% contrast and less than four percentage points of drift. These are checks on the diffuse fixture. The street scene uses different lighting.

| Nine frames | Original | Selected | Peak aligned pixel change in the lower patches |
| --- | ---: | ---: | ---: |
| Laptop diffuse | 2.2% | 34.7% | 3 → 3 |
| Medium diffuse | 3.6% | 36.4% | 4 → 3 |
| Medium sun | 30.9% | 45.0% | 3 → 5 |

## Protecting darker cuts

![Five residents with short cuts in Laptop shade and Medium side light. Original, equal-strength trial and corrected version for each.](../screenshots/realism/nape-rest-tone-zoom.png)

Assign the five resident fixtures short cuts and palette indices 0, 1, 2, 3 and 5 for this test. In deep shade, applying the same amount to all colours increased the number of fully black pixels from 8 to 21 and 0 to 11 in two 48-pixel nape samples. Fade the extra shelter with the hair colour during mesh creation. All three darkest samples now match their originals in shade and side light. The darkest cut already loses detail in shade. That remains a limitation.

## Resting expression

![Front and oblique faces in Medium sunlight and Laptop shade. Original, three trials and the selected fourth trial.](../screenshots/realism/nape-rest-lips-zoom.png)

In [MOT17-09 at 14.9–15 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15), the lips have a fine, closed seam. At [4–4.4 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,4.4) a darker opening is visible. In MOT17-02 the shadow is shallow and uneven. The clips do not establish whether the person is speaking. In the game many neutral mouths looked equally pressed shut.

Let the contact shadow extend farther down than up for a subset of walkers with relaxed corners. In a 100-seed check 15 crossed the halfway point of this curve. Reduce it as the head turns, in close-up and during speech. The change affects shading only. It leaves the jaw, teeth and speech controls alone.

Use `residents Medium check-lid check-rest`. At each anchor find the strongest three-column luma dip within two rows, using the mean two rows above and below as the reference. Require 33–53 levels at (799,315) and 36–58 at (564,348). The first trial concentrated too much darkness on one row. The second filled the oblique mouth too heavily in shade. A softer third version jumped by 25 levels in motion. The fourth keeps the broader frontal opening and narrows the shadow when viewed obliquely.

![Laptop pan. Before and after for the centre walker and the oblique walker.](../screenshots/realism/nape-rest-lip-pan-zoom.png)

In Medium the front dip rose from 27.3 to 38.0 levels and the oblique dip from 42.2 to 47.8. In shade the oblique dip relative to nearby skin went from 28% to 43%. The second trial reached 50% there. Three-column samples in the clips ranged from 23–36% on closed lips to 60–71% on visibly open mouths. Neither a dark seam nor a particular percentage demonstrates a convincing expression.

For `residents Laptop pan`, align each 17×9 mouth window by one pixel per frame. The frontal maximum luma step fell from 20 to 13 while the 99th percentile rose from seven to eight. The largest shift in the mean of a 3×3 patch fell from 7.00 to 3.89. The oblique peak fell from 21 to 20, but its 3×3 peak rose from 4.11 to 4.44.

![Five residents before and after, in sun, shade and side light.](../screenshots/realism/nape-rest-cast-zoom.png)

![Original and revised mouth through a walking turn.](../screenshots/realism/nape-rest-turn-zoom.png)

## At street level

![Laptop street, original on the left and revised on the right.](../screenshots/realism/nape-rest-street.png)

![Front, three-quarter, profile and rear three-quarter. Original above revised.](../screenshots/realism/nape-rest-native-zoom.png)

Use the same suburb 7 replay, light and eye pivot as [the frontal trial](forelock-lids.md#paused-street). Alternate the original and revised rig with 16 draws each. The first rear camera was behind a wall. The fourth column uses a separate replay on the pavement at −2.27 radians. Compare the two rows within each view. In profile the lower patches went from 0.6% brighter to 23.1% darker than the crown. Crown luma shifted from 123.2 to 119.7 as exposure settled. In the rear view, using lower patches at (785,474), (791,478) and (797,475), upper patches at (793,448), (799,445) and (805,448), the difference rose from 7.6% to 38.3%. Each pair kept one near rig and 19 crowd residents visible.

The first street replay preceded the dark-colour correction. The mesh arrays for this silver cut match exactly after the correction, and the final rear pair and the coloured cuts use the integrated revision. The [Linux timings](../../BENCHMARKS.md#nape-light-and-resting-lips--2026-12-27) cover the final code.

## What still looks artificial

The Laptop pan of the oblique walker also showed a larger single-pixel change near the ear, from 9 to 14 luma levels in the 13×18 patch starting at (330 − frame, 315). No detached edge was visible. The lower border is unusually sharp on several people. The centre of the rear cut in the five-person colour check crosses from 20% to 80% of the hair-to-neck luma difference in about 0.74 pixels in sun and 1.08 pixels in shade. Eight rear crops of MOT17-09 gave 1.25–2.23 pixels. Motion blur and compression matter. Some real trims are square. Check variation in softness before changing the outline on everyone. The cheeks barely respond when the expression changes. Tier 2 Characters stays open.
