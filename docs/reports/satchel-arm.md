# Passing a bag at the hip

The sleeve passed through the satchel in the forward swing. In [MOT17-02 around 12.0–12.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,12.6), the blue-grey polo wearer's free wrist moves from nearly below the sleeve to about 23 pixels ahead in a 960×540 frame. The shoulder stays rounded. The [MOT17-09 shopper at 4.4–4.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4,4.9) keeps a low, gathered hand distinct from the dark bag. These are silhouette cues from different views and loads. The joint angles are authored.

![Top before, bottom after. Front, oblique and two profile views.](../screenshots/realism/satchel-arm.png)

Allow the elbow to bend and travel outside the bag. Turn the forearm with the gathering fingers, about the line through the wrist. The forearm twist ranged from 2.0° to 12.8° on this walk. Translating the entire satchel still caught the thigh in 20 of 336 transition samples on a second build. Pivoting the bottom edge about the strap with the solved thigh kept the upper edge close to the jacket.

## Contact checks

Frames with at least one crossing, 5adf389 → b392cfb. The offline check skinned the actual indexed surfaces, including the leg fold displacement, and intersected edges against triangles both ways. No collision queries run in play.

| 60 Hz sample | Frames | Sleeve and bag | Bag and leg |
| --- | ---: | ---: | ---: |
| Red jacket, entering detail | 336 | 149 → 0 | 130 → 0 |
| Red jacket, steady | 81 | 41 → 0 | 23 → 0 |
| Canonical female, entering detail | 336 | 58 → 0 | 145 → 0 |
| Canonical female, steady | 81 | 0 → 0 | 29 → 0 |
| Canonical male, entering detail | 336 | 102 → 0 | 126 → 0 |
| Canonical male, steady | 81 | 14 → 0 | 31 → 0 |

Use the walk in `test_satchel_swing_clears_sleeve_and_thigh`. Repeat with starting phases 0 through 15/16 at intervals of 1/16 for ticks 1–21 and use phase 0 for ticks 61–141. For the canonical builds set the derived seed to 98 and bag to SATCHEL. The new red jacket walk also cleared both pairs at 20, 30 and 120 Hz with the same tick counts. The committed test samples four frames and checks bag edges against skinned limbs before shader displacement. It detected all four collisions on the old code. The 61 focused tests included seated contact, wrist follow-through and walking carriage. Other body shapes, speeds and turns can still clip.

## Camera and limitations

For the plate, use the test walk with the five-metre preview light, cancel root Z travel, place the camera at 5 m horizontal range and 1.55 m height looking at 0.94 m with a 42° vertical field. Left to right, Medium front tick 87, Laptop 0.35 rad tick 74, Laptop 1.22 rad ticks 74 and 93. Capture each in a fresh process with nine held draws at 1600×900, then crop 204×334 at (697,268). Jumping poses between captures left temporal artifacts.

![Suburb 7 on Laptop, previous on left](../screenshots/realism/satchel-street.png)

The live check at 08:15 has one rig and 21 crowd members in both captures. The walker is at a different point in the stride. In shade the hand still reads flat, and the bag is rigid. Separate review of seven staged pairs flagged the hard cheek shadow and poorly separated ear in profile. Check the facial normals and lighting on a fixed turn next.
