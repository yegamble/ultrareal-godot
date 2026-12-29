# Catching a speaking turn at five metres

![Street view from the front, three-quarter angle and profile](../screenshots/realism/crowd-speaking-jaw-street.png)

Read down the rows for the detailed rig, the previous crowd model and the revised crowd model. A resident in suburb 7 holds a speaking pose on Laptop at 17:15 in clear weather. This is a staged replay. The same 61-year-old wears a ponytail at a fixed position with the same pose time and camera offsets on both builds. The background simulation had 20 people visible in the first capture and 26 in the second. The dotted hairline and zipper in the street crops could include history from the preceding rig after 12 FSR2 frames. The isolated portraits below start from a fresh viewport.

## Where does the mouth open?

In [MOT17-09 at 4.1–4.4 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.1,4.4), a walker turns and the darkest one or two rows between the lips narrow and reappear. A [backlit turn in MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) shows the centre darkening as the face comes round. The clips show changes in appearance. They cannot tell us which sounds were made or exactly how far the jaw travelled.

![Held vowel comparison on three head shapes](../screenshots/realism/crowd-speaking-jaw-mouth.png)

A narrower lens gives 180 pixels per head here. The top row is at rest. The first attempt in the middle row carried the closed lip outline down into a V. The bottom row keeps the upper lip in place as the jaw swings and the lower lip forms a shallow arc. A second review at street size prompted softer edges where a single pixel covers both lip and opening.

![Frontal sun, five residents](../screenshots/realism/crowd-speaking-jaw-front.png)
![Same five residents in profile](../screenshots/realism/crowd-speaking-jaw-side.png)

These strips return to the row order of the street view. Each resident’s eyes are five metres from the camera. These are native crops of 1600 × 900 game frames at 42° vertical. The detailed rig can turn independently. Compare the middle and lower rows for the effect at identical yaw. The front view on Medium shows a distinct opening on the last two residents. It is still too dark in both shadows. The beard on the third obscures the change. In profile on Laptop the outline under the lower lip moves, though the chin remains angular.

![Oblique sunlight](../screenshots/realism/crowd-speaking-jaw-oblique.png)
![Opposite side with direct sun disabled](../screenshots/realism/crowd-speaking-jaw-shade.png)
![Second cast, ages 35 to 77](../screenshots/realism/crowd-speaking-jaw-age.png)
![Silent control](../screenshots/realism/crowd-speaking-jaw-rest.png)

The obliques use Laptop. The second cast and silence use Medium. The shared portraits are sampled after 132 updates, 70 for the second cast and 269 at rest, at 60 Hz. The first two times deliberately favour visible opening. The last returns the original crowd image pixel for pixel. Hair on the fourth profile still cuts a rigid stripe along the cheek.

## Who is listening?

![Two partners, before above and after below, left speaker then right speaker](../screenshots/realism/crowd-speaking-jaw-turns.png)

Two shared speakers 1.34 metres apart, seen from five metres on Laptop. The columns show ticks 105 and 212 of a 384-tick replay. They now turn toward each other and exchange the gesture as the jaw changes sides. The eyes start before the head. The shared heads still turn only sideways. The independent review found a roughly 39-pixel height difference across 284 pixels between the eyes. The taller person looks past the shorter one. Matching eye height and letting the head settle as the listener takes over are the next tests.

[Measurements and limitations](../../BENCHMARKS.md#crowd-speaking-jaw--2026-12-29)
