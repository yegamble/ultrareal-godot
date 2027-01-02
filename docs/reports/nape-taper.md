# The nape and temples at five metres

![Front, three quarters, profile and rear three quarters. Original above, revised below.](../screenshots/realism/nape-taper-street-zoom.png)

[Native size](../screenshots/realism/nape-taper-street.png) · [Both render orders](../screenshots/realism/nape-taper-order-zoom.png). The baseline is ae91b4f. Enlargements use nearest neighbours.

## Where the neck meets the collar

In [MOT17-09 at 16.4–16.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,16.9), the back of the neck widens towards a raised blue shirt collar. About 7 pixels separate the hair and shirt on a 41–48 pixel head. The game showed 22–23 pixels on a 66 pixel head, with a straight edge most of the way down. [MOT17-02 at 10.7 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.7,11) and [MOT17-13 at 19.5–19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.65) also show fabric rising at the back. Garments, posture and head size differ. The aim was to remove the straight edge and sharp corner.

[Five-metre profile pans](../screenshots/realism/nape-taper-nape-zoom.png) · [Native size](../screenshots/realism/nape-taper-nape.png). Each pair starts with the original. Laptop above Medium, frames 0, 4 and 8. Use the [five-metre fixture](short-crown-profile.md#reproduction) with `age Laptop nape` and `age Medium nape`. The lower neck now flares by up to about 7 mm on this resident. The curve meets the old surface at the hairline. A geometry check samples the centre and flanks on ten residents.

To measure the taper, follow the halfway point of red minus blue between the background and skin. On each of 13 rows interpolate across 17 pixels centred at x = 783 minus the pan index, starting at y = 483. Subtract the median x of the bottom three rows from the top three. For the [street replay](short-dark-locks.md#street-replay-and-limitations), use x = 37 and y = 71 within the 112×113 crop at (744,412). Replay the same walking glance at tick 122, switching only the mesh for 16 draws per block and measuring the last six.

| Median taper | Original | Revised |
| --- | ---: | ---: |
| Laptop pan, 9 frames | 0.24 px | 0.83 px |
| Medium pan, 9 frames | 0.08 px | 0.47 px |
| Laptop street, separate launches | 0.02 px | 0.63 px |
| Laptop street, first pair in one launch | 0.02 px | 0.27 px |
| Laptop street, reversed pair | 0.37 px | 0.44 px |

The old mesh retained much of the new outline when switched back. Both comparisons favour the curve but the magnitude depends on render history.

[Rear three-quarter pan on Medium](../screenshots/realism/nape-taper-hood-zoom.png). Rows show the original, the new curve alone, a rejected raised hood and the final raised binding. Moving the outer hood made a ledge and moved the profile seam by only 0.01 px. The binding now follows the back of the neck, leaving the front zipper alone. Using the first crossing at 55% of the exposed neck's green channel over five adjacent columns, the rear seam rose 1.69 px in Medium profile and 1.53 px in Laptop profile. Viewed from behind at an angle it rose 1.99 px on Medium and 2.02 px on Laptop. The side samples in profile stayed within 0.01 px. The neckline test checks that the fabric coordinate keeps increasing even at the deepest cut. On the child control that change in coordinates need not move the visible seam.

## Temple coverage

[Dark short hair at three quarters](../screenshots/realism/nape-taper-temple-zoom.png) · [Native size](../screenshots/realism/nape-taper-temple.png). Original and revised on Laptop, then on Medium. In [two street clips](short-dark-locks.md#street-replay-and-limitations) the middle half of the transition from hair to skin spanned 1.37–1.85 px. Compression and motion blur can widen the transition. We used this observation to check the abrupt edge in the game.

[Medium trials](../screenshots/realism/nape-taper-compare-anglemed-zoom.png). From the top, the original, then 20%, 45%, 68% and the final dark-only treatment. Use `age Medium oblique check-dark` and measure the slope-corrected width in three 16×5 strips at x = 784 minus the pan index, y = 454, 457 and 460. The lightest treatment barely moved the bottom strip and the strongest blurred it to 2.30 px. The first 45% trial also affected paler hair and failed a silver temple check. Keep the existing silver pattern and let darker roots reveal up to 45% of its coverage, rising from age 30 to 65.

Across nine one-pixel steps the median widths of the three strips went from 0.64, 0.88 and 1.13 px to 1.38, 1.51 and 1.77 px on Medium. On Laptop they went from 0.86, 1.01 and 1.08 px to 1.45, 1.65 and 1.69 px.

[Fixed three-quarter street camera](../screenshots/realism/nape-taper-same-zoom.png). The four columns are original, revised, revised, original. With no initial profile view the width at (40,42) was 0.86, 0.88, 0.84 and 0.77 px. The change is small compared with the order effect. Over eight rows starting at (39,41), estimate endpoints from the first and last three pixels of each 18-pixel row. Around the halfway crossing, the steepest step as a fraction of the full transition fell from 55% to 52% and from 57% to 53% in reverse order. Take medians across rows and then draws.

[After 64 profile draws](../screenshots/realism/nape-taper-match-zoom.png), the widths were 0.80, 0.72, 0.79 and 0.78 px. The steepest step was 55%, 58%, 55% and 58% in the same order. The street result changes direction between pairs. The improvement in the controlled pan does not reliably carry through to this view.

## Camera cuts and remaining issues

[Profile first, then profile after a cut](../screenshots/realism/nape-taper-cuts-zoom.png). Each pair is the original followed by the revision in separate launches, sampled at draws 10, 13 and 15 counting from zero. Both meshes were clear in the first view. After switching from three quarters, both showed bright points at the back of the head. In the [previous profile masks](cheek-colour.md#white-flecks-after-a-camera-cut), the original had two per draw, up to 86 luma levels over the local median. The revision had one per draw, up to 122 levels brighter. The masks miss other visible points near the ear. The effect predates this mesh. These captures do not isolate the cause or show that the new version is better on cuts.

[Direct light, shade and side light](../screenshots/realism/nape-taper-controls-zoom.png) · [Walking turn](../screenshots/realism/nape-taper-turn-zoom.png) · [Glance over two seconds](../screenshots/realism/nape-taper-mature-zoom.png) · [Gaze and blink controls](../screenshots/realism/nape-taper-gaze-zoom.png) · [Linux measurements](../../BENCHMARKS.md#nape-and-temples--2026-12-28). Independent review still found an angular sideburn, repeated glossy locks and a straight upper nape. The eyes lose definition in motion. Several people share a conspicuously similar skull outline. The five-metre character goal remains open.
