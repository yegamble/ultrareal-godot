# Crowd faces in motion

[Matched replay at 0.6×](../screenshots/realism/crowd-face.mp4). Left is 57dd77c. Two of the three walkers are shown in a 308×148 crop enlarged twice. The 9 m tracking shot deliberately magnifies the crowd tier. It uses seeds 51–53 walking at 1.35 m/s, with ticks 60–123 sampled every third tick at 60 Hz.

In [MOT17-09 at 12–13 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13), the shopper in grey retains brow shadows, a lit nose and a separate lip line. In [MOT17-02 at 2–3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=2,3), the group crossing the shaded square loses most fine detail. These observations inform which shapes to retain. The numerical checks below are specific to the simulation camera.

The old crowd faces had two eye shadows and barely visible mouths. The first trial produced pinhole eyes and two separate nose dots. The revision softens the iris, shades the bridge and underside together, adds low brows tinted by hair colour and warms the lip shadow. Fine features fade as each pixel covers more of the face.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/crowd_face_preview.gd -- <output-directory>` on Linux High. Append `wide` for a 42° visual control instead of the 14° scoring view. The test tracks the central head against the sky. A six-pixel strip must show separate nose and mouth dips of over 8 and 10 luma levels relative to both bordering rows in at least 18 of 22 frames. This checks local contrast. It does not measure identity or expression. The face shapes are still shared within a template and eyes remain fixed. [Linux timing](../../BENCHMARKS.md#crowd-faces--2026-12-26).
