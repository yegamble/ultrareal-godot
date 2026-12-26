# Free arms while waiting

[Eight-second comparison](../screenshots/realism/waiting-arms.mp4) with 25330be on the left and the revised pose on the right. Same [camera, seeds and timing](idle-stance.md), reusing the previous pass's revised images as the baseline.

In [MOT17-02, 12.53–13.47 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.53,13.47), the purple jacket's free elbow opens and returns while the other arm carries a bag. In [MOT17-09, 1.4–2.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.4,2.8), the pedestrian in green keeps one hand up at the shoulder strap as the other arm moves lower. These illustrate independent arm use during different activities. Neither gives a 3D target for a waiting pedestrian.

Previously both wrists on the red jacket moved less than 0.1 mm in depth relative to the chest despite the shift in stance. One elbow now opens away from the hip and bends as weight settles. The change is easiest to see around 4.25 seconds on the red jacket and 0.5 seconds on the blue. Wrist travel in the chest frame over eight seconds at 60 Hz follows.

| Seed | Free wrist before → after | Opposite wrist before → after |
|---|---|---|
| 803, satchel | 0.0 → 78.7 mm | 1.0 → 1.0 mm |
| 442, backpack | 0.0 → 68.3 mm | 0.0 → 0.0 mm |

The satchel-side wrist stayed at least 48.2 mm outside the estimated bag edge. This checks a joint against an envelope. Finger and sleeve clearance still need surface measurements. Repeating the same arm response on every shift remains a cue on long waits. [Performance results](../../BENCHMARKS.md#free-arms--2026-12-24).
