# Heel slide on turns

[Fixed-camera replay at one-fifth speed](../screenshots/realism/turn-contact.mp4). Above is 3c81700, below is the revision. Same adult seed 16, 1.25 m/s, 90° turn over ticks 45–60, showing ticks 48–65 at 60 Hz. Watch the leading white shoe against the pavement at ticks 55–58.

In the first 0.24 seconds from [MOT17-02 at 12 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13) the dark shoe on the left settles beside the same paving seam. In [MOT17-09 at 12 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13) the blue trainer rolls down while its heel stays in place. These are straight steps and establish the contact sequence only. The game turn is a stress test.

The solver kept predicting the landing point and foot heading after the heel reached the ground. The revision preserves both through flat plant and skips further swing and ground prediction during that interval. It still allows the trailing heel to pivot after weight transfers.

Peak displacement of the skinned heel centre from contact to flat plant on level ground, in millimetres, for eight turn timings in both directions.

| Hz | Strikes sampled | Before | Revised |
|---:|---:|---:|---:|
| 30 | 12 | 11.273 | 0.008 |
| 60 | 12 | 32.962 | 0.018 |
| 120 | 14 | 67.361 | 0.023 |

The samples differ by rate. Submillimetre values describe the rig only. A fast turn can still redirect the shoe abruptly just before contact. Check that approach and uneven surfaces next. [Linux results](../../BENCHMARKS.md#turning-heel--2026-12-24).
