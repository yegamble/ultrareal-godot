# The crown during a turn

At five metres, the curls kept a straight top edge as the pedestrian in red turned. Side curls rose almost level with the centre of the head. In [MOT17-09 at 4.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4) and [MOT17-02 at 15.0 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.0), the outline descends at the sides, more on one side than the other. Different haircuts, unknown camera distances and only two examples limit the comparison.

![Five metres at ticks 0, 6, 12, 18 and 24, 0ce7f76 above 0c7f89b](../screenshots/realism/crown-silhouette-turn.png)

## Silhouette

Taper the raised curls before they reach the top and leave the gaps between them. An initial symmetric taper rounded every cut in much the same way. Keeping more height opposite the part increased the difference between the two sides at tick 18 from 0.3 to 1.3 pixels. The street samples differ by 1.2 and 1.5 pixels. Across five heads, the highest outer curl now sits 7.3–9.3 mm below the apex, previously −0.4 to 3.6 mm, normalized to a 230 mm head and sampled at 48–66 mm radius.

| Group | Centre rise before | After | Near-level width before | After |
| --- | ---: | ---: | ---: | ---: |
| First four Medium heads | 1.5–3.0% | 4.6–5.9% | 40–55% | 29–33% |
| Turning walker, ticks 6–24 | 0–1.0% | 3.4–4.4% | 61–64% | 29–38% |
| Street examples | 6.0 and 7.6% | — | 33 and 31% | — |

Both measures are fractions of hair width. Trace the first sustained crossing of luma 100 for two rows, interpolating the edge. Compare the median height at the centre with the mean of the two quarter points, each measured over 10% of the width. Count columns in the inner 68% within 2.5% of width of the apex, using a three-column median for the apex. Silver hair is excluded from the dark-on-light game measurements.

The real samples use x582–624 at 960×540, light-on-dark at 74, and x474–509 at 820×461, dark-on-light at 75. Varying each threshold by ten levels kept the measured rises within 5.7–6.1% and 7.2–7.9%. Independent review rejected a third sample at 6.5 s where the trace followed an internal lock.

![Medium front then side light, previous above new in each pair](../screenshots/realism/crown-silhouette-medium.png)

## Mouth position

The mouth seam always crossed the same row. On a fixed skull across 16 identities the corresponding mesh row now sits 42.46–47.65 mm above the chin instead of 45.08 mm. The lips follow one third of the nose displacement with independent variation. The beard moves with the mouth. Teeth remain visible through the spread vowel.

[02 at 11.8–12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.8) and [09 at 14.9–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9) put nose-to-mouth spacing at 40–45% of eye-to-mouth spacing. Using five-column luma minima at each landmark, the Medium group changed from 36–42% to 35–42%. Some mouths still sit high. The improvement is individual variation. Resting expressions still look similar.

Moving the hollow separately from the lips caused sharp bends. An offline check of 384 centre profiles (male, female and elder, seeds 1–128) compared the two height blends with the final mouth offsets. Moving them together reduced lower-lip turns over 46° from 19 to zero and chin turns over 35° from two to zero. The tests locate anatomical rows using their rest coordinates and measure actual displaced vertices. The same curvature and clearance limits apply.

![Speech comparison on the bearded face](../screenshots/realism/crown-silhouette-speech.png)

## Captures

Use the [five-metre procedure](eye-lighting.md#reproduce) on 0ce7f76 and 0c7f89b. The eye widths through the glance stayed at 3, 3, 3 and 5 pixels. [Laptop daylight and shade](../screenshots/realism/crown-silhouette-laptop.png) and [native crops](../screenshots/realism/crown-silhouette-native.png) show the same two groups. The separate Laptop street pair uses the same resident, one near rig and 21 visible crowd members. Position differed by 0.17 m between pauses. Use the fixed cast for scoring.

![Five-metre street context, previous left and revised right](../screenshots/realism/crown-silhouette-street.png)

[Linux measurements](../../BENCHMARKS.md#five-metre-variation--2026-12-26). Shaded sockets, smooth hair masses and angular ear rims still stand out. Tier 2 Characters remains open.
