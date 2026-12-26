# Hair at the jaw through a glance

[Quarter-speed comparison](../screenshots/realism/jaw-locks.mp4) of [the same glance](glance-release.md) on cbc4327 and the revision. In the opening profile the diagonal cut through the front lock has gone. A narrow lengthwise shadow remains between the layers. In the reverse view the strand can still stand away from the cheek.

In [MOT17-02, 11.3–12.1 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.1) the black-bag carrier turns while the lower outline remains continuous near the jaw. In [MOT17-09, 13.6–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,15.2) long hair shifts against the shoulder as the wearer walks. Neither clip resolves a clearance distance. The geometry is an authored approximation.

The temple lock and shoulder hair passed through each other as their bone weights diverged. The loose lock now curves forward and ends above the collar. The front edge of the underlying hair shares its motion, fading back into the shoulder weights across adjacent columns. This runs at mesh creation, with no added bones, vertices, materials or animation steps.

The test checks 30 longitudinal edges per frame against nearby hair triangles at 60 Hz, ticks 112–155. It counts an edge at most once per frame. Seed 442 dropped from 234 hits to zero. Across seeds 436–451 with long hair forced, 3,695 hits fell to zero in 704 sampled poses. This test covers the specified turn and edges only. The raised-collar and ear tests run separately. [Performance evidence](../../BENCHMARKS.md#jaw-locks--2026-12-24).
