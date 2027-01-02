# Short grey hair and eyebrows at five metres

![Street replay at five metres from the front, at an angle and in profile](../screenshots/realism/crowd-fringe-street.png)

In the upper right profile a series of dark points runs behind the ear. In [MOT17-09 at frame 491](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.36,17.5), a similarly sized head in profile spans about 53 pixels. The cropped hair darkens gradually towards the nape. The grey heads crossing earlier in that clip have short, uneven tufts. In [MOT17-02 in shade](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.8,17.6), the curls break up the edge and the brow sometimes merges with the eye. The haircuts, light and compression differ. These comparisons cannot establish an exact target for shading.

The top row shows 37f1ae3 and the bottom row shows the revision. Both use Laptop in suburb 7 at 17:15 in clear weather. The camera and the 61-year-old resident replay the same speaking pose at tick 49. The local active count varied from 34 to 35 before replay. Both shots drew one detailed figure and 19 shared figures.

## Keeping the short fibres visible

![Matching diffuse and side-lit profiles, original, first trial and revision](../screenshots/realism/crowd-fringe-compare.png)

The first pair of columns uses Laptop, the second Medium. Each pair shows the speaking pose under diffuse light and a walking pose in side light. The rows show the original, the first trial and the revision. Packing finer locks into the same area made the stripes disappear. It also smoothed out the short hair in side light. The revision bends the short tufts back over a shorter distance and varies the amount of skin showing behind the ear. Extending the fade all the way to the nape exposed too much skin on three heads. The centre keeps its original coverage.

To measure the stripes, take seven 16-pixel rows behind the ear. For each row sum the absolute differences between successive luma samples, then subtract the absolute difference between the two ends. A smooth gradient contributes zero. Take the median over the seven rows. The MOT17-09 profile gave 4 levels at (81,129) in the cropped frame. The in-game street profile at (806,451) went from 66 to 42. A dip at least eight luma levels below the samples two pixels to either side appeared in all seven rows before and three after.

| Five-metre check | Original | First trial | Revision |
|---|---:|---:|---:|
| Laptop, excess luma | 62 | 14 | 40 |
| Medium, excess luma | 72 | 22 | 40 |
| Laptop, local variation under side light | 4.5% | 0.8% | 2.9% |
| Medium, local variation under side light | 5.5% | 0.9% | 3.4% |

Run `res://devtools/people_five_metres.gd` at fixed 60 Hz with the automatic render loop disabled. Use `-- <output> age Laptop receding` and `-- <output> age Laptop side check-age`, then repeat on Medium. The new test rejects repeated grooves. The existing side check requires 2.5–11% local variation and follows the ear through a nine-frame pan.

## Light between the brow and the upper lid

![Two residents, frames 0, 4 and 8 of the one-pixel pan](../screenshots/realism/crowd-fringe-faces.png)

Use `age Laptop bridge` and `age Medium bridge`. The first two rows show Laptop before and after. Medium follows in the same order. Each half shows frames 0, 4 and 8. The shorter inner shadow leaves some lit skin below the brow. Compare the darkest pair of brow rows to the strip two rows above the eye, relative to the forehead. Across 18 inner ends per preset the median separation rose from 6.7% to 11.6% on Laptop and 7.3% to 12.7% on Medium. The dark brow on the right softened from 33% to 27% contrast against the forehead on Laptop and 35% to 29% on Medium.

![Five game residents in sun and shade at different angles](../screenshots/realism/crowd-fringe-views.png)

![Three phases of a turn, before and after](../screenshots/realism/crowd-fringe-turn.png)

These native crops use five residents aged 35–77. Each pair of rows shows the original and revision in matching light. The first pair uses morning sun on Medium, followed by shade and two sunlit profiles on Laptop. The turn replays 0.2 seconds in Laptop side light with the three original frames above the three revised ones. Each camera uses a 42° vertical field of view at 1600 × 900 and a five-metre distance to the eye anchor.

The independent review still found the exposed crown uniformly coloured and the neckline too triangular. The brows separate more clearly but the faces remain visibly synthetic. [Linux performance and population](../../BENCHMARKS.md#short-grey-hair--2026-12-29). Tier 2 Characters stays open.
