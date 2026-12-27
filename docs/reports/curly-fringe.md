# Curls and the satchel hand at five metres

The [street replay](authored-orbit.md#in-the-street) exposed two issues. The fringe formed a hard sawtooth and the hand appeared to pass through the trousers. Here the same walker enters the detailed rig on Laptop, before (42f9b1a) and after (ec156de). These two live runs caught different strides. Use the controlled pairs below to judge the changes.

![Morning street, previous and revised](../screenshots/realism/curly-street.png)

## Forehead and ear

In [MOT17-09 at 4.4 and 14.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4), skin shows through the fringe before light reaches the forehead. The grey crown in [MOT17-02 at 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) retains small changes in brightness even where the outline is soft. Haircuts, camera response and lighting differ. The footage gives a comparison at similar pixel scale only.

![Previous and revised, daylight above shade, 4×](../screenshots/realism/curly-roots.png)

On the 44-column near shell the shortest waves had about three samples per curl. Damping them and tucking the side curls behind the ear helped the profile. Independent review caught a harder forehead edge in the first version. The median transition narrowed from 1.44 to 1.36 pixels. Reusing the sparse scalp coverage broadened it too far at 3.26–3.31. Tapering the coverage across the front gave **2.39 pixels**, against 2.95 and 2.01 in the two street samples. The largest single step per column fell from a median 51.1% to 35.6% of the transition. The street examples measured 29.4% and 34.2%.

Across five seeds the local RMS deviation of each root from its two neighbours fell from 6.5–8.3 to 2.8–5.2 mm while sweep still spans 29.5–37.5 mm on a 230 mm head. Mean one-pixel crown contrast changed from 12.5% to 12.0% against 13.1% on the grey crown. Aligned pan luma RMSE across the head fell from 1.71 to 1.68 levels. The right temple still flickers in one spot, with a worst step of 22 levels, up from 14.

![Medium, old above new for each heading](../screenshots/realism/curly-medium.png)
![Medium glance, old above new](../screenshots/realism/curly-turn.png)

## First detailed stride

In the 4.4 s street sample the fingers remain distinct from the leg alongside a bag. The crowd pose remembered pitch and elbow bend but lost the sideways reach. On recovery an outdoor satchel walker now starts with at least their usual arm roll. The steady swing remains the same.

![Five matched pauses with the hand framed tightly, old above new](../screenshots/realism/curly-satchel.png)

A separate offline check compared skinned triangles, including hip folds, across 16 starting phases and 21 detailed ticks per phase. Hand against trousers went from **60 to 0 of 336** intersecting samples (13 to 0 of 16 first ticks). Minimum sampled hand vertex clearance reached 23.7 mm. Hand against bag went from 3 to 0 and sleeve against trousers from 49 to 0. Sleeve against bag remains common at 149 versus 151, with first ticks worse at 6 versus 4. Bag against thigh remains at 130. The regression in test_people uses a simpler horizontal clearance check and a 20 Hz crowd lead-in.

## Reproduce

Use the [portrait procedure](resident-portraits.md#reproduce) with the ec156de capture script on both builds. Run `residents Laptop pan`, `residents Laptop shade`, `curls Medium` and `curls Medium turn`. The last two deliberately give the five walkers the same haircut. [Native crops](../screenshots/realism/curly-native.png) follow this order, previous above revised. For the pan translate each frame right by its index and take the median of nine frames. Sample 19×12 at (344,309) and 12×13 and 14×13 at (605,146) and (223,103) in the 960×540 footage. In each column interpolate 20–80% of the running rise from the darkest sample before the final four rows to the median of the last three. Ignore spans under 30 luma levels. For the grey crown average absolute horizontal and vertical neighbour differences over 21×9 at (584,209) and divide by mean brightness.

For the local hand replay use the first flat-ground resident with satchel at 1.425 m/s, 150 crowd ticks at 60 Hz, then phases 0 through 15/16 in steps of 1/16 at promotion. The hand plate uses phase 1/8 at ticks 1, 6, 11, 14 and 107, 14 frozen draws each, 5 m horizontal distance, +0.35 radians and a 7.2° telephoto field of view. The street view repeats the earlier Laptop setup at +0.35 radians and 42°, 35 active and 22 visible on both runs. An initial world freeze produced Jolt contact warnings. Both captures here used normal scene pause and logged none.

[Linux measurements](../../BENCHMARKS.md#five-metre-variation--2026-12-26) cover the unchanged crowd. Tier 2 Characters remains open. Look next at the bright ear crescent, the blocky grey curls, washed-out eyes, stiff shoulders and sleeve contact with the satchel.
