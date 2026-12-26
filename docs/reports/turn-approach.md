# Steering before heel contact

[One-fifth speed replay](../screenshots/realism/turn-approach.mp4). Fixed camera, bd3876a above and revision below. Adult seed 16 walks at 1.25 m/s, turning 90° over ticks 45–60. Watch the leading shoe over ticks 52–56.

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13) the dark shoe slows beside a paving seam. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13) the blue trainer has settled horizontally while the toe is still lowering. These are qualitative straight-step references. The turns and measurements below come from the simulation.

The old shoe could still be moving horizontally faster than the walker one frame before locking in place. The new swing aims into a turn ahead of the torso and limits changes in direction and landing position during the final approach.

A separate sweep used the canonical male rig at 0.95–1.55 m/s in 0.15 m/s increments, eight turn timings per direction, two seconds each. Peak horizontal ankle speed in the frame entering heel contact and counts of leg reach clamps across the full runs follow.

| Hz | Contacts | Before m/s | Revised m/s | Clamps before | Clamps revised |
|---:|---:|---:|---:|---:|---:|
| 30 | 60 | 3.40 | 1.47 | 8 | 8 |
| 60 | 66 | 3.37 | 0.78 | 15 | 12 |
| 120 | 66 | 3.31 | 0.60 | 31 | 17 |

An earlier version that limited steering without anticipating the turn raised clamps to 174. The retained version still has 37 clamped solves, including when the trailing leg stretches after a tight turn. At 30 Hz the maximum final-frame shoe rotation remains 200°/s. Check the trailing step and earlier swing speed next. [Linux results](../../BENCHMARKS.md#turn-approach--2026-12-25).
