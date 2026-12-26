# How hair meets the ear and cheek at five metres

Follow-up to [Temples and pupils](temples.md) for Tier 2 Characters. The three-hour scope prioritised the existing Five-metre variation check and full crowd over adding haircuts.

## The ear in profile

In [MOT17-09 at 8.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=8.1), the ponytail and grey-haired profiles show a continuous transition from ear to temple. The darkest shadow lies behind or below the ear. In [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9), soft shadows connect the temple and eyelid on shaded walkers. Camera distance and exposure are unknown. Neither clip supplies a matching beard.

In each pair the control is above the revision. The walker in red turns from profile over 0.4 seconds. The camera follows the walker at five metres of depth. The new capture mode uses the existing gaze control.

![Medium profile turn at 0.1 s intervals, enlarged 3×](../screenshots/realism/ear-contact-turn.png)

A dark band made the ear look pasted on. Material isolation traced the band to the sideburn. A broad tint only reduced the drop from 64.51% to 58.96% and brightened a patch **behind** the ear from 43.9 to 61.8. The revised cutout thins only the lower tip in front, with a separate density for swept hair. Shadow falls in the recesses of a covered ear. The raised rim remains visible.

The final drop measured **14.75%** and the rear patch averaged 44.0. The two street profiles gave 3.98% and 6.07%. These two examples cannot establish a calibrated target. A thin bright strip beside the other long cut remains visible when enlarged.

To reproduce, convert each image to 8-bit BT.601 luma. On each of six rows compute `max(0, 1 − minimum at join / mean on ear)`, then average. Coordinates include both endpoints.

| Image | Rows | Ear x | Join x |
|---|---|---|---|
| Medium side light, 1600×900 | 328–333 | 569–571 | 573–575 |
| MOT17-09, 960×540 | 173–178 | 443–445 | 446–449 |
| Same frame | 164–169 | 530–532 | 533–536 |

The rear patch covers x561–564 and y326–329 in the game frame.

## Beard and lighting

![Laptop residents and Medium walkers, daylight, enlarged 3×](../screenshots/realism/ear-contact.png)
![Laptop shade and Medium side light, enlarged 3×](../screenshots/realism/ear-contact-light.png)

[Compare all four pairs at native resolution](../screenshots/realism/ear-contact-native.png). On the centre resident, the beard used to stop abruptly at the cheek. The shader averages unresolved fibres, skips their four noise hashes and lets more skin show at the cheek and below the nose. In Laptop daylight the mean steepest one-pixel drop fell from 38.62 to 18.38 levels and the total contrast from 58.12 to 30.38. Both measures matter because a missing beard would score zero on both.

![Centre resident walking, 0.1 s intervals at native scale](../screenshots/realism/ear-contact-stride.png)

An independent review found the ear stays attached through these poses and the mouth remains readable in both lighting setups. Shaded eyes still look like similar dark ovals and the glance softens too much in motion. The stiff cheek lock and smooth skin also give the model away.

## Reproduce

Use the [portrait procedure](resident-portraits.md#reproduce) and the updated capture script for both builds. Compare f436b89 with 8d593f6. Retained controls from e91668d have the same character code. Rerendered Laptop pan and Medium profile starting frames matched them byte for byte. Append `turn` to `walk Medium` and crop 80×104 at (530,274) on the initial frame and frames 6, 12, 18 and 24. The beard walk uses 130×156 at (735,242). See [Linux timings](../../BENCHMARKS.md#five-metre-variation--2026-12-26).
