# Jaw shading during a turn

[Matched replay at 0.4×](../screenshots/realism/jaw-light.mp4). Left is c7f9170. Watch the dark stripe run from the chin toward the ear as seed 11 turns out of profile.

In [MOT17-02 at 11.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.1) the black-bag carrier turns in shade. In [MOT17-09 at 14.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.1,14.8) the pedestrian in grey has brighter overhead light. Both show a gradual change from cheek to neck. The clips inform the shape of the shadow only.

A five-row filter now softens the near mesh normals along the underside of the chin at build time. Baked occlusion fades over the lower jaw on both tiers. Positions, animation weights and shader work are unchanged.

| Seed 11 | Peak normal change before | After |
|---|---:|---:|
| Male | 64.96° | 24.61° |
| Female | 62.48° | 23.66° |
| Child | 44.18° | 26.05° |
| Elder | 66.39° | 24.89° |

The peak adjacent occlusion change fell from 0.180 to 0.055. In the raw 800×450 tick 52 view, the median largest vertical brightness step per column fell from 19 to 10 on an 8-bit grayscale patch at x 385–444, y 276–335. The underside still shows some banding toward the ear. Only one identity was rendered under this light. [Linux timing](../../BENCHMARKS.md#jaw-light--2026-12-25).
