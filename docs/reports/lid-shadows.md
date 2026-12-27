# Eye shadows and loose hair at five metres

In the [last comparison](temple-contact.md), the shaded eyes read as dark dots. Brightening the entire eye risked losing the direction of a glance. This Tier 2 Characters pass prioritised the existing Five-metre variation check and full crowd over new haircuts within the three-hour budget.

## The shape of the eye in shade

The woman in a blue top in [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) has a broad shadow tapering into her eye socket. On a walker crossing [MOT17-09 at 14.4–15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4), both ends of the eye stay visible at different angles. These clips give examples at a similar pixel scale. They cannot establish the exact lighting or distance.

Each pair shows 5efbd2b above 5973222. Compare [native crops](../screenshots/realism/lid-shadows-native.png) before inspecting the 3× enlargements.

![Laptop shade and daylight](../screenshots/realism/lid-shadows.png)
![Medium front, profile and three-quarter views](../screenshots/realism/lid-shadows-medium.png)

For each eye, take the mean cheek luma across seven pixels four and five rows below its centre. Subtract the darkest pixel in each column of an 11×5 window from the cheek value and clamp at zero. Compare the mean drop across the outer three columns on either side with the central three. Also track the central drop relative to the cheek, so a fading pupil cannot pass as a better taper.

The six shaded eyes across five residents had a median outer/central ratio of 42.4%. Shading the upper lid alone gave 44.9%, then extending the shadow along the lash gave 47.6%. Tapering the shadow around the corners and blending a little reflected skin colour into the eye gave **51.3%**. All six ratios increased. Median central contrast moved from 69.6% to 68.3%. The street examples measured 73.6% in the plaza and 54.5–78.8% on the crossing walker.

An independent review found that the glances still read correctly but the lit irises look softer. The bearded resident’s eye on the right of the image lost some separation between pupil and corners over the nine pan images. Its median difference divided by cheek luma fell from 9.5% to 6.9%. The eyes remain round in shade and the skin too smooth.

## Loose lock

![Five samples from a 0.4 s turn](../screenshots/realism/lid-shadows-turn.png)

In MOT17-09 at 14.4, 14.9 and 15.0 s a loose lock against clothing fades towards the end. Its contrast over the last five sampled rows was 30–37%. The render shows hair against a neck, so this is a qualitative comparison. The profile lock previously stayed dark and thick all the way to the tip. The lower four rings now taper in depth. The attachment, tucked side, motion weights and face clearance are unchanged.

In ten neck rows the median width fell from 2.78 to 2.00 pixels in profile and 2.54 to 2.01 six frames later. The final five rows lost contrast, 73% to 59% and 60% to 34%. The lock remained continuous in both windows. The profile still ends abruptly. The ear join retained its 14.75% drop.

## Speech at close range

![Side view of five mouth poses](../screenshots/realism/lid-shadows-speech.png)

On the walker in a green coat at [4.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.6), the mouth opening reads as a dark gap. In the [shaded plaza at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3) it appears as a narrow line. The existing [profile check](mouth-stability.md) caught a washed-out opening on main. The shader now shades the corners as the lips part, using the existing masks. At rest this change has no effect.

The separate [beard replay](beard-speech.md) on main saved an empty first frame with an added fixed 60 Hz clock. The tool now submits the rig on tick 16 before the same 18 measured ticks. Both timing modes retain every sample and the original thresholds. The standard replay counted 8 dark lip samples on main, 1 with only the early draw and **117 with the revised shading**, against a minimum of 90. The peak one-pixel dip rose from 25.87 to 27.27 levels. At fixed 60 Hz it reached 29.97, very close to the limit of 30. Both beard replays showed zero exposed pixels and at least eight lit incisor columns.

## Reproduce

Follow [the portrait procedure](resident-portraits.md#reproduce) with the same script on each build. Use `residents Laptop shade`, `residents Laptop pan`, `walk Medium` and `walk Medium turn`. The script prints the six eye positions and ratios. For the 960×540 footage check (526,228) in the plaza. For MOT17-09 sample (343,145), (288,138), (232,127), (202,128), (136,111), (100,106) at 14.4, 14.7, 14.9, 15.0, 15.2 and 15.3 s.

For lock width start at (581,352) in profile and (574,350) after six frames. On each row locate the darkest pixel within two columns. Interpolate to half recovery toward the brightest sample within four pixels on each side. Compute contrast against the darker of these two flanks. For the speech plate use ticks 20, 28, 34, 40 and 50 in the standard motion replay. See [Linux measurements](../../BENCHMARKS.md#five-metre-variation--2026-12-26).
