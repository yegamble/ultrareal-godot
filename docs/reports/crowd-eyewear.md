# Keeping glasses visible at five metres

![Street front, three-quarter and profile](../screenshots/realism/crowd-eyewear-street.png)

The [same suburb walk](crowd-head.md) with glasses enabled on the replayed resident. Rows show the **detailed model, previous crowd, revised crowd**. At 17:15 on Laptop, the glasses used to disappear on the forced switch. Each hold keeps 20 people in view. The third row restores the bridge, eye rims and temples. Some dots from the detailed model still linger in the previous crowd image. Street loads differ slightly in the background.

## What stays visible in motion

In [MOT17-09, 3.5–4.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.5,4.8), the outer corners and short side pieces remain clear as the wearer turns. The bridge and lower rim fade in and out. At 16.7 s a different wearer's side arm measures about 30% darker than the adjacent skin in an eight-pixel strip. [MOT17-02, 15.3–16.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.3,16.8) shows tinted lenses. They obscure both eyes. The game models clear glasses, so darkening a large area over each eye would be misleading. Scale, light and frame materials vary.

![Near, previous shared and revised shared model in sun and shade](../screenshots/realism/crowd-eyewear-angles.png)

For the second walker in the older cast the front uses Medium and the other views use Laptop. The first trial left a weak brass line over the temple and two nearly rectangular loops. A second review against the footage led to a curved bridge, raised inner corners, thinner lower rims and a stronger hinge. The arm bends up toward the ear.

| Side arm below surrounding skin | Previous crowd | First trial | Revised |
|---|---:|---:|---:|
| Three-quarter in shade | 0% | 16% | 29% |
| Profile in sun | 0% | 11% | 19% |

Compare row 455 against the mean of rows 452 and 458, using eight pixels starting at x 517 in shade or 529 in sun. In front, the five pixels starting at x 534 on row 453 drop from 154 to 125, the lower rim at row 460 from 142 to 135, and the eye at row 457 holds at 71. Luma uses a 0–255 scale.

![Two finishes and two shapes on five walkers](../screenshots/realism/crowd-eyewear-cast.png)

Glasses enabled on all five younger adults for comparison. Near, previous crowd and revised crowd from top to bottom. The third resident has round frames. These are controlled casts on a plain ground plane in clear 09:00 light, 42° vertical field of view and 1600 × 900. The camera is five metres from each eye-height pivot.

![Brass frames moving with the head](../screenshots/realism/crowd-eyewear-turn.png)
![Round frames moving with the head](../screenshots/realism/crowd-eyewear-round.png)

Each strip shows every other frame of 13 at 60 Hz, previous above revised, from walk tick 122. The camera tracks a short turn at 0.009 radian per step. In the first strip, following the darkest three-pixel run in the sunlit eye of the previous crowd and sampling the same place in the revised frame gives at most one level of luma change. The strongest dimming in the five-pixel strip above the eye stays three to four pixels higher across all 13 frames.

## Limits

![Narrow inspection lens showing no glasses, dark, brass and round](../screenshots/realism/crowd-eyewear-check.png)

The crowd draws the frame on the face. In profile it follows the cheek too closely and lacks the glints and projection of a separate frame. The eyes are still soft, the crown is faceted and hair loses volume. At [22 metres](../screenshots/realism/crowd-eyewear-distance.png) the rims fade with the eyes. [Linux costs and checks](../../BENCHMARKS.md#crowd-eyewear--2026-12-28).
