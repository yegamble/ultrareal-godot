# Jacket motion on a walking turn

[Matched replay at 0.4×](../screenshots/realism/jacket-motion.mp4). Left is b9df04d. Watch the white undershirt just above the trousers. Seed 11 walks at 1.25 m/s and turns toward the camera.

The purple outer layer in [MOT17-02 at 7–7.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.8) shifts around the hip as the wearer steps past. In [MOT17-09 at 5.23–5.43 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.23,5.43) the lower edge of the green jacket moves independently of the fabric held at the chest. Neither view isolates hip motion from hand or bag forces. The displacement limits are authored.

The near shader uses each hip's existing trouser fold control to lift the corresponding jacket or overshirt panel by up to 9 mm along the normal and widen the opening by up to 16 mm at reference stature. The effect tapers toward the waist and sides. It adds vertex work without new uniforms or CPU updates. It has no trailing motion after the thigh stops.

Run the fixed-pose regression on an isolated display with a fresh output directory.

```sh
"$GODOT" --disable-render-loop --windowed --resolution 800x450 --audio-driver Dummy --path game -s res://devtools/jacket_motion_preview.gd -- "$OUT"
```

| Hip load | Original shirt edges, x pixels | Revised |
|---|---|---|
| Neither | 377–424 | 377–424 |
| Wearer's left | 377–424 | 377–430 |
| Wearer's right | 377–424 | 370–424 |

These are means over rows 364–373. In the walking replay the visible opening also varies with occlusion, camera angle and step height. The far panel is partly hidden in oblique views. [Linux results](../../BENCHMARKS.md#jacket-motion--2026-12-25).
