# The eyes and grey hair at five metres

![Front, three-quarter and profile in the suburb. Original on the left](../screenshots/realism/shaded-eyes-street-zoom.png)

[Native pairs](../screenshots/realism/shaded-eyes-street.png) · [Street context](../screenshots/realism/shaded-eyes-views.png) · [Five walkers](../screenshots/realism/shaded-eyes-cast-zoom.png) · [Daylight, shade and low sun](../screenshots/realism/shaded-eyes-light.png) · [Walking glance](../screenshots/realism/shaded-eyes-walk-zoom.png)

## The fixed stare

A small dark square stood out inside the eye. In [MOT17-02 at 13 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.6,13.2) the iris blends into the lid in shade. In [MOT17-09 at 4.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.5,4.4) the corner light tapers into the upper lash. Similar apparent head sizes give a useful comparison. Glasses, compression and light all affect contrast.

![Original, softened iris, then lower lid catching light. Medium above Laptop](../screenshots/realism/shaded-eyes-feedback-zoom.png)

Compare mean Rec.709 luma in a 2×2 patch with the two columns immediately beside it. Search ±2 pixels around the expected top left and keep the largest fractional dip. Two video samples around (525,228) and (631,163) gave roughly 20–36%. Closed eyes can also score this low, so keep the existing checks on core, corner and lid contrast.

![One-pixel pan on Medium and Laptop, before above each revision](../screenshots/realism/shaded-eyes-pan-zoom.png)

Run `res://devtools/people_five_metres.gd -- <dir> age Medium bridge` under fixed 60 Hz with the render loop disabled. Repeat on Laptop. Across nine frames, the peak dip around (793,283) and (810,283) fell from 54.7% to 32.0% on Medium and 41.8% to 30.4% on Laptop. Moving the search by one pixel in any direction shifted results by at most 1.9 percentage points. Peak frame-to-frame change in the aligned 30×6 area from (787,280) fell from 14.7 to 8.0 and from 18.6 to 12.4 levels respectively.

## Side glances and closure

![Original, first filter and final. Open left, centre and right followed by two closed controls](../screenshots/realism/shaded-eyes-gaze-zoom.png)

The first filter dulled side glances. The final version eases off as the iris approaches either corner. In separate `gaze Medium` launches the original and final left and right images match byte for byte. Measure the right minus left change in 3×3 patches at x787, 790, 801 and 804 on row 323. The change went from +20, −21, +16 and −16 levels to +16, −17, +13 and −13 in the trial, then back to the originals. The two closed controls match each other exactly.

## Hair behind the ear

[Grey hair at 7.1–8.0 s and close crop at 16.4–16.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.1,16.9) show a curved, broken boundary. Neither matches the resident’s recession exactly. The game showed a straight wedge and three bright ridges.

![Original, reshaped band, raised roots trial, final blended normals. Medium over Laptop](../screenshots/realism/shaded-eyes-choice-zoom.png)

Reusing the 44×8 shell lets the hair turn down behind the ear and flatten at the nape. Raising the roots left a dark nick. Blending the visible rows’ normals toward the skull softened it. In `age Medium side check-age` and its Laptop equivalent, take the steepest horizontal drop in red minus blue in each of ten rows of a 10×10 patch from (357,269). Average the rows and take the median across the pan. Medium changed from 17.9 to 14.1 and Laptop from 16.4 to 15.4. The overall colour drop still spans 25 and 30 levels. The improvement is subtle and a few streaks remain.

## Street replay

For this Laptop comparison, pause suburb 7 at 17:15 with the walking resident outdoors. Replay 122 fixed ticks at his street speed to the same spot. His head turned 0.260 rad with a near-centred gaze. Place the camera at eye level five metres away and rotate it around him by 0, 0.7 and 1.5 radians. Alternate only his eye shader, keeping the revised hair throughout. Allow 16 draws per capture. All twelve images have one near rig and 19 crowd instances with 34 residents active at pause.

![Each row repeats original and revised twice](../screenshots/realism/shaded-eyes-order.png)

For the same 2×2 dip on row 470, the frontal eyes at x789 and x806 averaged 35.9% and 49.4% in the original, 33.2% and 43.1% in the revision. At three-quarter (x791) the mean went from 32.3% to 32.9%, in profile (x779) from 25.7% to 28.1%. Repeated draws of the same shader differed by up to nine points. The controlled pan shows a clear change. These street shots give weaker evidence and the side view still looks hard.

Independent review found the ear still blends into the scalp. The rim, inner hollow and contact under the lobe are the next comparison. The forehead and brows also look smooth. [Linux measurements](../../BENCHMARKS.md). Tier 2 Characters stays open.
