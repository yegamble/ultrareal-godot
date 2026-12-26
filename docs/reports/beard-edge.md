# Facial hair edges

[Speech replay at 0.4×](../screenshots/realism/beard-edge.mp4) compares 8ea6575 on the left with the revised shader. Both show the same 180 px crop of male seed 11, ticks 48–82 sampled every other tick at 60 Hz.

In [MOT17-02 around 1 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=0.7,1.5), the crossing pair's dark hair reads as a continuous mass in shade. In [MOT17-09 around 5.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.9,5.5), the grey hair at the capped man's ear blends into skin. These views guide edge contrast only. Neither resolves moustache strands at this scale.

Scalp noise had cut deep notches in the beard. A first trial narrowed the cutout variation but left vertical stripes. Shorter fibres and less root contrast reduced the largest adjacent step in the top edge from 7 to 3 pixels (first luma below 120, x 345–384, y 160–189). Mean luma in the dense interior stayed near 58. The lower jaw remains very dark, and teeth look grey when the lips spread.

Run Godot with `--disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/speech_profile_preview.gd -- <output-directory> beard`. On Linux High with 85% FSR2 the regression sums fractional coverage in each column of that region, mapping luma 70 to full and 160 to zero. Peak adjacent difference must stay below 3.5 equivalent pixels while the existing centre coverage check passes. This threshold is specific to the chosen view. [Timings](../../BENCHMARKS.md#beard-edge--2026-12-25).
