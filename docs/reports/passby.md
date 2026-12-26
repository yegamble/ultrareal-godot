# A glance at a passer

[Matched replay](../screenshots/realism/passby.mp4) with the revised scene above, a12990a below left and the revised pose below right. Look around 1.3 s as the walker approaches and 5.5 s as the car arrives. This is a controlled Godot replay using the street rigs, vehicle mesh and attention logic. The full world walk was measured separately.

In [MOT17-02 at 10–11.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10,11.5), passers cross near the stationary pair. The blue jacket's head changes direction while the feet remain planted. In [MOT17-13 at 1–2.5 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=1,2.5), cars close distance much faster than the foot traffic on either side. There is no obvious coordinated turn toward every car. The footage cannot identify the subject of a glance or establish exact tracking times.

Previously the waiting pedestrian turned away from both approaches. The near rig now looks briefly toward an approaching walker within 2.4 m or a moving vehicle within 6.5 m. It favors the walker and keeps the same subject while looking. Seeded timing varies the scan interval, duration and pause. Eyes lead a head turn capped at 3.2 rad/s while tracking. Foot placement, routes and occupied hands remain under their existing controls.

| Tick at 60 Hz | Subject | Previous yaw | Revised yaw |
|---|---|---|---|
| 140 | Walker from negative X | +28.5° | −36.6° |
| 390 | Car from positive X | −26.4° | +38.9° |

The regression uses female 442 at the origin facing +Z. Male 803 walks from (−4.6, 0, 1.45) at 1.5 m/s toward +X. The sedan moves from (42, 0, 3.6) at 6 m/s toward −X. The looks lasted 66 and 51 ticks with no steps. PeoplePreview lighting, 640×360, ticks 60–510 in steps of five. Close camera (−0.7, 1.68, 3.1) faces (0, 1.35, 0) at 25°. The walker briefly obscures the close view. No geometry changes. Five of 91 close pairs submitted one fewer 16,064-triangle draw in the revised pass. The other 86 matched.

Detection uses direction, distance, elevation and activity. A solid obstacle between two outdoor subjects can still hide the target from the viewer. [CPU measurements](../../BENCHMARKS.md#passing-glances--2026-12-24).
