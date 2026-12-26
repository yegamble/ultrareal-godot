# Domestic curtains · 2026-12-23

![Original and revised front, oblique and bay window views](../screenshots/neighbourhood/drapes.png)

Original at left, revised at right. The [existing Hampden 01:30 and Dilworth 13:50 video observations](neighbourhood-realism.md#reference-observations) show individual window fittings and porch decoration on similar homes. Our front and bay windows had different colours but the same ruler-straight folds. The tie placement is a design choice. Neither reference resolves fabric measurements.

The domestic shader now pulls pleats along with the inner hems and varies the tie heights. The first pass opened the gap to 133 pixels near the middle and looked unsupported. Reducing the pull and adding ties kept more fabric visible. These remain projected panels 12 cm behind the pane. The bay return still looks flat and the view through the central opening is dark.

## Pixel check

Same [entrance setup](entrances.md#capture-conditions), building index 1, three frames per view. Second camera offset 2.80 m along X. The front gap measured 66, 65, 65 pixels before and 76, 106, 94 after from top to bottom. The following check uses the dark opening as a proxy in this lighting. The full rental and shop controls also matched their original RGB pixels exactly.

```python
from PIL import Image
im = Image.open("docs/screenshots/neighbourhood/drapes.png")
def gap(offset, row):
    return sum(sum(im.getpixel((offset + x, row))) < 225 for x in range(60, 260))
before, after = [[gap(x, y) for y in (80, 192, 233)] for x in (0, 332)]
assert max(before) - min(before) <= 2
assert after[1] - after[0] > 20 and after[1] - after[2] > 6
```
