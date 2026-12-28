# Eyes in light and shade

![Street replay in late afternoon](../screenshots/realism/crowd-eyes-street.png)

**Detailed model, previous crowd, revised crowd**, top to bottom. The [five-metre Laptop replay](crowd-hairline.md) holds the red-haired walker at the same point in a glance. Twenty people remain visible. The face still loses relief across the bridge of the nose and jaw at the change of detail.

![Three-quarter shade on Laptop](../screenshots/realism/crowd-eyes-shade.png)
![Front in sunlight on Medium](../screenshots/realism/crowd-eyes-front.png)
![Profile on Laptop](../screenshots/realism/crowd-eyes-side.png)

In [MOT17-02 around frames 390–396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) and [MOT17-09 at 14.9–15.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.1) a dark centre survives inside softer lids. The eye nearest the camera is less uniformly dark than the crowd oval. In a five-pixel strip divide the darkest eye row by the mean of the fourth and fifth rows below it. Repeat with the strip shifted a pixel either way on both axes and take the median. The four clip samples gave 36–40%. The cameras, people and exposures differ, and the samples are close in time.

In shade the median over five walkers rose from 19% to 30%, versus 27% on the detailed model. The number of pixels below half the cheek level in a 7 × 5 patch fell from 22 to 10. The first attempt at lids darkened the strip to 15%. More reflected light brought it to 33%, but the independent review found pale dots beside both pupils in sun. The final version warms the corners and shades them under the upper lid. Sunlit profile brightness changed from 59% to 61%, compared with 52% in [one street profile](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,6.6). The frontal crowd eyes are still brighter than the detailed ones.

![Two fixed heads at the inspection scale looking left, ahead and right](../screenshots/realism/crowd-eyes-gaze.png)

In each pair the previous shader is above the new one. The head stays fixed. The iris travels under the lid using the same three signed gaze bits. The brow narrows towards the temple.

![Frames two ticks apart from a 60 Hz walk, previous over revised](../screenshots/realism/crowd-eyes-turn.png)
![Older cast at five metres, previous over revised](../screenshots/realism/crowd-eyes-silver.png)


Across 13 ticks the eyes follow the turn without the bright pair of dots from the earlier trial. At 22 metres the full control frame was byte-identical to the previous version. The short replay cannot rule out shimmer at other angles. At the detail change the older walker still loses lip shape and the bridge of the nose. The crowd collar and shoulder also meet at a sharp corner.

[Linux measurements](../../BENCHMARKS.md#crowd-eyes--2026-12-28)
