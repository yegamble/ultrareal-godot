# Hair falling against the cheek

[Quarter-speed replay](../screenshots/realism/cheek-fall.mp4), d877d08 left and revised right. Same [glance and camera](glance-release.md). At the end of the turn a wedge of background used to show through beside the mouth.

In [MOT17-02 at 11.3–12.1 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.1) the dark side hair stays close to the cheek during a turn. In [MOT17-09 at 13.6–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,15.2) the upper hair follows the face while the lower lengths swing toward the shoulder. Both are silhouette references. The clearances are authored.

Four upper rings of the loose lock now fit the generated cheek at mesh build time. The strand flattens near the cheekbone, then hangs from the lower cheek instead of bending beneath the jaw. The existing swing and skin weights remain. This approximates contact without a runtime collision solver. In profile the tip still looks pointed.

- Across ticks 112–155 and four mirrored or varied seeds (442, 443, 446, 447), lateral gaps at three inner strand vertices ranged from −2.80 to 27.36 mm before and 1.46 to 7.65 mm after. Negative means penetration. These probes sample the animated mesh, not every strand surface.
- Across ticks 145–155 on seed 442, background pixels between face and hair fell from 1,243 to zero. At 640×360, sample x=347–414, y=223–256, channel spread below 12 and mean above 120 with a darker pixel (mean below 70) to the right on the same row. This test depends on the preview backdrop.
- [Linux timing evidence](../../BENCHMARKS.md#cheek-fall--2026-12-24).
