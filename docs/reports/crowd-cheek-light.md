# Cheeks in backlight at five metres

![Three angles in the suburb replay](../screenshots/realism/crowd-cheek-light-street.png)

**Detailed model, previous crowd, revised crowd** from top to bottom. The [Laptop replay](crowd-hairline.md) holds a walker in a glance at five metres with 20 people visible. The change is most apparent in direct morning sun below.

![Profiles in sun on Laptop](../screenshots/realism/crowd-cheek-light-side.png)
![Front in sun on Medium](../screenshots/realism/crowd-cheek-light-front.png)
![Three-quarter in shade on Laptop](../screenshots/realism/crowd-cheek-light-shade.png)

In [MOT17-09 around 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,6.6) the side of the face rolls into the jaw and a lighter ear fold sits against the hair. In [MOT17-02 around frames 390 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) the cheek still has a gradient in the shade. Exposure and compression differ between the two clips. Only the game comparisons below share the lighting.

| Profile, mean luma ± spread on a 0–255 scale | Previous | Revised | Detailed |
|---|---:|---:|---:|
| First walker | 44.0 ± 0.4 | 57.5 ± 1.8 | 60.9 ± 3.3 |
| Second walker | 20.9 ± 0.2 | 24.6 ± 0.9 | 24.8 ± 1.2 |

Average each column over three rows and take the mean and standard deviation across ten columns. Within the 112 × 126 tiles these patches start at (44, 61) and (45, 59). Turning off cast shadows in an isolated diagnostic left the original means near 44 and 21. The crowd shader lacked the detailed shader's backlighting. Restoring it lifts the dark side in sun. The five shaded crops are unchanged in luma and still look flat.

![Detailed, previous, rejected and revised ears enlarged twice](../screenshots/realism/crowd-cheek-light-ears.png)

In the third row a stronger rim, altered normals and a darker hollow make the ear look like a closed ring. Independent review rejected this version. The last row keeps the old normals and admits a little more light at the rim. The fourth walker's hair still ends abruptly across the ear.

![Every other tick of the turn](../screenshots/realism/crowd-cheek-light-turn.png)
![Older walkers](../screenshots/realism/crowd-cheek-light-silver.png)

Previous above revised. Follow a 7 × 7 patch ten pixels left of centre and 32 below the moving crown in the middle walker's crop. Across 13 ticks at 60 Hz the largest change in mean brightness between ticks fell from 3.14 to 2.76 levels. Mean absolute pixel change rose from 2.08 to 2.14. The shadow still cuts diagonally across the cheek during the turn. Facial hair and the shape beneath the ear remain conspicuous at the detail change.

[Linux checks and costs](../../BENCHMARKS.md#crowd-backlighting--2026-12-28)
