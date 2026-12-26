# Cheek contour during a turn

[Quarter-speed replay](../screenshots/realism/cheek-contour.mp4) of the [passing glance](glance-release.md), 24dc7e3 left and revised right. Watch the dark band from below the eye toward the ear in the opening profile.

In [MOT17-09 at 14.1–14.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.1,14.8) the gray-shirted walker has a continuous rounded cheek down to the jaw. In [MOT17-02 at 11.3–12.1 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.1) the shaded face turns toward the camera with a broad transition below the eye. These clips inform shape qualitatively. The relative effects of age and individual variation are authored.

Previously the same narrow depression sat below every cheekbone. The mesh builder now uses a seeded fullness value to widen the cheekbone transition and vary the lower cheek. With seed 442 and fixed skull dimensions, the lower cheek was 2.69 mm inside a chord from jaw to cheekbone at both tested ages. It now sits 1.04 mm outside at 34 and 1.27 mm inside at 78. The regression samples one cross-section.

For ticks 113–123 the mean range of row brightness across the cheek fell from 25.46 to 20.56 (8-bit grayscale, original 640×360 renders, x=265–304, y=190–235). This is specific to the lighting and angle. The jaw underside still has a sharp shadow and the eyes look fixed near the end of the turn. [Linux measurements](../../BENCHMARKS.md#cheek-contour--2026-12-24).
