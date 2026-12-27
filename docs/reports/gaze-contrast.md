# Reading gaze at five metres

Across faces and angles the eyes looked like dark strokes of the same width. In [MOT17-09 at 14.4–15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4,15.3) the dark part of the eye stays tucked against the upper lid and one corner catches daylight through a stride. In [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) the eye almost disappears into the cheek shadow. Match apparent size only. Camera distance, exposure and lighting are unknown and a video frame cannot establish gaze direction this precisely.

![Paused front, three-quarter, tied hair, knit, shade and a turn at five metres. Before above revised](../screenshots/realism/gaze-contrast.png)

[Enlargement](../screenshots/realism/gaze-contrast-zoom.png) · [Front and profiles](../screenshots/realism/gaze-contrast-poses.png) · [Laptop and Medium in different light](../screenshots/realism/gaze-contrast-cast.png)

## Can you still see the iris?

Take six 8-bit luma samples across an open eye. Subtract the mean of the darkest adjacent pair from the average of the other four. Divide by the mean of six cheek pixels four rows below. A flat black line scores zero. This measures local contrast and can also pick up shadows from lashes and compression.

The six lit frames gave 26.4, 22.0, 32.7, 29.3, 33.8 and 20.3%. At 14.4, 14.7, 14.9, 15.0, 15.2 and 15.3 s start at (340,145), (285,138), (229,127), (199,128), (133,111) and (97,106). The shaded example at (523,229) gave 6.9%. The examples illustrate the range in these two clips.

| Eye and first pixel | 677806d | Revised |
| --- | ---: | ---: |
| Medium front left on screen, 787,324 | 4.0% | 21.8% |
| Medium front right, 801,324 | 6.8% | 14.9% |
| Laptop three-quarter, 795,336 | 5.9% | 14.9% |
| Laptop tied hair, 569,332 | 2.4% | 16.9% |
| Same eye in shade | 5.5% | 17.9% |

At five metres the broad reflection across the eye and the lid shadow at both corners flattened the iris into a bar. Keep the reflected light at the corners, attenuate it over the moving iris and narrow the lash as the lids close. The adjustment fades away at close range. No added meshes, textures or draws.

Independent review found a fixed stare in the first high-contrast version. A stronger diffuse fill washed the eye out at tick 12. Narrowing the reflection brought the shaded sample to 7.2%, but dropped the daylight sample to 2.0% and lost the eye at two turn frames. The chosen balance makes daylight glances clearer, with a cost in deep shade. The shaded example's darkest two pixels average 8.5 on both builds, while the four surrounding pixels rise from 10 to 13.5. The [two-row measure](eye-lighting.md) of the broader shadow across six shaded eyes increases from 70.6% to 80.7% against 56.8% in the street example. The sockets still look too deep.

## Do both eyes move?

![Open eyes left, centre, right, then closed left and right. Before above revision, enlarged four times](../screenshots/realism/gaze-contrast-directions.png)

In a temporary save directory, run `res://devtools/people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and arguments `-- <scratch> gaze Medium left`. Repeat for `centre`, `right`, `closed-left` and `closed-right`. Launch separately to match shader time and give FSR2 the same history. A continuous trial kept traces of earlier glances. The probe replays the same resident through 150 crowd ticks and 87 near ticks. With the head fixed, move gaze horizontally by ±0.025 in face coordinates. Use `residents Laptop` for the cast and append `shade` for skylight.

For the two frontal eyes above, the darkest pair started at offsets 2 / 2 / 3 and 3 / 3 / 3 before. Now it follows the target at 1 / 2 / 3 and 0 / 2 / 3. Across rows 323–325, compare the mean luma of the left and right three columns at the two extremes. The first eye changes by +20.4 / −20.4 levels and the second by +15.2 / −16.8, against +3.6 / −3.4 and +2.7 / −3.2. The closed pair is pixel-identical in each build. A scratch probe also applied the rig on every approach tick. Its ten face crops agree exactly with this replay. Full frames differ below the head, between rows 391 and 698.

![Tracking a Medium walking turn at ticks 6, 12, 18 and 24](../screenshots/realism/gaze-contrast-turn.png)

The lit eye spans 3 / 2 / 4 / 5 pixels in the walking turn, previously 3 / 3 / 3 / 5. The loss at tick 12 and the heavy shading above are unresolved. The close [blink](../screenshots/realism/gaze-contrast-blink.png) still has speckling during the fast turn. All 44 frames from `turn_blink_preview.gd` match the previous close view and the peak isolated contrast remains 73.1 levels at tick 124.

![Paused Laptop street at five metres, previous left and revision right](../screenshots/realism/gaze-contrast-street.png)

Separate [street runs](nape-light.md#check-the-street-view) caught the same walker about 22 cm apart along the pavement. Both had one near rig and 21 crowd instances. Footfall and exposure differ. Use the replay for comparisons. The blunt hairline and similar facial proportions still give the models away. Tier 2 Characters stays open.
