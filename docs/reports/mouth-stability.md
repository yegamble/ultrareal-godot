# Mouth edges in profile

[Matched replay at 0.4×](../screenshots/realism/mouth-stability.mp4). Left is 61bec90. Both show the same 150 px crop enlarged threefold, male seed 11, ticks 48–82 at 60 Hz sampled every second tick. Watch the dark notch where the lips project toward the left.

In [MOT17-09 at 4.2–5.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,5.3), the dark opening narrows and widens with the green-clad pedestrian's mouth. In [MOT17-02 at 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8), the shaded mouth reads mostly as a line. Neither clip resolves pixel-level motion comparable to the simulation close-up.

For the moving profile regression run Godot windowed with `--disable-render-loop --resolution 800x450 --path game -s res://devtools/speech_profile_preview.gd -- <output-directory> motion`. The test uses High on Linux with FSR2 at 85%. In x 296–333, y 240–262 it measures how far a pixel's 8-bit luma dips below the darker neighbour on each axis. This discounts a simple silhouette step. Peak must stay below 30. To catch an over-lightened mouth, at least 90 samples in x 302–324 must remain below 80 across the 18 frames. Bounds are specific to this view.

A native-resolution control without temporal reconstruction still showed the notch (peak 63.80). A first smoothing trial reduced the peak but retained only 77 dark samples. The revision estimates the width of a pixel at the mouth seam, limits smoothing to an open mouth and softens the transition to the cavity and teeth. Closed lips keep their previous shading.

Across two matched runs the peak fell from 41.73 to 20.60 with dark samples falling from 165 to 121. The opening is lighter and the teeth still need a frontal check. Only one clean-shaven profile was scored. Check beard coverage and a frontal speaker next. [Linux timing](../../BENCHMARKS.md#mouth-stability--2026-12-25).
