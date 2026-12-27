# Silver temples and eye corners at five metres

**Tier 2 Characters remains open.** The [previous street review](chin-and-brow.md) found small round eyes and a dark diagonal running from above the ear to the fringe. All pictures below come from Godot. The reference clips have different light, head angles, scale, motion blur and compression.

## Three-quarter view

In [MOT17-09 at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.1) the silver hair changes direction over the ear. The transition into skin has no continuous dark border. In [MOT17-02 at 10.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10,10.6) the light catches a softer, irregular temple. Track the darkest two adjacent columns within ±2 px of the edge. Compare against the darker of the two three-column means at offsets 3–5. The median depression is −8.1% at x = 174 over rows 124–130 in the first sample, +4.2% starting at (859,216) and moving left 0.4 px per row over eight rows in the second. A negative value means the edge is lighter than the darker flank. Independent review also flagged the risk of replacing a groove with a pale stripe.

In the [eye samples](chin-and-brow.md#light-above-the-lash) the upper lash tapers along the eye instead of ending at a pinprick. Measure horizontal RMS radius in a 7×5 patch aligned to the darkest seven-column row. Weight by darkness beyond half the difference from cheek to darkest pixel. The street clips gave 1.45 and 1.53 px. These two walkers show a direction for comparison, with no universal target for eye shape.

![Laptop above Medium. From left, original, first taper, wider taper and revision](../screenshots/realism/temple-and-lash-trials-zoom.png)

| Median of nine aligned positions | Temple Laptop | Temple Medium | Eye Laptop | Eye Medium |
|---|---:|---:|---:|---:|
| cca97c2 | 15.8% | 18.6% | 0.89 px | 0.83 px |
| First taper | 13.5% | 16.4% | 0.97 px | 0.91 px |
| Wider taper | 8.5% | 9.3% | 1.13 px | 1.00 px |
| Revision | 6.5% | 6.9% | 1.27 px | 1.14 px |

Use the [same capture setup](temple-transition.md#street-replay) and run `people_five_metres.gd` with `age Laptop oblique` and `age Medium oblique`. The new pan turns 0.7 rad from the walker's gaze. The temple starts at (798 − frame,453) and moves left 0.6 px per row over nine rows. The near eye starts at (810 − frame,470). The table uses the game’s rounded luma. The next comparison uses unrounded luma and its own coordinates.

![Positions 0, 4 and 8. Before and after on Laptop, then on Medium](../screenshots/realism/temple-and-lash-angle-zoom.png)

## Check against the street

The [paired street replay](temple-transition.md#street-replay) kept one detailed walker and 19 crowd residents throughout. The first comparison was inconclusive. At (793,453), the temple depression went from 14.3 to 14.5%, while the largest adjacent red-minus-blue step fell from 28 to 22 levels. Near-eye spread rose from 0.65 to 0.76 px obliquely. The median over both front eyes and the oblique eye went from 0.79 to 0.76 px. The eyes still read as dots at native scale.

![Four paired views, previous above revised](../screenshots/realism/temple-and-lash-native-zoom.png)
![Native scale, previous left](../screenshots/realism/temple-and-lash-street.png)

To test sensitivity to order, repeat just the oblique view in four blocks in one paused scene. Keep the last 14 draws of 28 in each. The revised blocks bracket two original blocks. All 56 frames kept the same camera, pose and population.

| Block in sequence | Median temple depression | Longest run over 12%, median rows | Eye radius |
|---|---:|---:|---:|
| Revised | 10.2% | 2 | 0.74 px |
| Original | 16.0% | 7 | 0.67 px |
| Original again | 17.6% | 8 | 0.63 px |
| Revised again | 15.2% | 7 | 0.84 px |

Each revised block had a lower median depression, but the same revision varied by 5.0 points. The near eye also looks longer in both revised blocks. No block had a median run above the brighter flank by more than 12%. The seam remains visible. The numerical change in the controlled pan overstates the improvement in the street.

![Oblique replay in block order, first, seventh and last retained draws](../screenshots/realism/temple-and-lash-order-zoom.png)

## Keep the detail and the gaze

The silver cut now carries the thinning roots across the temple. More skin shows between locks at the sides. A stronger taper alone softened the texture above another walker’s ear from 8.1 to 7.9 on Laptop, below the existing 8.0 gradient floor. Turning the lower ends of the locks and retaining the dark groups above the ear brought the gradient back to 8.1 on Laptop and 8.3 on Medium. Geometry, alpha rules and texture sample count are unchanged.

![Other walker in diffuse light. Original, soft trial and revision, Laptop then Medium](../screenshots/realism/temple-and-lash-ear-zoom.png)

The upper lash now carries a narrow arc farther towards the temple on mature faces. A little reflected light separates the iris from the shadow. The change recedes as the lid shuts. With `age Medium bridge` the original failed the existing 42% limit for peak two-pixel isolation at 46.4%. A stronger lash alone gave 44.0%. The revision reached 40.4%, with 35.4% on Laptop against 39.6% originally. In the five-person cast the median Medium iris contrast held at 16.7%, the weakest moving eye at 12.9%.

![Diffuse light on the central resident, before and after on Laptop then Medium](../screenshots/realism/temple-and-lash-bridge-zoom.png)
![Sun, shade and side views, original above revision in each pair](../screenshots/realism/temple-and-lash-controls-zoom.png)
![Turning at ticks 0, 6, 12, 18 and 24](../screenshots/realism/temple-and-lash-turn-zoom.png)
![Three gaze directions and two closed poses](../screenshots/realism/temple-and-lash-gaze-zoom.png)

The point over the forehead grew deeper by 0.34 px on both presets. The largest adjacent step fell from 6 to 4 px on Laptop. The wedge and the regular channels behind it remain conspicuous. Compare the fringe under different sun angles and check for a light border as well as a dark one.

![Frontal silver cut at three positions on both presets](../screenshots/realism/temple-and-lash-corner-zoom.png)
![Five other short cuts](../screenshots/realism/temple-and-lash-trim-zoom.png)
