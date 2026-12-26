# Faces in daylight and shade

The lower face gave the pedestrians away. In direct light the underside of the nose formed a dark horizontal bar, while the lips nearly vanished. The upper neck also filled the jawline. In the first male test head, the width just above the chin was **88%** of cheek width. It is now **72%**. The samples are near 5.8% and 42% of head height above the chin.

| Earlier · 1fcd271 | Revised |
|---|---|
| ![Earlier face lighting](../screenshots/realism/portrait-before.jpg) | ![Revised nose, lips, eyes and hair](../screenshots/realism/portrait-after.jpg) |
| ![Earlier side view and beard](../screenshots/realism/profile-before.jpg) | ![Revised side view and beard](../screenshots/realism/profile-after.jpg) |
| ![Earlier faces at 3.4 m](../screenshots/realism/distance-before.jpg) | ![Revised faces at 3.4 m](../screenshots/realism/distance-after.jpg) |
| ![Earlier faces under skylight](../screenshots/realism/shade-before.jpg) | ![Revised faces under skylight](../screenshots/realism/shade-after.jpg) |

The mesh now concentrates the same 44 rings around the lips, eyelids and nose. The underside of the nose shares some of the surrounding skin's lighting. A tapered neck leaves the jaw visible. The beard uses the same contours. The shader varies brow and hairline edges, eyelid tilt, skin sheen and the colour of the upper and lower lips.

## Check against the recordings

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5,16), the lip line remains distinct as a person in green turns and speaks. In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13) the face above a pale blue jacket is deep in shade. The second clip is a low-resolution check. Head angle, glasses, exposure and talking affect these measurements. Four frames cannot establish a universal target.

| Frame | Nose centre | Mouth centre | Eye spacing, px | Nose / mouth luma |
|---|---:|---:|---:|---:|
| 09 at 5 s | 525,160 | 525,168 | 17 | 1.27 |
| 09 at 6 s | 260,133 | 262,145 | 23 | 1.80 |
| 09 at 15 s | 191,136 | 192,142 | ~16 | 0.86 |
| 02 at 12 s | 515,236 | 514,240 | ~10 | 1.13 |
| Game left, sun | 136,392 | 142,438 | 89 | 0.50 → 1.00 |
| Game centre, sun | 585,379 | 585,420 | 86 | 0.58 → 1.20 |
| Game left, skylight | 136,392 | 142,438 | 89 | 1.05 → 1.29 |
| Game centre, skylight | 585,379 | 585,420 | 86 | 1.28 → 1.76 |

The change in sun wasn't just darker lips. Relative to the cheek, the left character's nose went from 0.43 to 0.79 while the mouth went from 0.85 to 0.78. Shifting both sample centres together by up to one pixel on each axis gave a range of 0.83–2.29 for nose to mouth in the four video frames, 0.49–0.73 for the earlier sunlit faces and 0.91–1.24 for the revised sunlit faces.

A first attempt made the eye sockets too dark in shade. The centre character's eye to cheek ratio fell from 0.45 to 0.34. Restoring diffuse light to the eyes brought it to 0.46. The lips on this face still look heavy in shade. The most conspicuous cue during speech is the fixed mouth shape. Check it next in a moving conversation, alongside changes of gaze.

## Repeating the check

Use the [capture script](../../game/devtools/pedestrian_capture.gd) in both versions with a private display and isolated save, log and output paths as in [AGENTS.md](../../AGENTS.md). The reference copy used the mesh and shader from 1fcd271. These are controlled views with a fixed camera. The last one removes direct sun and screen-space ambient occlusion.

```sh
"$GODOT" --disable-render-loop --windowed --resolution 800x450 --audio-driver Dummy \
  --log-file "$OUT/log.txt" --path game -s res://devtools/pedestrian_capture.gd -- "$OUT" faces </dev/null
```

Use the original 1160×640 PNGs (face0 and face3) and 960×540 video frames. The JPEGs above are for viewing. Convert to 8-bit luma (Pillow L), then resize with Lanczos by 17 divided by the original eye spacing. Round dimensions and scaled coordinates to the nearest integer. Divide mean luma of a 7×3 patch at the base of the nose by that of the same size patch at the lip line. For cheek controls, average patches six scaled pixels below the eyes. The left eye pair in the image is at (98,334) and (187,334), the centre pair at (542,324) and (628,324).

[Mesh, draw and CPU measurements](../../BENCHMARKS.md#facial-profiles--2026-12-23)
