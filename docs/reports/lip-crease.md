# How the lip crease ends

The same horizontal dash crossed several different faces at five metres. In [MOT17-09 at 4.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4,5) the open mouth of the pedestrian in green has a strong shadow in the middle that fades on the right. In [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.5) the mouth of the pedestrian in blue also loses its far corner. Both shadows cross a row boundary over nine columns. Head roll, speech and viewpoint all affect this. Match apparent head size, since the original cameras' distances are unknown.

![Four Medium and two Laptop faces, front and oblique walk and a turn. Original above the revision, at native resolution](../screenshots/realism/lip-crease.png)

[Enlarged](../screenshots/realism/lip-crease-zoom.png) · [Front, three-quarter and profiles](../screenshots/realism/lip-crease-poses.png) · [Sun, shade and side light](../screenshots/realism/lip-crease-cast.png) · [Walking turn](../screenshots/realism/lip-crease-turn.png)

## A dark centre with softer corners

Take the mean 8-bit greyscale in a three-pixel horizontal strip. Subtract it from the average of the same strip two rows above and below. Keep the strongest dip within two rows of the mouth. Repeat four columns to either side. Values below are rounded, left to right. The [five-metre preview](eye-lighting.md#reproduce) prints the first two game measurements for `curls Medium`.

| Sample | Pixel centre | Original | Revised |
| --- | --- | --- | --- |
| 09 | 618,181 | 70 / 130 / 19 | — |
| 02 | 530,240 | 12 / 14 / 3 | — |
| Medium red | 571,343 | 31 / 50 / 52 | 24 / 50 / 43 |
| Medium blue | 799,317 | 42 / 32 / 46 | 26 / 42 / 30 |
| Laptop tied hair | 565,349 | 20 / 31 / 29 | 19 / 29 / 23 |
| Front, tick 87 | 798,340 | 40 / 51 / 34 | 41 / 48 / 26 |
| Oblique, tick 93 | 792,352 | 46 / 51 / 35 | 32 / 40 / 33 |
| Turn, tick 24 | 580,336 | 34 / 42 / 32 | 32 / 39 / 21 |

The mesh now bends the lip rows and beard together while retaining the centre and the rounded-vowel coordinates. Across 16 fixed-skull identities the corners moved from exactly level to −1.93 through +2.21 mm at 230 mm head height. Geometry alone barely changed the five-metre shots. The first shader trial pinched the smile into a V. The revision separates left and right lift, tapers the line into the cheeks and shades the hollow beneath the lower lip. Independent review preferred the new smile but found little difference in several faces. In the blue shirt the right end now lifts a pixel, and the oblique walk crosses two rows too. The frontal redhead and the walker in knitwear still have the same darkest row across nine columns. The tied-back resident actually lost a row of variation.

## Moving checks

![Speech in profile and behind a moustache, each with original above revised](../screenshots/realism/lip-crease-speech.png)

The [profile replay](mouth-stability.md) had a 28.49-level peak notch and 118 dark samples on the original. The first combined treatment raised the peak to 29.56, close to the limit of 30. Blending back towards the original shading at close range gave 27.27 with 102 dark samples. Run the same preview with `beard` to check the upper lip through rounded vowels. Both runs showed zero exposed moustache pixels and nine lit incisor columns. The blocky moustache edge is still conspicuous at this distance.

![Paused Laptop walker on the street at five metres, original left and revision right](../screenshots/realism/lip-crease-street.png)

The [street camera](nape-light.md#check-the-street-view) followed the same walker in two separate runs. Footfall and lighting differ slightly. The street run submitted one near rig and 21 crowd residents. Godot warned of leaked ObjectDB instances on exit after saving the frame. The matched rig shots above are the better control. The matching dark eyes still make the expression look artificial. Tier 2 Characters remains open.
