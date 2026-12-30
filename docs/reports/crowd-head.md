# Keeping a resident recognizable when the crowd takes over

![Paused five metres away in the suburb. Before and after with both levels of detail.](../screenshots/realism/crowd-head-street.png)

Rows throughout the four-row comparisons are **previous near, previous crowd, revised crowd, revised near**. Front, oblique and profile from the [walking test](crowd-step.md), suburb seed 7 at 17:15, clear. The same 61-year-old is replayed to tick 122 at 60 Hz. The camera is five metres from the eye-height pivot. Each model holds for 12 draws on Laptop with 20 people visible. The head swap is forced to expose the differences. Upscaler history carries across each switch. Some fine dots linger near the mouth and jacket. The street background can vary between loads.

## What gave it away

The shared head lost both ears and the entire band of hair behind them. Compare [MOT17-09 at 6.5 and 7.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.5), where silver locks break into shorter, angled sections over the ear. In [MOT17-02 at 10.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.5,11), a shaded ear almost blends into the face. The blurred rear view in [MOT17-13 at 19.5 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,20) supports a taper behind the ear but resolves little texture. Camera, scale and exposure differ.

![Profiles in morning sun](../screenshots/realism/crowd-head-profile.png)

Five residents on a plain ground plane, 09:00 clear, 42° vertical field of view, 1600 × 900. These profiles use Laptop. All casts replay the same stride, walking speed and tick as the street subject with individual glances. Each cast starts with fresh frame history.

- Each ear has 13 vertices. The first version caught a sharp highlight above a black wedge. An independent review flagged it. Blending the normals toward the side of the head cut the median brightness step from 71 to 21 on a 0–255 scale. The near ears measured 15. Compare 5 × 5 patches on the rim and lobe eight pixels apart. The first shader also put shirt colour around the throat. The final scalp mask leaves the neck coordinate alone.
- On the third profile the first silver pattern ran in long vertical grooves. Subtract the mean of the two neighbours two pixels left and right from each luma sample. Divide the RMS after averaging down the columns by the original residual RMS. Over 19 × 11 pixels on the crown, the share fell from 0.92 to 0.49 after changing the bend and direction of the locks. The near cut measured 0.48 and the two daylight silver views 0.41 and 0.40. Shifting the final crop by one pixel gives 0.40–0.59. These are local diagnostics for stripes.
- On the near heads the visible core above the ear extends farther forward. The outer eyelid curves toward the temple. Median contrast three pixels out from the eye against skin five pixels below increased from 31% to 36% in the front holds. Two samples each from MOT17-02 at 13.0–13.2 s and MOT17-09 at 14.9–15.0 s measured about 33–36%. The five oblique eyes in shade changed by just 0.3 luma levels on average per 11 × 7 patch, taking the median across eyes.

![Front view on Medium](../screenshots/realism/crowd-head-front.png)
![Shaded three-quarter view on Laptop](../screenshots/realism/crowd-head-shade.png)
![Rear view on Medium](../screenshots/realism/crowd-head-back.png)

## Motion and limits

![Alternate frames of the short turn. Previous crowd above the revision.](../screenshots/realism/crowd-head-turn.png)

Thirteen consecutive 60 Hz steps from tick 122, tracking the walker and rotating the view by 0.009 radian per step. The ear stays attached and the locks turn with the head. The strip shows every second frame, previous crowd above the revision. Mean absolute change per frame in a fixed 14 × 10 crown patch rose from 2.5 to 3.8 luma levels as detail returned. This includes head movement. No single flash stood out in the reviewed frames. Longer pans and hardware testing remain open.

The shared face still loses glasses, jaw structure and eyelid relief. The hoodie flattens across the shoulders. The second profile has a straight blue-grey edge at the back, and even the near faces look sculpted. [Linux costs and checks](../../BENCHMARKS.md#crowd-heads--2026-12-28).
