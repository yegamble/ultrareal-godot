# Lower eyelids at five metres

[Paused suburb walker](../screenshots/realism/lower-lid-street.png) · [Street context](../screenshots/realism/lower-lid-street-wide.png) · [Five residents](../screenshots/realism/lower-lid-cast.png)

![Original on the left and revision on the right, enlarged three times](../screenshots/realism/lower-lid-eyes-zoom.png)

[Native crops](../screenshots/realism/lower-lid-eyes.png) show the red-haired walker in Laptop sun, Medium sun and Laptop shade, followed by the tied walker in sun and two residents in side light. The dark band at the eye was ending abruptly against the skin. The darkest centre was already close to the street examples.

## What the clips show

In [MOT17-09 at 14.4 to 15.3 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4,15.3), the skin below the nearer eye becomes brighter over several rows. Six frames gave a largest one-row increase of 21.5–28.8% of cheek brightness with 61–69% central contrast. [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) gave 20.8% and 58% in deeper shade. These are local observations. Different blur, lighting, scale and exposure limit the comparison.

For the first clip use (342,144), (289,137), (234,126), (202,127), (136,110), (100,105) at 14.4, 14.7, 14.9, 15.0, 15.2 and 15.3 s, then (525,228) in the second. Average the middle five columns of display luma on each row. From the first iris row down four rows, take the maximum increase. Divide by the mean over seven columns four and five rows below the starting row. Central contrast compares the middle 3×2 eye patch to the same cheek sample.

## Change and checks

![Successive trials in sunlight and shade](../screenshots/realism/lower-lid-trials.png)

From left, 3412f64, clipping the lash by the moving iris rim, a wider aperture filter, a curved shadow concentrated under the iris, and the selected version. The first two sharpened the transition on the neighbouring eye. The selected shader uses the eyelid arc to attenuate upper-lash spill, especially at the corners, and carries the shadow into the lower skin fold. The lower edge stays attached to the lid during glances. The correction fades out at a closed blink and at close range.

| Red-haired walker (356,326) | Steepest rise | Central contrast |
| --- | --- | --- |
| Laptop sun | 29.7 → 24.8% | 64.9 → 65.2% |
| Medium sun | 33.2 → 28.9% | 60.7 → 60.4% |
| Laptop shade | 35.2 → 28.9% | 83.8 → 83.6% |

The tied resident at (572,332) had a steeper edge in sun, from 19.9% to 21.6% on Laptop and 14.3% to 16.1% on Medium. The red-haired resident in shade still has very dark eyes. To reproduce, run `res://devtools/people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and `-- <scratch-directory> residents Medium check-lid`. The 1600×900 regression fails above 31% or when the centre drops below 50% contrast or the visible band narrows below five pixels. It failed with the previous shader and passed after the change. The separate side-lit temple regression also passed.

![Original above revision, left, centre and right gaze, then two closed controls](../screenshots/realism/lower-lid-gaze-zoom.png)

[Native gaze crops](../screenshots/realism/lower-lid-gaze.png). Use separate launches with `gaze Medium` and each of `left`, `centre`, `right`, `closed-left` and `closed-right`. In adjacent 3×3 patches starting at (787,323) and (801,323), left to right gaze changed the two halves by +19.8 / −20.4 and +16.0 / −16.2 grey levels. Each kept at least 96% of the original response. The row below shifted by at most 0.7 levels in either half. Both closed controls matched the previous renders pixel for pixel.

![Same paused walker in the suburb, before on the left](../screenshots/realism/lower-lid-street-zoom.png)

Laptop, suburb seed 7 at 08:15. Pause the walker, use an eye-height camera at five metres with a 42° vertical field, and swap just the near material for each paired view, allowing 16 draws. The front eye at (808,456) measured 31.2 → 30.5%. The raw jump held at 47 grey levels. The three-quarter view at (795,456) measured 31.4 → 29.4%. Exposure moved several levels between shots. The live difference is much subtler than in the controlled lighting. The profile is included for shape review. Short curls, featureless cheek planes and a fixed expression still give the model away.

## Motion and follow-up

In the [one-pixel camera pan](../screenshots/realism/lower-lid-pan.png), the mean lower edge across nine positions went from 31.9 to 25.8%. The centre stayed 65–67% darker than the cheek. The sheet shows offsets 0, 2, 4, 6 and 8. In the [walking turn](../screenshots/realism/lower-lid-turn.png) at ticks 0, 6, 12, 18 and 24, contrast at the weakest sampled open eye (592,323 at tick 12) held at 33.0 → 33.3%. Both sheets show the original above the revision.

In a separate review against the two clips the profile eye was just two pixels wide. The lack of separation between cheek, jaw and neck stood out more, especially below the pointed sideburn. Adjacent 2×2 patches on the profile cheek (x 788–799, y 464–469) span roughly 127–131 grey levels, compared with 168–182 in MOT17-09 at 6.5 s (x 169–180, y 142–147). Recheck the shape and light across the jaw on several people before changing it. These are different faces under different light.
