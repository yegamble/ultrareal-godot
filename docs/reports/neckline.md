# Shirt contact at the neck

[Matched turn at 0.4×](../screenshots/realism/neckline.mp4). Left is 6a194de. Watch the white undershirt where it meets the blue collar on the right.

The shoulder bag carrier in [MOT17-02 at 11.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.1) has a raised collar against the throat in shade. The grey top in [MOT17-09 at 14.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.1,14.8) drapes in a continuous curve below the neck. These are qualitative layering cues. The clips do not calibrate shadow intensity.

The trunk shader switched between front and back at a single depth, leaving a step at the side of the opening. The neckline now wraps smoothly around the throat and the undershirt fades beneath the jacket. Near skin darkens within 0.6% of stature above the fabric. This approximates contact and does not simulate cloth pressure.

Run the render regression on an isolated display with Godot 4.5.2 and a fresh output directory.

```sh
"$GODOT" --disable-render-loop --windowed --resolution 800x450 --audio-driver Dummy --path game -s res://devtools/neckline_preview.gd -- "$OUT"
```

At ticks 38, 44, 48 and 52, median red-channel contrast rose from 0 throughout to 21, 21, 20 and 20 levels in the replay source frames. A fresh render measured 21, 20, 20 and 20. The test compares skin 13 and 3 pixels above the detected fabric edge in columns 370–440. The 4–45 guard checks for a visible but limited shadow on this specific rig and lighting. The jacket still looks stiff and other skin tones need separate validation. [Linux results](../../BENCHMARKS.md#neckline--2026-12-25).
