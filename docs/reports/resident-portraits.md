# Five-metre portraits in sun and shade

Tier 2 Characters, existing Five-metre variation check. The three-hour budget prioritizes matched views and the full crowd over new hairstyles. This covers procedural models. Realistic people remain an open task.

## What stood out

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.8) the short grey fringe crosses the part and the outer outline stays rounded. At 14.4–15.3 s the closest walker's visible eye reads as a tapered horizontal shadow. In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7.2) fine detail recedes under the trees. At 12.9 s the pale crown catches sky light over a darker nape and a high back neckline. The street cameras' distances and exposure are unknown. Only game renders appear here.

Each pair shows 3dfc056 above the revision. These are controlled, paused walking poses at 5 m depth. Laptop residents come first, then Medium walkers.

![Daylight, native pixels](../screenshots/realism/portrait-day.png)

The top two rows below are the same Laptop poses without direct sun. The bottom two use the Medium walkers at alternate angles under low side light.

![Shade and side light](../screenshots/realism/portrait-light.png)

[Threefold head crops](../screenshots/realism/portrait-crops.png) show both original casts followed by both revised casts. Below, the camera tracks the central walker for 0.4 s at 0.1 s intervals.

![Walking sequence](../screenshots/realism/portrait-stride.png)

## Evidence and limits

- The blond walker's highest short lock stood 3.58 mm above the scalp peak. It now sits 1.66 mm below. On a fixed adult head with short cuts seeded 0–126, 34 cuts had a lock that exceeded the crest by over 0.8% of head height. None do now. The minimum lateral spacing of adjacent fringe tips went from 0.01 to 4.25 mm. The outer hair edge at the temple still looks solid.
- The knit and tee now wrap higher around the nape. In the centre Laptop crop, peak skin width across the neckline went from 55 to 41 pixels. Count red > 105 and red minus blue > 20 on each row of x 769–831, y 327–354. At a threshold of 15 the result is 55 to 42 pixels.
- Independent review caught a trial that merged the upper lash with the brow in side light. A second check rejected shallow orbital relief. The chosen brow narrows toward the nose, the lash softens toward the corners and only the exposed eye recovers skylight. In the side-lit centre eye at (810,299), the ridge returned from 0.4% in the rejected trial to 4.5% of nearby skin, previously 4.4%.
- Six decoded MOT17-09 frames at 14.4, 14.7, 14.9, 15.0, 15.2 and 15.3 s gave 5.6–10.5% for one visible eye. This is a diagnostic on one person. Use the brightest ridge between brow and lash in three columns over ten rows divided by mean luma in seven columns at offsets −10, −9, +4 and +5. MOT17-02 was too dark for this measurement.

| Centre walker, screen left / right | Before | After |
| --- | --- | --- |
| Laptop daylight | 8.2 / 17.3% | 2.8 / 13.6% |
| Laptop shade | 50.0 / 49.9% | 36.5 / 36.6% |
| Medium daylight | 5.9 / 11.2% | 6.5 / 13.1% |

The shaded lid is still bright and the bearded walker's left pupil still resembles a dot. A one-pixel pan lowered hair luma RMSE from 1.680 to 1.621. In two 11×11 patches around the Laptop eyes, motion-compensated luma RMSE changed from 2.01 to 1.79 and 2.02 to 2.19. Next inspect that right eye during turns and break up the hair outline behind the ears.

## Reproduce

Run the [five-metre capture](five-metres-faces.md#reproduction) with Godot 4.5.2 and separate output directories. Use the same capture script on both revisions. Run `residents Laptop` alone and with `shade`, `stride` or `pan` appended. Run `walk Medium` alone and with `side` appended. The native crops are 1110×185 at (242,225). See [Linux measurements](../../BENCHMARKS.md#five-metre-variation--2026-12-26).
