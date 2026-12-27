# Short hair and moving eyes at five metres

**Tier 2 Characters remains open.** The silver cut had a hard band above each ear and a long, square-ended sideburn. In shade the sockets looked inked in. During the turn the near eye lost its iris. I compared the same posed residents against the game at bceab8a and used the existing MOT17 street clips for independent visual review. The clips differ in camera, lighting, blur and hair style. Every image below comes from Godot.

## Short cut

In MOT17-09 at 6.5, 7.0 and 7.1 seconds, a grey cut turns from profile toward the back. The visible tip extends roughly 0.6–2.1 pixels below the hair over the ear. The much thinner cut in MOT17-13 around 19.5 seconds shows more scalp. Neither sets a universal length.

From left to right, the original, a trial that erased texture over the ear, a shorter square tip and the integrated cut. Laptop above Medium. The last version trims the two adjacent columns together and lets skin show through the last three rows of the closest cuts. The first attempt raised the roots too high on other heads. Limiting travel by the lower of the two neighbouring edges restored the original clearance test. Across both ears and all 127 phases on a canonical adult, minimum clearance is 4.2% of head height and the first five rows remain ordered. The denser, longer style remains available.

![Profile trials](../screenshots/realism/temple-transition-taper-zoom.png)

| Paused walk, median of nine positions | Laptop before → after | Medium before → after |
| --- | ---: | ---: |
| Visible sideburn depth, px | 6.53 → 2.32 | 6.86 → 2.14 |
| Contrast above ear / upper crown | 1.75 → 1.16 | 1.78 → 1.22 |
| Rear crown contrast | 10.43 → 8.52% | 11.45 → 9.42% |
| Largest aligned rear pixel step, levels | 9 → 5 | 6 → 4 |
| Strongest profile repeat, share of variance | 17.33 → 14.15% | 17.10 → 13.27% |

For the tip, compare three-column red minus blue profiles at x = 797 and 803, offset by the pan, from y = 456 to 479. Normalize to the top three and bottom four rows, track the running maximum and compare interpolated halfway crossings. Take the median at offsets −1, 0 and +1. The result is sensitive to colour plateaus. For the rear, compare overlapping 2×2 luma averages in two 10×10 windows at (790,446) and (801,454). Divide each standard deviation by its mean. The new guard rejects both flat and striped patches.

The material varies fibre direction at the vertices of pale short locks. It softens coarse bands around the ear and keeps the fine strand sample. A stronger bend increased the rear repeat. The final pattern still looks painted. In six views of MOT17-09 the median strongest repeat accounted for about 7.8% of the variance, and in two views of MOT17-13 about 4%. Fit a plane to the 20×12 patch centred at (795,455) in profile, then measure additional variance explained by a sine and cosine pair at pitches 3.5–6 px every 0.25 px and angles every 5°. Use the best median over nine one-pixel offsets. The rear result barely changed on Medium, from 14.91 to 14.82%.

Frames 0, 4 and 8 of the pans. In the separate five-person drift check, aligned hair luma error held at 1.55 levels and temple error fell from 1.87 to 1.81, with the same 30-level peak. Each pair shows the original above the revision. Laptop profile and rear, then Medium profile and rear.

![Pans](../screenshots/realism/temple-transition-ear-zoom.png)

## Eyes in motion and shade

In MOT17-02 frames 390 and 396 and MOT17-09 around 14.7–15.2 seconds, the dark centre remains small and distinct from the corners. In a 7×3 window aligned to the darkest nearby row, a median four pixels were darker than 40% of local cheek luma in both clips. Across six game eyes in Laptop shade the median fell from 11.5 to 8.5. In Medium sun it remains just one. A single brightness adjustment would miss that difference.

Each group shows the original, added reflection, warm light alone and the final version. In shade the reflective trial raised the median blue minus red from 4.0 to 7.1 levels. In sun the weakest fixed iris contrast dropped to 2.7%. Both new tests reject it. Light now returns at the exposed corners and lower lid while the centre stays darker. Median blue minus red is 3.2. The median and weakest contrasts in sun are 14.2% and 7.4%. The fixed check compares the middle 3×3 with two columns per side, normalized to nearby cheek luma.

![Six open eyes in shade then sun](../screenshots/realism/temple-transition-margin-zoom.png)

The walking turn follows the near iris every six ticks. Compare the darkest 2×2 patch relative to flanks three pixels away and normalize to the cheek, taking the median over nine one-pixel shifts. Samples at ticks 12 and 18 improve from 10.6% each to 12.1% and 12.6%. Samples from the street clips reach 28–37%. The moving eye still loses definition.

![Walking turn, original above revised](../screenshots/realism/temple-transition-turn-zoom.png)

The two dark centres still travel two and three pixels from left to right. At centre the second minimum moved one pixel. The closed-lid patches are identical between gaze directions.

![Gaze and closed lids, original above revised](../screenshots/realism/temple-transition-gaze-zoom.png)

![Five residents in sun, shade and profile, original above revised](../screenshots/realism/temple-transition-controls-zoom.png)

## Street replay

At 17:15 in suburb 7, hold a 61-year-old resident at the same step after 122 ticks walking at 1.49 m/s. Use the short cut on his silver palette for inspection. On Laptop, place the camera five metres from the eye pivot at yaw offsets 0, −0.7, −1.5 and −2.27 radians from the look direction. Draw 16 times for each combination of mesh and material. The street lighting and temporal reconstruction settle during capture. Use the controlled shots above for numerical comparisons.

![Street details, original above revised](../screenshots/realism/temple-transition-native-zoom.png)

![Street crops at native scale, original left](../screenshots/realism/temple-transition-street.png)

The independent reviewer found a clearer sideburn in the street replay, 6.19 → 2.41 px. But the six-pixel repeat at the rear rose from 18.02 to 18.51% of patch variance. One detailed rig and 19 crowd residents remained present throughout the eight captures.

The frontal silver fringe still forms a distinct wedge, the locks have repeated spacing and the eyes still look hollow in shade. The profile edge stays at x = 821 from y = 483 through 494 in the revised street crop in full-frame coordinates. The upper lip and chin are hard to distinguish. In the MOT17-09 view at 6.5 seconds the outline recedes by about four pixels, with different head pitch and expression. Prioritize these in the next comparison.

Use a new folder per check. The [prior capture instructions](crown-margin.md) also apply to this pass. Run `age Laptop crown`, `age Medium crown`, both presets with `nape` and `forelock`, `residents Laptop shade check-socket`, `residents Medium check-lid check-rest`, `residents Medium side check-temple check-jaw`, `residents Laptop pan`, `residents Medium turn`, both presets with `residents` and `trim`, and the five `gaze Medium` views. Enlargements use nearest-neighbour sampling.
