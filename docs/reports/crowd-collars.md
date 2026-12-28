# Fitting the crowd neckline

![Five metres from a walker in the suburb replay](../screenshots/realism/crowd-collars-street.png)

**Detailed model, previous crowd, revised crowd** from top to bottom. The same [late afternoon glance](crowd-hairline.md) on Laptop keeps 20 residents visible. Watch the red fabric meet the neck. The crowd hoodie now curves down at the front and rises at the back. Its hood still lies flatter than the detailed one.

In [MOT17-09 at 4.1–4.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.1,4.3) the blue polo opens below the collar points. [The profile at 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,6.6) and [MOT17-02 around frames 390 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) show the edge running down from the nape towards the chest. Over 19 columns the polo dips about 8 px at the centre and the two side views fall roughly 10–14 px. These are local colour crossings in compressed footage. Scale, garment, pose and lighting differ from the game.

![Medium in sunlight](../screenshots/realism/crowd-collars-front.png)
![Laptop in shade](../screenshots/realism/crowd-collars-shade.png)
![Laptop in profile](../screenshots/realism/crowd-collars-side.png)

| Five-metre view, median across five people | Previous | Revised | Detailed |
|---|---:|---:|---:|
| Front, columns on the most common edge row out of 19 | 19 | 6 | 8 |
| Front, centre below the two ends | 0 px | 2 px | 2.5 px |
| Three-quarter, vertical span | 0 px | 5 px | 7 px |
| Profile, vertical span | 0 px | 2 px | 4 px |

Trace the largest single-row drop in red minus blue near each neckline, using green on the red jacket in profile. Use three-column medians for the centre, the ends and the span. Count repeated heights before smoothing. The fourth profile is less reliable where hair and the strap overlap the edge. The two raised profiles still look too shallow. An independent review spotted that the grey crew sat 5 px low in the first curved version. Raising the sides and back brought its median edge to row 97, matching the detailed profile. Its fall towards the chest increased from 1 to 4 px.

![Eight garments on the same template, previous over revised](../screenshots/realism/crowd-collars-grid.png)

These magnified five-metre views hold the template, skin tone and dye fixed. The shader now reads the wearer's cut. From left, tee, stripe, shirt, knit, jacket, hoodie, overshirt and vest. The jacket and overshirt still share an opening.

![Looking up, rejected trial over correction](../screenshots/realism/crowd-collars-throat.png)

A low camera exposed a blue band below the chin on both shorter necks. The rear shirt edge reached the triangles where the face texture coordinates begin. The revised edge stays below that join. The automated view finds zero blue pixels along either throat, down from eight on each in this trial.

![A turn sampled every two ticks at 60 Hz](../screenshots/realism/crowd-collars-turn.png)
![Older walkers at five metres](../screenshots/realism/crowd-collars-silver.png)

These pairs show previous over revised. The shoulders still have angular joins. Facial hair disappears on the switch and a triangular shadow flattens the cheek and jaw. Speckles remain around hair and clothing in the street replay. [Linux tests and costs](../../BENCHMARKS.md#crowd-necklines--2026-12-28).
