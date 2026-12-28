# Eye shadow and cheek colour at five metres

![Residents in direct light, shade and side light. Original first in each pair.](../screenshots/realism/cheek-colour-controls-zoom.png)

[Native resolution](../screenshots/realism/cheek-colour-controls.png) · [Older walkers](../screenshots/realism/cheek-colour-older-zoom.png) · [Walking turn](../screenshots/realism/cheek-colour-turn-zoom.png) · [Glance and blink controls](../screenshots/realism/cheek-colour-gaze-zoom.png) · [Two seconds of motion](../screenshots/realism/cheek-colour-mature-zoom.png). Each pair starts with c7c720f.

## What stood out

Shaded eyes looked like blue-black dots. In [MOT17-02, frames 390 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) and [MOT17-09 at 14.9 and 15.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.0) the shadows retained some lid colour. Including two heads at 4.2 s and a side view at 6.5 s in the second clip, all seven eye samples had less blue than their surrounds by 0.66–4.17 percentage points. Some frames repeat people. Exposure, scale and compression differ. A one-pixel shift could reverse the weakest result.

Compare blue as a fraction of summed display RGB in a 5×3 eye patch with its 11×9 surround excluding the patch. Take the median difference over nine offsets of up to one pixel in each axis, then across five heads, one eye per head.

| Five-metre view | Original | Revised | Eyes with more blue than their surround |
| --- | ---: | ---: | ---: |
| Laptop shade | +1.40 pp | −0.62 pp | 5 → 2 |
| Medium sun | +0.14 pp | −1.24 pp | 3 → 0 |
| Medium older cast | +0.60 pp | −0.45 pp | 3 → 1 |

[Shade trials](../screenshots/realism/cheek-colour-shadows-zoom.png) show the original, reduced eye reflection, warmer lid and final revision. Less reflection widened the dark patch from 7 to 8.5 pixels, exceeding the eight-pixel limit. The final material warms light under the lash and at the exposed corners. [Sun trials](../screenshots/realism/cheek-colour-sun-zoom.png) show original, stronger tint and final. An independent comparison favoured the final balance. The effect is small at native size.

The same pink patch repeated on every cheek. In the first four video samples the cheek differed from the nose bridge by −0.39 to +0.18 points of red share. The side view reached +2.27. Flush now varies with existing facial traits and slight left-right asymmetry.

## Reproduction

Run the [five-metre capture](short-crown-profile.md#reproduction) with `residents Laptop shade check-socket`. The six fixed eye centres include both frontal eyes. Their median difference went from +2.14 to −0.72 points, within the −3.5 to +0.6 range. The median dark patch stayed at seven pixels. The cheek minus bridge red share in paired 3×3 samples on the same row ranged from +2.64 to +3.54 before and +0.36 to +3.31 after. This cast should have at least one value at or below +1.5 and another at or above +2.2. The original failed both checks.

## Feedback on the profile

Eye contrast on the older walker at far right fell from 35.8% to 33.0%. At (1222,339) compare the darkest 2×2 touching that pixel with a 7×2 cheek sample five rows down. [Extending the lash shadow to the corneal reflection](../screenshots/realism/cheek-colour-reflection-zoom.png) recovered 34.9%. In each pair the chosen version is first. The trial also widened the shaded eye to eight dark pixels and cut median Medium iris contrast from 15.8% to 14.1% against an original 16.7%. We kept the narrower shadow. Several eyes still look round and the face softens too much during a quick turn.

## Street replay

[Front, three-quarter, profile and rear three-quarter views](../screenshots/realism/cheek-colour-street-zoom.png) · [Both render orders](../screenshots/realism/cheek-colour-order-zoom.png). The top row uses the original. Repeat the [suburb walk](dark-hair-reflections.md) at 17.25 h on Laptop with the same 61-year-old, dark short hair and pose after 122 ticks. Hold each view for 16 draws per block. At (45,59), (62,59) and (76,59) in the 112×113 crop starting at (744,412), take the median blue difference over the final six draws.

| Blue share difference in points | Original | Revised | Revised | Original |
| --- | ---: | ---: | ---: | ---: |
| Front | +0.95 | +0.27 | −0.09 | +0.20 |
| Three quarters | +1.41 | +0.37 | +0.15 | +0.48 |
| Profile | −1.35 | −1.67 | −1.87 | −1.72 |

The front and three-quarter pairs shifted in the same direction in both orders. Original samples drifted by up to 0.93 points. The profile already had a warm shadow and the change there was small compared with drift.

## White flecks after a camera cut

[Same pose, same shader, same profile before and after the cut](../screenshots/realism/cheek-colour-cut-zoom.png). Hold the revised walker for 16 draws in profile, 16 at three quarters and 16 in profile again. The camera moves by 0.8 radians. Each row shows draws 11, 13 and 16. In the crop above, sample rectangles (x, y, width, height) of (41,37,14,12), (34,44,7,16) and (36,60,8,6). Count pixels at least 30 display luma levels above their 3×3 median, using Rec. 709 weights.

On Laptop with FSR2, all six fresh samples had zero flecks. Every return sample had seven. The same seven positions averaged 25.5 levels in the fresh shot and 108.3 on return at draw 11. By draw 16 they had faded to 101.0. The remaining 321 pixels changed by only 0.4–0.6 levels on average between matching draws.

[Repeating with spatial FSR at the same 0.75 scale](../screenshots/realism/cheek-colour-spatial-zoom.png) yielded zero before and after. Peak positive residual after the cut was 23 levels versus 120 with FSR2. This implicates temporal history. Each run held the same pose, hair, material and camera positions, though the background simulation and crowd differed between launches. No production upscaler change. Use a fresh profile for judging the haircut and retain the cut as a separate stress test. [Linux measurements](../../BENCHMARKS.md#eye-shadow-and-cheek-colour--2026-12-28).
