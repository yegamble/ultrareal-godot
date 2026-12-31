# Passing glances in the crowd

[Replay at 0.6×](../screenshots/realism/crowd-glance.mp4). Left is 665f136. Both track the same walkers at 1.35 m/s from 9 m, using a 14° field of view to inspect the crowd tier. The 308×148 crop shows two of three people at twice the captured size. Frames 18–165 sampled every third tick at 60 Hz.

In [MOT17-09 at 4.2–6.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,6.2), the man in a cap looks sideways as he continues walking. His companion faces forward sooner. In [MOT17-02 at 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8), the pedestrian in blue turns from profile toward the camera while the shoulders stay angled. Timing and direction are qualitative observations. The angle limits come from the existing near rig.

Previously the crowd head stayed fixed to the body. Walkers now share the near glance timer and look into turns. Rotation tapers down the long hair. These are spontaneous glances, with no awareness of specific passers at crowd distance. The eyes still follow the head rigidly.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/crowd_face_preview.gd -- <output-directory> glance`. Omit `glance` for the frontal landmark control, which holds yaw at zero. At tick 63 the left walker's facial landmarks shifted about 5 px right while the centre walker still faced ahead. At tick 111 they shifted about 5 px right and 3 px left respectively. Both were back within one pixel by tick 165. Estimated by matching the 18×19 px regions around the eyes and nose over ±8 px horizontal offsets after removing column means. An initial trial had consecutive seeds looking aside together. Permuting the initial delay spread the two onsets by 0.60 s at 60 Hz. Applying that timing globally disrupted seated satchel clearance, so the offset now applies only to walkers starting in the crowd tier. The seated check recovered and all 50 walking frames were pixel-identical to the staggered trial.

[Linux timings](../../BENCHMARKS.md#crowd-glances--2026-12-26).
