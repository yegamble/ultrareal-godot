# When the other person answers

[Four-second comparison at 24 fps](../screenshots/realism/talk-comparison.mp4) · [Performance](../../BENCHMARKS.md#conversation--2026-12-23)

Both characters turned, nodded and gestured with sealed lips. These strips show the same half-second of the first speaker before and after the change.

![Fixed lip seam on the earlier face](../screenshots/realism/speaking-previous.jpg)

![Open, narrow, round and spread shapes on the same face](../screenshots/realism/speaking-final.jpg)

## Street evidence

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,6), the person in green purses their lips at 4.2 s, opens them by 4.6 s, rounds them at 4.9 s and opens wider again at 5.1 s. Dark pixels in a 13×5 patch changed from **3 → 16 → 5 → 20**. At 960×540, use 30 fps frames 126, 138, 147 and 153 and centre the patches at (640,178), (601,171), (550,170) and (503,161). The count uses 8-bit luma below 96. Thresholds of 80 and 110 kept the same rise, dip and rise.

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=9,14), the person in the blue jacket turns from profile toward the street between 10.2 and 11.6 s while the shoulders still face the group. The low resolution limits this check to head movement. Both clips are silent. Changes in angle and exposure limit the comparison to timing.

## Replay and corrections

The jaw pivots below the ear and pulls the lower lip, chin and beard with it. The nearby face shader varies the lip width and dark opening while the head can glance away. The gestures and the two speech phrases share a turn clock. The lip motion is procedural and independent of audio.

In the original PNGs of the first person, frames 5, 10, 14 and 18 had **2, 2, 2, 2** dark rows. The first attempt gave **9, 6, 13, 7** and looked too open. Reducing the angle cap from 0.104 to 0.081 radians and tapering the opening gave **6, 4, 9, 4**. Count rows with mean luma below 18 across six pixels starting at x−3, from y−14 to y+16 inclusive. Use (303,232), (296,228), (296,224) and (292,220).

| Reply at 2.50 s · earlier | Revised |
|---|---|
| ![Gap along beard and closed lips](../screenshots/realism/speaker-previous.jpg) | ![Beard follows the jaw as the second person answers](../screenshots/realism/speaker-final.jpg) |

On the far cheek a gap let the background show between beard and face. Tucking the sparse edge into the skin took this from **84 → 0** bright pixels on frame 60 of the second angle. In the 26×26 patch starting at (145,200), skip the leading background per row, then count pixels with red above 130. At thresholds 110 and 150 the revised count also stayed zero.

The [paired test](../../game/tests/test_people.gd) measured 73 and 60 of 300 frames above one quarter of the opening range, no simultaneous openings above 1% and a resting listener. The [mesh test](../../game/tests/test_people_detail.gd) sampled one eight-second cycle at 120 Hz. The centre lower lip dropped 5.93 mm relative to the head, with a largest step of 0.61 mm.

## Repeat

Use the isolated display and output paths from the [portrait check](facial-profiles.md#repeating-the-check) and run [pedestrian_capture.gd](../../game/devtools/pedestrian_capture.gd) with `talk` in place of `faces`. For the earlier capture, use the same tool with the people code from 6494485. Two fixed 512×384 cameras record 96 frames each at 24 fps after one second of warmup. The two actors stand 1.1 m apart on a plane. The solver runs at 120 Hz. A wide view records both actors once per second. The paired test covers in-game partner selection.

The eyes and brows still hold much the same expression during the reply. Check gaze changes and reactions in a real visit or consultation next. The straight beard outline and hair contours are also visible at this distance.
