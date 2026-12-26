# Window daylight · 2026-12-23

![Street pair followed by near pair, original above revised](../screenshots/neighbourhood/window-daylight.png)

The [Hampden and Dilworth video notes](neighbourhood-realism.md#reference-observations) describe different window fittings and porch details, diffuse light in Baltimore and stronger sun and canopy shade in Charlotte. The MOT17 street samples [02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=2) and [09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=2) also show recessed storefronts containing both shaded surfaces and bright glass. These are qualitative comparisons. The footage supplies no curtain measurements.

At 5e176e3 the two windows right of the door looked nearly identical. The rental roller shade was as bright at the jamb as in its center. Daylight reaching the fabric now depends on how much of the opening it sees from 12 cm behind the glass. A stable per-pane factor varies domestic lining brightness. This approximates diffuse light, leaving direct sun, individual mullion shadows and nearby trees unresolved.

## Pixel regression

Same [entrance fixture](entrances.md#capture-conditions), suburb 7 index 1. Wide camera at (7, 2, 18) m aimed at (0, 2.85, 1). Near crops show bay, front drapes and rental shade. Each pair is original above revised. Mean RGB codes from the 8-bit captures are display values. The two domestic fabric strips changed from 103 and 102 to 100 and 72. The rental edge and center changed from 127 and 125 to 100 and 123. Full shop and zero-daylight control frames were pixel identical. The latter tests the daylight uniform with fixed outdoor lighting.

Run from the repository root with Pillow.

```python
from PIL import Image, ImageStat
im = Image.open("docs/screenshots/neighbourhood/window-daylight.png").convert("RGB")
def mean(x, y, w, h):
    return sum(ImageStat.Stat(im.crop((x, y, x+w, y+h))).mean) / 3

def check_pair(wide, near):
    assert mean(572, wide+128, 16, 44) - mean(746, wide+128, 16, 44) > 15
    assert mean(701, near+65, 20, 85) - mean(665, near+65, 7, 85) > 15
    assert abs(mean(447, near+95, 40, 110) - mean(447, 563, 40, 110)) < 1

check_pair(234, 744)
```
