# Lid motion during a passing glance

[Quarter-speed replay](../screenshots/realism/lid-motion.mp4) with c6e811a on the left. Same seed 442, camera, 60 Hz motion and ticks 112–155 as [the turn blink](turn-blink.md). Watch the nearer eye at ticks 125–128.

In [MOT17-02 at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.3) the eye region narrows into the shaded socket during a turn. In [MOT17-09 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,14.6) the upper fold reads as a soft shadow. Neither clip resolves individual lid travel. The game had a stationary lower lid during closure and the fold moved the full distance of the upper lashes.

The lower lid now rises towards the centre by up to 0.0065 head heights, about 1.5 mm on a 230 mm head. The corners stay fixed. The upper crease fades and travels less than the lash line. This affects both spontaneous and turn blinks on near faces. A few dark specks remain during fast closure.

## Render check

Run on an isolated display with a scratch home and save root. Use an absolute output path.

```sh
"$GODOT" --disable-render-loop --windowed --resolution 800x450 --audio-driver Dummy --log-file "$OUT/preview.log" --path game -s res://devtools/turn_blink_preview.gd -- "$OUT" </dev/null
```

The preview measures the vertical centre of dark pixels in the near eye, weighted by luma deficit below 122/255. The bounds are specific to this camera, lighting and 640×360 llvmpipe capture. It checks open and closed height, not anatomical accuracy. [Timing evidence](../../BENCHMARKS.md#lid-motion--2026-12-24).

The original shader failed all four closure samples at rows 177.97–178.34. The revision passed at 176.74–177.09, a mean rise of 1.20 pixels. Open frame 122 was byte-identical at row 174.73.
