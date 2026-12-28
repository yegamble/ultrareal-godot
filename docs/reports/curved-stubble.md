# The stubble line at five metres

![Original above, revised below in the suburb](../screenshots/realism/curved-stubble-street-zoom.png)

The same band of shadow ran from the upper lip across both cheeks. In [MOT17-09, 16.4–17.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.4,17.1) short facial hair climbs towards the ear. Part of the jaw is obscured. Light beside the mouth varies considerably across the two cheeks under a cap in the same clip at 3.8–4.4 s.

## Check the landmarks first

An initial comparison suggested the ridge of the nose needed more contrast. A fixed offset of four to six pixels below the eyes sampled the nostril shadow in the footage. Sampling 40–60% of the eye-to-nostril distance instead gave a luma range of 27–29% of the adjacent cheek in [MOT17-02, frames 390 and 396](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) and 7–8% in [MOT17-09 at 14.9 and 15.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.0). The game already fell between them at 10–13%. Those clips have different light, facial hair, scale and motion blur. The side of the lower cheek retained about 87–93% of the upper cheek luma in these examples. Use that as a clue about where to look.

[Five trials](../screenshots/realism/curved-stubble-options-zoom.png) show the base, regional skin roughness, a deeper nasal sidewall, weaker cheek shadow and the curved stubble line. Roughness barely moved the centre walker's bridge. The extra recess increased the weaker plane contrast from 9.3% to 9.7% in the diffuse Medium pan. The broad cheek intervention failed the existing older walker check in direct light, leaving 4.54 levels of separation against a minimum of five. The curved edge kept 7.20, compared with 11.09 originally.

[Compare original, weaker cheek shadow and curved stubble](../screenshots/realism/curved-stubble-choice-zoom.png). A smooth dip beside each mouth corner lowers the line by up to 24 mm on a 230 mm head. It uses the existing rest coordinates so it stays anchored as the lips move. The centre of the moustache and the sides near the ears keep their coverage. Faces with no stubble skip the calculation.

## Reproduce the check

[Slow frontal pan](../screenshots/realism/curved-stubble-pan-zoom.png), original above revision for Laptop then Medium. Run the [five-metre capture](short-crown-profile.md#reproduction) with `age Laptop forelock` or `age Medium forelock`. At mouth height (803 − frame, 487), measure 3×3 display luma 11 pixels left and right. Divide each by the same cheek 11 pixels higher. Take the lower ratio, then its median over nine positions. The 84–97% guard is specific to the diffuse frontal shot. The original material failed on both presets.

| Preset | Original | Revised |
| --- | ---: | ---: |
| Laptop | 81.5% | 88.1% |
| Medium | 80.0% | 86.8% |

[Front, three-quarter and profile](../screenshots/realism/curved-stubble-profile-zoom.png) · [Older walkers under two lights](../screenshots/realism/curved-stubble-age-zoom.png) · [Two-second glance](../screenshots/realism/curved-stubble-mature-zoom.png) · [Mixed cast](../screenshots/realism/curved-stubble-controls-zoom.png) · [Turn](../screenshots/realism/curved-stubble-turn-zoom.png). Each pair shows the original first. The change is clearest beside the mouth. At a distance the upper lip still looks drawn, the eyes can read as dark dots and the cheeks lack fine colour variation.

## Street replay

[Both render orders](../screenshots/realism/curved-stubble-order-zoom.png). Repeat the [previous suburb capture](dark-hair-reflections.md) at 17.25 h on Laptop. Hold the walking pose and camera at five metres for 16 draws per block. Use medians over the last six. In the 112×113 crop at (744,412) compare 3×3 cheek means on rows 75 and 64 at x=43 in front and x=59 at three quarters. Use x=54 and x=70 respectively for the centre of the mouth.

| Lower cheek as a percentage of upper cheek | Original | Revised | Revised | Original |
| --- | ---: | ---: | ---: | ---: |
| Front | 80.9 | 85.2 | 85.6 | 83.0 |
| Three quarters | 77.9 | 83.0 | 83.2 | 80.6 |

The two original blocks drifted by up to 2.7 percentage points. Both orders favoured the change. Centre-mouth luma remained within 1.2 levels of the original in all four pairs. The white hair specks after a camera cut remain visible. [Linux measurements](../../BENCHMARKS.md#curved-stubble--2026-12-28).
