# Long hair at the shoulder

[Quarter-speed replay](../screenshots/realism/shoulder-hair.mp4) from 8161b4b and the revision. Same [glance](cheek-fall.md), seed 442, ticks 112–155 at 60 Hz. Watch the thicker section behind the small lock beside the cheek.

In [MOT17-09 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,14.6), the lengths narrow into separate ends over the grey shirt. In [MOT17-02 at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.3), hair stays compact behind the jaw through a turn. These are silhouette cues. Neither clip resolves individual strand motion.

The old mesh ended in a thick slab where it met the shirt. A first taper at the very bottom left tick 122 pixel-identical. A deeper sweep opened a gap over the shoulder. The retained version thins the outer layer beginning above the shoulder, shortens it unevenly and curves the front edge back. It uses the existing mesh and bone weights. Hair can still intersect the shirt as the head turns. There is no dynamic cloth contact.

At tick 131 the dark edge measured 12, 11, 11, 10, 10 pixels across rows 336–340 before and 6, 6, 6, 5, 5 after (640×360, x 371–388 inclusive, red below 100). This is a local silhouette measurement, not a target derived from the footage.

[Linux timing and stationary sampling results](../../BENCHMARKS.md#shoulder-hair--2026-12-24).
