# Keeping curls visible at five metres

![Street replay from front, three-quarter and side](../screenshots/realism/crowd-hairline-street.png)

**Detailed mesh, previous crowd, revised crowd** from top to bottom. For this check the [suburb walker](crowd-head.md) wears the same red curls in all three rows. The Laptop camera sits five metres from the eye pivot at 17:15. The replay holds a walking glance after 122 ticks at 60 Hz. All 20 people remain in view during the forced switch. The angular fringe, shallow nose and soft eyes still give the crowd model away. Both street captures show speckles along the hairline.

![Morning sun on Medium](../screenshots/realism/crowd-hairline-front.png)
![Profiles on Laptop](../screenshots/realism/crowd-hairline-side.png)
![Oblique views in shade on Laptop](../screenshots/realism/crowd-hairline-shade.png)

In [MOT17-09 at 6.5–7.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.4) the forelock projects forward in profile, and the highlights break into short groups. In [MOT17-02 around frames 390 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) the wavy hair seen from behind retains irregular patches of light beside a much smoother dark style. The clips differ in lighting, camera and hair colour. They guide how much variation survives at this scale.

The five walkers above use their own hair. In the first column of the front view, the mean width 26–31 pixels below the crop top went from 42.7 to 50.3 px. The detailed cut spans 50.8 px. Eye-level width stayed at 49 px. The outline includes pixels more than 22 RGB levels in Euclidean distance from the surrounding background. An independent review found a flush forehead in the first revision. Moving several rows forward took the profile from 2.5 px behind the brow to 1.8 px ahead, compared with 2.7 px ahead on the detailed model. This compares the right edge in rows 26–31 and 40–45.

The first material trial left regular zigzags. The final sweep bends around irregular locks and fades with distance. Compare each luma sample to the mean two pixels either side. In a 20 × 7 patch at (43, 21) inside the red hair, mean absolute difference rose from 0.9 to 11.4 on an 8-bit scale. The detailed cut gave 13.6, the five wavy reference patches 7.9–11.7. The second walker’s dark crown stays quieter at 2.8. A matching value alone cannot establish realism.

![Alternate frames of a moving head, previous above revised](../screenshots/realism/crowd-hairline-turn.png)

Across 13 frames at 60 Hz the new highlights travel with the head. Tracking an 18 × 6 patch six pixels below the moving crown, mean absolute frame change increased from 1.15 to 3.90 luma levels. This includes motion, shading and pixel rounding. No lock visibly detaches here. Fine shimmer on hardware is still unverified. [Costs and tests](../../BENCHMARKS.md#crowd-curls--2026-12-28).
