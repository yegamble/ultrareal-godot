# Ear folds in profile at five metres

![Original, wider bowl, shading only, wider bowl with shading, final. Medium over Laptop](../screenshots/realism/ear-bowl-trial-zoom.png)

In [MOT17-09 at 7.1–8.0 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.1,8.1), the outer rim catches a broken sliver of light. The hollow below it gives way to a softer lobe. In [MOT17-02 at 10.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.2,10.5), the shaded ear is barely visible. The game showed a smooth oval in the same tones as the scalp. The comparison uses heads of similar apparent size. Video compression, hair, angle and light affect the measurements.

## Shaping the fold

The near mesh uses five existing contours around the ear canal. Lower the tragus by 2.5 mm and lift the small fold behind the notch by 0.95 mm on a 230 mm head. The material attenuates sky light, reflections and subsurface scattering inside the bowl. The rim and lobe keep the light.

Moving the rear fold back 1.5 mm made the shaded pocket flash on Medium. Moving only the rear fold reproduced the 23-level jump. Even a smaller 0.85 mm shift with less movement of the lower cartilage flashed. The final version leaves the rear fold where it was.

![Aligned one-pixel pan. Original, rejected wide bowl with shading, final. Medium above Laptop](../screenshots/realism/ear-bowl-pan-zoom.png)

## Measuring the recess

Use rounded 0.299 R + 0.587 G + 0.114 B. Average five rows through the hollow and compare two adjacent columns to the darker of the two flanking pairs. Take the strongest fractional dip within one pixel horizontally. The lit video frames gave 14.9% at (332,155) and 16.7% at (513,166). A 7.5 s frame varied from −10.4% to 13.8% under one-pixel shifts and is unreliable. The shaded view gave 7.4% at (858,224).

Run `res://devtools/people_five_metres.gd -- <dir> age Medium side check-age` at a fixed 60 Hz with the render loop disabled. Repeat on Laptop. Track the left column of the pair from (354,273) one pixel left per frame. In this fixture the nine-frame median must be 9–18%. The existing motion limit of 18 levels now covers four more columns at the front of the ear.

| Preset | Median dip, before → after | Largest aligned step, 22×26 area | Mean absolute step, 8×15 ear |
| --- | --- | --- | --- |
| Medium | 7.5 → 11.9% | 10 → 9 | 0.80 → 0.82 |
| Laptop | 8.3 → 12.7% | 11 → 13 | 0.97 → 1.06 |

The Laptop ear moves slightly more in brightness. The rear flash is gone. The mean uses x351–358 and y266–280 before alignment. The original narrower temple and nape region still peaks at 6 and 9.

[Frontal pan](../screenshots/realism/ear-bowl-front-zoom.png) · [Different walkers and lighting](../screenshots/realism/ear-bowl-cast-zoom.png) · [Mid-stride glances](../screenshots/realism/ear-bowl-glance-zoom.png)

## Paused street replay

![Front, three-quarter and profile. Original and revised repeated twice](../screenshots/realism/ear-bowl-street-zoom.png)

[Native size](../screenshots/realism/ear-bowl-street.png) · [Street context](../screenshots/realism/ear-bowl-views.png) · [Linux measurements](../../BENCHMARKS.md)

Use the [same replay method](shaded-eyes.md#street-replay) in suburb 7 at 17:15 with the same identity, walk speed and 122 fixed ticks. Switch the near mesh and shader together at each angle. All 12 frames held one near rig and 19 crowd instances with 34 residents active at pause. Exposure still changed between captures. A skin patch at x796–798, y470–476 in profile fell from 99 to 89 levels. Use local ratios.

- At (802,473) in profile, the dip went from 3.8 to 10.2%, then 4.1 to 10.5%.
- At (814,473) in three-quarter view it went from 2.8 to 6.8%, then 5.6 to 8.6%.
- The frontal ears show only a few columns. Compare the three columns from x776 and x816 at y470–476 to the same width four pixels inward. Darkness increased by 0.4–1.5 percentage points. The change is easy to miss at native scale.

An independent review found the rim stayed attached in the turn and the lobe remained soft. The evenly arched brows, round sockets and regular scallops along the grey fringe still look artificial. Tier 2 Characters stays open.
