# Loose hair at the shoulder

[Quarter-speed comparison](../screenshots/realism/hair-ends.mp4) of 856af18 and the revised mesh. Same [glance](cheek-fall.md), seed 442, ticks 112–155 at 60 Hz. Look at the front lock above the red collar.

In [MOT17-02 at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.3) the side hair on the pedestrian carrying a black bag stays compact during a turn. In [MOT17-09 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,14.6) long hair separates into uneven lengths across a grey shoulder. Only the broad shapes are clear. The game tapered the loose lock into a needle. The first wider cut looked blunt, so the final version slopes across the bundle. The tucked side and cheek fit remain unchanged.

- At tick 122 on the uncropped 640×360 frames, the dark tip covered 1, 1, 1 pixels across rows 333–335 before and 4, 5, 4 after (x 330–345 inclusive, red channel below 100). This measures a single profile against a bright background.
- Final ring width increased from 4 to 8 mm at nominal head size. Six existing vertices now end at different heights. The tip still moves as one bundle and the larger section behind it still has a hard edge.
- [Linux performance](../../BENCHMARKS.md#hair-ends--2026-12-24).
