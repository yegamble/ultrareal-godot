# Temples and pupils at five metres

This follow-up to [Resident portraits](resident-portraits.md) covers the existing Five-metre variation check for Tier 2 Characters. Within the three-hour budget, matching views and keeping all 128 walkers took priority over adding new cuts.

## Street comparison

In [MOT17-09 at 14.9–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9) a lock crosses the top of the ear and the eye narrows toward both corners. In [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) the shaded face has a continuous eye shadow. The footage provides qualitative references. Exact camera distance and exposure are unknown.

Each pair shows f772c54 above 55855da. The crops enlarge native pixels threefold. [See all four pairs at output size](../screenshots/realism/temples-native.png).

![Laptop and Medium in daylight](../screenshots/realism/temples.png)
![Laptop in shade and Medium in side light](../screenshots/realism/temples-light.png)

The man in blue on the right had a black hook over his ear. The short hairs now let skin show through and ear width and lean vary with the resident. In his 11×6 pixel window at (1256,299) the number of pixels below luma 80 fell from 17 to 5. The sideburns of other cuts vary in length and curve toward the cheek.

An independent review caught flicker missed by the crown test. Limiting the bend to the lower two rings brought the largest single-frame change across six tracked temple patches from 82 in the rejected trial to 31 levels, versus 35 on main. Motion-compensated luma RMSE was 2.004 before and 2.003 after. The 99th percentile absolute change stayed at 7. The blonde temple still varies more than before.

The iris and pupil now use the lid's filter width. To check the dark dot in shade, take an 11×5 window around each eye at (792,298) and (807,298). Measure the peak drop below nearby skin down each column. Divide the average of the outer three columns on each side by the central three. The two ratios rose from 43/45% to 46/48%. Six frames of one MOT17-09 walker measured 55–79%. The exposed ear on the red knit still looks too isolated in profile, and shaded pupils remain too round.

![Laptop through 0.4 seconds of walking](../screenshots/realism/temples-stride.png)

Use the [same capture commands](resident-portraits.md#reproduce), with the revised pan measurement on both sets of models. [Linux measurements](../../BENCHMARKS.md#five-metre-variation--2026-12-26) include crowd template construction and frame costs.
