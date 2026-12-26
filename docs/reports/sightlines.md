# Waiting behind a wall

[Matched Godot replay](../screenshots/realism/sightlines.mp4) with 85daf66 on the left and the revision on the right. The wall is between the two people. The camera can see past its edge before the waiting person can.

In [MOT17-02 at 10–11.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10,11.5), a passing walker briefly disappears behind the stationary pair from the camera's viewpoint. [MOT17-13 at 1–2.5 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=1,2.5) shows vehicles crossing the opening between blocks while the building corners screen the side streets. These observations motivate testing visibility from each observer's eyes. The clips do not establish reaction times.

Use the [passing setup](passby.md) with a solid 1.8 × 2.2 × 0.14 m wall centered at (−1.1, 1.1, 0.78). Camera at (1.15, 1.85, 3.3) aimed at (0, 1.35, 0), vertical field 25°. Sample ticks 90–230 every five updates at 60 Hz. At tick 140 the previous gaze pointed 36.6° left into the wall. The revised pedestrian keeps looking independently. The old pose tracked the walker in all 13 obstructed samples from tick 110 through 170. The revision tracked none and first acquired the walker at sampled tick 180.

A first trial retained the old 25 cm approach cutoff and missed the emerging walker altogether. Accept a still-approaching walker until closest approach. Test one world ray at acquisition and every 100 ms during tracking. A blocked acquisition leaves the ordinary scan interval intact. A moving obstacle may take a check interval plus a frame to interrupt attention. Collision shapes approximate visual edges, including transparent surfaces. Other pedestrian bodies do not block glances. A hidden nearest candidate can delay selection of another subject.

[Linux performance](../../BENCHMARKS.md#passing-sightlines--2026-12-24)
