# Short hair over the crown

[Matched turn at 0.4×](../screenshots/realism/short-crown.mp4). Left is ad07e42. Follow the upper outline and the highlight above the forehead as seed 11 turns.

The pedestrian in purple in [MOT17-02 at 7.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,8) has a soft, uneven crown. In [MOT17-09 at 0.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=0,1), the short cut at left has more volume over the forehead than at the temple. The clips inform the silhouette only. Millimetre ranges are design choices.

The angular hair relief faded to zero before reaching the top. Near short cuts now carry a broad sweep and smaller tufts over the existing vertices. Using scalp coordinates keeps the surface continuous at the shared cap. This is computed during mesh construction.

| Seed | Last ring height range before | After |
|---|---:|---:|
| 11 | 0.04 mm | 5.10 mm |
| 29 | 0.03 mm | 5.98 mm |
| 442 | 0.04 mm | 6.64 mm |

Across 18 raw 800×450 views the median upward displacement per view was 3–6 pixels. For each column from x 260 through 569, compare the first grayscale value below 95 in the top 144 rows where both views have a hit. The front edge still has a regular notch pattern and the short hair remains rigid during the turn. [Linux measurements](../../BENCHMARKS.md#short-crown--2026-12-25).
