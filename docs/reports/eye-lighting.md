# Five-metre glances and curls

The open eye almost disappeared when the walker in the red knit turned into the sun. In [MOT17-09, 14.4–15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4,15.3) a dark arch persists through the stride. In [MOT17-02, 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) the eye in shade fades into the socket at both ends. The clips give examples at a similar pixel scale. Range, light and exposure differ.

![Medium profile and turn at ticks 0, 6, 12, 18 and 24, previous above revised](../screenshots/realism/eye-lighting-turn.png)

## What changed

At small projected sizes the upper lashes shade the iris as well as the lid. Spread the reflection over the pixel, and let the lid share the eye's skylight. The nose casts two soft shadows under the wings. Compare 5be34ed above dedd0a5 in each pair.

| Sample | Previous | Revised | Street examples |
| --- | --- | --- | --- |
| Lit eye contrast over four turn frames | 23–28% | 30–39% | 56–70% |
| Continuous dark width in pixels | 0 / 0 / 0 / 1 | 3 / 3 / 3 / 5 | 6–7 |
| Shaded eyes, redhead and centre | 70.5 / 66.2% | 73.0 / 69.4% | 56.8% |
| Tip to nose base contrast on tick 18 | 14.1% | 20.2% | 49–54% |
| Light between nose wings, two front views | 7.4 / 4.7% | 9.2 / 5.8% | — |

Independent review still found shaded eyes too uniformly dark. Raising reflectivity at the corners helped just one shaded face and lost a column of the lit eye at tick 12. A stronger lash made the shaded redhead reach 79.5%. Neither trial was kept.

![Laptop shade then daylight](../screenshots/realism/eye-lighting-laptop.png)

On the silver profile a white stripe crossed the temple. The curls now taper ahead of the ear. Average lift there relative to behind the ear fell from 96–105% to 69–76% over five seeds. Blending normals only along the sides retained crown texture on the redhead (12.0 to 12.1% one-pixel contrast, versus 10.3% when smoothing the whole scalp). The stripe fell from 46.2% to 4.9% local contrast. Different grey cuts in [02 at 7.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7.2) and [09 at 8.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=8.1) gave 3.9% and 3.7%. The angular crown and stiff mouths still give the models away.

![Medium frontal and side light](../screenshots/realism/eye-lighting-medium.png)

[Native crops](../screenshots/realism/eye-lighting-native.png) show Laptop daylight and shade, then Medium front and turn. Below is a separate Laptop check in suburb 7 at 08:15. The camera followed the same walker at five metres with one near rig and 21 crowd walkers visible. Position differed by 0.54 m between pauses, so only the controlled shots above were scored.

![Street pause, previous left and revised right](../screenshots/realism/eye-lighting-street.png)

## Reproduce

Use the [portrait procedure](resident-portraits.md#reproduce) at 1600×900 with the dedd0a5 script on both builds. Capture `residents Laptop pan`, `residents Laptop shade`, `curls Medium` and `curls Medium turn`. The enlargements use nearest neighbours.

- Eye contrast compares the darkest central 3×2 patch with the cheek below. Count contiguous columns at least 30% darker across those rows. Compare 960×540 clips at (233,126) in 09 at 14.9 s and (526,228) in 02 at 12.9 s.
- At (583,322) compare five-pixel row means, brightest of rows −5 through −2 to darkest of −1 through +1. The separate frontal check requires both 2×2 wing patches darker than the central patch.
- For the stripe, start at (1237,293) in the Medium turn start. In each of 19 rows across 26 pixels take the largest positive fractional drop from a four-pixel mean to the brighter flank eight pixels either side, then average. For 02 use (391,215), 20×16 and three-pixel means. For 09 use (520,154), 14×12 and two-pixel means. Each flank is two widths away.

The [blink preview](lid-motion.md#render-check) now isolates the original level head. Seeded roll and neck pitch introduced since calibration shifted the eye nearly six pixels sideways and failed the same three rows on both builds. With the offsets neutral only in the preview, closure spans rows 176.38–177.33, peak isolated contrast 71.6. Removing lower lid lift still fails ticks 127 and 128. Live posture and the original thresholds are unchanged.

[Linux costs and crowd checks](../../BENCHMARKS.md#five-metre-variation--2026-12-26). Tier 2 Characters remains open.
