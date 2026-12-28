# Silver highlights and a clear view through the glance

![Suburb street, original above and revised below](../screenshots/realism/silver-hair-and-glances-street-zoom.png)

In [MOT17-09 at 6.5 and 7.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5,7.4), small bright patches turn through the grey hair. The crown catches more light than the area below the ear. In [MOT17-13 at 19.5 and 19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.65) a walker with thinner hair has broad, softer transitions across the back of the head. Different styles, motion blur, exposure and camera distances limit the comparison.

## Highlights above the ear

![Original and revised front, three-quarter and profile views on Laptop and then Medium](../screenshots/realism/silver-hair-and-glances-combined-zoom.png)

The earlier silver cut had long parallel highlights. [Trial columns](../screenshots/realism/silver-hair-and-glances-trials-zoom.png) show the original, a new bend, wider locks and the selected change. Bending the texture towards each column’s arc lost too much contrast on both presets. The root mean square gradient fell to 7.29 and 7.81, below the existing minimum of 8. A milder bend passed but repeated more. Wider locks left a visible dark spot above the ear. Shortening highlights along the existing sweep keeps the geometry and the width of the locks intact.

Use the [five-metre pan](short-crown-profile.md#reproduction) with the age cast and oblique view. In the 105-pixel hair patch at (790 − frame, 454), median gradient alignment across nine frames dropped from 0.675 to 0.539 on Laptop and from 0.726 to 0.589 on Medium. Contrast stayed close at 8.99 to 8.96 and 9.19 to 9.08. Alignment in the two grey hair patches of MOT17-09 was 0.469 and 0.158 at (160,123) and (401,144). The thinner hair in MOT17-13 measured 0.485 and 0.559 at (209,469) and (100,492), at much lower contrast.

The largest difference between aligned consecutive frames rose from 8 to 13 luma levels on Laptop and 6 to 7 on Medium. Averaging over three by three pixels reduced the new peaks to 2.00 and 1.67. In profile the locks are more mottled, with contrast rising from 9.63 to 11.46 and 9.69 to 11.10. The narrow forehead V persists.

In the paused suburb replay, centred at (787,453), highlights repeated less often at equal intervals. Over the final six draws, peak gradient correlation fell from 0.244 to 0.124 and from 0.160 to 0.088 in reverse order. Use the same gradient vectors as the pan, subtract their mean and measure the normalized dot product across overlapping pixels. Take the largest for integer offsets of 2–5 right and 1–4 down, at least three pixels away with a total horizontal plus vertical shift of at most six. Report the median across draws. These values are sensitive to alignment. The overall direction changed little. The profile at (797,453) was inconclusive, with correlation falling from 0.051 to 0.037 in one order and increasing from −0.023 to 0.107 in the other.

[Street order check](../screenshots/realism/silver-hair-and-glances-order-zoom.png). Oblique above and profile below, original, revised, revised, original.

## Two seconds of walking

![Glance at ticks 0, 36, 60, 72, 96 and 120 on Medium, before above and after below](../screenshots/realism/silver-hair-and-glances-focus-look-zoom.png)

In the previous [glance](mouth-and-limb-weights.md) another head emerged through the jaw. The five walkers in this capture start 95 cm apart and move at 1.28 m/s. With the original headings at least one pair was closer than 60 cm for 106 of 120 ticks. The nearest pair came within 4.3 cm at tick 74. Three background walkers now drift in the direction of travel. The closest pair stays 75.6 cm apart. The tracked path, camera and glance timing are unchanged. A new regression checks all ten pairs over two seconds. This measures root separation in the capture fixture only. Live pedestrian avoidance is unchanged.

[Full group at four moments](../screenshots/realism/silver-hair-and-glances-paths-look.png) · [Laptop glance](../screenshots/realism/silver-hair-and-glances-focus-watch-zoom.png) · [Residents in sun, shade and side light](../screenshots/realism/silver-hair-and-glances-controls-zoom.png) · [Turn](../screenshots/realism/silver-hair-and-glances-turn-zoom.png)

The broad skin tones and dark eyes still look artificial at this distance. Tier 2 Characters remains open. See [Linux results](../../BENCHMARKS.md#silver-hair-and-glances--2026-12-28).
