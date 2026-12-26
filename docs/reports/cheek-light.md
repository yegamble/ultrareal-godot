# Cheek light at five metres

A hard boundary crossed the mouth and chin as the red-haired walker turned. Compare the gradual change on the cheeks in [MOT17-09 at 4.4, 6.5 and 8.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4,8.2) and [MOT17-02 at 11.8, 12.9 and 15.0 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.8,15.1). Across those samples the steepest two-pixel fall was 4.8–12.2% of the lit side. The images differ in ambient light, scale and lens blur. Use these values only as examples.

![31bd349 above 5cee40c. Medium front, Laptop oblique and two profiles](../screenshots/realism/cheek-native.png)

[Same pixels at 3×](../screenshots/realism/cheek-zoom.png)

## Isolate the cause

![Profile at twice native size. Original, shadows off, clay, clay without shadows, unlit skin and revised](../screenshots/realism/cheek-controls.png)

The steepest drop in the first profile stayed at 30.9% with sun shadows disabled. A constant matte material reached 38.3% with or without shadows. Unlit skin had only a 1.1% step. Smoothing the chin normals through two extra rows left the cheek unchanged. The near material had suppressed light spreading across most of the face. Restore that response below the eyelids and outside the nose and lips. The material still uses the same textures, geometry and lighting passes.

## Measure the roll into shade

Use the [satchel walk and camera](satchel-arm.md#camera-and-limitations), 1600×900. Average display luma in three rows centred at y. Compare columns two pixels apart and divide the largest drop by the mean of the first two columns. Also check the entire fall between the first and last two-column means. A featureless cheek would have a small step too.

| View and tick | Inclusive x, y | Steepest step | Total fall | Width from 20% to 80% of fall |
|---|---|---|---|---|
| Front 87 | 802–810, 331 | 28.1 → 19.8% | 49.4 → 40.7% | 2.6 → 3.0 px |
| Oblique 93 | 795–806, 342 | 27.2 → 21.5% | 55.4 → 50.1% | 3.1 → 3.9 px |
| Profile 74 | 781–797, 346 | 30.9 → 23.1% | 49.1 → 50.6% | 2.2 → 3.4 px |
| Profile 93 | 781–797, 343 | 33.9 → 23.6% | 49.0 → 48.8% | 2.0 → 4.8 px |

The first mask lowered Laptop lid contrast from 9.9 / 13.5% to 5.6 / 7.8%. Starting the effect well below the eye left the first Medium cheek at 28.4%. A shorter transition restored both lid readings. The [five-person check](eye-lighting.md#reproduce) now prints the cheek readings on `curls Medium`. At (576,334) and (805,310) the steepest drops fell from 28.6 / 29.0% to 23.6 / 23.7%. Nose separation stayed at 9.0 / 5.8%.

![Medium turn, old above new at ticks 6, 12, 18 and 24](../screenshots/realism/cheek-turn.png)

[Medium daylight and side light](../screenshots/realism/cheek-falloff-med.png) · [Laptop daylight and shade](../screenshots/realism/cheek-falloff-lap.png) · [Live street check](../screenshots/realism/cheek-street.png). Each pair starts with the old build. The live walker moves between captures. The mouth corner still sits in a dark band on one face and the shaded ear merges with the neck. The steps remain steeper than the street examples.
