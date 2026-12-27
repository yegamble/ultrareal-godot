# A receding fringe and a profile eye at five metres

**Tier 2 Characters stays open.** All images are Godot captures. Compare against fab1044. In the controlled pans each group of four rows shows Laptop before and after, then Medium before and after. The camera moves one output pixel per step. Pictures show positions 0, 4 and 8 at twice native size. Measurements use all nine frames at 1600×900.

## Forehead

In [MOT17-02 around 13 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.3) and [MOT17-09 around 14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.2) separate wisps soften the edge. Our deepest point sat four columns away from the middle. The old three-column average missed it. Short thinning cuts now lift the heavier side and taper the clumps before their tips. The crown anchors stay put.

![Front pans](../screenshots/realism/fringe-and-profile-front-zoom.png)

Measure the lowest point within nine pixels of centre against the two three-column flanks at ±9. Median depth fell from 6.00 to 4.92 px on Laptop and from 5.96 to 4.92 on Medium. The old centre measure actually rose from 3.92 to 4.29 and 4.17 to 4.33. The leading tip still switches between two strands. Peak depth change increased from 0.08 to 0.33 px on Laptop and stayed at 0.29 on Medium. The largest aligned 3×3 mean luma step rose from 2.39 to 3.12 and 3.87 to 3.91 levels respectively. The remaining fringe looks too solid.

## Silver hair

Light breaks across the hair above the ear in [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.4) and [MOT17-02 around 10.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10,10.6). For a rough comparison, subtract the mean gradient inside a 105-pixel diagonal region. Divide the gap between the two covariance eigenvalues by their sum. Parallel lines approach 1. Seven nearby video samples range from 0.267 to 0.735, median 0.386. Angles, cuts, scale, exposure, blur and compression differ. This is a diagnostic for striping.

![Three-quarter pans](../screenshots/realism/fringe-and-profile-temple-zoom.png)

Shortening the highlights created a bright hook during the Laptop pan. Moving their phase along the existing fibres reduced its peak aligned 3×3 luma change from 2.93 to 1.66 levels. Main was 1.06. Medium went from 1.05 to 1.10. The new checks require directional coherence below 0.78 and RMS gradient at least 8 so smearing everything fails too.

| Controlled temple | Coherence | RMS gradient | Groove below flanks |
|---|---|---|---|
| Laptop | 0.819 → 0.672 | 9.71 → 8.87 | 6.5% → 5.3% |
| Medium | 0.826 → 0.735 | 10.26 → 9.23 | 6.9% → 6.2% |

## Eye in profile

Thickening the lash mostly darkened the pupil. Instead the angled fold continues toward the temple on mature faces and lifts with the cheek. The horizontal RMS radius of the near eye at half shadow depth rose from 0.62 to 0.69 px on Laptop and 0.55 to 0.73 on Medium. The ratio of width to height rose from 1.12 to 1.37 and 1.10 to 1.41. The sunlit MOT17-09 profile gives 1.07 px and 1.64. Two shaded MOT17-02 samples give 1.44 px and 1.42. A cost of the wider fold is weaker pupil contrast within the eye, from 36.2% to 31.1% and 37.2% to 28.6%. Both remain above the new 20% floor.

![Profile pans](../screenshots/realism/fringe-and-profile-profile-zoom.png)

## Paused street replay

On Laptop, pause suburb:7 at the café with the same pose, camera, one detailed rig and 19 other visible residents. Hold the camera five metres from the eye-height pivot. Swap the previous and revised mesh and material in that scene. Keep the last six of 16 draws per block. The camera angles in radians are 0, −0.70, −1.50 and −2.27 relative to the glance.

![Front to rear, previous above revised](../screenshots/realism/fringe-and-profile-native-zoom.png)
![At native size, original left](../screenshots/realism/fringe-and-profile-street.png)

Repeat the oblique pair in reverse order. The table and image follow capture order. At this angle the two flank strips start at x = 798 and 812 on the full image. The temple patch is centred at (788,451).

| Version | Median lowest lock depth | Temple coherence |
|---|---:|---:|
| Previous | 5.29 px | 0.795 |
| Revised | 4.38 px | 0.831 |
| Revised again | 3.77 px | 0.837 |
| Previous again | 4.23 px | 0.881 |

![Draws 10, 13 and 15 of the four blocks](../screenshots/realism/fringe-and-profile-order-zoom.png)

The fringe is shallower in both orders. **Street striping is inconclusive.** Moving the patch up to two pixels gives a mean difference of about −0.006, against 0.082 between unchanged original blocks. Independent review still sees regular tracks and a flat cheek between the ear and eye. The top of the head also stays within one pixel of the apex for 21 pixels in profile and 20 from behind on both presets. The silver profile at 6.5 s spans 12 pixels. Different skulls and haircuts make that a cue for the next silhouette check.

## Other residents

Pairs show before then after. Check five residents in frontal light, shade and side light, then five short cuts under the two presets. The moving turn uses successive six-tick intervals. The last pair checks left, centre and right gaze and two closed lids. During the turn the weakest recorded iris contrast was 12.9%. Upscaling still softens the eyes and long hair reads as solid.

![Lighting and five residents](../screenshots/realism/fringe-and-profile-controls-zoom.png)
![Other short cuts](../screenshots/realism/fringe-and-profile-trim-zoom.png)
![Turn](../screenshots/realism/fringe-and-profile-turn-zoom.png)
![Gaze](../screenshots/realism/fringe-and-profile-gaze-zoom.png)

Run `res://devtools/people_five_metres.gd` with the project's regular unattended capture settings, output directory, `age`, preset and one of `forelock`, `oblique`, `nape` or `crown`. See [Linux measurements](../../BENCHMARKS.md#receding-fringe-and-profile-eye--2026-12-27). No reference images are included.
