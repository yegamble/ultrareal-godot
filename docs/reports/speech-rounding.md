# Lip motion during speech

[Matched silent replay at 0.4×](../screenshots/realism/speech-rounding.mp4). Left is ca1ba8b. Male seed 11, head held in profile, production articulation at turn 0.1, ticks 48–82 sampled every other tick at 60 Hz. Watch the forward motion of the lip edges in the second half.

In [MOT17-09 at 4.2–5.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,5.3) the green-clad pedestrian opens her mouth, purses it near 4.9 s and opens it again. In [MOT17-02 at 10.4–11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8) the blue-clad pedestrian's mouth changes shape while turning. The shaded second view is less distinct. Neither clip supplies a depth measurement.

Rounding previously changed colour coverage while the jaw drove the silhouette. The near shader now moves both lips along the head axis with a soft falloff into the cheeks. The authored maximum at a 230 mm head height is 3.8 mm forward or 1.2 mm back. An earlier trial displaced along individual normals and distorted the edges. A held sound follows a turning head and releases on rig reuse.

Run `res://devtools/speech_profile_preview.gd` windowed at 800×450 with a disposable output directory after `--`. It disables temporal reconstruction for this measurement only. At 50% jaw opening, moving rounding from zero to +0.8 advanced the mean lip edge by 3.67 px versus 0.17 px before. At −0.8 it retracted 1.44 px versus 0.06 px before. Nose and chin stayed fixed and the released edge matched neutral. The regression samples the first skin pixel in each row from y 243 through 260.

One identity rendered. The dark mouth opening still looks speckled during fast changes in the ordinary replay. Check temporal reconstruction and beard coverage next. [Linux timing](../../BENCHMARKS.md#speech-rounding--2026-12-25).
