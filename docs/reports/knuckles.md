# Continuous skin at the knuckles

[Walking close-up, original on the left](../screenshots/realism/knuckles.mp4) · [Linux measurements](../../BENCHMARKS.md#knuckles--2026-12-23)

In [MOT17-09 at 5.27–5.69 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69), the fingers fan out over the green jacket. The gaps narrow into the hand and the light continues across the knuckles. In [MOT17-02 at 7–7.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.83), the curled hand on the bag reads as a single compact shape. The second clip is too distant to resolve individual knuckles. Web depths are authored.

The [walker 88 replay](inner-fingers.md) at f30aeef showed four abrupt transverse edges where open finger tubes overlapped the palm cap. Each pair of neighbouring fingers now shares an edge at the web. A mesh traversal from both wrists reached zero finger tips before and eight after. Every directed edge on that surface now has exactly one reverse edge. The thumb remains a separate surface and the wrist join still shows in the close-up.

At tick 90, the average peak brightness step across the four joins fell from 33.57 to 4.21 grayscale levels out of 255. On each original 640×360 PNG, take 7×21 pixel windows centred on (245,110), (274,132), (300,154) and (324,166). Convert to Pillow L, average each row, take the largest absolute change between adjacent rows per window and average those four maxima. This measures the seam in one fixed view only.

At 60 Hz the middle and ring fingertip excursions stayed at 13.92 and 14.47 mm. On carrier 442, sampled thumb and index distances to the strap remained 0.82 and 1.57 mm. These tests cover the walking and backpack examples, leaving extreme curls and other hand sizes to check.
