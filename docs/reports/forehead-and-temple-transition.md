# A softer edge to short, thinning hair

![Paused suburb street at five metres, earlier cut above and revision below](../screenshots/realism/forehead-and-temple-transition-street-zoom.png)

In [MOT17-09, 5.8–6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.8,6.5), the part and a shorter grey cut break into the forehead at different angles. In [MOT17-02, 13.0–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2), the darker hairline arcs upwards in shade. The game retained a pointed, solid tuft in the centre even where the hair had thinned.

![Front, three-quarter and profile. Original then revision on Laptop, repeated on Medium](../screenshots/realism/forehead-and-temple-transition-combined-zoom.png)

The [trial columns](../screenshots/realism/forehead-and-temple-transition-trials-zoom.png) show the original, a lower corner at the temple, raised roots, a stronger fade and the chosen version. The temple change reduced the point above the neighbouring locks from 4.75 to 2.19 mm on a 23 cm head. It barely changed the front view. Raising the roots erased too much of this person's peak and the strong fade exceeded the existing scalp limit. Keeping the temple change and tapering colour through five rows of the centre lock kept the sweep. Both new regression checks fail on 7d6ddb2 and all 43 hair checks pass here.

## At five metres

Use the [age cast pan](short-crown-profile.md#reproduction) with forelock, oblique and nape views. Below, each link shows frames 0, 4 and 8 in the same row order as above.

| Median across nine positions | Laptop, old → new | Medium, old → new |
| --- | ---: | ---: |
| [Front](../screenshots/realism/forehead-and-temple-transition-front-zoom.png), centre dip | 2.10 → 0.86 px | 1.93 → 1.13 px |
| [Oblique](../screenshots/realism/forehead-and-temple-transition-face-zoom.png), centre dip | 2.35 → 1.45 px | 2.54 → 1.52 px |
| Existing wider forelock depth test | 3.75 → 2.62 px | 4.00 → 2.75 px |

Measure down from the mean of the edges six pixels either side. Centre on (803 − frame, 452) or (814 − frame, 452). Average red minus blue over three adjacent columns. Interpolate the first crossing sustained for two rows halfway between local hair and skin medians. For those medians use ±6 columns and rows −11 to −8 and +4 to +9. The silver part in 09 measured +1.39 and +0.77 px at (336,96) and (202,90). The shorter cut measured −0.43 and −1.51 at (34,111) and (179,123). For 02 use luma and rows −4 to −2 and +4 to +6 at (527,219) and (529,219), giving −1.01 and −1.49. These cuts, exposures and projected sizes differ. The sample illustrates variation.

[Profile](../screenshots/realism/forehead-and-temple-transition-profile-zoom.png) still shows mottling above the ear. In the oblique pan a faint pale band persists at magnification. Across the 17×11 patch starting at (806 − frame, 447), the largest single-pixel change in red minus blue grew from 16 to 26 on Laptop and 25 to 35 on Medium. Over 3×3 pixels the peaks were 3.56 and 4.44, with peak luma changes of 2.81 and 3.05. Independent review found no obvious flash at native size.

## Street check

[Front, oblique and profile in both orders](../screenshots/realism/forehead-and-temple-transition-order-zoom.png). On Laptop, pause the suburb at 17.25 h, clear weather. Give the 61-year-old walker the short cut and apply walking tick 122 at a fixed position. Hold the pose and camera five metres apart. Draw the original, revised, revised and original meshes for 16 draws each, measuring the final six of each block.

The median dip at (803,448) went from 2.09 to 1.26 px in the first pair and 1.40 to 1.00 in the reverse pair. At (812,448) the oblique change was smaller, from 2.61 to 2.53 and 2.65 to 2.30. It reverses at a 60% colour threshold. The angled view still has a dark triangle below the brighter locks. Over the final six draws, changes in the revised 3×3 means stayed within 0.65 luma levels in both views.

[Five residents in daylight, shade and side light](../screenshots/realism/forehead-and-temple-transition-controls-zoom.png) and [the turn](../screenshots/realism/forehead-and-temple-transition-turn-zoom.png) check other people. The flat right-hand iris in the front view, smooth cheeks and regular edge of the crown still look synthetic. See [Linux measurements](../../BENCHMARKS.md#forehead-and-temple-transition--2026-12-28).

## Next comparison

[Colour 0 on the same head](../screenshots/realism/forehead-and-temple-transition-dark-zoom.png) exposes a much larger issue in both versions. In a 9×7 crown patch at (802 − frame, 443) in front on Laptop and (798 − frame, 444) oblique on Medium, the mean luma was just 4.6 and 2.0 on a 0–255 scale (median across nine frames). Local standard deviation was 2.1 and 0.8. This extra visual probe changed only the hair colour and recorded the frames before the silver hair checks.

Dark locks in 02 above at (519,218) and (521,218) averaged 23 levels, with standard deviations of 7.3 and 6.8. In [09 at 14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9), (243,106) gave 41 and 7.6. Check for lost highlights in dark hair under varied light, without matching one video's exposure.
