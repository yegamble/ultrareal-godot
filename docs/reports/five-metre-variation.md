# Hair, expressions and clothes at five metres

[Five walkers](../screenshots/realism/five-metres-traits.png) · [Five suburb residents](../screenshots/realism/five-metres-residents.png) · [Timing and cost](../../BENCHMARKS.md#five-metre-variation--2026-12-26)

The top row of each image shows 1f9b094. The bottom row repeats the same poses under the same daylight. The camera is 1.55 m high and 5 m from the centre walker horizontally. People stand on the same depth plane at 0.95 m intervals. The fixtures isolate the models from the street environment.

## Reference observations

- [MOT17-09 at 4.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.8) shows fine stripes on a blue polo, an open green layer over white, uneven hair at the temples and different mouth openings. [At 12.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12.5) the tied hair and loose striped top have very different outlines.
- [MOT17-02 at 10.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.5) shows a broken, curly grey outline beside dark tied hair. [At 15 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15) loose light hair falls towards the shoulder. The video distances are unknown. These are qualitative observations at roughly comparable screen sizes.

## Iterations

- The first fringe had isolated spikes. Across the middle 29 columns of each of the first four walkers' crowns, the largest adjacent height changes went from 5/5/4/3 pixels in that attempt to 2/2/1/1 after tapering and returning the ends to the shell. The original smooth caps measured 2/1/1/1. Foreground starts at RGB distance greater than 20 from the sky. Curled hair now varies in depth towards the crown. Short cuts vary from a lifted centre to a peak.
- Too many faces smiled in the first pass. Mouth curvature now clusters nearer neutral with separate brow, lid and left/right variation. Of 100 test seeds, 11 exceeded the strong lift threshold. These are design controls, not estimates of emotion in the recordings. Blinks still close the eyes and speech takes priority.
- Widened open collars after the tips crossed the undershirt. Split polo stripes, shirt pockets and knit borders distinguish similar garments. Of 24 active adults sampled at 08:15 in a disposable seed-7 suburb, six shared the same off-white. Deterministic dye and wear changed the distinct RGB565 tops from 10 to 21 and top/bottom pairs from 19 to 24. Some colour differences are small. The five residents shown were selected for contrasting hair and overlapping wardrobe colours.

The curls still look sculpted. Several people carry the head and shoulders at the same angle. Check backlit hair against moving backgrounds, gaze changes during a conversation and the transition to the distant crowd next.

## Reproduction

Use Godot 4.5.2 with `--fixed-fps 60 --disable-render-loop --windowed --resolution 800x450 --path game -s res://devtools/people_five_metres.gd -- <output-directory>`. Append `residents` for the second cast. Both render at 1600×900 and 42° vertical field of view. Crop at native scale to 1110×330 from (242,217) or 1110×340 from (242,207) for residents. Run the same fixture against both versions. For the separate colour regression use `res://devtools/crowd_face_preview.gd` with `dye` after the directory.
