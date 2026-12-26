# Overshirt sleeves in motion

[Matched walk and turn, 0.4×](../screenshots/realism/sleeve-checks.mp4). Left is 8c36b42. Male seed 11 walks at 1.25 m/s, centred for inspection, ticks 18–52 sampled every other tick at 60 Hz.

In [MOT17-09, 5.23–5.43 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.23,5.43) green cloth continues over the shoulder as the wearer raises a hand. In [MOT17-02, 7–7.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.8) the purple outer layer continues around the upper arm by the bag. Both support fabric continuity. Neither provides a plaid pattern measurement.

The simulated overshirt switched to solid blue on the arms. The detailed mesh now carries the same print down each unbent sleeve, folded symmetrically at two meridians to avoid interpolation through the wrap. The print follows skinning and turns inside the cuff. Four repeats around the arm are an art choice. Taper narrows them at the wrist.

At tick 18 in the 800×450 source, average grayscale across x 452–469 on the sleeve and 414–423 on the chest. Count local minima at y 155–273 darker by over three levels than both rows 14 pixels away, merging adjacent ties. Chest bands stayed at y 190 and 237. The sleeve went from zero to two at 187 and 239. Alignment varies with perspective and flexion. Only one wearer was rendered. The face still has conspicuously flat cheeks and a hard jaw contour in profile.

[Linux measurements](../../BENCHMARKS.md#sleeve-checks--2026-12-25)
