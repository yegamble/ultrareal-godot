# Keeping the trailing leg within reach

[Side-by-side replay](../screenshots/realism/turn-reach.mp4) at 0.6×. The left side is c5f0fd8. Identical fixed camera, canonical adult male, 1.25 m/s, 90° turn from ticks 39 to 54 at 60 Hz. Every third tick from 52 to 103 is shown. Watch how far the backpack drops after the change of direction. The closest shoe briefly reaches the lower frame edge.

At [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13) the backpack carrier transfers weight while the trailing foot comes forward. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13) the shopper in blue trainers stays upright through push-off. Both are ordinary steps sampled at 250 ms intervals. The sharp turn is a game stress test.

The old walk kept the original stride timing while the planted shoe pointed across the new path. The solver lowered the pelvis until the leg could reach, then snapped back up. The revision shortens and quickens steps according to the angle between planted shoe and new heading, preserving braking time before heel contact. The crowd tier and path speed are unchanged.

The regression test covers 240 flat-ground turns at five speeds from 0.95 to 1.55 m/s, eight timings and both directions on this rig. No unsupported walking frames in the measured interval.

| Hz | Lowest pelvis before → after (m) | Peak vertical speed before → after (m/s) | Unreachable solves before → after |
|---:|---:|---:|---:|
| 30 | 0.164 → 0.676 | 15.15 → 2.03 | 8 → 0 |
| 60 | 0.176 → 0.726 | 33.75 → 1.69 | 12 → 0 |
| 120 | 0.119 → 0.734 | 69.37 → 1.66 | 17 → 0 |

The low-rate turn still has the strongest vertical movement. Check faster turns and uneven ground next. [Linux results](../../BENCHMARKS.md#turn-reach--2026-12-25).

A separate 60 Hz sweep repeated the same 80 cases per rig on the canonical female, child, elder and toddler. Unreachable solves went from 17, 6, 13 and 0 respectively to zero on all four. At contact the maximum angle between shoe and requested heading increased on those rigs (female 26° to 39°, child 26° to 41°, elder 26° to 39°, toddler 33° to 43°). Check how the next step realigns the shoe.
