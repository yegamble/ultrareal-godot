# Look references and thresholds

`tools/look_score.sh <species> [record]` (TASKS tier 1 #6) renders one species
alone on a flat lawn under the game's sky and scores its crown at three fixed
views. It writes `build/look/<species>/score.json`, a JPG and a mask PNG per view.

## Setup

Medium preset, 1600x900, FOV 60 (vertical), 11:00 on day 172, cloud cover 0.4,
no wind, variant 0 drawn as the game draws LOD0 trees.

| View | Camera |
|---|---|
| `eye_12m` | 2 m eye height, 12 m from the trunk, aimed at half the tree height |
| `deg35_25m` | 25 m from the crown centre, 35 degrees above it |
| `canopy_up` | 1.7 m high, 1.5 m from the trunk, looking straight up |

The oak is 22 m tall with a 14 m crown radius, so `eye_12m` clips the crown top
(`frame_clipped: true` in the scores). The view is kept as specified.

## Metrics

The tree mask is the difference between two frames with a flat background and fixed
exposure: one with the tree drawn, one with the tree drawn shadows-only. The game's
clouds drift and auto exposure adapts between frames, so those frames cannot be the
mask frames. Colours come from the frame under the game's sky. The crown is the
mask above the projected trunk height. For `canopy_up` it is the whole frame,
trunk included.

- `coverage`: the share of the crown bounding box that is tree. `sky_share` is 1 minus coverage.
- `mean_luma` and `luma_hist`: Rec. 709 luma on the stored sRGB values, in 32 bins.
- `mean_hue_deg`: a saturation-weighted circular mean. `mean_saturation` is a plain mean.
- `iou` and `luma_emd`: compare against a reference frame. They run only when
  `<species>/<view>.png` and `<species>/<view>_mask.png` exist here. In a mask,
  white is the crown. Each frame needs its source and licence beside it in
  `<species>/SOURCES.md`.

## Thresholds

`thresholds.json` holds a band per species, view and metric. `record` writes bands
around the current scores:

- coverage: at least 0.03 below the score
- luma: plus or minus 0.03
- hue: plus or minus 6 degrees
- saturation: plus or minus 0.05
- once references exist, IoU at least 0.02 below the score and EMD at most 0.01 above it

Without references, these bands only catch regressions; they cannot say which way
is better. Tighten them towards the reference once frames and masks are added.
Run-to-run spread on the M2 is up to 0.01 luma and 0.002 coverage.

Exit codes: 0 pass (or no thresholds for the species), 1 a band missed, 2 a frame
was not drawn (contended window: UNVERIFIED) or setup error.
