# Moustache contact during speech

[Before and after at 0.4×](../screenshots/realism/beard-speech.mp4). Watch the pale strip above the upper lip on the left as the mouth rounds. Both sides use the same 180 px crop, male seed 11 with beard, fixed camera, ticks 48–82 sampled every other tick at 60 Hz. The baseline is 5981d27.

In [MOT17-09 at 4.2–5.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,5.3) the speaker purses and reopens her mouth. In [MOT17-02 at 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8) the mouth stays a narrow dark feature through a head turn. These clips inform the opening and contrast only. Neither provides close beard detail.

The beard shared the jaw hinge but missed the skin's forward displacement. Holding jaw opening at 0.5 and changing rounding from 0 to 0.8 exposed 54 bright pixels in the moustache centre. Sharing the same lip displacement kept that count at zero. In motion, exposure fell from 7 of 18 frames to zero, with peak area falling from 96 pixels to zero.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/speech_profile_preview.gd -- <output-directory> beard`. On Linux High with 85% FSR2 the test checks that rounding exceeds 0.8 and fewer than ten pixels exceed luma 130 in x 356–381, y 184–197. This threshold applies to this dark beard and view only. The outer beard edge still looks serrated and the tooth band looks grey during spread vowels. [Timings](../../BENCHMARKS.md#beard-speech--2026-12-25).
