# Wrist skin and cuffs

[Walking replay](../screenshots/realism/wrist-skin.mp4) · [Linux measurements](../../BENCHMARKS.md#wrist-skin--2026-12-23)

![Original on the left and revised on the right. Bare wrist above and sleeve below.](../screenshots/realism/wrist-cuffs.png)

In [MOT17-09 at 5.27–5.69 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.27,5.69) the free hand turns toward the green jacket. The exposed wrist blends into the hand. The opposite wrist has a distinct dark band. In [MOT17-02 at 7–7.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.83), the purple sleeve ends visibly at the bag hand. These clips distinguish skin from clothing but cannot resolve skinning weights.

At d03682f the arm extended into a separately capped palm. The tilted intersection showed as a diagonal ridge. The new near mesh joins 14 forearm samples to 12 wrist samples. The two materials retain separate coordinates but share positions and bone weights. Only exposed wrists share normals. No crowd mesh changes.

Repeat the [walker 88 replay](inner-fingers.md) with the camera target 15 mm below the left wrist instead of 96 mm. On each 640×360 grayscale PNG take the largest adjacent-row brightness step in each column of x=300…340, y=110…204, then the median across columns. The 25-frame mean fell from 4.72 to 3.92 levels out of 255. Fifteen frames improved, three tied and seven increased. This proxy also picks up ordinary shading. The peak fell from 8 to 5. For long sleeves use walker 89 at ticks 63, 90 and 108. Both stills above show tick 90.

The sleeve still tapers tightly to the wrist and lacks a visible fabric lip. The thumb base also retains a separate overlapping surface.
