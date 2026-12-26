# Cheek shading through a turn

[Matched replay at 0.4×](../screenshots/realism/cheek-profile.mp4). Left is 33f04cd. Male seed 11 walks at 1.25 m/s while turning from profile, ticks 18–52 sampled every other tick at 60 Hz.

In [MOT17-02 at 11.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.6) the pedestrian in blue shows a broad shaded cheek in profile. In [MOT17-09 at 14.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4) light rolls across the nearer walker's cheek toward the jaw. The reference faces are small. They inform the overall shape of the light, not a numeric target.

The simulated face showed horizontal light bands from ear to mouth. Filter the detailed mesh's side normals once at build time using seven vertical samples with a taper toward the eye, lips and jaw. No vertex positions change. Peak angle from the midpoint of adjacent normals dropped from 1.29–1.63° to 0.65–0.86° across four seed-11 body types.

For the ten profile frames through tick 36, track the leftmost baseline red channel above 165 in x 245–339, y 188–274, taking median y at that x. Average 8-bit grayscale across x offsets 50–89 over y offsets −2 through 57. Subtract the mean of rows four pixels above and below each interior row. The mean within-frame standard deviation of this residual fell from 0.729 to 0.604 levels (17%). The broader light range rose from 9.07 to 11.40 levels. This is a small shading change. The angular chin and the sharply outlined lower ear still stand out. Only one identity was rendered.

[Linux measurements](../../BENCHMARKS.md#cheek-profile--2026-12-25)
