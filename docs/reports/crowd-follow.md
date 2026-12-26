# Shoulders during a passing glance

[Before and after at 0.6×](../screenshots/realism/crowd-follow.mp4). Left is d971537. The 358×248 crop is enlarged twice. Watch the centre walker's diagonal strap and the left walker's sleeve as they glance in opposite directions. Same three seeds, camera, stride and 50 samples as the [glance replay](crowd-glance.md). Tick 24 before the turn matched pixel for pixel.

In [MOT17-09, 4.2–6.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,6.2), the cap wearer's face swings farther sideways than his shirt collar. In [MOT17-02, 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8), the blue shirt stays oblique while the face turns toward the camera. These are qualitative cues. The near rig's 20% chest contribution guided the crowd approximation.

Previously only the head and hair turned. The first five yaw steps stay in the neck. Beyond that the shoulders take a quarter of the excess angle, tapering to zero at the hips. At 18.8° the shoulder turn is 3.58°. Sleeves, hands, straps and long hair ends follow. The response depends on angle, so there is no independent settling on release. The eyes still turn rigidly with the face.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/crowd_face_preview.gd -- <output-directory> shoulder`. At native scale with temporal filtering off, reverse the glance at tick 60 and measure the dark strap centroid across 21 rows. Travel rose from 0.00 to 3.28 px. The shoe crop varied by at most one 8-bit level. Use `glance` for the moving sequence.

[Linux measurements](../../BENCHMARKS.md#crowd-shoulders--2026-12-26).
