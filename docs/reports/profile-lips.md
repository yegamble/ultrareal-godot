# A stubbled mouth in profile

The striped walker's mouth almost disappeared in side light. Widening the model's lip arc gained half a pixel in projection but deepened a different resident's crease from 18.3% to 27.1%. The final mesh stays unchanged. Where the closed mouth, lower lip and stubble share pixels, a softer reflection just below a rougher, shaded crease keeps them distinct. The adjustment fades with speech and at close range.

![Original above, revised below](../screenshots/realism/profile-lips-lighting-zoom.png)

Left to right, Medium low sun, Laptop low sun, Medium skylight, Medium daylight, front and red-haired profile. [Native crops](../screenshots/realism/profile-lips-lighting.png) · [Both casts](../screenshots/realism/profile-lips-cast.png) · [Trials](../screenshots/realism/profile-lips-choices.png) in order from the original through stronger shadow, revised arch, brighter reflection and final.

## Street comparisons

- [MOT17-09, 16.4–17.45 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,17.45). A short crease and a separate lower contour are often visible between glasses and beard. Median local contrast was 17.2% across seven pauses, from 3.8% in a blurred frame to 34.7%.
- [MOT17-02, 10.4 and 10.7 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,10.7). In shopfront shade the mouth remains a few brightness levels below adjacent skin. Contrast was 15.3% and 12.6%. Motion blur, pose, compression and light differ between samples. These are examples, not universal targets.

## Camera motion

![Original and revised Medium, then original and revised Laptop](../screenshots/realism/profile-lips-pan-zoom.png)

Run `res://devtools/people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and an output directory followed by `curls Medium side check-mouth` or `curls Laptop side check-mouth`. At 1600×900 the camera steps one pixel per frame at the five-metre depth plane. At (330,302), shifted left with the walker, compare the darkest three-column row within ±1 vertically with the average of the two rows on each side at offsets 2 and 3. One column inward, require a dip against the darker side too. Use display luma. The peak is the largest motion-compensated luma change in an 8×8 mouth patch, starting at (329,299).

| Nine frames | Median contrast | Interior vs darker side | RMS change | Peak |
| --- | ---: | ---: | ---: | ---: |
| Medium before | 7.5% | 0.0% | 1.472 | 14 |
| Medium after | 12.3% | 4.8% | 1.409 | 10 |
| Laptop before | 9.8% | −0.8% | 1.510 | 12 |
| Laptop after | 14.8% | 3.6% | 1.547 | 11 |

A stronger highlight passed a still check but flashed on Laptop, reaching 37 in step four. The final result keeps the peak down, with slightly higher RMS on Laptop. Medium sky-only contrast went from 8.9% to 24.6%, lower than the first shader's 36.7%. Daylight went from 2.5% to 7.7% and still looks faint. The frontal crease stayed at 21.6%. The lip-to-chin outline is still too flat and the rear curls form a shelf.

![Walking turn sampled every six ticks, original above](../screenshots/realism/profile-lips-turn-zoom.png)

In a scratch copy of the same fixture, track walker 0 in `curls Medium turn` looking toward (−0.07, 0, 1). For daylight and skylight keep the side headings and use the default sun or hide the sun.

## Suburb at 17:15

![Same resident, prior shader on left](../screenshots/realism/profile-lips-street-zoom.png)

[Native pairs](../screenshots/realism/profile-lips-street.png) · [Street context](../screenshots/realism/profile-lips-views.png)

In suburb seed 7, pause the nearest visible outdoor adult walker with stubble. Use Laptop, 42° field of view and 5 m to eye height. The selected resident is 61. Swap the shader on the same rig for each camera heading and wait 16 draws each time. The mesh inputs are identical. All three pairs kept one near rig and 19 crowd walkers. With temporal reconstruction active, small differences can also come from frame history.

The profile at (780,474) went from 13.4% to 21.5%, with ±1 column ranges of 10.7–13.4% and 15.9–21.5%. The frontal sample at (799,474) went from 23.6% to 25.5% and the oblique sample at (785,474) from 16.1% to 15.9%. Independent review still finds the straight grey hairline and regular vertical bands above the ear conspicuous. Check that resident again before calling the ageing convincing.
