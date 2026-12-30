# Resting expressions across the two crowd models

![A walking resident at five metres on Laptop](../screenshots/realism/crowd-expression-street.png)

From top to bottom, the detailed rig, the previous shared head and the revised shared head. The [street replay](crowd-ponytail.md) fixes the pose and camera. Watch the left corner of the mouth in the front view. The change in profile is much smaller.

In [MOT17-02 around 12.7–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.7,13.3) a person turning in shade shows one corner more clearly than the other. A walker in [MOT17-09 around 14.7–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.3) holds a closed mouth with a slight dip to one side. [At 5.8–6.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.8,6.2) the lips part and the shadow inside the mouth has a different shape. The footage mixes expression, motion, head roll, exposure and compression. This pass covers resting expressions only.

![Five expressions on a single enlarged face](../screenshots/realism/crowd-expression-control.png)
![Same controls with a 54 pixel head](../screenshots/realism/crowd-expression-scale.png)

The columns show lowered corners, neutral, raised corners and opposite left and right biases. Both controls keep the camera five metres away and change only its field of view between scales. Skin, hair, pose and lighting stay fixed.

1. The previous crowd derived its crease from hair and skin colour. Changing the expression seed made no visible difference.
2. Moving the crease and lower lip left much of the colour in place. The result faded in shade.
3. Moving all the colour produced a marked V on the smiling face. The eyes still looked straight ahead with the same opening.
4. The final tint follows the crease partway. The brighter strip between the lower lid and cheek rises on a smile. The centre of the mouth and the upper lash stay put.

![Oblique shade on Laptop](../screenshots/realism/crowd-expression-shade.png)
![Front in sun on Medium](../screenshots/realism/crowd-expression-front.png)
![Reversed sun on Medium](../screenshots/realism/crowd-expression-reverse.png)
![Profile on Laptop](../screenshots/realism/crowd-expression-side.png)

The gallery has the same row order as the street replay. At normal size in shade, compare the first and fourth mouths. The effect is subtle. The crowd still has fewer expressions than the detailed rig and the cheek response is shading on a fixed surface. The hard diagonal shadow along the cheek and jaw, smooth hairlines and narrow lips still read as synthetic.

The pairs below show the previous crowd above the revision. Both walking strips show every other frame of a glance. [Measurements and Linux timings](../../BENCHMARKS.md#crowd-expression--2026-12-29)

![Turning towards the camera](../screenshots/realism/crowd-expression-motion.png)
![Turn in profile](../screenshots/realism/crowd-expression-profile.png)
![Older residents](../screenshots/realism/crowd-expression-age.png)
![At 22 metres](../screenshots/realism/crowd-expression-far.png)
