# Beard shadow

[Speech replay at 0.4×](../screenshots/realism/beard-shadow.mp4). Left is 24974b7. Both show a 180 px crop of the same male seed 11, with the head fixed, ticks 48–82 sampled every other tick at 60 Hz. Watch the underside of the chin.

In [MOT17-09 around 5.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.9,5.5) the capped man's jaw retains a gradient toward the neck. In [MOT17-02 around 1 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=0.7,1.5) the nearer crossing pedestrian's shaded jaw loses detail but the hair, face and neck still read separately. Neither provides a matched beard or exposure. The numerical limits below are specific to the game capture.

In pack28 all 280 samples under the chin fell below 10 on the 8-bit luma scale. Backlighting alone left all 280 below 10. Blending in skin beneath shorter hair left 185 below 10. Letting the exposed skin scatter light and adjusting the falloff brought that count to zero. The lower edge still looks sharply cut in profile. Other beard colours and lighting need review.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/speech_profile_preview.gd -- <output-directory> beard`. At Linux High with 85% FSR2 the check samples x 372–411 and y 277–283. Mean luma must stay between 10 and 25 with standard deviation above 1 to retain variation. Mean rose from 3.71 to 14.14 and deviation from 0.39 to 1.40. [Timings](../../BENCHMARKS.md#beard-shadow--2026-12-25).
