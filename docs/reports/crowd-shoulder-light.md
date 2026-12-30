# Light across hair at the shoulder

In the [last turn](crowd-nape-and-lids.md#how-hair-falls-over-a-hood), the blond hair cleared the hood but changed colour abruptly across the whole lock. In [MOT17-02, frames 443, 451 and 454](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=14.77,15.13) the blond hair darkens gradually towards the shoulder. In [MOT17-09, frames 435 and 450](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.50,15.02) the strongest contrast follows gaps between dark locks over the pale shirt. The two videos have different blur, lighting and camera distances.

![Silver and blond profiles with shadows on, shadows off, first fit and final fit](../screenshots/realism/crowd-shoulder-light-stages.png)

Read left to right. Switching off cast shadows in the second column left the stripe intact. In the third column each strand’s shading follows its direction across five rows above and below the bend. The last version takes one more row above the bend into account and returns to the original normals earlier towards the ends. The mesh outline, weights, gaps, material and crowd templates are unchanged.

![Five speakers at three instants before and after the change](../screenshots/realism/crowd-shoulder-light-turn.png)

The first three rows show c9cd72b. The last three repeat frames 24, 30 and 36 on b9074e1. Each eye anchor is five metres from the camera. All five speakers wear hoodies and the long cut to isolate the bend. These are native crops from 1600 × 900, 42° vertical field of view, Medium in morning sun. In the fourth column, the number of pixels darkening together across an 11-pixel strip fell from 8–9 to 3–4 through the turn. The lower locks still form one dark mass. The silver cut has a stiff ledge in profile.

![Matched front, three-quarter and profile pairs](../screenshots/realism/crowd-shoulder-light-views.png)

The first pair is Medium in sun, the second Laptop in shade, the third Laptop in sun. The front views look the same at this scale. The second person’s eyes still sit in a wide dark patch. Two trials that let more light reach the upper lid failed the existing walking checks. The first reduced the iris to four pixels. The second restored it to five but lost the outer lid in shade. Both were discarded.

[Measurements, limitations and Linux costs](../../BENCHMARKS.md#light-over-the-hood--2026-12-29). Tier 2 Characters remains open.
