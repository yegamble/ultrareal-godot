# Upper teeth during speech

[Matched replay at 0.4×](../screenshots/realism/speech-teeth.mp4). Left is 89b9603. Both use a 180 px crop, male seed 11 with beard, ticks 48–82 at 60 Hz sampled every second tick. Watch the first spread vowel, especially the transition from closed lips.

In [MOT17-09 at 4.2–5.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,5.3), the green-jacketed pedestrian's mouth opens and narrows around a dark centre. In [MOT17-02 at 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8) the shaded pedestrian turns with a narrow, low-contrast mouth. These views guide contrast and timing. Neither resolves individual incisors.

The old highlight followed the lip bow and spilled onto the upper lip during small openings. The revised shader places the cutting edge in face coordinates, shadows it under the upper lip and softens the central junction. A first trial left a continuous strip. The second distinguishes the two central incisors. This is surface shading. At oblique angles the teeth still lack real depth.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/speech_profile_preview.gd -- <output-directory> beard` and repeat with `motion` for profile. On Linux High at 85% FSR2, pack28 covers the spread vowel. In x 360–379 and y 211–214, peak 8-bit luma must stay below 140. At least eight columns must have a highlight over ten levels brighter than both samples three pixels above and below. This guards against hiding the teeth. Bounds apply to this camera and exposure only. [Timings](../../BENCHMARKS.md#speech-teeth--2026-12-25).
