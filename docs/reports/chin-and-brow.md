# Chin and brow light at five metres

**Tier 2 Characters remains open.** The [previous face](silver-iris.md) had a bright shelf across the chin. The dark line under it barely changed as the camera moved. Independent review also found too little variation across the upper lid in shade. Compare 80971f1 with the revision in the [same 18 controlled sequences and street replay](temple-transition.md#street-replay). All pictures here are Godot renders.

![Street, before above after, front through rear three-quarter](../screenshots/realism/chin-and-brow-native-zoom.png)

![Street at native scale, original left, one detailed walker and 19 crowd residents throughout](../screenshots/realism/chin-and-brow-street.png)

## Follow the underside of the chin

In [MOT17-02 at 13.0 and 13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) the steepest two-pixel fall carried 52–72% of the local change from chin to throat. In [MOT17-09 at four instants from 14.7 to 15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.2) it carried 28–34%. Follow a five-column strip from the chin to the hollow, comparing the maximum fall two rows apart with the entire range. Take the median over nine shifts of the endpoints by up to one pixel. Scale, light, compression and motion blur differ. The footage provides a direction for comparison, with no calibrated distance.

The paired street replay went from 89.7% to 55.2% in front and 88.5% to 52.4% obliquely. The paths in full frame coordinates run from (798,494) to (798,500) and (812,494) to (804,500). For the controlled frontal pan, use the fixed strip at x = 802 − frame, y = 494…500 and take the median across nine positions without extra shifts.

| Controlled pan | Laptop | Medium |
|---|---:|---:|
| Fall in two rows, before → after | 100 → 66.7% | 100 → 82.0% |
| Rise above collar, final, limit 24 levels | 20.42 | 14.83 |
| Upper throat step in profile, final, limit 6 | 5.00 | 3.83 |

The centre normals had been smoothed too far around the bend. At four ring heights, fit up to 48% of the forward slope of the neutral hm08 mesh in the project’s body generator. Use the change in centreline depth across 5 mm at a 230 mm chin-to-crown scale. Fade the fit to zero at the sides and by age 12. Mean absolute tilt error against that single reference across ten heads fell from 19.93° to 11.25°. Position hashes matched for all ten and four controls. The fit alone left the shelf visible. The first throat shadow raised the collar step to 25.67 levels. A shallower version passed that check but kept most of the stripe. Spread the shadow over the underside of the chin as well as the upper neck.

![Laptop from left, original, normals, deep shadow, shallower shadow, combined revision](../screenshots/realism/chin-and-brow-chin-zoom.png)

![Front at positions 0, 4 and 8, original then revised on Laptop, then Medium](../screenshots/realism/chin-and-brow-jaw-zoom.png)
![Profile in the same order](../screenshots/realism/chin-and-brow-profile-zoom.png)

## Light above the lash

In the brighter clip the outer lid was 18–25 percentage points lighter than the inner lid relative to the cheek. The shaded clip had a strong light gradient across the whole face. Use only the direction there. Align to the darkest seven-column row and compare the two outer and inner samples at offsets 2 and 3, two rows up. The central shaded pair rose from 11.8 and 11.0 points to 16.1 and 21.9. The fold now follows the resting brow, exposing a little more skin towards the temple. It closes with the lid.

The first trial reduced median contrast across six eyes in sun from 41.5% to 38.4%. Reducing both the fold rise and the light at the edge of the lash recovered 39.4%. Median Medium iris contrast went from 16.4 to 16.7%, the weakest eye from 8.0 to 7.9%, and the weakest moving iris from 13.0 to 12.9%.

![Six eyes in shade and sun, original, first trial and final for each](../screenshots/realism/chin-and-brow-lids-zoom.png)
![Sun, shade and side views, before above after for each](../screenshots/realism/chin-and-brow-controls-zoom.png)
![Turn at ticks 0, 6, 12, 18 and 24](../screenshots/realism/chin-and-brow-turn-zoom.png)
![Left, centre, right and two closed poses](../screenshots/realism/chin-and-brow-gaze-zoom.png)
![Other short cuts, Laptop then Medium](../screenshots/realism/chin-and-brow-trim-zoom.png)

**Remaining differences.** Medium still shows a line under the chin. Independent review found that the eyes on the silver resident still look like dots, particularly at three-quarter angles. In a 7×5 patch, weight the horizontal spread by darkness beyond half the peak relative to the cheek. The RMS radius was 1.45–1.53 px in the two video samples, 0.69 px in the revised street views. Check corner taper through a turn and keep the gaze visible. The repeating locks above the ear also remain.
