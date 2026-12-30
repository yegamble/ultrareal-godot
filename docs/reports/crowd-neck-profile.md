# A level gaze and a softer hairline at five metres

![Five people at rest, each view before and after](../screenshots/realism/crowd-neck-levels.png)

Each pair shows 4fb3e6c above fc04a2c. The 35–77 age group stands at eye distance 5 m for 132 ticks at 60 Hz. Use a 42° vertical field of view at 1600 × 900 with morning sun. Front and rear three-quarter are Medium, opposite profiles Laptop. Crops retain the original pixels.

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.16,10.87) the pale coat and purple jacket move with shoulders forward and chins level or slightly lowered. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.23,16.90) the short cut narrows into the neck and the walker looks across the street. Those observations guide the pose. Video scale, pitch and compression preclude matching a specific person's angles.

## What was lifting the chin

The neck and skull already counter 90% of the chest and spine pitch. A second correction lifted the face as the back rounded. With that removed, the three residents with bent backs (second, third, fifth) went from +2.53°, +1.09°, +3.98° elevation to −0.61°, −0.36°, −0.86° in the still. The two upright controls stayed at −0.11° and −0.16°.

Over one second after settling, the largest upward tilt at full stoop was 10.75° standing and 10.37° walking. Both now stay within 1.73° of level. Chest motion stayed the same. A seated speaker can still look up or down to a partner 39 cm higher or lower. The eye direction error fell from roughly 5° to below 0.01° in this fixture.

The neutral hm08 head gains only 0.15 mm in rear depth between 54% and 59% of chin-to-crown height, normalized to 230 mm. The detailed adult model went from 1.66 to 0.16 mm at the standard depth. The wider 46.9–59% interval still gains 3.08 mm against 1.70 mm. This change projects to about half a pixel at most on the standard head. It was hard to pick out unaided.

## The line across the neck

![Progression of three receding cuts under the same light](../screenshots/realism/crowd-neck-taper.png)

Independent review found that the brightest upward step from dark hair to skin fell on a single scanline across nine columns of the red jacket's nape. The rows show the original, more skin between roots, an uneven cut added to that trial, then the final taper with surface normals following the neck at the bottom. The three trials include the pitch and skull changes. For each 112 × 126 crop, average luma (0.299 R + 0.587 G + 0.114 B) across x 47–55 in each row from y 55 to 66. Take the largest positive difference between successive means.

| Nape | Original | More skin | Uneven cut | Final |
|---|---:|---:|---:|---:|
| Red | 50.6 | 48.7 | 29.4 | 11.4 |
| Glasses | 13.1 | 17.2 | 9.4 | 6.2 |
| Blue | 12.9 | 9.7 | 9.0 | 8.7 |

The red cut now peaks in the same row in at most three columns. The dark cut still lines up in seven. These are checks for a straight lighting edge in one pose. The sharpest remaining differences include the solid dark mass behind the ear and the similar skull outlines.
