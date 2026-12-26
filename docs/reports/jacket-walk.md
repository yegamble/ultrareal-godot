# Open jackets on a walking turn

[Matched replay at 0.4×](../screenshots/realism/jacket-walk.mp4). Left is 7ccf50b. Seed 11 walks at 1.25 m/s and turns from an oblique view toward the camera. Watch how much of the white shirt shows below the waist.

In [MOT17-09 at 5.23–5.43 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.23,5.43) the green jacket draws together above a wedge of white fabric. In [MOT17-02 at 7–7.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.8) the purple outer layer hangs unevenly around the bag and moving arm. These are qualitative observations. The profile dimensions are authored.

The original shader held a fixed 104 mm gap below mid-chest at reference stature. The new near mesh supplies the same curved opening to the surface relief and the shader, varying the waist and left/right offset by identity. The three test residents have 43, 56 and 87 mm waist gaps at reference stature for both jacket and overshirt. The first trial left sharp folds at oblique angles. Increasing the depth transition from 15 to 32 mm softened them.

| Visible undershirt at tick 52 | Original | Revised |
|---|---:|---:|
| Upper chest | 63 px | 65 px |
| Waist | 52 px | 22 px |
| Lower hem | 53 px | 50 px |

Median pixel count over ten rows starting at y 180, 300 and 380 in the 800×450 PNGs, x 340–439, red above 136 and absolute red–blue difference below 22. The profile follows existing skinning. The panels cannot yet swing independently of the torso. Distant crowd templates retain the simpler opening. [Linux measurements](../../BENCHMARKS.md#jacket-walk--2026-12-25).
